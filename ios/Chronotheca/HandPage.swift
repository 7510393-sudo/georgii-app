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
    /// Набор письма (P1338): ластик вместо пера.
    @Published var erasing = false
    /// Толщина пера — три ступени (P1371; вместо тонкого 4 / широкого 9,
    /// P1365). Запоминается. У каждого вида пера свои три числа (P1389,
    /// автор по 458: «перьевое и шариковая сильно толстеют, ручка не
    /// меняется практически совсем»): перо Apple понимает толщину
    /// по-своему. По снимку автора с iPad (ширина линии в точках при
    /// 2 / 3 / 5): перьевое (×1,25) — 3 / 5 / 7, ровная ручка (5 Apple
    /// урезает до 4) — 4 / 6 / 8. Цель — тонкая около 1,5, средняя 2,5,
    /// толстая 4. У перьевой разница между ступенями меньше (P1398, автор
    /// по 460: «сделать меньше разницу между толщиной линий у пера»):
    /// 1,5 / 2 / 2,75 вместо 1,5 / 2,5 / 4; тоньше 1,5 Apple не даёт.
    static let nibs: [Kind: [CGFloat]] = [
        .fountain: [1.5, 2, 2.75],
        .pen: [0.75, 1.25, 2],
        // Карандаш (P1400): у Apple тоньше 2,4 не бывает; на глаз,
        // проверить снимком автора.
        .pencil: [2.4, 3.5, 5],
    ]
    static let steps = 3
    @Published var nib = min(max(UserDefaults.standard.object(forKey: Prefs.penNib) as? Int ?? 1, 0), 2) {
        didSet { UserDefaults.standard.set(nib, forKey: Prefs.penNib) }
    }
    /// Вид пера (P1371): два — перо (P1365) и ручка с ровной линией
    /// (P1390, автор: «два пера»; вместо ручки Apple, шариковой P1376 и
    /// карандаша). Запоминается; всякий прежний выбор, кроме пера, —
    /// ручка.
    /// Третий прибор — карандаш (P1400, по P1393).
    enum Kind: String, CaseIterable { case fountain, pen, pencil }
    @Published var kind = HandDesk.storedKind {
        didSet { UserDefaults.standard.set(kind.rawValue, forKey: Prefs.penKind) }
    }
    private static var storedKind: Kind {
        let raw = UserDefaults.standard.string(forKey: Prefs.penKind) ?? ""
        if let kind = Kind(rawValue: raw) { return kind }
        return raw.isEmpty ? .fountain : .pen
    }
    /// Цвет чернил (P1400, по P1392): три, без палитры. Запоминается.
    enum Ink: Int, CaseIterable {
        case black, blue, red
        var color: UIColor {
            switch self {
            case .black: return UIColor(red: 0x1C / 255, green: 0x21 / 255, blue: 0x28 / 255, alpha: 1)
            case .blue: return UIColor(red: 0x1F / 255, green: 0x3A / 255, blue: 0x7A / 255, alpha: 1)
            case .red: return UIColor(red: 0x8B / 255, green: 0x1E / 255, blue: 0x2D / 255, alpha: 1)
            }
        }
        var name: String {
            switch self {
            case .black: return T("Чёрные чернила", "Black ink")
            case .blue: return T("Синие чернила", "Blue ink")
            case .red: return T("Красные чернила", "Red ink")
            }
        }
    }
    @Published var ink = Ink(rawValue: UserDefaults.standard.integer(forKey: Prefs.penInk)) ?? .black {
        didSet { UserDefaults.standard.set(ink.rawValue, forKey: Prefs.penInk) }
    }
    /// Высота листа в строках (P1377). Три — штатное место (P1358): с ним
    /// лист поднимается кнопкой; выше — до `top`. Сами строки не
    /// прибавляются: лист, уезжающий из-под пера, раздражал (P1348). Пока
    /// лист ведут, — с долей строки: идёт за пальцем плавно (P1357);
    /// отпустили — встаёт по ближайшей строке.
    @Published var tall = CGFloat(Pen.empty)
    /// Строк, ушедших вверх внутри листа (P1349, P1377) — тоже с долей.
    @Published var shift: CGFloat = 0
    @Published var dragging = false
    /// Мягкая подсказка о расшифровке Google (P1379): первые три
    /// расшифровки Apple на iPad у кнопки проступает и тает строка.
    @Published var googleHint = false
    /// Раскрыт выбор пера под кнопкой (P1381).
    @Published var picking = false
    private static let hintKey = "pen.googleHint"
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

    private weak var store: DayStore?
    private var day: Date?
    private var saving: Task<Void, Never>?
    /// Пара файлов рукописи дня, как её прочитали (P1363): по метке видно,
    /// не правили ли её с тех пор в другом месте.
    private var pair: Handwriting.Read?
    /// Писали или стирали с тех пор, как рукопись легла в папку.
    private var dirty = false
    /// Черновик не записался — место на устройстве кончилось (P1484).
    @Published private(set) var unsaved = false

    /// Есть нерасшифрованное: штрихи, которых ещё не читали (P1361).
    var hasNew: Bool { drawing.strokes.contains { !read.contains($0.randomSeed) } }
    /// Расшифрованные штрихи — по их меткам: рукопись остаётся на листе,
    /// а второй раз то же не расшифровывается (P1361).
    private var read: Set<UInt32> = []
    /// Прочитанные строки: из каких штрихов и каким текстом легли в запись
    /// (P1460) — дописали в строку, и она читается заново на своём месте.
    private var known: [HandLines.Known] = []

    /// Лист поднимается не выше `HandDesk.room` — столько строк (P1349).
    var top: CGFloat { max(CGFloat(Pen.empty), (Self.room / cell).rounded(.down)) }
    /// Высота видных строк листа.
    var visible: CGFloat { min(tall, top) * cell }
    /// Сколько ушло вверх внутри листа — с долей под пальцами.
    var hidden: CGFloat { shift * cell }
    /// Высота холста и линейки — по целым строкам, с запасом в строку
    /// (P1364): пока пальцы ведут лист, холст не пересчитывается на каждом
    /// кадре, а только на новой строке; сдвигаются холст и линейка одним
    /// и тем же смещением — написанное не отстаёт от строк.
    var paper: CGFloat { (max(min(tall, top) + shift, CGFloat(used)).rounded(.up) + 1) * cell }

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

    /// Лист ведут — за середину верхней строки (край рамки, P1385) или
    /// пальцем по самому листу (P1385; прежде двумя, P1348). У рамки и у листа в ней разный черёд (P1377, автор: «за
    /// рамку вверх — сперва движется рамка, за ней лист; двумя пальцами —
    /// сперва прокручивается лист до предела, потом с ним тянется рамка»):
    /// - край рамки: рамка растёт до `top` или опускается до трёх строк, лист
    ///   идёт с её верхним краем; дальше — прокручивается лист внутри;
    /// - палец по листу: вверх — лист прокручивается, пока за написанным не
    ///   покажется пустая строка, потом растёт рамка, потом снова лист;
    ///   вниз — лист до начала, потом рамка до трёх строк.
    /// Путь считается от начала хода: пальцы вернулись — всё вернулось.
    private var from = (tall: CGFloat(0), shift: CGFloat(0))
    private var byGrip = false
    func liftBegan(grip: Bool) {
        from = (min(tall, top), shift)
        byGrip = grip
        dragging = true
    }

    /// `moved` — насколько пальцы ушли вверх от начала.
    func lifted(_ moved: CGFloat) {
        var d = moved / cell
        var t = from.tall
        var s = from.shift
        // Сдвинуть к пределу на сколько хватит хода; остаток — дальше.
        func take(_ value: inout CGFloat, to limit: CGFloat) {
            guard d != 0 else { return }
            let next = d > 0 ? min(max(value, limit), value + d) : max(min(value, limit), value + d)
            d -= next - value
            value = next
        }
        let low = CGFloat(Pen.empty)
        let most = CGFloat(Self.most)
        switch (byGrip, moved > 0) {
        case (true, true):
            take(&t, to: top); take(&s, to: most)
        case (true, false):
            take(&t, to: low); take(&s, to: 0)
        case (false, true):
            take(&s, to: max(0, CGFloat(used + 1) - t)); take(&t, to: top); take(&s, to: most)
        case (false, false):
            take(&s, to: 0); take(&t, to: low)
        }
        if Int(t) != Int(tall) || Int(s) != Int(shift) { Feel.tick() }
        if abs(t - tall) * cell > 0.25 { tall = t }
        if abs(s - shift) * cell > 0.25 { shift = s }
    }

    /// Отпустили: встаёт по ближайшей строке; смахнули вниз — на три.
    func liftEnded(flung: Bool) {
        dragging = false
        withAnimation(.easeOut(duration: Motion.change)) {
            if flung {
                tall = CGFloat(Pen.empty)
                shift = 0
            } else {
                tall = min(tall.rounded(), top)
                shift = shift.rounded()
            }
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
        tall = CGFloat(Pen.empty)
        shift = 0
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
        known = HandLines.load(store.date)
        HandWords.study(store.diaryText, day: store.date)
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
        HandInk.fetch()
        // Поднимается всегда на штатные три строки (P1358); написанное
        // прокручено так, что под ним пустая строка (P1377).
        measure(AppWindow.bounds.width)
        tall = CGFloat(Pen.empty)
        shift = max(0, CGFloat(used + 1 - Pen.empty))
        let typing = UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder),
                                                     to: nil, from: nil, for: nil)
        DispatchQueue.main.asyncAfter(deadline: .now() + (typing ? 0.35 : 0)) {
            withAnimation(.easeOut(duration: Motion.big)) { self.open = true }
        }
    }

    /// Убрать лист — кнопкой или касанием вне его (P1348).
    /// Поворот iPad (P1373, видео автора по 454: лист в повороте
    /// растягивался, проступал поверх полупрозрачного экрана и пропадал).
    /// Одно движение за раз (P1280): пока поворачивается экран, лист
    /// прячется без хода; когда части встали, проступает на новом месте.
    @Published private(set) var turning = false
    private var turnEnd: DispatchWorkItem?
    func turned() {
        guard open else { return }
        turnEnd?.cancel()
        var still = Transaction()
        still.disablesAnimations = true
        withTransaction(still) { if !turning { turning = true } }
        let item = DispatchWorkItem { [weak self] in
            guard let self else { return }
            self.measure(AppWindow.bounds.width)
            withAnimation(.easeOut(duration: Motion.big)) { self.turning = false }
        }
        turnEnd = item
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.7, execute: item)
    }

    /// Страница дня ушла с экрана (P1373): при повороте её на миг
    /// собирают заново — лист не закрывается, если страница сразу
    /// вернулась. Считаются показы (P1386, автор: «при повороте
    /// рукописный лист пропадает»): новая страница может появиться раньше,
    /// чем ушла прежняя, — тогда отмена ухода приходила до самого ухода, и
    /// лист закрывался.
    private var leaving: DispatchWorkItem?
    private var shown = 0
    var isShown: Bool { shown > 0 }

    func appeared() {
        shown += 1
        leaving?.cancel()
        leaving = nil
    }

    func leave() {
        shown = max(0, shown - 1)
        leaving?.cancel()
        let item = DispatchWorkItem { [weak self] in
            guard let self, self.shown == 0 else { return }
            self.close()
        }
        leaving = item
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3, execute: item)
    }

    func close() {
        guard open else { return }
        picking = false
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
        unsaved = !PenDraft.save(drawing, for: day)
    }

    /// Положить рукопись в папку дня (P1363): пара файлов — картинка
    /// страницы и штрихи — и плитка в ряду вложений. Своя нетронутая пара
    /// переписывается; поправленная в другом месте — своя ложится рядом
    /// (P182). Стёрли всё — плитка уходит, пара — в корзину на 30 дней.
    func settle() {
        flush()
        guard let store, let day, let root = store.handRoot,
              Calendar.current.isDate(day, inSameDayAs: store.date),
              store.canEditDiary, dirty || PenDraft.has(day) else { return }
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
        known = []
        HandLines.keep([], for: day)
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

    /// Расшифровать ещё не читанное и дописать в конец записи дня; строка,
    /// в которую дописали, — читается заново и встаёт на своё место (P1460).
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
        // По штрихам — ML Kit, если включён (P1366); иначе по картинке.
        // Строки ищутся по всему листу: новый штрих — в своей строке (P1460).
        let jobs = !HandInk.on ? [] : HandLines.plan(
            HandInk.rows(drawing.strokes), read: read, known: known,
            drawn: Set(drawing.strokes.map(\.randomSeed)), diary: store.diaryText)
        let asks = jobs.map(\.ask)
        let wide = width / max(scale, 0.01)
        let diary = store.diaryText
        // Что человек поправил в прошлых расшифровках дня (P1415).
        HandWords.study(store.diaryText, day: day)
        reading = true
        Task { @MainActor in
            let said = await HandInk.read(asks, width: wide, diary: diary)
            let ink = said.contains { !$0.isEmpty }
            let text = ink ? "" : await Self.recognize(image)
            self.reading = false
            // Пока читали, открыли другой день — туда не пишем.
            guard ink || !text.isEmpty, store.canEditDiary, self.day == day,
                  Calendar.current.isDate(store.date, inSameDayAs: day) else { return }
            var left: Set<UInt32> = []
            var grew = true
            if ink {
                // Отметка времени — по тем же правилам, что у набранного (P1331).
                let out = HandLines.write(jobs, said: said, diary: store.diaryText,
                                          known: self.known, stamp: { store.takeStamp() })
                HandWords.heard(said.filter { !$0.isEmpty }.joined(separator: " "), day: day)
                store.diaryText = out.diary
                self.known = out.known
                left = out.left
                grew = out.grew
                HandLines.keep(out.known, for: day)
            } else {
                // Свои исправления — и у расшифровки Apple (P1415).
                let mended = HandWords.mend(text)
                HandWords.heard(mended, day: day)
                let line = (store.takeStamp() ?? "") + mended
                let old = store.diaryText
                store.diaryText = old.isEmpty ? line
                    : old + (old.hasSuffix("\n") ? "" : "\n") + line
            }
            self.read.formUnion(seeds.subtracting(left))
            PenDraft.keep(read: self.read, for: day)
            Feel.light()
            if grew { NotificationCenter.default.post(name: Pen.grew, object: nil) }
            self.offerGoogle()
        }
    }

    /// Сложить выбор пера (P1381).
    func fold() {
        guard picking else { return }
        withAnimation(.easeOut(duration: Motion.change)) { picking = false }
    }

    private func offerGoogle() {
        guard !HandInk.on, Pen.here else { return }
        let shown = UserDefaults.standard.integer(forKey: Self.hintKey)
        guard shown < 3 else { return }
        UserDefaults.standard.set(shown + 1, forKey: Self.hintKey)
        withAnimation(.easeOut(duration: Motion.change)) { googleHint = true }
        DispatchQueue.main.asyncAfter(deadline: .now() + 6) { [weak self] in
            withAnimation(.easeOut(duration: Motion.big)) { self?.googleHint = false }
        }
    }

    /// Распознавание — на самом iPad, без сети (P1193, `docs/50`). На iOS 26
    /// — способ Apple «документ целиком» (P1365; выбран ещё в P1193 по
    /// образцу почерка автора: читает все строки, старый их терял), на
    /// прежних iOS — старый.
    nonisolated static func recognize(_ image: CGImage) async -> String {
        if #available(iOS 26.0, *) {
            let request = RecognizeDocumentsRequest()
            if let found = try? await request.perform(on: image) {
                // Строки рукописи — строками текста; пустые между ними — прочь.
                let text = found.map { $0.document.text.transcript }
                    .joined(separator: "\n")
                    .components(separatedBy: "\n")
                    .map { $0.trimmingCharacters(in: .whitespaces) }
                    .filter { !$0.isEmpty }
                    .joined(separator: "\n")
                if !text.isEmpty { return text }
            }
        }
        return lines(image)
    }

    /// Старый способ — построчно (iOS 17–25).
    nonisolated private static func lines(_ image: CGImage) -> String {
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
    /// `false` — не записался.
    static func save(_ drawing: PKDrawing, for date: Date) -> Bool {
        guard let url = url(date) else { return false }
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(),
                                                 withIntermediateDirectories: true)
        return (try? drawing.dataRepresentation().write(to: url, options: .atomic)) != nil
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
            .opacity(desk.open ? 0 : 1)
            .allowsHitTesting(!desk.open)
    }
}

