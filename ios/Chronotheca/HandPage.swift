import SwiftUI
import PencilKit
import UIKit.UIGestureRecognizerSubclass
import Vision

// Перо на iPad (P1193, P1348, P1353): кнопка пера — у открытого дня,
// слева от «＋»; или коснулись страницы карандашом. Снизу, как клавиатура,
// поднимается лист для письма во всю ширину экрана: первая строка — кнопки,
// ниже — строки. Коснулись пальцем чего-то вне листа — лист уходит вниз.
// Расшифровка встаёт в конец записи. Только iPad и Mac.

/// Перо есть только на iPad и на Mac (там приложение — то же iPad-овское).
enum Pen {
    static var here: Bool {
        UIDevice.current.userInterfaceIdiom == .pad || ProcessInfo.processInfo.isiOSAppOnMac
    }

    /// Высота строки рукописи: пишут крупнее, чем печатают. Две клетки
    /// плана (P1336): у клетки каждая вторая линия — линия строки.
    static let line: CGFloat = PageTexture.cell * 2

    /// Строк для письма у только что поднятого листа: с кнопками — четыре
    /// (P1348).
    static let empty = 3

    /// Запись пополнилась расшифровкой — лист дня доезжает до её конца над
    /// листом пера.
    static let grew = Notification.Name("pen.grew")

    /// Где лист пера на экране: касание пальцем вне его убирает лист.
    @MainActor static var sheetRect: CGRect = .zero
    /// Когда карандаш последний раз писал: ладонь в это время — не касание.
    @MainActor static var pencilAt = Date.distantPast

    /// Полоса «домой» у низа окна — последняя строка над ней.
    @MainActor static var homeInset: CGFloat {
        UIApplication.shared.connectedScenes
            .compactMap { ($0 as? UIWindowScene)?.keyWindow?.safeAreaInsets.bottom }
            .first ?? 0
    }
}

/// Рукопись открытого дня: штрихи, их черновик и расшифровка.
///
/// Рукопись — вложение дня (P1363, отменяет черновик у приложения P1346):
/// убрали лист — она ложится в папку дня парой файлов, картинкой и
/// штрихами (`Handwriting`), и встаёт плиткой в ряд вложений, как снимок.
/// Пока пишут — штрихи чуть погодя ложатся черновиком у приложения
/// (`PenDraft`): закрыли iPad посреди письма — не пропало.
@MainActor
final class HandDesk: ObservableObject {
    /// Один на приложение: лист пера лежит поверх всего экрана, а пишут в
    /// открытый день (P1348).
    static let shared = HandDesk()

    private init() {
        // Ушли из приложения — рукопись ложится в папку дня (P1363).
        NotificationCenter.default.addObserver(forName: UIApplication.didEnterBackgroundNotification,
                                               object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { HandDesk.shared.settle() }
        }
    }

    @Published var drawing = PKDrawing()
    @Published var open = false
    /// Идёт расшифровка — кнопка ждёт.
    @Published var reading = false
    /// Набор письма (P1338): ластик вместо пера, толстая линия.
    @Published var erasing = false
    @Published var thick = false
    /// Строки, поднятые двумя пальцами сверх трёх (P1348). Сами строки не
    /// прибавляются: лист, уезжающий из-под пера, раздражал. Три строки —
    /// штатное место листа (P1358): с ним лист поднимается кнопкой и к нему
    /// опускается двумя пальцами, написанное — внутри листа.
    @Published var extra = 0
    /// Пока лист ведут двумя пальцами (P1357): доля строки сверх целых —
    /// лист идёт за пальцами плавно, а не скачками по строке; отпустили —
    /// встаёт по ближайшей строке.
    @Published var stretch: CGFloat = 0
    @Published var dragging = false
    /// Рукопись во всю ширину листа в любом положении (P1360, автор: «не
    /// ухудшать горизонталь в угоду вертикали; на iPad mini — совсем узко»).
    /// Написанное шире листа — после поворота — лист показывает уменьшенным,
    /// целиком: строки, линейка и почерк мельче, ничего не обрезано.
    /// Считается, когда лист поднимают и когда меняется его ширина, — не на
    /// каждом штрихе, чтобы лист не мельчал под пером.
    @Published private(set) var scale: CGFloat = 1
    private var width: CGFloat = 0
    /// Строка на экране — с уменьшением.
    var cell: CGFloat { Pen.line * scale }
    /// Холст — для «шага назад».
    weak var canvas: PKCanvasView?

    private weak var store: DayStore?
    private var day: Date?
    private var saving: Task<Void, Never>?
    /// Пара файлов рукописи дня, как её прочитали (P1363): по метке видно,
    /// не правили ли её с тех пор в другом месте.
    private var pair: Handwriting.Read?
    /// Писали или стирали с тех пор, как рукопись легла в папку.
    private var dirty = false

    func undo() {
        canvas?.undoManager?.undo()
    }

