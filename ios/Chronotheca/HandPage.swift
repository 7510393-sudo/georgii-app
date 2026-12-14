import SwiftUI
import PencilKit
import Vision

// Перо на iPad (P1193, P1330): над набранной записью дня — полоса для
// письма пером. Кнопка пера — слева от надписи «Дневник», расшифровка —
// справа (автор). Только iPad; на iPhone рукопись — квадратик вложения.

/// Перо есть только на iPad и на Mac (там приложение — то же iPad-овское).
enum Pen {
    static var here: Bool {
        UIDevice.current.userInterfaceIdiom == .pad || ProcessInfo.processInfo.isiOSAppOnMac
    }

    /// Высота строки рукописи: пишут крупнее, чем печатают. Две клетки
    /// плана (P1336): у клетки каждая вторая линия — линия строки.
    static let line: CGFloat = PageTexture.cell * 2

    /// Полоса — не меньше трёх пустых строк, и всегда две пустые под
    /// последней написанной (P1330).
    static func height(_ drawing: PKDrawing) -> CGFloat {
        let used = drawing.strokes.isEmpty ? 0 : drawing.bounds.maxY
        return max(3, (used / line).rounded(.up) + 2) * line
    }

    /// Подсказки режима письма (P1334): коснулись спящего — кнопка пера
    /// вспыхивает; повели одним пальцем — ещё и строка «двумя пальцами».
    enum Nudge { case tap, drag }
    static let nudged = Notification.Name("pen.nudged")
    private static var lastNudge = Date.distantPast
    /// Когда карандаш последний раз касался полосы (P1335): пока пишут и
    /// ещё две секунды после, ладонь ездит по экрану — это не просьба.
    static var pencilAt = Date.distantPast
    static func nudge(_ kind: Nudge) {
        let now = Date()
        guard now.timeIntervalSince(pencilAt) > 2 else { return }
        // Не чаще раза в три секунды: ладонь касается много раз подряд.
        guard now.timeIntervalSince(lastNudge) > 3 else { return }
        lastNudge = now
        NotificationCenter.default.post(name: nudged, object: kind)
    }

    /// Сколько раз режим письма показал подсказку при включении — первые
    /// три раза (P1334).
    static var introShown: Int {
        get { UserDefaults.standard.integer(forKey: "pen.intro") }
        set { UserDefaults.standard.set(newValue, forKey: "pen.intro") }
    }

    static var twoFingers: String {
        T("Лист двигают двумя пальцами.", "Move the page with two fingers.")
    }
    static var wakeHint: String {
        T("Когда пишет перо, всё вокруг затихает.", "While the pen writes, everything around goes quiet.")
    }
}

/// Рукопись открытого дня: штрихи, их сохранение и расшифровка.
@MainActor
final class HandDesk: ObservableObject {
    @Published var drawing = PKDrawing()
    @Published var open = false
    /// Идёт расшифровка — кнопка ждёт.
    @Published var reading = false
    /// Набор письма (P1338): ластик вместо пера, толстая линия.
    @Published var erasing = false
    @Published var thick = false
    /// Холст — для «шага назад».
    weak var canvas: PKCanvasView?

    func undo() {
        canvas?.undoManager?.undo()
    }
    /// Ширина полосы — по ней снимается картинка страницы.
    var width: CGFloat = 0

    private weak var store: DayStore?
    private var day: Date?
    private var read: Handwriting.Read?
    private var saving: Task<Void, Never>?

    var hasNew: Bool { drawing.strokes.count > readCount }

    /// Сколько штрихов уже расшифровано: следующее нажатие берёт только
    /// новые (автор: «написал, нажал, пишешь дальше»).
    private var readCount: Int {
        get { read.map { UserDefaults.standard.integer(forKey: Self.readKey($0.link)) } ?? 0 }
        set { if let read { UserDefaults.standard.set(newValue, forKey: Self.readKey(read.link)) } }
    }
    private static func readKey(_ link: String) -> String { "pen.read." + link }

    /// Прочитать рукопись дня, если она есть.
    func load(_ store: DayStore) {
        if day.map({ Calendar.current.isDate($0, inSameDayAs: store.date) }) == true, self.store === store {
            return
        }
        flush()
        self.store = store
        day = store.date
        read = nil
        drawing = PKDrawing()
        if let link = Handwriting.link(in: store.photos), let root = store.handRoot,
           let found = Handwriting.load(link, root: root),
           let strokes = try? PKDrawing(data: found.strokes) {
            drawing = strokes
            read = found.read
        }
        // Новый день — пером не пишут, пока не включат (P1337).
        open = false
    }