/// Кнопки листа пера для стилуса (P1364, автор по 450/451: «кнопки стилусом
/// не нажимаются почти совсем»; отменяет своё касание у кнопки P1361).
/// Пока перо пишет, карандаш забирают себе холст и жесты страницы, и до
/// кнопки касание стилуса почти не доходило. Теперь кнопки листа
/// записаны с местом на экране, а касание стилусом смотрит наблюдатель
/// на самом окне (`PenSpotWatch`), которому никто не может помешать:
/// стилус лёг на кнопку и поднялся почти на месте — нажата она. Палец
/// нажимает кнопку как обычно; дважды одно нажатие не срабатывает.
@MainActor
enum PenSpots {
    struct Spot {
        var rect: CGRect
        var act: @MainActor () -> Void
    }
    static var spots: [String: Spot] = [:]
    private static var last: [String: Date] = [:]

    /// Нажать кнопку — один раз, откуда бы ни пришло касание.
    static func fire(_ id: String, _ act: @MainActor () -> Void) {
        if let at = last[id], Date().timeIntervalSince(at) < 0.4 { return }
        last[id] = Date()
        act()
    }

    /// Кнопка под стилусом — с запасом в несколько точек.
    /// Из нескольких — меньшая (P1381): кнопка выбора пера лежит поверх
    /// места, касание которого выбор закрывает.
    static func hit(_ point: CGPoint) -> String? {
        spots.filter { $0.value.rect.insetBy(dx: -6, dy: -6).contains(point) }
            .min { $0.value.rect.width * $0.value.rect.height < $1.value.rect.width * $1.value.rect.height }?.key
    }
}