    /// Есть нерасшифрованное: штрихи, которых ещё не читали (P1361).
    var hasNew: Bool { drawing.strokes.contains { !read.contains($0.randomSeed) } }
    /// Расшифрованные штрихи — по их меткам: рукопись остаётся на листе,
    /// а второй раз то же не расшифровывается (P1361).
    private var read: Set<UInt32> = []

    /// Строк для письма — всего, и видных, и ушедших вверх внутри листа.
    var lines: Int { Pen.empty + extra }

    // Лист поднимается не выше `HandDesk.room`, дальше строки
    // прибавляются внутри него и уходят вверх (P1349) — `visible`.

    /// Высота строк для письма — всех и видных — с долей строки под
    /// пальцами (P1357). Всех — не меньше написанного: лист опустили ниже
    /// него — верх написанного внутри листа, видны последние строки (P1358).
    private var asked: CGFloat { CGFloat(lines) * cell + stretch }
    var total: CGFloat { max(asked, CGFloat(used) * cell) }
    var visible: CGFloat { min(asked, max(CGFloat(Pen.empty), (Self.room / cell).rounded(.down)) * cell) }

    /// Ширина листа — от холста при каждой раскладке, при подъёме — окна.
    func measure(_ width: CGFloat? = nil) {
        if let width { self.width = width }
        guard self.width > 0 else { return }
        let wide = drawing.strokes.isEmpty ? 0 : drawing.bounds.maxX
        let next = min(1, self.width / max(self.width, wide))
        if abs(next - scale) > 0.005 { scale = next }
    }

    /// Строк, занятых написанным: столько лист не отдаёт, пока не
    /// расшифровали.
    var used: Int {
        drawing.strokes.isEmpty ? 0 : Int((drawing.bounds.maxY / Pen.line - 0.15).rounded(.up))
    }

    /// Выше всего лист встаёт так, что над ним видны корешок дня с датой,
    /// надпись «Дневник» и три строки записи (P1349, автор: «сверху — место
    /// для корешка и даты, затем „Дневник“, затем 2–3 строчки текста»).
    static var room: CGFloat {
        let top = (AppWindow.current?.safeAreaInsets.top ?? 24) + DayPage.folder.tabHeight
            + GridSnap.cell * 2 + DiaryView.size * 1.45 * 3 + 8
        return AppWindow.bounds.height - top - Pen.line - Pen.homeInset
    }

    /// Лист ведут — двумя пальцами по листу или одним за корешок (P1362).
    /// Вверх — сперва лист растёт до предела, дальше строки прибавляются
    /// внутри него (P1349). Вниз — сперва убираются строки внутри, потом
    /// лист опускается до штатных трёх строк, не ниже (P1358). Пальцы
    /// ведут дробно (P1357): целые — строки, доля — лист идёт плавно.
    private var liftFrom = 0
    func liftBegan() {
        liftFrom = extra
        dragging = true
    }

    /// `moved` — насколько пальцы ушли вверх от начала.
    func lifted(_ moved: CGFloat) {
        let line = cell
        let want = CGFloat(liftFrom) * line + moved
        let held = min(CGFloat(Self.most) * line, max(0, want))
        let whole = Int(held / line)
        let part = held - CGFloat(whole) * line
        if whole != extra {
            extra = whole
            Feel.tick()
        }
        if abs(part - stretch) > 0.25 { stretch = part }
    }

    /// Отпустили: встаёт по ближайшей строке; смахнули вниз — на три.
    func liftEnded(flung: Bool) {
        dragging = false
        let up = !flung && stretch > cell / 2 && extra < Self.most
        withAnimation(.easeOut(duration: Motion.change)) {
            if flung { extra = 0 } else if up { extra += 1 }
            stretch = 0
        }
    }

    /// Строк внутри листа — с запасом, но не без конца.
    static let most = 60

    /// Черновик открытого дня, если он есть.
    func load(_ store: DayStore) {
        if day.map({ Calendar.current.isDate($0, inSameDayAs: store.date) }) == true, self.store === store {
            return
        }
        settle()
        self.store = store
        day = store.date
        extra = 0
        pair = nil
        dirty = false
        drawing = PKDrawing()
        let links = store.photos + DayStore.attachmentLinks(in: store.diaryText)
        if let link = Handwriting.link(in: links), let root = store.handRoot,
           let found = Handwriting.load(link, root: root),
           let strokes = try? PKDrawing(data: found.strokes) {
            drawing = strokes
            pair = found.read
        }
        // Черновик, не дошедший до папки (iPad закрыли посреди письма, или
        // написан сборками 445–449, когда рукопись была только у приложения),
        // — новее пары: с ним и пишут дальше, уберут лист — ляжет в папку.
        if let draft = PenDraft.load(store.date) { drawing = draft }
        read = PenDraft.read(store.date)
        measure()
        // Новый день — пером не пишут, пока не включат (P1337).
        open = false
    }

    func toggle() {
        open ? close() : raise()
    }

