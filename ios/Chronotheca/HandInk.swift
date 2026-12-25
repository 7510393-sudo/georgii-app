import Foundation
import PencilKit
#if !targetEnvironment(simulator)
import MLKitCommon
import MLKitDigitalInkRecognition
#endif

/// Расшифровка рукописи по штрихам — Google ML Kit (P1366): видит порядок
/// и направление движения пера, скоропись читает лучше, чем Apple по
/// картинке. Включается только в Настройках, с предупреждением: словарь
/// языка скачивается с серверов Google один раз, сама рукопись распознаётся
/// на iPad и никуда не уходит. Выключено или словаря нет — Apple, как прежде
/// (`HandDesk.recognize`). В симуляторе ML Kit нет (у библиотеки нет сборки
/// для него) — там всегда Apple.
enum HandInk {
    /// Точка штриха: координаты листа и время в миллисекундах.
    /// Читают её только на iPad (ML Kit), «Мёртвый код» смотрит сборку
    /// симулятора — там ML Kit нет (P1413).
    struct Dot: Sendable {
        // periphery:ignore
        let x: Float
        // periphery:ignore
        let y: Float
        // periphery:ignore
        let t: Int
    }

    /// Строка рукописи — штрихи, каждый — точки (P1413: со знаком абзаца).
    struct Row: Sendable {
        var strokes: [[Dot]] = []
        /// С неё начинается новый абзац: перед ней пустая строка листа или
        /// она начата с отступом. Иначе это перенос внутри абзаца — в записи
        /// строки идут через пробел, а не с новой строки.
        var paragraph = false
        /// Метки штрихов и края каждого — по порядку `strokes` (P1460).
        var seeds: [UInt32] = []
        var lefts: [CGFloat] = []
        var rights: [CGFloat] = []

        var left: CGFloat { lefts.min() ?? .infinity }

        /// Правый край штрихов с такими метками.
        func right(where fits: (UInt32) -> Bool) -> CGFloat {
            zip(seeds, rights).filter { fits($0.0) }.map(\.1).max() ?? -.infinity
        }

        /// Та же строка, но только из этих штрихов.
        func only(_ fits: (UInt32) -> Bool) -> Row {
            var out = Row(paragraph: paragraph)
            for i in strokes.indices where fits(seeds[i]) {
                out.strokes.append(strokes[i])
                out.seeds.append(seeds[i])
                out.lefts.append(lefts[i])
                out.rights.append(rights[i])
            }
            return out
        }
    }

    /// Строка, которую надо прочитать, и что о ней известно (P1460).
    struct Ask: Sendable {
        var row: Row
        /// Запись перед строкой; `nil` — строка идёт следом за прежней.
        // periphery:ignore
        var before: String?
        /// Строкой кончается запись.
        // periphery:ignore
        var ends = true
        /// Прежде читалась с большой буквы — с неё и остаётся.
        // periphery:ignore
        var capital = false
    }

    static var on: Bool { UserDefaults.standard.bool(forKey: Prefs.inkGoogle) }

    /// Язык словаря: русский, если он среди языков iPad, иначе первый.
    /// Нужен только на iPad, как `Dot` (P1413).
    // periphery:ignore
    static var tag: String {
        let langs = Locale.preferredLanguages.map { String($0.prefix(2)) }
        if langs.contains("ru") { return "ru" }
        return langs.first ?? "en"
    }