extension View {
    /// Кнопка листа пера, которую нажимает и стилус (P1364).
    func penSpot(_ id: String, _ act: @escaping @MainActor () -> Void) -> some View {
        background(GeometryReader { g in
            Color.clear
                .onAppear { PenSpots.spots[id] = .init(rect: g.frame(in: .global), act: act) }
                .onChange(of: g.frame(in: .global)) { _, f in PenSpots.spots[id] = .init(rect: f, act: act) }
                .onDisappear { PenSpots.spots[id] = nil }
        })
    }
}

/// Смотрит касания стилуса на окне, пока лист пера поднят (P1364).
/// Ничего не забирает и не даёт себя остановить чужим жестам.
final class PenSpotWatch: UIGestureRecognizer {
    private var start: CGPoint?
    private var began = Date.distantPast

    override init(target: Any?, action: Selector?) {
        super.init(target: target, action: action)
        cancelsTouchesInView = false
        delaysTouchesBegan = false
        delaysTouchesEnded = false
        allowedTouchTypes = [NSNumber(value: UITouch.TouchType.pencil.rawValue)]
    }

    convenience init() { self.init(target: nil, action: nil) }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
        guard let touch = touches.first, touch.type == .pencil else { return }
        let at = touch.location(in: nil)
        start = MainActor.assumeIsolated { PenSpots.hit(at) } == nil ? nil : at
        began = Date()
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent) {
        guard let from = start, let touch = touches.first else { return }
        let at = touch.location(in: nil)
        if hypot(at.x - from.x, at.y - from.y) > 14 { start = nil }
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent) {
        press()
        state = .failed
    }

    /// Касание отняли (холст или система) — нажатие всё равно в счёт.
    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent) {
        press()
        state = .failed
    }

    private func press() {
        defer { start = nil }
        guard let from = start, Date().timeIntervalSince(began) < 0.8 else { return }
        Task { @MainActor in
            guard let id = PenSpots.hit(from), let spot = PenSpots.spots[id] else { return }
            Feel.tick()
            PenSpots.fire(id, spot.act)
        }
    }

    override func reset() {
        super.reset()
        start = nil
    }

    override func canPrevent(_ preventedGestureRecognizer: UIGestureRecognizer) -> Bool { false }
    override func canBePrevented(by preventingGestureRecognizer: UIGestureRecognizer) -> Bool { false }
}