    /// Поднять лист. Открыта клавиатура — сперва она уходит, потом
    /// поднимается лист: два хода разом дают скачки (P1280).
    func raise() {
        guard day != nil, !open, store?.canEditDiary == true else { return }
        forgetIfRemoved()
        // Поднимается всегда на штатные три строки (P1358).
        extra = 0
        stretch = 0
        measure(AppWindow.bounds.width)
        let typing = UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder),
                                                     to: nil, from: nil, for: nil)
        DispatchQueue.main.asyncAfter(deadline: .now() + (typing ? 0.35 : 0)) {
            withAnimation(.easeOut(duration: Motion.big)) { self.open = true }
        }
    }

    /// Убрать лист — кнопкой или касанием вне его (P1348).
    func close() {
        guard open else { return }
        withAnimation(.easeOut(duration: Motion.big)) { open = false }
        settle()
    }

    /// Человек написал или стёр — положить черновик чуть погодя, не на
    /// каждый штрих.
    func changed(_ new: PKDrawing) {
        drawing = new
        dirty = true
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
        guard dirty, let day else { return }
        PenDraft.save(drawing, for: day)
    }

    /// Положить рукопись в папку дня (P1363): пара файлов — картинка
    /// страницы и штрихи — и плитка в ряду вложений. Своя нетронутая пара
    /// переписывается; поправленная в другом месте — своя ложится рядом
    /// (P182). Стёрли всё — плитка уходит, пара — в корзину на 30 дней.
    func settle() {
        flush()
        guard let store, let day, let root = store.handRoot,
              Calendar.current.isDate(day, inSameDayAs: store.date),
              store.canEditStrip, dirty || PenDraft.has(day) else { return }
        forgetIfRemoved()
        if drawing.strokes.isEmpty {
            if let pair, let at = store.photos.firstIndex(of: pair.link) {
                _ = store.removeAttachment(at: at, delete: true)
            }
            pair = nil
            dirty = false
            PenDraft.drop(day)
            return
        }
        guard let picture = Self.picture(drawing, width: width) else { return }
        switch Handwriting.save(picture: picture, strokes: drawing.dataRepresentation(),
                                over: pair, date: day, root: root) {
        case .saved(let fresh):
            // Прежнюю пару правили в другом месте — та остаётся на странице,
            // своя встаёт рядом (P182).
            pair = fresh
            dirty = false
            store.attachHand(fresh.link)
            PenDraft.drop(day)
        case .failed:
            break   // черновик остался у приложения — ляжет в следующий раз
        }
    }

    /// Плитку рукописи убрали со страницы (одним вопросом, как у вложений):
    /// лист пера чистый, расшифрованное забыто (P1363).
    private func forgetIfRemoved() {
        guard let pair, let store, let day, !store.hasHand(pair.link) else { return }
        self.pair = nil
        drawing = PKDrawing()
        dirty = false
        read = []
        PenDraft.keep(read: [], for: day)
        PenDraft.drop(day)
    }

    /// Картинка страницы рукописи — белая бумага, чернила; во всю ширину
    /// листа и до последней строки написанного.
    private static func picture(_ drawing: PKDrawing, width: CGFloat) -> Data? {
        let size = CGSize(width: max(width, drawing.bounds.maxX + 20),
                          height: max(drawing.bounds.maxY + Pen.line / 2, Pen.line * CGFloat(Pen.empty)))
        var data: Data?
        UITraitCollection(userInterfaceStyle: .light).performAsCurrent {
            let ink = drawing.image(from: CGRect(origin: .zero, size: size), scale: 2)
            data = UIGraphicsImageRenderer(size: size).image { ctx in
                UIColor.white.setFill()
                ctx.fill(CGRect(origin: .zero, size: size))
                ink.draw(at: .zero)
            }.pngData()
        }
        return data
    }

    /// Расшифровать ещё не читанное и дописать в конец записи дня.
    /// Рукопись остаётся на листе (P1361, автор по 449: «текст должен
    /// оставаться там, где его написал пользователь; захочет удалить часть
    /// — ластиком»; отменяет таяние штрихов P1346).
    func transcribe() {
        guard !reading, hasNew, let store, store.canEditDiary, let day else { return }
        let fresh = drawing.strokes.filter { !read.contains($0.randomSeed) }
        let seeds = Set(fresh.map(\.randomSeed))
        let part = PKDrawing(strokes: fresh)
        let rect = part.bounds.insetBy(dx: -24, dy: -24)
        var image: CGImage?
        UITraitCollection(userInterfaceStyle: .light).performAsCurrent {
            let ink = part.image(from: rect, scale: 2)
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
                self.read.formUnion(seeds)
                PenDraft.keep(read: self.read, for: day)
                Feel.light()
                NotificationCenter.default.post(name: Pen.grew, object: nil)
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

/// Черновик рукописи — у самого приложения, пока пишут (P1363): в папку
/// дня рукопись ложится, когда лист убирают (`HandDesk.settle`); черновик
/// тогда стирается. Расшифрованное остаётся на листе (P1361).
enum PenDraft {
    private static func url(_ date: Date) -> URL? {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first?
            .appendingPathComponent("PenDraft")
            .appendingPathComponent(String(Vault.stamp(date).prefix(10)) + ".drawing")
    }

    /// Метки расшифрованных штрихов дня (P1361).
    private static func readKey(_ date: Date) -> String {
        "pen.read." + String(Vault.stamp(date).prefix(10))
    }

    static func read(_ date: Date) -> Set<UInt32> {
        let list = UserDefaults.standard.array(forKey: readKey(date)) as? [NSNumber] ?? []
        return Set(list.map(\.uint32Value))
    }

    static func keep(read: Set<UInt32>, for date: Date) {
        UserDefaults.standard.set(read.map { NSNumber(value: $0) }, forKey: readKey(date))
    }

    static func load(_ date: Date) -> PKDrawing? {
        guard let url = url(date), let data = try? Data(contentsOf: url) else { return nil }
        return try? PKDrawing(data: data)
    }

    /// Есть черновик, ещё не положенный в папку дня.
    static func has(_ date: Date) -> Bool {
        url(date).map { FileManager.default.fileExists(atPath: $0.path) } ?? false
    }

    static func drop(_ date: Date) {
        guard let url = url(date) else { return }
        try? FileManager.default.removeItem(at: url)
    }

    /// Черновик пишется и пустым: стёрли всё — плитка рукописи уйдёт со
    /// страницы, когда лист уберут (P1363).
    static func save(_ drawing: PKDrawing, for date: Date) {
        guard let url = url(date) else { return }
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(),
                                                 withIntermediateDirectories: true)
        try? drawing.dataRepresentation().write(to: url, options: .atomic)
    }
}

private struct PenRoomKey: EnvironmentKey {
    static let defaultValue: CGFloat = 0
}

extension EnvironmentValues {
    /// Сколько низа экрана закрыл лист пера (P1348); 0 — лист внизу.
    /// Только у открытого дня.
    var penRoom: CGFloat {
        get { self[PenRoomKey.self] }
        set { self[PenRoomKey.self] = newValue }
    }
}

/// Кнопка пера у открытого дня (P1353): слева от «＋», над клавиатурой —
/// тоже. Лист поднят — она под ним, а на его верхней строке на том же
/// месте — такая же, ею лист убирают. Поднимает лист и палец, и стилус
/// (P1362, автор по 449: «пока мы не в рукописном тексте, руками на эту
/// область не облокачиваемся — вызов только стилусом избыточен»; отменяет
/// P1359 и подсказку стилусом P1353).
struct PagePen: View {
    @ObservedObject private var desk = HandDesk.shared

    var body: some View {
        PenButton(desk: desk, open: false)
            .penTap { desk.raise() }
            .opacity(desk.open ? 0 : 1)
            .allowsHitTesting(!desk.open)
    }
}

/// Касание кнопки и стилусом, и пальцем (P1361): обычные кнопки стилус
/// не видят, пока перо пишет.
private struct PenTouch: UIViewRepresentable {
    let pencil: @MainActor () -> Void
    let finger: @MainActor () -> Void

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIView(context: Context) -> UIView {
        let view = UIView()
        view.backgroundColor = .clear
        let byPencil = UITapGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.pencilTap))
        byPencil.allowedTouchTypes = [NSNumber(value: UITouch.TouchType.pencil.rawValue)]
        view.addGestureRecognizer(byPencil)
        let byFinger = UITapGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.fingerTap))
        byFinger.allowedTouchTypes = [NSNumber(value: UITouch.TouchType.direct.rawValue),
                                      NSNumber(value: UITouch.TouchType.indirectPointer.rawValue)]
        view.addGestureRecognizer(byFinger)
        context.coordinator.pencil = pencil
        context.coordinator.finger = finger
        return view
    }

    func updateUIView(_ view: UIView, context: Context) {
        context.coordinator.pencil = pencil
        context.coordinator.finger = finger
    }

    @MainActor
    final class Coordinator: NSObject {
        var pencil: (@MainActor () -> Void)?
        var finger: (@MainActor () -> Void)?
        @objc func pencilTap() { pencil?() }
        @objc func fingerTap() { finger?() }
    }
}

