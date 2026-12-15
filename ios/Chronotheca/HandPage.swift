import SwiftUI
import PencilKit
import Vision

// Перо на iPad (P1193, P1346): кнопка пера — слева от надписи «Дневник».
// Нажали — низ листа и нижнюю строку разделов закрывает полоса для письма:
// строка кнопок и под ней строки. Расшифровка встаёт в конец записи, над
// полосой; лист растёт вверх, как переписка. Только iPad и Mac.

/// Перо есть только на iPad и на Mac (там приложение — то же iPad-овское).
enum Pen {
    static var here: Bool {
        UIDevice.current.userInterfaceIdiom == .pad || ProcessInfo.processInfo.isiOSAppOnMac
    }

    /// Высота строки рукописи: пишут крупнее, чем печатают. Две клетки
    /// плана (P1336): у клетки каждая вторая линия — линия строки.
    static let line: CGFloat = PageTexture.cell * 2

    /// Пустых строк под написанным — не меньше трёх (P1346).
    static let empty = 3

    /// Полоса выросла или ужалась — лист доезжает так, чтобы полоса
    /// стояла внизу экрана (P1346: «страница растёт вверх»).
    static let grew = Notification.Name("pen.grew")

    /// Полоса «домой» у низа окна — последняя строка над ней.
    @MainActor static var homeInset: CGFloat {
        UIApplication.shared.connectedScenes
            .compactMap { ($0 as? UIWindowScene)?.keyWindow?.safeAreaInsets.bottom }
            .first ?? 0
    }
}

/// Рукопись открытого дня: штрихи, их черновик и расшифровка.
///
/// Рукопись — черновик для текста (P1346): расшифрованное тает из полосы,
/// в папке человека остаётся только текст записи. Нерасшифрованное
/// приложение держит у себя, пока его не расшифруют, — закрыли iPad, оно
/// не пропало.
@MainActor
final class HandDesk: ObservableObject {
    @Published var drawing = PKDrawing()
    @Published var open = false
    /// Идёт расшифровка — кнопка ждёт.
    @Published var reading = false
    /// Набор письма (P1338): ластик вместо пера, толстая линия.
    @Published var erasing = false
    @Published var thick = false
    /// Строки, вытянутые двумя пальцами сверх трёх пустых (P1346).
    @Published var extra = 0
    /// Холст — для «шага назад».
    weak var canvas: PKCanvasView?
    /// Высота экрана листа: пустых строк — не больше, чем на него влезет.
    var room: CGFloat = 0

    private weak var store: DayStore?
    private var day: Date?
    private var saving: Task<Void, Never>?

    func undo() {
        canvas?.undoManager?.undo()
    }

    var hasNew: Bool { !drawing.strokes.isEmpty }

    /// Сколько строк занято написанным.
    private var used: Int {
        drawing.strokes.isEmpty ? 0 : Int((drawing.bounds.maxY / Pen.line).rounded(.up))
    }

    /// Строк для письма: под написанным — три пустые, или сколько вытянули.
    var lines: Int { max(used + Pen.empty, Pen.empty + extra) }

    /// Вытянули ещё строку двумя пальцами — если пустых меньше экрана.
    func stretch() -> Bool {
        let most = max(Pen.empty, Int(room / Pen.line) - 1)
        guard lines + 1 - used <= most else { return false }
        extra = lines + 1 - Pen.empty
        return true
    }

    /// Черновик открытого дня, если он есть.
    func load(_ store: DayStore) {
        if day.map({ Calendar.current.isDate($0, inSameDayAs: store.date) }) == true, self.store === store {
            return
        }
        flush()
        self.store = store
        day = store.date
        extra = 0
        drawing = PenDraft.load(store.date) ?? PKDrawing()
        // Новый день — пером не пишут, пока не включат (P1337).
        open = false
    }

    func toggle() {
        guard day != nil else { return }
        if !open {
            guard store?.canEditDiary == true else { return }
            UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
        }
        open.toggle()
        if !open { flush() }
    }

    /// Человек написал или стёр — положить черновик чуть погодя, не на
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

    /// Положить черновик сейчас.
    func flush() {
        saving?.cancel()
        saving = nil
        guard let day else { return }
        PenDraft.save(drawing, for: day)
    }