/// Кнопка пера (P1348, P1353): на странице — слева от «＋»; на первой
/// строке листа — на том же месте.
struct PenButton: View {
    var desk: HandDesk?
    var open = false
    var tag = "pen.toggle"

    var body: some View {
        Button { PenSpots.fire(tag) { desk?.toggle() } } label: {
            // Заметнее прочих (P1345): круг цвета акцента; включено —
            // залит, перо белое.
            ZStack {
                // Лист поднят — та же кнопка, не залитая (P1372, автор:
                // «кнопки — менее броскими, тонким контуром»).
                Circle().fill(Look.accent.opacity(open ? 0.16 : 0.12))
                Circle().stroke(Look.accent.opacity(0.7), lineWidth: open ? 1 : 1.5)
                Image(systemName: "pencil.tip")
                    .font(.system(size: 19, weight: .semibold))
                    .foregroundStyle(Look.accent)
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
        Button { PenSpots.fire("pen.read") { desk.transcribe() } } label: {
            // Без надписи, рядом с кнопкой пера (P1372): значок в тонком
            // круге, как прочие кнопки листа.
            ZStack {
                Image(systemName: "text.viewfinder")
                    .font(.system(size: 16, weight: .regular))
                    .opacity(busy ? 0 : 1)
                if busy { ProgressView().controlSize(.small) }
            }
            .foregroundStyle(ready ? Look.ink : Look.inkFaint)
            .frame(width: 36, height: 36)
            .background(PenRing(on: false))
            .frame(width: 44, height: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!ready || busy)
        .animation(.easeOut(duration: Motion.change), value: ready)
        .accessibilityLabel(T("Расшифровать рукопись", "Transcribe handwriting"))
        // Готовность — у самого листа в миг нажатия (P1378): здесь она
        // запоминалась при показе кнопки, и стилус после первой
        // расшифровки нажимал впустую.
        .penSpot("pen.read") { desk.transcribe() }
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
                 label: T("Ластик", "Eraser")) {
                desk.picking = false
                desk.erasing.toggle()
            }
            // Перо — одна кнопка (P1381, автор: «нажимаешь — раскрывается
            // вниз: три пишущих прибора, три толщины линии»; вместо двух
            // кнопок по кругу P1371): значок вида и линия толщины.
            Button {
                Feel.tick()
                PenSpots.fire("pen.pick") { pick() }
            } label: {
                VStack(spacing: 2) {
                    Image(systemName: Self.icon(desk.kind))
                        .font(.system(size: 13, weight: .regular))
                    Capsule()
                        .fill(desk.erasing ? Look.inkSoft : Color(desk.ink.color))
                        .frame(width: 14, height: [1, 2, 3.5][desk.nib])
                }
                .foregroundStyle(desk.erasing ? Look.inkSoft : Look.ink)
                .frame(width: 36, height: 36)
                .background(PenRing(on: !desk.erasing || desk.picking))
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(Self.name(desk.kind))
            .penSpot("pen.pick") { pick() }
            tool(paperIcon, on: false, label: T("Бумага", "Paper")) { nextPaper() }
        }
    }

    /// Кнопка пера: при ластике — снова пишет; выбор раскрывается и
    /// складывается (P1381).
    private func pick() {
        desk.erasing = false
        withAnimation(.easeOut(duration: Motion.change)) { desk.picking.toggle() }
    }

    static func icon(_ kind: HandDesk.Kind) -> String {
        switch kind {
        case .fountain: return "scribble.variable"
        case .pen: return "signature"
        case .pencil: return "pencil"
        }
    }

    static func name(_ kind: HandDesk.Kind) -> String {
        switch kind {
        // P1391, автор: «ручка перьевая и ручка шариковая» (вместо «Перо»
        // и «Ручка», P1388, P1390).
        case .fountain: return T("Перьевая ручка", "Fountain pen")
        case .pen: return T("Шариковая ручка", "Ballpoint pen")
        case .pencil: return T("Карандаш", "Pencil")
        }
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

    private func tool(_ icon: String, on: Bool, label: String, act: @escaping @MainActor () -> Void) -> some View {
        Button {
            Feel.tick()
            PenSpots.fire(label, act)
        } label: {
            Group {
                // Линейка — строки в той же рамке, что клетка и чистая
                // (P1395, автор: «во всех трёх положениях есть рамка»).
                if icon == "line.3.horizontal" {
                    ZStack {
                        Image(systemName: "square")
                        Image(systemName: icon).font(.system(size: 8, weight: .regular))
                    }
                } else {
                    Image(systemName: icon)
                }
            }
                .font(.system(size: 15, weight: .regular))
                .foregroundStyle(on ? Look.ink : Look.inkSoft)
                .frame(width: 36, height: 36)
                .background(PenRing(on: on))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
        .penSpot(label, act)
    }
}

/// Лист пера (P1348): поднимается снизу, как клавиатура, во всю ширину
/// экрана — закрывает нижнюю строку и маленькие части. Первая строка —
/// кнопки (автор): перо (убрать лист), набор письма, «Расшифровать» у
/// правого края. Ниже — строки; пальцем по листу его листают, за середину
/// верхней строки — поднимают выше, не выше экрана. Сам он не растёт.
struct PenSheet: View {
    @ObservedObject var desk: HandDesk

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                PenTools(desk: desk)
                // Середина верхней строки — край рамки (P1385, автор:
                // «корешок со стрелочками не нужен, сделай чувствительной
                // середину строки»; вместо корешка P1362): потянули —
                // движется рамка, за ней лист (P1377). Чёрточка посередине —
                // знак, что за край можно взять.
                GripPan(desk: desk)
                    .frame(minWidth: 12, maxWidth: .infinity)
                    .frame(height: Pen.line)
                    .overlay {
                        Capsule()
                            .fill(Look.inkFaint.opacity(0.55))
                            .frame(width: 36, height: 4)
                            .allowsHitTesting(false)
                    }
                    .accessibilityElement()
                    .accessibilityLabel(T("Высота листа", "Sheet height"))
                    .accessibilityAdjustableAction { dir in
                        desk.liftBegan(grip: true)
                        desk.lifted(dir == .increment ? desk.cell : -desk.cell)
                        desk.liftEnded(flung: false)
                    }
                // Там же, где кнопка на странице, — слева от места «＋»
                // (P1353): поднялся лист — она на его верхней строке.
                PenButton(desk: desk, open: true, tag: "pen.off")
                    .penSpot("pen.off") { desk.close() }
                // «Расшифровать» — между кнопкой пера и краем экрана, на
                // месте «＋» (P1378).
                ReadButton(desk: desk, ready: desk.hasNew, busy: desk.reading)
            }
            .padding(.leading, 12)
            .padding(.trailing, 12)
            .frame(height: Pen.line)
            // Подсказка — на самом листе, левее кнопок пера: касание по ней
            // не «вне листа» (P1379).
            .overlay(alignment: .trailing) {
                if desk.googleHint {
                    GoogleHint(desk: desk)
                        .padding(.trailing, 12 + 44 + 8 + 44 + 8)
                        .transition(.opacity)
                }
            }
            // Линейка и холст — одной высоты и одним смещением (P1364, автор
            // по 451: «двигаю двумя пальцами — разлиновка уходит вверх, а
            // буквы трогаются только через строку»): прежде линейку двигал
            // лист, а написанное — прокрутка холста, и они расходились.
            // Видно не больше строк, чем помещается в `room`; остальные — внутри листа,
            // выше (P1349).
            HandCanvas(desk: desk)
                .frame(height: desk.visible)
                // Касание мимо выбора пера — выбор складывается (P1381).
                .overlay {
                    if desk.picking {
                        Color.clear
                            .contentShape(Rectangle())
                            .onTapGesture { desk.fold() }
                            .penSpot("pen.pickOff") { desk.fold() }
                    }
                }
        }
        // Выбор пера — под кнопкой пера, поверх строк (P1381).
        .overlay(alignment: .topLeading) {
            if desk.picking {
                PenPicker(desk: desk)
                    .fixedSize()
                    .padding(.leading, 12 + 36 + 2 - 4)
                    .padding(.top, Pen.line - 2)
                    .transition(.opacity.combined(with: .scale(scale: 0.96, anchor: .topLeading)))
            }
        }
        .padding(.bottom, Pen.homeInset)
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
                .onAppear { Pen.sheetRect = g.frame(in: .global) }
                .onChange(of: g.frame(in: .global)) { _, f in Pen.sheetRect = f }
        })
        .onDisappear { Pen.sheetRect = .zero }
        // Пальцы ведут — лист за ними без хода; иначе — мягко (P1357).
        .animation(desk.dragging ? nil : .easeOut(duration: Motion.change), value: desk.visible)
    }
}