extension View {
    /// Кнопки листа пера отвечают и стилусу (P1361, автор по 449: «плохо
    /// реагируют кнопки на листе»): пока перо пишет, жесты страницы — а с
    /// ними и обычные кнопки — карандаш не видят (P1357), и касание
    /// стилусом по кнопке пропадало. Своё касание кнопки видит и стилус, и
    /// палец.
    func penTap(_ act: @escaping @MainActor () -> Void) -> some View {
        allowsHitTesting(false).overlay { PenTouch(pencil: act, finger: act) }
    }
}

/// Кнопка пера (P1348, P1353): на странице — слева от «＋»; на первой
/// строке листа — на том же месте.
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
        .accessibilityIdentifier(tag)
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
        .penTap { desk.transcribe() }
    }
}

/// Набор письма (P1338): ластик, шаг назад, толщина, бумага.
private struct PenTools: View {
    @ObservedObject var desk: HandDesk
    @AppStorage(Prefs.penPaper) private var paper = "lines"

    var body: some View {
        HStack(spacing: 2) {
            // Ластик или линия — включено одно (P1348, автор: «две кнопки
            // могут быть нажаты одновременно, а так быть не может»).
            tool(desk.erasing ? "eraser.fill" : "eraser", on: desk.erasing,
                 label: T("Ластик", "Eraser")) { desk.erasing.toggle() }
            // Линия — сама линия, тонкая или толстая (P1345). Нажали при
            // ластике — снова пишет; ещё раз — другая толщина.
            Button {
                Feel.tick()
                if desk.erasing { desk.erasing = false } else { desk.thick.toggle() }
            } label: {
                Capsule()
                    .fill(Look.ink)
                    .frame(width: 20, height: desk.thick ? 6 : 2)
                    .rotationEffect(.degrees(-30))
                    .frame(width: 36, height: 36)
                    .background(Circle().fill(Look.accent.opacity(desk.erasing ? 0 : 0.16)).frame(width: 30, height: 30))
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(T("Толщина линии", "Line width"))
            .penTap {
                Feel.tick()
                if desk.erasing { desk.erasing = false } else { desk.thick.toggle() }
            }
            tool("arrow.uturn.backward", on: false, label: T("Шаг назад", "Undo")) { desk.undo() }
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
        .penTap {
            Feel.tick()
            act()
        }
    }
}

/// Лист пера (P1348): поднимается снизу, как клавиатура, во всю ширину
/// экрана — закрывает нижнюю строку и маленькие части. Первая строка —
/// кнопки (автор): перо (убрать лист), набор письма, «Расшифровать» у
/// правого края. Ниже — строки; двумя пальцами лист поднимают выше, не
/// выше экрана. Сам он не растёт.
struct PenSheet: View {
    @ObservedObject var desk: HandDesk

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                PenTools(desk: desk)
                Spacer(minLength: 12)
                ReadButton(desk: desk, ready: desk.hasNew, busy: desk.reading)
                // Там же, где кнопка на странице, — слева от места «＋»
                // (P1353): поднялся лист — она на его верхней строке.
                PenButton(desk: desk, open: true, tag: "pen.off")
                    .penTap { desk.close() }
            }
            .padding(.leading, 12)
            .padding(.trailing, 12 + 44 + 8)
            .frame(height: Pen.line)
            ZStack(alignment: .topLeading) {
                // Линейка — вровень со строками холста и тогда, когда
                // холст сдвинут на долю строки (P1357).
                HandLines(scale: desk.scale)
                    .frame(height: desk.visible + desk.cell)
                    .offset(y: -(desk.total - desk.visible).truncatingRemainder(dividingBy: desk.cell))
                HandCanvas(desk: desk)
            }
            // Видно не больше строк, чем помещается в `room`; остальные — внутри листа,
            // выше, холст прокручен к последней (P1349).
            .frame(height: desk.visible)
            .clipped()
        }
        .padding(.bottom, Pen.homeInset)
        .overlay(alignment: .top) { PenGrip(desk: desk).offset(y: -PenGrip.height) }
        .background {
            UnevenRoundedRectangle(topLeadingRadius: 14, topTrailingRadius: 14)
                .fill(Ru.tint(DayStore.today()))
                .overlay(alignment: .top) {
                    UnevenRoundedRectangle(topLeadingRadius: 14, topTrailingRadius: 14)
                        .stroke(Look.accent.opacity(0.35), lineWidth: 1)
                }
                .shadow(color: .black.opacity(0.14), radius: 10, y: -2)
                .ignoresSafeArea(edges: .bottom)
        }
        .background(GeometryReader { g in
            Color.clear
                // С корешком (P1362): касание корешка — не «вне листа».
                .onAppear { Pen.sheetRect = PenGrip.with(g.frame(in: .global)) }
                .onChange(of: g.frame(in: .global)) { _, f in Pen.sheetRect = PenGrip.with(f) }
        })
        .onDisappear { Pen.sheetRect = .zero }
        // Пальцы ведут — лист за ними без хода; иначе — мягко (P1357).
        .animation(desk.dragging ? nil : .easeOut(duration: Motion.change), value: desk.visible)
    }
}