    /// Штрихи — по строкам самой рукописи, сверху вниз: ML Kit читает одну
    /// строку за раз. Строки ищутся по тому, как написано, а не по клетке
    /// листа (P1399; вместо деления по клетке P1366): рукописная строка
    /// ложится на границу клеток, и высокая буква («б», «в», заглавная)
    /// уходила в клетку выше — слог из середины слова читался отдельной
    /// строкой в начале текста. Высота точек — от верха своей строки
    /// (P1380): с размером строки (`WritingArea`) ML Kit отличает большие
    /// буквы от маленьких.
    static func rows(_ strokes: [PKStroke]) -> [Row] {
        let mids = strokes.map(\.renderBounds.midY)
        let (of, centers) = lines(mids)
        var rows = Array(repeating: Row(), count: centers.count)
        var left = Array(repeating: CGFloat.infinity, count: centers.count)
        for (i, stroke) in strokes.enumerated() {
            left[of[i]] = min(left[of[i]], stroke.renderBounds.minX)
            let top = centers[of[i]] - Pen.line / 2
            let start = stroke.path.creationDate.timeIntervalSince1970
            let dots = stroke.path.interpolatedPoints(by: .distance(3)).map { point -> Dot in
                let at = point.location.applying(stroke.transform)
                return Dot(x: Float(at.x), y: Float(at.y - top),
                           t: Int((start + point.timeOffset) * 1000))
            }
            if !dots.isEmpty {
                rows[of[i]].strokes.append(dots)
                rows[of[i]].seeds.append(stroke.randomSeed)
                rows[of[i]].lefts.append(stroke.renderBounds.minX)
                rows[of[i]].rights.append(stroke.renderBounds.maxX)
            }
        }
        // Абзацы (P1413, снимок автора по 470: перенос строки рукописи
        // становился переносом в записи — «…для айфона и / Алкада»): новый
        // абзац — после пустой строки листа (разрыв больше полутора строк)
        // или со строки с отступом от левого края прежних строк.
        var margin = CGFloat.infinity
        var last: CGFloat?
        for k in rows.indices where !rows[k].strokes.isEmpty {
            if let last {
                rows[k].paragraph = centers[k] - last > Pen.line * 1.5
                    || left[k] > margin + Pen.line * 1.5
            }
            last = centers[k]
            margin = min(margin, left[k])
        }
        return rows.filter { !$0.strokes.isEmpty }
    }

    /// Строки рукописи по серединам штрихов (P1399): номер строки у каждого
    /// штриха и середины строк сверху вниз. Середины по высоте — подряд;
    /// разрыв больше трети клетки строки — новая строка. Кучка, чья
    /// середина ближе 0,6 клетки к соседней (точки над «ё», хвост «у»,
    /// высокая «б»), — не строка, а часть соседней. Затем каждый штрих — к
    /// ближайшей середине.
    static func lines(_ mids: [CGFloat]) -> (of: [Int], centers: [CGFloat]) {
        guard !mids.isEmpty else { return ([], []) }
        let order = mids.indices.sorted { mids[$0] < mids[$1] }
        var groups: [[CGFloat]] = [[mids[order[0]]]]
        for k in order.dropFirst() {
            if mids[k] - groups[groups.count - 1].last! > Pen.line / 3 {
                groups.append([mids[k]])
            } else {
                groups[groups.count - 1].append(mids[k])
            }
        }
        // Кучка выше строки — две строки слились: хвосты «р», «у», «д» снизу
        // и высокие «Я», «Г», «б», скобки сверху закрыли разрыв (P1413,
        // снимок автора по 470: вторая и третья строки читались одной, с
        // потерей заглавных и точек). Такую кучку делят по шагу строк листа,
        // а сетку сдвигают по самим штрихам — по их среднему по кругу, так
        // что строка на границе клеток не режется (P1399).
        groups = groups.flatMap { Self.split($0) }
        func middle(_ g: [CGFloat]) -> CGFloat { g[g.count / 2] }
        // Сливать, пока есть кучки ближе 0,6 клетки: меньшая — к большей.
        var merged = true
        while merged && groups.count > 1 {
            merged = false
            for j in 1..<groups.count where middle(groups[j]) - middle(groups[j - 1]) < Pen.line * 0.6 {
                groups[j - 1] = (groups[j - 1] + groups[j]).sorted()
                groups.remove(at: j)
                merged = true
                break
            }
        }
        let centers = groups.map(middle)
        let of = mids.map { m in
            centers.indices.min { abs(centers[$0] - m) < abs(centers[$1] - m) } ?? 0
        }
        return (of, centers)
    }