/// Выбор пера (P1381, автор: «как в MyScript Notes»): три пишущих прибора,
/// три толщины и три цвета чернил (P1400). Выбранное — сразу; складывается кнопкой пера, касанием
/// мимо, ластиком, уходом листа.
private struct PenPicker: View {
    @ObservedObject var desk: HandDesk
    static let cell: CGFloat = 92

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 4) {
                ForEach(HandDesk.Kind.allCases, id: \.self) { kind in
                    choice("pen.kind." + kind.rawValue, on: desk.kind == kind, label: PenTools.name(kind)) {
                        desk.kind = kind
                    } face: {
                        VStack(spacing: 4) {
                            Image(systemName: PenTools.icon(kind))
                                .font(.system(size: 18, weight: .regular))
                            Text(PenTools.name(kind))
                                .font(Look.sans(11))
                                .lineLimit(1)
                                .minimumScaleFactor(0.8)
                        }
                    }
                }
            }
            // Плашка — по своим кнопкам, не во всю ширину листа (P1388):
            // черта задаёт ширину сама, иначе тянулась бы до края.
            Rectangle().fill(Look.inkFaint.opacity(0.4))
                .frame(width: PenPicker.cell * 3 + 4 * 2, height: 0.5)
            HStack(spacing: 4) {
                ForEach(0..<HandDesk.steps, id: \.self) { i in
                    choice("pen.nib.\(i)", on: desk.nib == i, label: T("Толщина линии", "Line width")) {
                        desk.nib = i
                    } face: {
                        Capsule()
                            .frame(width: 30, height: [1.5, 3, 5.5][i])
                            .rotationEffect(.degrees(-20))
                    }
                }
            }
            Rectangle().fill(Look.inkFaint.opacity(0.4))
                .frame(width: PenPicker.cell * 3 + 4 * 2, height: 0.5)
            // Цвет чернил (P1400): третий ряд.
            HStack(spacing: 4) {
                ForEach(HandDesk.Ink.allCases, id: \.self) { ink in
                    choice("pen.ink.\(ink.rawValue)", on: desk.ink == ink, label: ink.name) {
                        desk.ink = ink
                    } face: {
                        Circle()
                            .fill(Color(ink.color))
                            .frame(width: 20, height: 20)
                    }
                }
            }
        }
        .padding(8)
        .background {
            RoundedRectangle(cornerRadius: 12)
                .fill(Ru.tint(DayStore.today()))
                .overlay(RoundedRectangle(cornerRadius: 12).stroke(Look.accent.opacity(0.35), lineWidth: 1))
                .shadow(color: .black.opacity(0.14), radius: 8, y: 2)
        }
    }

    private func choice<Face: View>(_ id: String, on: Bool, label: String,
                                    act: @escaping @MainActor () -> Void,
                                    @ViewBuilder face: () -> Face) -> some View {
        Button {
            Feel.tick()
            PenSpots.fire(id, act)
        } label: {
            face()
                .foregroundStyle(on ? Look.ink : Look.inkSoft)
                .frame(width: Self.cell, height: 50)
                .background(RoundedRectangle(cornerRadius: 9).fill(Look.accent.opacity(on ? 0.14 : 0)))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
        .accessibilityAddTraits(on ? .isSelected : [])
        .penSpot(id, act)
    }
}