/// Корешок посередине верха листа пера (P1362, автор по 449: «маленький
/// корешок, чтобы одним пальцем за него вытягивать страницу на нужную
/// высоту; как корешок, который убирает в сторону карту, только
/// посередине верхней части листа; на нём две стрелочки вверх и вниз»).
/// Ведёт лист так же, как два пальца по листу.
private struct PenGrip: View {
    @ObservedObject var desk: HandDesk
    static let height: CGFloat = 22
    static let width: CGFloat = 116

    static func with(_ sheet: CGRect) -> CGRect {
        CGRect(x: sheet.minX, y: sheet.minY - height, width: sheet.width, height: sheet.height + height)
    }

    var body: some View {
        GripOutline()
            .fill(Look.chrome.opacity(0.65))
            .overlay(GripOutline().stroke(Look.inkSoft.opacity(0.65), lineWidth: 1))
            .overlay(
                HStack(spacing: 10) {
                    Image(systemName: "chevron.up")
                    Image(systemName: "chevron.down")
                }
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(Look.inkSoft)
                .offset(y: 1))
            .frame(width: Self.width, height: Self.height)
            .contentShape(Rectangle().inset(by: -10))
            .gesture(
                DragGesture(minimumDistance: 2, coordinateSpace: .global)
                    .onChanged { v in
                        if !desk.dragging { desk.liftBegan() }
                        desk.lifted(-v.translation.height)
                    }
                    .onEnded { v in
                        desk.liftEnded(flung: v.velocity.height > 700)
                    })
            .accessibilityLabel(T("Высота листа", "Sheet height"))
            .accessibilityAdjustableAction { dir in
                desk.liftBegan()
                desk.lifted(dir == .increment ? desk.cell : -desk.cell)
                desk.liftEnded(flung: false)
            }
    }
}