    /// Расшифровать написанное и дописать в конец записи дня; расшифрованные
    /// штрихи тают из полосы (P1346).
    func transcribe() {
        guard !reading, hasNew, let store, store.canEditDiary else { return }
        let taken = drawing.strokes.count
        let rect = drawing.bounds.insetBy(dx: -24, dy: -24)
        var image: CGImage?
        UITraitCollection(userInterfaceStyle: .light).performAsCurrent {
            let ink = drawing.image(from: rect, scale: 2)
            image = UIGraphicsImageRenderer(size: rect.size).image { ctx in
                UIColor.white.setFill()
                ctx.fill(CGRect(origin: .zero, size: rect.size))
                ink.draw(at: .zero)
            }.cgImage
        }
        guard let image else { return }
        reading = true
        Task.detached(priority: .userInitiated) {
            let text = Self.recognize(image)
            await MainActor.run {
                self.reading = false
                guard !text.isEmpty, store.canEditDiary else { return }
                // Отметка времени — по тем же правилам, что у набранного (P1331).
                let line = (store.takeStamp() ?? "") + text
                let old = store.diaryText
                store.diaryText = old.isEmpty ? line
                    : old + (old.hasSuffix("\n") ? "" : "\n") + line
                self.forget(taken)
                Feel.light()
                NotificationCenter.default.post(name: Pen.grew, object: nil)
            }
        }
    }

    /// Убрать расшифрованные штрихи; написанное за время расшифровки
    /// поднимается на верхнюю строку.
    private func forget(_ count: Int) {
        let rest = Array(drawing.strokes.dropFirst(count))
        var next = PKDrawing(strokes: rest)
        if !rest.isEmpty {
            let top = (next.bounds.minY / Pen.line).rounded(.down) * Pen.line
            next = next.transformed(using: CGAffineTransform(translationX: 0, y: -max(0, top)))
        }
        drawing = next
        extra = 0
        flush()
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

/// Черновик рукописи — у самого приложения, не в папке человека (P1346):
/// это ещё не запись, а то, что станет текстом. Расшифровали — файла нет.
enum PenDraft {
    private static func url(_ date: Date) -> URL? {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first?
            .appendingPathComponent("PenDraft")
            .appendingPathComponent(String(Vault.stamp(date).prefix(10)) + ".drawing")
    }

    static func load(_ date: Date) -> PKDrawing? {
        guard let url = url(date), let data = try? Data(contentsOf: url) else { return nil }
        return try? PKDrawing(data: data)
    }

    static func save(_ drawing: PKDrawing, for date: Date) {
        guard let url = url(date) else { return }
        if drawing.strokes.isEmpty {
            try? FileManager.default.removeItem(at: url)
            return
        }
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(),
                                                 withIntermediateDirectories: true)
        try? drawing.dataRepresentation().write(to: url, options: .atomic)
    }
}

private struct PenWritingKey: EnvironmentKey {
    static let defaultValue = false
}

extension EnvironmentValues {
    /// Пишут пером (P1346): низ листа — полоса для письма.
    var penWriting: Bool {
        get { self[PenWritingKey.self] }
        set { self[PenWritingKey.self] = newValue }
    }
}

/// Кнопка пера — слева от надписи «Дневник» (автор). У соседнего листа —
/// та же, без действия: страницы рисуются одним кодом (P114).
struct PenButton: View {
    var desk: HandDesk?
    var open = false
    var tag = "pen.toggle"