/// Строка у «Расшифровать» (P1379, автор: «как человек догадается, что
/// надо включать и скачивать словарь?»): касание — лист уходит, выезжает
/// листок настроек и сам доезжает до «Дополнений». Тон мягкий (P482).
private struct GoogleHint: View {
    var desk: HandDesk
    @EnvironmentObject private var shell: Shell

    var body: some View {
        Button {
            desk.googleHint = false
            desk.close()
            // Одно движение за раз (P1280): сперва уходит лист.
            DispatchQueue.main.asyncAfter(deadline: .now() + Motion.big + 0.05) {
                shell.overlays.settingsAt = Overlays.ink
                shell.overlays.pullOut()
            }
        } label: {
            Text(T("Google расшифровывает точнее — попробовать ›",
                   "Google transcribes more accurately — try it ›"))
                .font(Look.sans(12.5))
                .foregroundStyle(Look.inkSoft)
                .lineLimit(2)
                .multilineTextAlignment(.trailing)
                .frame(maxWidth: 300, alignment: .trailing)
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(Capsule().fill(Ru.tint(DayStore.today())))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .penSpot("pen.google") {
            desk.googleHint = false
            desk.close()
            DispatchQueue.main.asyncAfter(deadline: .now() + Motion.big + 0.05) {
                shell.overlays.settingsAt = Overlays.ink
                shell.overlays.pullOut()
            }
        }
    }
}

/// Ход за край рамки — середину верхней строки листа (P1364, P1385):
/// одним пальцем или стилусом, прочие жесты ждут, пока он не окажется
/// не ходом.
private struct GripPan: UIViewRepresentable {
    var desk: HandDesk

    func makeCoordinator() -> Coordinator { Coordinator(desk: desk) }

    func makeUIView(context: Context) -> UIView {
        let view = UIView()
        view.backgroundColor = .clear
        let pan = GripRecognizer(target: context.coordinator, action: #selector(Coordinator.moved(_:)))
        pan.maximumNumberOfTouches = 1
        pan.allowedTouchTypes = [NSNumber(value: UITouch.TouchType.direct.rawValue),
                                 NSNumber(value: UITouch.TouchType.pencil.rawValue)]
        view.addGestureRecognizer(pan)
        return view
    }

    func updateUIView(_ view: UIView, context: Context) {
        context.coordinator.desk = desk
    }

    @MainActor
    final class Coordinator: NSObject {
        var desk: HandDesk
        init(desk: HandDesk) { self.desk = desk }

        @objc func moved(_ g: UIPanGestureRecognizer) {
            switch g.state {
            case .began:
                desk.liftBegan(grip: true)
                desk.lifted(-g.translation(in: nil).y)
            case .changed:
                desk.lifted(-g.translation(in: nil).y)
            case .ended, .cancelled, .failed:
                desk.liftEnded(flung: g.state == .ended && g.velocity(in: nil).y > 700)
            default:
                break
            }
        }
    }

    private final class GripRecognizer: UIPanGestureRecognizer {
        override func shouldBeRequiredToFail(by other: UIGestureRecognizer) -> Bool {
            !(other is PenSpotWatch) && !(other is OutsideWatch)
        }
    }
}

/// Слой листа пера над всем окном (P1348): лист выезжает снизу; его
/// высота — месту под концом записи; касание вне его — лист уходит.
struct PenLayer: View {
    @ObservedObject var desk: HandDesk
    @EnvironmentObject private var shell: Shell
    @EnvironmentObject private var archive: Archive
    @State private var outside = PenOutside()

    var body: some View {
        Color.clear
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            // Лист поднимается только кнопкой (P1394; стилус по дню его
            // больше не поднимает — отменяет «В» P1353 и P1374).
            .overlay(alignment: .bottom) {
                if desk.open {
                    PenSheet(desk: desk)
                        // В повороте — спрятан, проступает после (P1373).
                        .opacity(desk.turning ? 0 : 1)
                        .allowsHitTesting(!desk.turning)
                        .background(OutsideHook(outside: outside))
                        .background(GeometryReader { g in
                            Color.clear
                                // Место под записью — по листу, каким он
                                // поднялся (три строки), и только (P1382,
                                // автор: «поднимаю лист — нижний экран
                                // подтягивается, вложения лезут над кромкой,
                                // погода едет; это лишнее»): лист выше или
                                // ниже страницу дня не трогает, он просто
                                // её закрывает. Прежде место следовало за
                                // листом по целым строкам (P1357).
                                .onAppear { shell.penRoom = g.size.height }
                        })
                        .transition(.move(edge: .bottom))
                }
            }
            .onChange(of: desk.unsaved) { _, unsaved in
                guard unsaved else { return }
                shell.say(T("Рукопись пока не записалась — похоже, на \(Device.word) нет места.", "The handwriting isn’t saved yet — the \(Device.word) seems to be out of space."), for: 6)
            }
            .onChange(of: desk.open) { _, open in
                if !open { shell.penRoom = 0 }
                // Свои слова для расшифровки — из описи, когда поднят лист (P1415).
                if open && HandInk.on { HandWords.learn(archive) }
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

    /// Кнопки листа под стилусом (P1364).
    private let spots = PenSpotWatch()

    /// На окно, где лежит сам лист; лист ушёл — снять.
    @MainActor func attach(to window: UIWindow?) {
        for g in [watch, spots] as [UIGestureRecognizer] {
            if let window {
                if g.view !== window { g.view?.removeGestureRecognizer(g); window.addGestureRecognizer(g) }
            } else {
                g.view?.removeGestureRecognizer(g)
            }
        }
    }
}

/// Касание вне листа пера только убирает лист (P1364, автор по 451:
/// «любое касание свободного экрана вне поднятого листа — сигнал, чтобы
/// лист ушёл; поставить курсор — ещё раз нажать»; прежде касание делало
/// и своё — ставило курсор, поднимало клавиатуру). Палец лёг вне листа и
/// поднялся почти на месте — касание забирается целиком: прочие жесты
/// ждут, пока это не окажется ходом. Ход (листание, тяга) — сразу «не
/// вышло», и он идёт куда шёл; долгое нажатие — тоже, через полсекунды.
/// Внутри листа и сразу после карандаша (ладонь) — «не вышло» сразу.
private final class OutsideWatch: UIGestureRecognizer {
    var onTap: (@MainActor () -> Void)?
    private var start: CGPoint?
    private var began = Date.distantPast
    private static let hold: TimeInterval = 0.5

    override init(target: Any?, action: Selector?) {
        super.init(target: target, action: action)
        cancelsTouchesInView = true
        delaysTouchesBegan = false
        delaysTouchesEnded = false
    }

    convenience init() { self.init(target: nil, action: nil) }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
        // Карандашом — тоже (P1357, автор по 448: «рукописная страница
        // должна уходить при любом касании»): вне листа карандаш не пишет.
        guard start == nil, touches.count == 1, let touch = touches.first,
              touch.type == .pencil || touch.type == .direct,
              (event.allTouches?.count ?? 1) == 1,
              touch.type == .pencil || Date().timeIntervalSince(Pen.pencilAt) > 1
        else { state = .failed; return }
        let at = touch.location(in: nil)
        guard !MainActor.assumeIsolated({ Pen.sheetRect }).contains(at) else { state = .failed; return }
        start = at
        let mark = Date()
        began = mark
        Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(Self.hold * 1_000_000_000))
            guard let self, self.began == mark, self.state == .possible, self.start != nil else { return }
            self.state = .failed
        }
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent) {
        guard let from = start, let touch = touches.first else { return }
        let at = touch.location(in: nil)
        if hypot(at.x - from.x, at.y - from.y) > 12 { state = .failed }
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent) {
        guard start != nil, Date().timeIntervalSince(began) < Self.hold, let onTap else {
            state = .failed
            return
        }
        state = .ended
        Task { @MainActor in onTap() }
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent) {
        state = .failed
    }