    func toggle() {
        guard day != nil else { return }
        open.toggle()
        if open {
            UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
        } else { flush() }
    }

    /// Человек написал или стёр — положить на диск чуть погодя, не на
    /// каждый штрих.
    func changed(_ new: PKDrawing) {
        drawing = new
        saving?.cancel()
        saving = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 1_500_000_000)
            guard !Task.isCancelled else { return }
            self?.flush()
        }
    }

    /// Положить рукопись сейчас: пара файлов в папке рукописей и строка
    /// вложения в записи дня (P1328).
    func flush() {
        saving?.cancel()
        saving = nil
        guard let store, let day, let root = store.handRoot,
              Calendar.current.isDate(day, inSameDayAs: store.date),
              store.canEditStrip else { return }
        // Пустую рукопись не заводим; уже заведённую — переписываем пустой.
        if drawing.strokes.isEmpty && read == nil { return }
        let size = CGSize(width: max(width, drawing.bounds.maxX + 20), height: Pen.height(drawing))
        var picture: Data?
        UITraitCollection(userInterfaceStyle: .light).performAsCurrent {
            let ink = drawing.image(from: CGRect(origin: .zero, size: size), scale: 2)
            picture = UIGraphicsImageRenderer(size: size).image { ctx in
                UIColor.white.setFill()
                ctx.fill(CGRect(origin: .zero, size: size))
                ink.draw(at: .zero)
            }.pngData()
        }
        guard let picture else { return }
        let carried = readCount
        switch Handwriting.save(picture: picture, strokes: drawing.dataRepresentation(),
                                over: read, date: day, root: root) {
        case .saved(let fresh):
            read = fresh
            readCount = carried
            store.attachHand(fresh.link)
        case .failed:
            break
        }
    }

    /// Расшифровать то, что написано после прошлой расшифровки, и
    /// дописать в конец записи дня. Рукопись остаётся (P1193).
    func transcribe() {
        guard !reading, hasNew, let store, store.canEditDiary else { return }
        flush()
        let fresh = PKDrawing(strokes: Array(drawing.strokes[min(readCount, drawing.strokes.count)...]))
        let rect = fresh.bounds.insetBy(dx: -24, dy: -24)
        var image: CGImage?
        UITraitCollection(userInterfaceStyle: .light).performAsCurrent {
            let ink = fresh.image(from: rect, scale: 2)
            image = UIGraphicsImageRenderer(size: rect.size).image { ctx in
                UIColor.white.setFill()
                ctx.fill(CGRect(origin: .zero, size: rect.size))
                ink.draw(at: .zero)
            }.cgImage
        }
        guard let image else { return }
        let count = drawing.strokes.count
        reading = true
        Task.detached(priority: .userInitiated) {
            let text = Self.recognize(image)
            await MainActor.run {
                self.reading = false
                guard !text.isEmpty, store.canEditDiary else { return }
                // Отметка времени — только в расшифрованном тексте, по
                // тем же правилам, что у набранного (P1331); в самой
                // рукописи ничего само не появляется.
                let line = (store.takeStamp() ?? "") + text
                let old = store.diaryText
                store.diaryText = old.isEmpty ? line
                    : old + (old.hasSuffix("\n") ? "" : "\n") + line
                self.readCount = count
                Feel.light()
            }
        }
    }

    /// Распознавание — на самом iPad, без сети (P1193, `docs/50`).
    nonisolated static func recognize(_ image: CGImage) -> String {
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.usesLanguageCorrection = true
        let wanted = Array(Locale.preferredLanguages.prefix(2)) + ["ru-RU", "en-US"]
        let known = (try? request.supportedRecognitionLanguages()) ?? []
        request.recognitionLanguages = wanted.filter { known.contains($0) }
        try? VNImageRequestHandler(cgImage: image).perform([request])
        let lines = (request.results ?? [])
            .sorted { $0.boundingBox.maxY > $1.boundingBox.maxY }
            .compactMap { $0.topCandidates(1).first?.string }
        return lines.joined(separator: "\n")
    }
}