/// Трапеция на верхнем крае листа: у листа шире, кверху скошена — как
/// корешок у края карты (P855), повёрнутый.
private struct GripOutline: Shape {
    func path(in r: CGRect) -> Path {
        let bevel: CGFloat = 12
        var p = Path()
        p.move(to: CGPoint(x: r.minX, y: r.maxY + 1))
        p.addLine(to: CGPoint(x: r.minX + bevel, y: r.minY + 3))
        p.addQuadCurve(to: CGPoint(x: r.minX + bevel + 4, y: r.minY),
                       control: CGPoint(x: r.minX + bevel + 0.5, y: r.minY))
        p.addLine(to: CGPoint(x: r.maxX - bevel - 4, y: r.minY))
        p.addQuadCurve(to: CGPoint(x: r.maxX - bevel, y: r.minY + 3),
                       control: CGPoint(x: r.maxX - bevel - 0.5, y: r.minY))
        p.addLine(to: CGPoint(x: r.maxX, y: r.maxY + 1))
        return p
    }
}

/// Слой листа пера над всем окном (P1348): лист выезжает снизу; его
/// высота — месту под концом записи; касание вне его — лист уходит.
struct PenLayer: View {
    @ObservedObject var desk: HandDesk
    @EnvironmentObject private var shell: Shell
    @State private var outside = PenOutside()

    var body: some View {
        Color.clear
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            // Карандаш на открытом дне — лист поднимается (P1353): только
            // «День», лист открыт целиком, выше нижней строки.
            .background {
                if Pen.here {
                    PencilHook { [shell] at in
                        shell.screen == .today && shell.deck == .day
                            && (shell.barTop <= 0 || at.y < shell.barTop)
                    }
                }
            }
            .overlay(alignment: .bottom) {
                if desk.open {
                    PenSheet(desk: desk)
                        .background(OutsideHook(outside: outside))
                        .background(GeometryReader { g in
                            Color.clear
                                // Место под записью — по целым строкам (P1357):
                                // пока пальцы ведут лист, страница дня не
                                // пересчитывается на каждом кадре.
                                .onAppear { shell.penRoom = g.size.height - desk.stretch }
                                .onChange(of: g.size.height - desk.stretch) { _, h in
                                    if abs(shell.penRoom - h) > 1 { shell.penRoom = h }
                                }
                        })
                        .transition(.move(edge: .bottom))
                }
            }
            .onChange(of: desk.open) { _, open in
                if !open { shell.penRoom = 0 }
            }
    }
}

/// Вешает «касание вне листа» на окно, где лист: пока лист есть — висит.
private struct OutsideHook: UIViewRepresentable {
    let outside: PenOutside

    func makeUIView(context: Context) -> Hook {
        let view = Hook()
        view.outside = outside
        view.isUserInteractionEnabled = false
        return view
    }

    func updateUIView(_ view: Hook, context: Context) {
        view.outside = outside
    }

    static func dismantleUIView(_ view: Hook, coordinator: ()) {
        view.outside?.attach(to: nil)
    }

    final class Hook: UIView {
        var outside: PenOutside?
        override func didMoveToWindow() {
            super.didMoveToWindow()
            outside?.attach(to: window)
        }
    }
}

/// Касание пальцем вне листа пера убирает лист (P1348, автор: «когда
/// человек касается других элементов экрана, лист уходит вниз»). Само
/// касание делает своё, как без листа. Листают — лист остаётся: это не
/// касание, а ход. Касания, пока пишет карандаш, и два пальца — не в счёт.
final class PenOutside {
    private lazy var watch: OutsideWatch = {
        let g = OutsideWatch()
        g.onTap = { HandDesk.shared.close() }
        return g
    }()