    override func reset() {
        super.reset()
        start = nil
    }

    /// Прочие жесты ждут, пока это не окажется не касанием, — кроме
    /// кнопок листа под стилусом.
    override func shouldBeRequiredToFail(by other: UIGestureRecognizer) -> Bool {
        !(other is PenSpotWatch)
    }
}

/// Строки полосы — тонкие линии, чтобы писать ровно (P1336: линейка,
/// клетка, как в плане, или чистая — в настройках). Рисуются в одной
/// рамке с холстом и сдвигаются вместе с ним (P1364).
private final class HandRuling: UIView {
    var paper = "lines" { didSet { if paper != oldValue { setNeedsDisplay() } } }
    /// Уменьшение листа (P1360): клетка и строки — вровень с холстом.
    var scale: CGFloat = 1 { didSet { if scale != oldValue { setNeedsDisplay() } } }

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .clear
        isOpaque = false
        isUserInteractionEnabled = false
        contentMode = .redraw
    }

    required init?(coder: NSCoder) { fatalError() }

    override func draw(_ rect: CGRect) {
        guard let ctx = UIGraphicsGetCurrentContext() else { return }
        let size = bounds.size
        switch paper {
        case "grid":
            let cell = PageTexture.cell * scale
            ctx.setFillColor(UIColor(Look.accent).withAlphaComponent(0.17).cgColor)
            var y = cell
            while y < size.height + 0.5 {
                ctx.fill(CGRect(x: 0, y: y - 0.7, width: size.width, height: 0.7))
                y += cell
            }
            var x = PageTexture.gridX * scale
            while x < size.width {
                ctx.fill(CGRect(x: x, y: 0, width: 0.7, height: size.height))
                x += cell
            }
        case "plain":
            break
        default:
            ctx.setStrokeColor(UIColor(Look.inkFaint).withAlphaComponent(0.35).cgColor)
            ctx.setLineWidth(0.5)
            var y = Pen.line * scale
            while y < size.height + 0.5 {
                ctx.move(to: CGPoint(x: 16, y: y - 0.5))
                ctx.addLine(to: CGPoint(x: size.width - 16, y: y - 0.5))
                y += Pen.line * scale
            }
            ctx.strokePath()
        }
    }
}

/// Рамка листа под строками (P1364): внутри — линейка и холст одной
/// высоты, сдвинутые одним смещением; рамка обрезает и ловит касания
/// только в видной части — выше листа холст не пишет.
private final class HandBox: UIView {
    let ruling = HandRuling()
    let canvas = FirstCanvas()
    /// Высота линейки и холста и сколько их ушло вверх.
    var paper: CGFloat = 0 { didSet { if paper != oldValue { setNeedsLayout() } } }
    var above: CGFloat = 0 { didSet { if above != oldValue { place() } } }

    override init(frame: CGRect) {
        super.init(frame: frame)
        clipsToBounds = true
        backgroundColor = .clear
        addSubview(ruling)
        addSubview(canvas)
    }

    required init?(coder: NSCoder) { fatalError() }

    override func layoutSubviews() {
        super.layoutSubviews()
        place()
    }

    private func place() {
        let frame = CGRect(x: 0, y: -above, width: bounds.width, height: max(paper, bounds.height + above))
        if ruling.frame != frame { ruling.frame = frame }
        if canvas.frame != frame { canvas.frame = frame }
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
        fit()
    }

    /// Холст — весь на виду у листа: сам он не прокручивается (P1364).
    func fit() {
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
        if contentSize != bounds.size { contentSize = bounds.size }
        if contentOffset != .zero { setContentOffset(.zero, animated: false) }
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
                && !(g is OutsideWatch) && !(g is PenSpotWatch) {
                guard !muted.contains(where: { $0.g === g }), g.allowedTouchTypes.contains(pencil) else { continue }
                muted.append((g, g.allowedTouchTypes))
                g.allowedTouchTypes = g.allowedTouchTypes.filter { $0 != pencil }
            }
            up = view.superview
        }
    }
}

/// Ход пальца по листу (P1385): жесты страницы под листом — листание
/// дней, тяга к картотеке — ждут, пока он не окажется не ходом; свои
/// жесты холста (письмо стилусом) не ждут.
private final class LiftRecognizer: UIPanGestureRecognizer {
    var holds = true