    /// Делит кучку (по возрастанию) выше 0,9 строки по шагу строк листа.
    static func split(_ g: [CGFloat]) -> [[CGFloat]] {
        guard let lo = g.first, let hi = g.last, hi - lo > Pen.line * 0.9 else { return [g] }
        let step = Pen.line
        var s: CGFloat = 0
        var c: CGFloat = 0
        for m in g {
            let a = 2 * CGFloat.pi * m / step
            s += sin(a)
            c += cos(a)
        }
        let phase = atan2(s, c) / (2 * CGFloat.pi) * step
        var parts: [Int: [CGFloat]] = [:]
        for m in g {
            parts[Int(((m - phase) / step).rounded()), default: []].append(m)
        }
        return parts.keys.sorted().compactMap { parts[$0] }
    }

#if !targetEnvironment(simulator)
    private static var model: DigitalInkRecognitionModel? {
        guard let id = DigitalInkRecognitionModelIdentifier(forLanguageTag: tag)
            ?? DigitalInkRecognitionModelIdentifier(forLanguageTag: "en-US") else { return nil }
        return DigitalInkRecognitionModel(modelIdentifier: id)
    }

    /// Скачать словарь, если включено и его ещё нет: при включении и при
    /// каждом подъёме листа (вдруг в прошлый раз не было сети).
    static func fetch() {
        guard on, let model, !ModelManager.modelManager().isModelDownloaded(model) else { return }
        _ = ModelManager.modelManager().download(
            model,
            conditions: ModelDownloadConditions(allowsCellularAccess: true,
                                                allowsBackgroundDownloading: true))
    }

    /// Словарь скачан — читает Google (P1380: видно в настройках).
    @MainActor static var ready: Bool {
        guard let model else { return false }
        return ModelManager.modelManager().isModelDownloaded(model)
    }

    /// Прочитанное — по порядку строк, пустое — не прочлось; пусто вовсе —
    /// выключено или словаря нет. `width` — ширина листа, `diary` — запись
    /// дневника перед рукописью: конец уже написанного помогает угадать
    /// строку, как подсказки клавиатуры (P1380, по описанию ML Kit — до 20
    /// знаков).
    @MainActor static func read(_ asks: [Ask], width: CGFloat, diary: String) async -> [String] {
        guard on, !asks.isEmpty, let model,
              ModelManager.modelManager().isModelDownloaded(model) else { return [] }
        let recognizer = DigitalInkRecognizer.digitalInkRecognizer(
            options: DigitalInkRecognizerOptions(model: model))
        var out: [String] = []
        var tail = diary
        let area = WritingArea(width: Float(max(width, 100)), height: Float(Pen.line))
        for ask in asks {
            let row = ask.row
            let ink = Ink(strokes: row.strokes.map { dots in
                Stroke(points: dots.map { StrokePoint(x: $0.x, y: $0.y, t: $0.t) })
            })
            let said = ask.before ?? tail
            let context = DigitalInkRecognitionContext(preContext: String(said.suffix(20)), writingArea: area)
            let options: [String] = await withCheckedContinuation { done in
                recognizer.recognize(ink: ink, context: context) { result, _ in
                    done.resume(returning: result?.candidates.map(\.text) ?? [])
                }
            }
            // Не первая догадка Google, а та, где больше настоящих и своих
            // слов, со своими исправлениями (P1415).
            let marks = HandMarks.find(row.strokes, line: Float(Pen.line))
            let bare = (HandWords.choose(options, marks: marks.count) ?? "").trimmingCharacters(in: .whitespaces)
            guard !bare.isEmpty else {
                out.append("")
                continue
            }
            // Точки и запятые, которых Google не увидел, — между своими
            // словами (P1461); остальные — как нарисованы, после них —
            // большая буква (P1433).
            let full = HandMarks.insert(row.strokes, line: Float(Pen.line), into: bare)
            let clean = HandMarks.apply(marks, to: full, fresh: ask.capital || HandMarks.ended(said))
            out.append(clean)
            if ask.ends { tail = said + " " + clean }
        }
        // Распознаватель жив до конца всех строк (P1378).
        withExtendedLifetime(recognizer) {}
        return out
    }
#else
    static func fetch() {}
    @MainActor static var ready: Bool { false }
    @MainActor static func read(_: [Ask], width _: CGFloat, diary _: String) async -> [String] { [] }
#endif
}
