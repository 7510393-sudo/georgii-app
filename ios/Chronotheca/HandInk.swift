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
    struct Dot: Sendable {
        let x: Float
        let y: Float
        let t: Int
    }

    /// Строка рукописи — штрихи, каждый — точки.
    typealias Row = [[Dot]]

    static var on: Bool { UserDefaults.standard.bool(forKey: Prefs.inkGoogle) }

    /// Язык словаря: русский, если он среди языков iPad, иначе первый.
    static var tag: String {
        let langs = Locale.preferredLanguages.map { String($0.prefix(2)) }
        if langs.contains("ru") { return "ru" }
        return langs.first ?? "en"
    }

    /// Штрихи — по строкам листа (по середине штриха), сверху вниз: ML Kit
    /// читает одну строку за раз.
    static func rows(_ strokes: [PKStroke]) -> [Row] {
        var rows: [Int: Row] = [:]
        for stroke in strokes {
            let row = Int((stroke.renderBounds.midY / Pen.line).rounded(.down))
            let start = stroke.path.creationDate.timeIntervalSince1970
            let dots = stroke.path.interpolatedPoints(by: .distance(3)).map { point -> Dot in
                let at = point.location.applying(stroke.transform)
                return Dot(x: Float(at.x), y: Float(at.y),
                           t: Int((start + point.timeOffset) * 1000))
            }
            if !dots.isEmpty { rows[row, default: []].append(dots) }
        }
        return rows.keys.sorted().compactMap { rows[$0] }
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

    /// Текст по строкам; nil — выключено, словаря нет или ничего не прочлось.
    @MainActor static func read(_ rows: [Row]) async -> String? {
        guard on, !rows.isEmpty, let model,
              ModelManager.modelManager().isModelDownloaded(model) else { return nil }
        let recognizer = DigitalInkRecognizer.digitalInkRecognizer(
            options: DigitalInkRecognizerOptions(model: model))
        var lines: [String] = []
        for row in rows {
            let ink = Ink(strokes: row.map { dots in
                Stroke(points: dots.map { StrokePoint(x: $0.x, y: $0.y, t: $0.t) })
            })
            let text: String? = await withCheckedContinuation { done in
                recognizer.recognize(ink: ink) { result, _ in
                    done.resume(returning: result?.candidates.first?.text)
                }
            }
            if let text {
                let clean = text.trimmingCharacters(in: .whitespaces)
                if !clean.isEmpty { lines.append(clean) }
            }
        }
        // Распознаватель жив до конца всех строк (P1378).
        withExtendedLifetime(recognizer) {}
        return lines.isEmpty ? nil : lines.joined(separator: "\n")
    }
#else
    static func fetch() {}
    @MainActor static func read(_ rows: [Row]) async -> String? { nil }
#endif
}