    var body: some View {
        Button { desk?.toggle() } label: {
            // Заметнее прочих (P1345): круг цвета акцента; включено —
            // залит, перо белое.
            ZStack {
                Circle().fill(open ? Look.accent : Look.accent.opacity(0.12))
                Circle().stroke(Look.accent.opacity(open ? 0 : 0.7), lineWidth: 1.5)
                Image(systemName: "pencil.tip")
                    .font(.system(size: 19, weight: .semibold))
                    .foregroundStyle(open ? Color.white : Look.accent)
            }
            .frame(width: 38, height: 38)
            .frame(width: 44, height: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(desk == nil)
        .accessibilityLabel(T("Перо", "Pen"))
        .accessibilityIdentifier(desk == nil ? "pen.side" : tag)
    }
}

/// Кнопка пера открытого листа — следит за его рукописью.
struct LivePenButton: View {
    @ObservedObject var desk: HandDesk

    var body: some View {
        PenButton(desk: desk, open: desk.open)
    }
}

private struct ReadButton: View {
    var desk: HandDesk
    var ready = false
    var busy = false

    var body: some View {
        Button { desk.transcribe() } label: {
            HStack(spacing: 6) {
                ZStack {
                    Image(systemName: "text.viewfinder")
                        .font(.system(size: 18, weight: .regular))
                        .opacity(busy ? 0 : 1)
                    if busy { ProgressView().controlSize(.small) }
                }
                Text(T("Расшифровать", "Transcribe"))
                    .font(Look.sans(14))
            }
            .foregroundStyle(ready ? Look.ink : Look.inkFaint)
            .padding(.horizontal, 12)
            .frame(height: 36)
            .background(Capsule().fill(Look.inkFaint.opacity(0.14)))
            .frame(height: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!ready || busy)
        .animation(.easeOut(duration: Motion.change), value: ready)
        .accessibilityLabel(T("Расшифровать рукопись", "Transcribe handwriting"))
    }
}

/// Набор письма (P1338): ластик, шаг назад, толщина, бумага.
private struct PenTools: View {
    @ObservedObject var desk: HandDesk
    @AppStorage(Prefs.penPaper) private var paper = "lines"

    var body: some View {
        HStack(spacing: 2) {
            tool(desk.erasing ? "eraser.fill" : "eraser", on: desk.erasing,
                 label: T("Ластик", "Eraser")) { desk.erasing.toggle() }
            tool("arrow.uturn.backward", on: false, label: T("Шаг назад", "Undo")) { desk.undo() }
            // Толщина — сама линия, тонкая или толстая (P1345).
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

/// Полоса для письма — низ листа, пока пишут (P1346). Первая строка —
/// кнопки (автор: «кнопки управления — на первой строке письменной
/// области»): набор письма слева, «Расшифровать» у правого края — рука
/// правши лежит справа и ниже, но расшифровывают, когда уже не пишут.
struct PenPanel: View {
    @ObservedObject var desk: HandDesk

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                // Выключить перо — и отсюда (P1347): у длинной записи кнопка
                // у «Дневника» уходит вверх за край экрана.
                PenButton(desk: desk, open: true, tag: "pen.off")
                PenTools(desk: desk)
                Spacer(minLength: 12)
                ReadButton(desk: desk, ready: desk.hasNew, busy: desk.reading)
            }
            .padding(.horizontal, 12)
            .frame(height: Pen.line)
            ZStack(alignment: .topLeading) {
                HandLines()
                HandCanvas(desk: desk)
            }
            .frame(height: CGFloat(desk.lines) * Pen.line)
        }
        .padding(.bottom, Pen.homeInset)
        // Чуть светлее листа, край цвета акцента сверху и лёгкая тень над
        // ним (P1338): сюда смотрят, когда пишут.
        .background {
            Rectangle()
                .fill(Color.white.opacity(0.10))
                .overlay(alignment: .top) { Rectangle().fill(Look.accent.opacity(0.35)).frame(height: 1) }
                .shadow(color: .black.opacity(0.10), radius: 8, y: -2)
        }
        .animation(.easeOut(duration: Motion.change), value: desk.lines)
        .onChange(of: desk.lines) { _, _ in
            NotificationCenter.default.post(name: Pen.grew, object: nil)
        }
    }
}

/// Лист тянут двумя пальцами вверх дальше его конца — полоса пера
/// прибавляет строку (P1346, автор: «пустые строки дополняются при
/// вытягивании двумя пальцами, но пустую страницу можно вытянуть только на
/// высоту одного экрана»). Своя тяга рядом с прокруткой листа: прокрутке
/// не мешает, касаний не забирает.
final class PenStretch: NSObject, UIGestureRecognizerDelegate {
    weak var desk: HandDesk?
    private var start: CGFloat = 0
    /// Где был конец листа, когда прибавили строку: следующую — когда лист
    /// уже вырос.
    private var grownAt: CGFloat = -1

    private lazy var pan: UIPanGestureRecognizer = {
        let g = UIPanGestureRecognizer(target: self, action: #selector(moved(_:)))
        g.minimumNumberOfTouches = 2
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

    @MainActor @objc private func moved(_ g: UIPanGestureRecognizer) {
        guard let scroll = g.view as? UIScrollView, let desk, desk.open else { return }
        switch g.state {
        case .began:
            start = scroll.contentOffset.y
            grownAt = -1
        case .changed:
            let wanted = start - g.translation(in: scroll).y
            let end = scroll.contentSize.height - scroll.bounds.height + scroll.adjustedContentInset.bottom
            guard end != grownAt, wanted - end > Pen.line * 0.6 else { return }
            desk.room = scroll.bounds.height
            if desk.stretch() {
                grownAt = end
                Feel.tick()
            }
        default:
            break
        }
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
            desk.changed(view.drawing)
        }

        func pencilInteractionDidTap(_ interaction: UIPencilInteraction) {
            desk.erasing.toggle()
        }
    }
}