    override func shouldBeRequiredToFail(by other: UIGestureRecognizer) -> Bool {
        guard holds, let mine = view, let theirs = other.view else { return false }
        if other is PenSpotWatch || other is OutsideWatch { return false }
        return !theirs.isDescendant(of: mine)
    }
}

/// Холст PencilKit: пишет только карандаш, палец листает лист.
private struct HandCanvas: UIViewRepresentable {
    @ObservedObject var desk: HandDesk
    @AppStorage(Prefs.penPaper) private var paper = "lines"

    func makeCoordinator() -> Coordinator { Coordinator(desk: desk) }

    func makeUIView(context: Context) -> HandBox {
        let box = HandBox()
        let view = box.canvas
        view.drawingPolicy = ProcessInfo.processInfo.isiOSAppOnMac ? .anyInput : .pencilOnly
        view.backgroundColor = .clear
        view.isOpaque = false
        view.isScrollEnabled = false
        view.tool = Coordinator.tool(desk)
        view.drawing = desk.drawing
        view.delegate = context.coordinator
        // Холст длиннее видного (P1349): строки выше уходят внутрь листа —
        // лист сдвигает весь холст (P1364). Сам он пальцем не
        // прокручивается — лист ведёт ход пальца (ниже).
        view.isScrollEnabled = true
        view.panGestureRecognizer.isEnabled = false
        view.alwaysBounceVertical = false
        view.showsVerticalScrollIndicator = false
        // Лист листают одним пальцем (P1385, автор: «листающимся от одного
        // пальца; движение двумя пальцами убрать»; вместо двух пальцев
        // P1348): пальцем по листу не пишут — пишет только стилус. Пока
        // палец на листе, дни не листаются. На Mac мышь пишет — там, как
        // прежде, двумя пальцами по трекпаду.
        let mac = ProcessInfo.processInfo.isiOSAppOnMac
        let lift = LiftRecognizer(target: context.coordinator, action: #selector(Coordinator.lifted(_:)))
        lift.holds = !mac
        lift.minimumNumberOfTouches = mac ? 2 : 1
        lift.allowedTouchTypes = [NSNumber(value: UITouch.TouchType.direct.rawValue)]
        view.addGestureRecognizer(lift)
        // Двойное касание карандаша — ластик и обратно.
        let pencil = UIPencilInteraction()
        pencil.delegate = context.coordinator
        view.addInteraction(pencil)
        return box
    }

    func updateUIView(_ box: HandBox, context: Context) {
        let view = box.canvas
        box.ruling.paper = paper
        box.ruling.scale = desk.scale
        box.paper = desk.paper
        box.above = desk.hidden
        context.coordinator.desk = desk
        view.claim(desk.open)
        // Перо выключено — рукопись только видна (P1337).
        // Пока раскрыт выбор пера, холст не пишет (P1381): касание мимо
        // выбора только закрывает его.
        view.isUserInteractionEnabled = desk.open && !desk.picking
        let tool = Coordinator.tool(desk)
        if (view.tool is PKEraserTool) != desk.erasing
            || (view.tool as? PKInkingTool)?.width != (tool as? PKInkingTool)?.width
            || (view.tool as? PKInkingTool)?.inkType != (tool as? PKInkingTool)?.inkType
            || context.coordinator.ink != desk.ink {
            view.tool = tool
            context.coordinator.ink = desk.ink
        }
        if view.drawing != desk.drawing {
            context.coordinator.quiet = true
            view.drawing = desk.drawing
            context.coordinator.quiet = false
        }
        // Холст — все строки; какая часть видна, решает лист (P1364).
        view.scale = desk.scale
        view.onWidth = { [weak desk] w in desk?.measure(w) }
        view.fit()
    }

    @MainActor
    final class Coordinator: NSObject, PKCanvasViewDelegate, UIPencilInteractionDelegate {
        /// Чернила — тёмные; в тёмном виде PencilKit сам показывает их
        /// светлыми на тёмном листе (P1338), в картинке рукописи — тёмные
        /// на белом.
        /// Перьевое перо (P1365, автор: «как в Nebo: вниз — одной толщины,
        /// вбок — тоньше; эффект hand-made, приятно для процесса»): у пера
        /// Apple линия зависит от направления и нажима, как у скошенного
        /// кончика. Вид пера и одна из трёх толщин — кнопками листа (P1371).
        static func tool(_ desk: HandDesk) -> PKTool {
            if desk.erasing { return PKEraserTool(.vector) }
            let type: PKInkingTool.InkType
            switch desk.kind {
            case .fountain: type = .fountainPen
            // Ручка (P1390, P1376): линия ровная, без нажима и наклона.
            case .pen: type = .monoline
            // Карандаш (P1400): зерно и нажим — сам PencilKit.
            case .pencil: type = .pencil
            }
            let range = type.validWidthRange
            // Свои ступени у каждого пера (P1389; заменяет перьевое ×1,25, P1383).
            let nib = HandDesk.nibs[desk.kind]?[desk.nib] ?? 2
            let width = min(max(nib, range.lowerBound), range.upperBound)
            return PKInkingTool(type, color: desk.ink.color, width: width)
        }
        var desk: HandDesk
        var quiet = false
        /// Цвет, с которым поставлено перо (P1400): цвет у PencilKit
        /// сравнивать нельзя — он отдаёт его пересчитанным.
        var ink: HandDesk.Ink?

        init(desk: HandDesk) { self.desk = desk }

        func canvasViewDrawingDidChange(_ view: PKCanvasView) {
            guard !quiet else { return }
            Pen.pencilAt = Date()
            desk.changed(view.drawing)
        }

        func canvasViewDidBeginUsingTool(_ view: PKCanvasView) { Pen.pencilAt = Date() }
        func canvasViewDidEndUsingTool(_ view: PKCanvasView) { Pen.pencilAt = Date() }

        /// Палец по листу — лист прокручивается, потом рамка (P1385, P1377).
        @objc func lifted(_ g: UIPanGestureRecognizer) {
            switch g.state {
            case .began:
                desk.liftBegan(grip: false)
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

/// Кнопка листа пера — тонкий круг (P1372, автор: «кнопки менее
/// броские, обвести тонким контуром»); включённая — чуть залита.
private struct PenRing: View {
    var on: Bool
    var body: some View {
        ZStack {
            Circle().fill(Look.accent.opacity(on ? 0.12 : 0))
            Circle().stroke(Look.inkFaint.opacity(0.7), lineWidth: 0.75)
        }
        .frame(width: 30, height: 30)
    }
}