    /// На окно, где лежит сам лист; лист ушёл — снять.
    @MainActor func attach(to window: UIWindow?) {
        if let window {
            if watch.view !== window { watch.view?.removeGestureRecognizer(watch); window.addGestureRecognizer(watch) }
        } else {
            watch.view?.removeGestureRecognizer(watch)
        }
    }
}

/// Смотрит на касания и ничего не забирает: всегда «не вышло», и касание
/// идёт куда шло. Палец лёг вне листа пера и поднялся почти на месте —
/// значит, коснулись другого. Обычное «касание» среди жестов страницы до
/// своей очереди не доходило — на снимках лист не уходил.
private final class OutsideWatch: UIGestureRecognizer {
    var onTap: (@MainActor () -> Void)?
    private var start: CGPoint?
    private var began = Date.distantPast

    override init(target: Any?, action: Selector?) {
        super.init(target: target, action: action)
        cancelsTouchesInView = false
        delaysTouchesBegan = false
        delaysTouchesEnded = false
    }

    convenience init() { self.init(target: nil, action: nil) }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
        // Карандашом — тоже (P1357, автор по 448: «рукописная страница
        // должна уходить при любом касании»): вне листа карандаш не пишет.
        guard touches.count == 1, let touch = touches.first,
              touch.type == .pencil || touch.type == .direct,
              (event.allTouches?.count ?? 1) == 1,
              touch.type == .pencil || Date().timeIntervalSince(Pen.pencilAt) > 1 else { start = nil; return }
        let at = touch.location(in: nil)
        start = Pen.sheetRect.contains(at) ? nil : at
        began = Date()
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent) {
        guard let from = start, let touch = touches.first else { return }
        let at = touch.location(in: nil)
        if hypot(at.x - from.x, at.y - from.y) > 12 { start = nil }
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent) {
        if start != nil, Date().timeIntervalSince(began) < 0.6, let onTap {
            Task { @MainActor in onTap() }
        }
        start = nil
        state = .failed
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent) {
        start = nil
        state = .failed
    }

    override func reset() {
        super.reset()
        start = nil
    }

    override func canPrevent(_ preventedGestureRecognizer: UIGestureRecognizer) -> Bool { false }
}

/// Карандаш коснулся открытого дня (P1353, «В»): лист пера поднимается.
/// Касание карандаша забирается — оно не ставит курсор и не зовёт
/// клавиатуру; пальцы и всё прочее идут как шли.
final class PencilWatch: UIGestureRecognizer {
    /// Можно ли поднимать лист — по месту касания в окне.
    var allowed: (@MainActor (CGPoint) -> Bool)?

    override init(target: Any?, action: Selector?) {
        super.init(target: target, action: action)
        cancelsTouchesInView = true
        delaysTouchesBegan = false
        delaysTouchesEnded = false
        allowedTouchTypes = [NSNumber(value: UITouch.TouchType.pencil.rawValue)]
    }

    convenience init() { self.init(target: nil, action: nil) }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
        guard let touch = touches.first, touch.type == .pencil, let allowed,
              MainActor.assumeIsolated({ !HandDesk.shared.open && allowed(touch.location(in: nil)) })
        else { state = .failed; return }
        state = .began
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent) {
        if state == .began || state == .changed { state = .changed }
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent) {
        guard state == .began || state == .changed else { state = .failed; return }
        state = .ended
        Task { @MainActor in
            Pen.pencilAt = Date()
            HandDesk.shared.raise()
        }
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent) {
        state = .cancelled
    }
}

/// Вешает «карандаш на странице» на окно приложения (P1353).
private struct PencilHook: UIViewRepresentable {
    let allowed: @MainActor (CGPoint) -> Bool

    func makeUIView(context: Context) -> Hook {
        let view = Hook()
        view.watch.allowed = allowed
        view.isUserInteractionEnabled = false
        return view
    }

    func updateUIView(_ view: Hook, context: Context) {
        view.watch.allowed = allowed
    }

    static func dismantleUIView(_ view: Hook, coordinator: ()) {
        view.watch.view?.removeGestureRecognizer(view.watch)
    }

    final class Hook: UIView {
        let watch = PencilWatch()
        override func didMoveToWindow() {
            super.didMoveToWindow()
            guard let window, watch.view !== window else { return }
            watch.view?.removeGestureRecognizer(watch)
            window.addGestureRecognizer(watch)
        }
    }
}

/// Строки полосы — тонкие линии, чтобы писать ровно.
/// Какая бумага под пером — в настройках (P1336): линейка, клетка, как
/// в плане, или чистая.
private struct HandLines: View {
    @AppStorage(Prefs.penPaper) private var paper = "lines"
    /// Уменьшение листа (P1360): клетка и строки — вровень с холстом.
    var scale: CGFloat = 1