private struct HandDeskKey: EnvironmentKey {
    static let defaultValue: HandDesk? = nil
}

private struct PenAsleepKey: EnvironmentKey {
    static let defaultValue = false
}

extension EnvironmentValues {
    /// Режим письма (P1333): всё на странице, кроме полосы пера, спит.
    var penAsleep: Bool {
        get { self[PenAsleepKey.self] }
        set { self[PenAsleepKey.self] = newValue }
    }

    /// Рукопись открытого дня — только у открытого листа.
    var handDesk: HandDesk? {
        get { self[HandDeskKey.self] }
        set { self[HandDeskKey.self] = newValue }
    }
}

/// Кнопки у надписи «Дневник»: перо слева, расшифровка справа (автор).
/// У соседнего листа — те же, но без действия: страницы рисуются одним
/// кодом (P114).
struct PenButton: View {
    var desk: HandDesk?
    var open = false
    /// Вспышка: коснулись затихшего (P1334).
    var flash = false

    var body: some View {
        Button { desk?.toggle() } label: {
            // Заметнее прочих (P1345, автор: «кнопка включения режима должна
            // быть значительно заметнее»): круг цвета акцента; включено —
            // залит, перо белое.
            ZStack {
                Circle().fill(open ? Look.accent : Look.accent.opacity(0.12))
                Circle().stroke(Look.accent.opacity(open ? 0 : 0.7), lineWidth: 1.5)
                Image(systemName: "pencil.tip")
                    .font(.system(size: 19, weight: .semibold))
                    .foregroundStyle(open ? Color.white : Look.accent)
            }
            .frame(width: 38, height: 38)
            .scaleEffect(flash ? 1.18 : 1)
            .shadow(color: Look.accent.opacity(flash ? 0.6 : 0), radius: flash ? 8 : 0)
            .frame(width: 44, height: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(desk == nil)
        .accessibilityLabel(T("Перо", "Pen"))
        .accessibilityIdentifier(desk == nil ? "pen.side" : "pen.toggle")
    }
}

struct ReadButton: View {
    var desk: HandDesk?
    var ready = false
    var busy = false

    var body: some View {
        Button { desk?.transcribe() } label: {
            ZStack {
                Image(systemName: "text.viewfinder")
                    .font(.system(size: 21, weight: .regular))
                    .foregroundStyle(ready ? Look.ink : Look.inkFaint)
                    .opacity(busy ? 0 : 1)
                if busy { ProgressView().controlSize(.small) }
            }
            .frame(width: 44, height: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(desk == nil || !ready || busy)
        .accessibilityLabel(T("Расшифровать рукопись", "Transcribe handwriting"))
    }
}

/// Кнопки открытого листа — следят за его рукописью.
struct LivePenButtons: View {
    @ObservedObject var desk: HandDesk
    let right: Bool

    var body: some View {
        if right {
            ReadButton(desk: desk, ready: desk.open && desk.hasNew, busy: desk.reading)
                .opacity(desk.open ? 1 : 0)
        } else {
            // Перо — первым у левого края, набор письма за ним (P1345, автор:
            // «расшифровка — максимально справа, включение режима и другие —
            // максимально слева»).
            HStack(spacing: 8) {
                PenButton(desk: desk, open: desk.open, flash: flash)
                if desk.open { PenTools(desk: desk).transition(.opacity) }
            }
            .animation(.easeOut(duration: 0.2), value: desk.open)
            // Вспышка (P1334) — на самой кнопке пера (P1345: прежде пятно
            // вставало под серединой ряда — под кнопкой толщины).
            .onReceive(NotificationCenter.default.publisher(for: Pen.nudged)) { _ in blink() }
        }
    }

    @State private var flash = false

    private func blink() {
        Task { @MainActor in
            for _ in 0..<3 {
                withAnimation(.easeOut(duration: 0.16)) { flash = true }
                try? await Task.sleep(nanoseconds: 220_000_000)
                withAnimation(.easeIn(duration: 0.2)) { flash = false }
                try? await Task.sleep(nanoseconds: 240_000_000)
            }
        }
    }
}

/// Набор письма (P1338): ластик, шаг назад, толщина, бумага — слева от
/// кнопки пера, на строке «Дневника»: рука правши лежит справа и ниже.
private struct PenTools: View {
    @ObservedObject var desk: HandDesk
    @AppStorage(Prefs.penPaper) private var paper = "lines"

    var body: some View {
        HStack(spacing: 2) {
            tool(desk.erasing ? "eraser.fill" : "eraser", on: desk.erasing,
                 label: T("Ластик", "Eraser")) { desk.erasing.toggle() }
            tool("arrow.uturn.backward", on: false, label: T("Шаг назад", "Undo")) { desk.undo() }
            // Толщина — сама линия, тонкая или толстая (P1345: «≡» читалось
            // как линейка бумаги).
            Button {
                Feel.tick()
                desk.thick.toggle()
            } label: {
                Capsule()
                    .fill(Look.ink)
                    .frame(width: 20, height: desk.thick ? 6 : 2)
                    .rotationEffect(.degrees(-30))
                    .frame(width: 36, height: 36)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(T("Толщина линии", "Line width"))
            tool(paperIcon, on: false, label: T("Бумага", "Paper")) { nextPaper() }
        }
        .padding(.horizontal, 4)
        .background(Capsule().fill(Look.inkFaint.opacity(0.14)))
    }

    private var paperIcon: String {
        switch paper {
        case "grid": return "squareshape.split.3x3"
        case "plain": return "square"
        default: return "line.3.horizontal"
        }
    }

    /// Линейка → клетка → чистая → линейка.
    private func nextPaper() {
        paper = paper == "lines" ? "grid" : paper == "grid" ? "plain" : "lines"
    }

    private func tool(_ icon: String, on: Bool, label: String, act: @escaping () -> Void) -> some View {
        Button {
            Feel.tick()
            act()
        } label: {
            Image(systemName: icon)
                .font(.system(size: 16, weight: on ? .semibold : .regular))
                .foregroundStyle(on ? Look.ink : Look.inkSoft)
                .frame(width: 36, height: 36)
                .background(Circle().fill(Look.accent.opacity(on ? 0.16 : 0)).frame(width: 30, height: 30))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }
}

/// Спящая часть страницы в режиме письма (P1333): бледнее и не отвечает.
/// Касание по спящему ничего не делает, только зовёт подсказку (P1334).
struct PenAsleep: ViewModifier {
    let on: Bool
    /// Как затихает (P1335, P1338): под калькой — страница и маленькие
    /// части; бледнее — нижняя строка, она сама калька.
    /// `open` — без кальки: набранная запись под полосой пера видна, как
    /// есть (P1345: «окошко — рукопись и под ней её печатный текст»), но
    /// не правится.
    enum Hush { case vellum, faint, open }
    var look: Hush = .vellum
    /// Знак двух пальцев у правого края — на набранной записи.
    var mark = false
    /// Калька заходит ниже самого вида (P1345): низ страницы и место под
    /// строкой разделов — одним листом, без полос.
    var below: CGFloat = 0
    func body(content: Content) -> some View {
        content
            .allowsHitTesting(!on)
            .opacity(on && look == .faint ? 0.45 : 1)
            .overlay {
                if on {
                    ZStack(alignment: .topTrailing) {
                        if look == .vellum { SleepVellum() }
                        Color.white.opacity(0.001)
                            .onTapGesture { Pen.nudge(.tap) }
                        if mark { TwoFingers().padding(.trailing, 6).padding(.top, 10) }
                    }
                    .padding(.bottom, -below)
                    .transition(.opacity)
                }
            }
            .animation(.easeOut(duration: 0.25), value: on)
    }
}

/// Калька над затихшей частью (P1335, автор: «идея с калькой нравится»):
/// та же, что у нижней строки, — размыто и белёсо, но видно, что под ней.
private struct SleepVellum: View {
    var body: some View {
        // Сквозь кальку видно, что под ней (P1345, автор по 442: «зачем-то
        // исчезла часть страницы с делами»): прежде размытие прятало дела
        // целиком. Теперь — белёсый лист без размытия.
        Rectangle().fill(Vellum.paper.opacity(0.75))
            .allowsHitTesting(false)
    }
}

/// Знак «двумя пальцами» (P1335): две точки между стрелками вверх и вниз,
/// тихо у правого края, пока пишет перо. Повели лист одним пальцем —
/// знак покачивается вверх-вниз.
private struct TwoFingers: View {
    @State private var sway: CGFloat = 0

    var body: some View {
        VStack(spacing: 3) {
            Image(systemName: "chevron.up").font(.system(size: 10, weight: .semibold))
            HStack(spacing: 4) {
                Circle().frame(width: 7, height: 7)
                Circle().frame(width: 7, height: 7)
            }
            Image(systemName: "chevron.down").font(.system(size: 10, weight: .semibold))
        }
        .foregroundStyle(Look.inkSoft)
        .padding(.vertical, 8)
        .padding(.horizontal, 6)
        .background(Capsule().fill(Look.inkFaint.opacity(0.18)))
        .offset(y: sway)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
        .onReceive(NotificationCenter.default.publisher(for: Pen.nudged)) { note in
            guard (note.object as? Pen.Nudge) == .drag else { return }
            Task { @MainActor in
                for y in [-10.0, 10.0, -6.0, 0.0] {
                    withAnimation(.easeInOut(duration: 0.16)) { sway = y }
                    try? await Task.sleep(nanoseconds: 170_000_000)
                }
            }
        }
    }
}

/// Ведут лист одним пальцем в режиме письма (P1334) — он стоит, а
/// подсказка говорит, что двумя. Карандаш сюда не идёт: им пишут.
final class OneFingerNudge: NSObject, UIGestureRecognizerDelegate {
    private lazy var pan: UIPanGestureRecognizer = {
        let g = UIPanGestureRecognizer(target: self, action: #selector(moved(_:)))
        g.maximumNumberOfTouches = 1
        g.allowedTouchTypes = [NSNumber(value: UITouch.TouchType.direct.rawValue)]
        g.cancelsTouchesInView = false
        g.delegate = self
        return g
    }()

    func set(_ on: Bool, on view: UIView?) {
        if on, let view {
            if pan.view !== view { pan.view?.removeGestureRecognizer(pan); view.addGestureRecognizer(pan) }
        } else {
            pan.view?.removeGestureRecognizer(pan)
        }
    }

    @objc private func moved(_ g: UIPanGestureRecognizer) {
        // Ведут явно вверх или вниз, на полтора сантиметра.
        let t = g.translation(in: g.view)
        if g.state == .changed, abs(t.y) > 60, abs(t.y) > abs(t.x) * 2 { Pen.nudge(.drag) }
    }

    /// Ладонь — широкое касание: не просьба (P1335).
    func gestureRecognizer(_ g: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
        touch.majorRadius < 22
    }

    func gestureRecognizer(_ g: UIGestureRecognizer,
                           shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool { true }
}

/// Строки полосы — тонкие линии, чтобы писать ровно.
/// Какая бумага под пером — в настройках (P1336): линейка, клетка, как
/// в плане, или чистая.
private struct HandLines: View {
    @AppStorage(Prefs.penPaper) private var paper = "lines"

    var body: some View {
        Canvas { ctx, size in
            switch paper {
            case "grid":
                let cell = PageTexture.cell
                let ink = GraphicsContext.Shading.color(Look.accent.opacity(0.17))
                var y = cell
                while y < size.height + 0.5 {
                    ctx.fill(Path(CGRect(x: 0, y: y - 0.7, width: size.width, height: 0.7)), with: ink)
                    y += cell
                }
                var x = PageTexture.gridX
                while x < size.width {
                    ctx.fill(Path(CGRect(x: x, y: 0, width: 0.7, height: size.height)), with: ink)
                    x += cell
                }
            case "plain":
                break
            default:
                var y = Pen.line
                while y < size.height + 0.5 {
                    var path = Path()
                    path.move(to: CGPoint(x: 16, y: y - 0.5))
                    path.addLine(to: CGPoint(x: size.width - 16, y: y - 0.5))
                    ctx.stroke(path, with: .color(Look.inkFaint.opacity(0.35)), lineWidth: 0.5)
                    y += Pen.line
                }
            }
        }
        .allowsHitTesting(false)
    }
}

/// Полоса пера открытого листа.
struct HandPart: View {
    @EnvironmentObject private var store: DayStore
    @ObservedObject var desk: HandDesk

    var body: some View {
        // Не пустая стопка (P1339): у пустой `onAppear` не приходит, и
        // рукопись дня не читалась — перо не включалось (снимки iPad к 442).
        VStack(spacing: 0) {
            Color.clear.frame(height: 0)
            // Рукопись видна всегда, когда она есть (P1337); перо только
            // включает письмо. Пустая полоса — только пока пишут.
            if desk.open || !desk.drawing.strokes.isEmpty {
                ZStack(alignment: .topLeading) {
                    HandLines()
                    HandCanvas(desk: desk)
                }
                .frame(height: Pen.height(desk.drawing))
                // Пока пишут, полоса — единственный открытый лист среди
                // кальки (P1338): чуть светлее, с краями сверху и снизу и
                // лёгкой тенью — сюда смотрят в первую очередь.
                .background {
                    if desk.open {
                        Rectangle()
                            .fill(Color.white.opacity(0.10))
                            .overlay(alignment: .top) { Rectangle().fill(Look.accent.opacity(0.35)).frame(height: 1) }
                            .overlay(alignment: .bottom) { Rectangle().fill(Look.accent.opacity(0.35)).frame(height: 1) }
                            .shadow(color: .black.opacity(0.12), radius: 8, y: 2)
                            .transition(.opacity)
                    }
                }
                // Подсказка режима письма (P1334) — строкой над полосой,
                // проступает и тает; писать не мешает.
                .overlay(alignment: .top) {
                    if let hint {
                        Text(hint)
                            .font(Look.sans(13))
                            .foregroundStyle(Look.inkSoft)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 6)
                            .background(.regularMaterial, in: Capsule())
                            .overlay(Capsule().stroke(Look.inkFaint.opacity(0.4), lineWidth: 0.5))
                            .padding(.top, 4)
                            .allowsHitTesting(false)
                            .transition(.opacity)
                    }
                }
                .animation(.easeInOut(duration: 0.3), value: hint)
                .background(GeometryReader { g in
                    Color.clear.onAppear { desk.width = g.size.width }
                        .onChange(of: g.size.width) { _, w in desk.width = w }
                })
                .transition(.opacity)
            }
        }
        .animation(.easeOut(duration: 0.25), value: desk.open)
        .animation(.easeOut(duration: 0.2), value: Pen.height(desk.drawing))
        .onAppear { desk.load(store) }
        .onChange(of: store.date) { _, _ in desk.load(store) }
        .onDisappear { desk.flush() }
        // Первые три включения — подсказка сама; дальше — когда ведут
        // лист одним пальцем или касаются спящего (P1334).
        .onChange(of: desk.open) { _, open in
            told = []
            guard open, Pen.introShown < 3 else { return }
            Pen.introShown += 1
            told.insert(.drag)
            show(Pen.twoFingers)
        }
        // Каждая строка — раз за включение пера (P1335); дальше подсказывают
        // вспышка пера и знак двух пальцев.
        .onReceive(NotificationCenter.default.publisher(for: Pen.nudged)) { note in
            guard desk.open, let kind = note.object as? Pen.Nudge, !told.contains(kind) else { return }
            told.insert(kind)
            show(kind == .drag ? Pen.twoFingers : Pen.wakeHint)
        }
    }

    @State private var hint: String?
    @State private var hiding: Task<Void, Never>?
    @State private var told: Set<Pen.Nudge> = []

    private func show(_ text: String) {
        hint = text
        hiding?.cancel()
        hiding = Task { @MainActor in
            try? await Task.sleep(nanoseconds: 3_000_000_000)
            guard !Task.isCancelled else { return }
            hint = nil
        }
    }
}

/// Полоса пера соседнего листа — картинкой из тех же штрихов (P114).
struct HandPicture: View {
    let date: Date
    let link: String?
    let root: URL?
    @State private var drawing = PKDrawing()

    var body: some View {
        VStack(spacing: 0) {
            Color.clear.frame(height: 0)
            if !drawing.strokes.isEmpty {
                ZStack(alignment: .topLeading) {
                    HandLines()
                    GeometryReader { g in
                        Image(uiImage: drawing.image(from: CGRect(origin: .zero, size: g.size), scale: 2))
                    }
                }
                .frame(height: Pen.height(drawing))
            }
        }
        .onAppear(perform: load)
        .onChange(of: link) { _, _ in load() }
    }

    private func load() {
        guard let link, let root, let found = Handwriting.load(link, root: root),
              let strokes = try? PKDrawing(data: found.strokes) else { drawing = PKDrawing(); return }
        drawing = strokes
    }
}

/// Холст, которому карандаш достаётся первым (P1345, автор по 442:
/// «стилус не пишет»): жесты страницы над ним — листание дней, тяга к
/// картотеке, касания пустого места — могли брать ход карандаша себе, и
/// штрих обрывался. Теперь, пока перо пишет, эти жесты карандаша не видят
/// вовсе; пальцы — как прежде.
private final class FirstCanvas: PKCanvasView {
    /// Чьи жесты не видят карандаш, и какие касания они видели прежде.
    private var muted: [(g: UIGestureRecognizer, was: [NSNumber])] = []

    override func didMoveToWindow() {
        super.didMoveToWindow()
        if window == nil { claim(false) }
    }

    /// Пока перо пишет, жесты страницы выше холста не видят карандаш —
    /// только пальцы; холст — наоборот. Перо выключили — как было.
    func claim(_ on: Bool) {
        if !on || window == nil {
            for m in muted { m.g.allowedTouchTypes = m.was }
            muted = []
            return
        }
        let pencil = NSNumber(value: UITouch.TouchType.pencil.rawValue)
        let mine = Set(gestureRecognizers?.map(ObjectIdentifier.init) ?? [])
        var up = superview
        while let view = up {
            for g in view.gestureRecognizers ?? [] where !mine.contains(ObjectIdentifier(g)) {
                guard !muted.contains(where: { $0.g === g }), g.allowedTouchTypes.contains(pencil) else { continue }
                muted.append((g, g.allowedTouchTypes))
                g.allowedTouchTypes = g.allowedTouchTypes.filter { $0 != pencil }
            }
            up = view.superview
        }
    }
}

/// Холст PencilKit: пишет только карандаш, палец листает страницу.
private struct HandCanvas: UIViewRepresentable {
    @ObservedObject var desk: HandDesk

    func makeCoordinator() -> Coordinator { Coordinator(desk: desk) }

    func makeUIView(context: Context) -> PKCanvasView {
        let view = FirstCanvas()
        view.drawingPolicy = ProcessInfo.processInfo.isiOSAppOnMac ? .anyInput : .pencilOnly
        view.backgroundColor = .clear
        view.isOpaque = false
        view.isScrollEnabled = false
        view.tool = Coordinator.tool(desk)
        view.drawing = desk.drawing
        desk.canvas = view
        view.delegate = context.coordinator
        // Двойное касание карандаша — ластик и обратно.
        let pencil = UIPencilInteraction()
        pencil.delegate = context.coordinator
        view.addInteraction(pencil)
        return view
    }

    func updateUIView(_ view: PKCanvasView, context: Context) {
        context.coordinator.desk = desk
        (view as? FirstCanvas)?.claim(desk.open)
        // Перо выключено — рукопись только видна (P1337).
        view.isUserInteractionEnabled = desk.open
        let tool = Coordinator.tool(desk)
        if (view.tool is PKEraserTool) != desk.erasing
            || (view.tool as? PKInkingTool)?.width != (tool as? PKInkingTool)?.width {
            view.tool = tool
        }
        if view.drawing != desk.drawing {
            context.coordinator.quiet = true
            view.drawing = desk.drawing
            context.coordinator.quiet = false
        }
    }

    @MainActor
    final class Coordinator: NSObject, PKCanvasViewDelegate, UIPencilInteractionDelegate {
        /// Чернила — тёмные; в тёмном виде PencilKit сам показывает их
        /// светлыми на тёмном листе (P1338), в картинке рукописи — тёмные
        /// на белом.
        static let ink = UIColor(red: 0x1C / 255, green: 0x21 / 255, blue: 0x28 / 255, alpha: 1)
        static func tool(_ desk: HandDesk) -> PKTool {
            desk.erasing ? PKEraserTool(.vector)
                : PKInkingTool(.pen, color: ink, width: desk.thick ? 6 : 2.5)
        }
        var desk: HandDesk
        var quiet = false

        init(desk: HandDesk) { self.desk = desk }

        func canvasViewDrawingDidChange(_ view: PKCanvasView) {
            guard !quiet else { return }
            Pen.pencilAt = Date()
            desk.changed(view.drawing)
        }

        func canvasViewDidBeginUsingTool(_ view: PKCanvasView) { Pen.pencilAt = Date() }
        func canvasViewDidEndUsingTool(_ view: PKCanvasView) { Pen.pencilAt = Date() }

        func pencilInteractionDidTap(_ interaction: UIPencilInteraction) {
            desk.erasing.toggle()
        }
    }
}