    var body: some View {
        Canvas { ctx, size in
            switch paper {
            case "grid":
                let cell = PageTexture.cell * scale
                let ink = GraphicsContext.Shading.color(Look.accent.opacity(0.17))
                var y = cell
                while y < size.height + 0.5 {
                    ctx.fill(Path(CGRect(x: 0, y: y - 0.7, width: size.width, height: 0.7)), with: ink)
                    y += cell
                }
                var x = PageTexture.gridX * scale
                while x < size.width {
                    ctx.fill(Path(CGRect(x: x, y: 0, width: 0.7, height: size.height)), with: ink)
                    x += cell
                }
            case "plain":
                break
            default:
                var y = Pen.line * scale
                while y < size.height + 0.5 {
                    var path = Path()
                    path.move(to: CGPoint(x: 16, y: y - 0.5))
                    path.addLine(to: CGPoint(x: size.width - 16, y: y - 0.5))
                    ctx.stroke(path, with: .color(Look.inkFaint.opacity(0.35)), lineWidth: 0.5)
                    y += Pen.line * scale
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
    /// Высота всех строк холста.
    var rows: CGFloat = 0
    private var seen: CGFloat = 0
    /// Уменьшение рукописи (P1360) и кому сказать о новой ширине.
    var scale: CGFloat = 1
    var onWidth: (@MainActor (CGFloat) -> Void)?
    private var told: CGFloat = 0

    /// Холст — во всю свою ширину (P1357, автор по 448: «начинаешь писать —
    /// следов нет, потом поле вдруг реагирует, и появляются написанные
    /// раньше фигуры»): ширину холста задавали при первом показе, когда
    /// своей ширины у него ещё не было, — в точку, и штрихи ложились за
    /// его край, пока что-нибудь не пересчитывало лист. Теперь — при каждой
    /// раскладке.
    override func layoutSubviews() {
        super.layoutSubviews()
        fit(shown: seen)
    }

    /// Видна последняя часть холста высотой `shown`.
    func fit(shown: CGFloat) {
        seen = shown
        let width = bounds.width
        guard width > 0 else { return }
        if abs(width - told) > 0.5 {
            told = width
            let tell = onWidth
            Task { @MainActor in tell?(width) }
        }
        // Как в образце PencilKit: холст шириной в лист, уменьшен целиком;
        // пальцами его не увеличивают.
        if zoomScale != scale || minimumZoomScale != scale || maximumZoomScale != scale {
            maximumZoomScale = max(scale, maximumZoomScale)
            minimumZoomScale = scale
            maximumZoomScale = scale
            zoomScale = scale
        }
        let size = CGSize(width: width, height: max(rows, bounds.height))
        if contentSize != size { contentSize = size }
        let hidden = max(0, size.height - max(shown, bounds.height))
        if abs(contentOffset.y - hidden) > 0.5 {
            setContentOffset(CGPoint(x: 0, y: hidden), animated: false)
        }
    }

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
            // Свои наблюдатели на окне карандаш видят (P1357): касание
            // карандашом вне листа его убирает.
            for g in view.gestureRecognizers ?? [] where !mine.contains(ObjectIdentifier(g))
                && !(g is OutsideWatch) && !(g is PencilWatch) {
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
        // Холст длиннее видного (P1349): строки выше уходят внутрь листа.
        // Пальцем его не листают — его ведут двумя пальцами (ниже).
        view.isScrollEnabled = true
        view.panGestureRecognizer.isEnabled = false
        view.alwaysBounceVertical = false
        view.showsVerticalScrollIndicator = false
        // Двумя пальцами лист поднимают выше или опускают (P1348).
        let lift = UIPanGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.lifted(_:)))
        lift.minimumNumberOfTouches = 2
        lift.allowedTouchTypes = [NSNumber(value: UITouch.TouchType.direct.rawValue)]
        view.addGestureRecognizer(lift)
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
        // Холст — все строки, видна последняя часть (P1349); с долей
        // строки под пальцами (P1357).
        (view as? FirstCanvas)?.scale = desk.scale
        (view as? FirstCanvas)?.onWidth = { [weak desk] w in desk?.measure(w) }
        (view as? FirstCanvas)?.rows = desk.total
        (view as? FirstCanvas)?.fit(shown: desk.visible)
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

        /// Двумя пальцами — лист выше или ниже (P1348, P1358).
        @objc func lifted(_ g: UIPanGestureRecognizer) {
            switch g.state {
            case .began:
                desk.liftBegan()
            case .changed:
                desk.lifted(-g.translation(in: g.view).y)
            case .ended, .cancelled, .failed:
                desk.liftEnded(flung: g.state == .ended && g.velocity(in: g.view).y > 700)
            default:
                break
            }
        }

        func pencilInteractionDidTap(_ interaction: UIPencilInteraction) {
            desk.erasing.toggle()
        }
    }
}
