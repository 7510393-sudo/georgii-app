import SwiftUI
import UIKit
import UniformTypeIdentifiers

/// Мелкие виды оболочки: уголок настроек, полоска и корешок «Сегодня»,
/// шов страниц, сдвиг вбок. Вынесено из `RootView.swift` без правок (P919).

/// Уголок листка, заложенного выше экрана: слева торчит его правый нижний
/// угол с шестерёнкой (P229, P236); у него тень — он лежит поверх
/// страницы. С P735 — старая бумага, как прошлое.
struct Corner: View {
    static let size: CGFloat = 58
    /// Насколько верх уголка спрятан за верхним краем (P496).
    static let lift: CGFloat = 2
    /// Листок заходит за левый край экрана и под верх: рваными видны только
    /// правый и нижний края (P735).
    private static let hidden: CGFloat = 10

    let icon: String
    let tint: Color
    @Environment(\.colorScheme) private var scheme
    @AppStorage(Prefs.plainPast) private var plainPast = false
    @State private var art: PageTexture.AgedArt?

    var body: some View {
        ZStack(alignment: .topTrailing) {
            // Уголок — справа (P793): листок зеркально, рваные — левый и
            // нижний края, за правый край экрана он заходит.
            sticker
                .scaleEffect(x: -1, y: 1)
            Image(systemName: icon)
                .font(.system(size: 18))
                .foregroundStyle(tint)
                .frame(width: 30, height: 26)
                .padding(.trailing, 9)
                .padding(.top, 7)
        }
        .frame(width: Corner.size, height: Corner.size, alignment: .topTrailing)
        // Сверху листок уходит под край ровно — без растворения (P735:
        // переход цвета сверху выбивался из старой бумаги).
        .clipShape(BelowTop())
        .contentShape(CornerShape())
    }

    /// Старая бумага, потрёпанная сильнее карточек — за уголок берутся
    /// часто (P735, по слову автора): шире охра и подпалина, рваный край.
    /// Лист — из пачки заготовок (P732); пока его нет — ровная бумага.
    private var sticker: some View {
        let w = (Corner.size * 0.86 + Corner.hidden).rounded()
        let h = (Corner.size * 0.80 + Corner.hidden).rounded()
        let order = PageTexture.agedOrder(size: CGSize(width: w, height: h), band: 16, seed: 5)
        let ready = plainPast ? nil : (art ?? PageTexture.agedReady(order))
        return ZStack {
            // Без «Ретро» (P737) — прежняя белая бумага листков, ровная.
            if plainPast {
                // Как листок настроек, который за него тянут (P757).
                Desk()
            } else {
                Scheme.current.past
                Image(uiImage: PageTexture.paper)
                    .resizable(resizingMode: .tile)
                    .opacity(scheme == .dark ? 0.2 : 0.3)
            }
            if let ready {
                Image(uiImage: ready.frame)
                    .resizable()
                    .opacity(scheme == .dark ? 0.35 : 1)
            }
        }
        .frame(width: w, height: h)
        .mask {
            if let ready { Image(uiImage: ready.cut).resizable() } else { Rectangle() }
        }
        .compositingGroup()
        .shadow(color: .black.opacity(0.4), radius: 4, x: 3, y: 3.5)
        .offset(x: -Corner.hidden, y: -Corner.hidden)
        .task(id: "\(order.key)|\(plainPast)") {
            guard !plainPast else { return }
            art = await PageTexture.aged(order, turn: .front)
        }
    }
}

/// Всё, что ниже верхнего края уголка: тень и бумага справа и снизу не
/// обрезаются, сверху листок уходит под край.
struct BelowTop: Shape {
    func path(in r: CGRect) -> Path {
        Path(CGRect(x: r.minX - 40, y: r.minY, width: r.width + 80, height: r.height + 40))
    }
}

/// Видимая часть уголка — для касаний.
struct CornerShape: Shape {
    func path(in r: CGRect) -> Path {
        // Уголок справа (P793).
        Path(CGRect(x: r.maxX - r.width * 0.86, y: r.minY, width: r.width * 0.86, height: r.height * 0.80))
    }
}

/// Голосовая запись открывается небольшой шторкой снизу: имя, ход
/// записи, «играть» и «убрать» — весь экран ей ни к чему (P360).
struct VoiceShown: ViewModifier {
    @EnvironmentObject private var overlays: Overlays
    @EnvironmentObject private var store: DayStore

    static func isVoice(_ opened: Overlays.OpenedPhoto, _ store: DayStore) -> Bool {
        let links = store.photos
        let name = opened.url?.lastPathComponent
            ?? (links.indices.contains(opened.index) ? links[opened.index] : "")
        return Diary.kind(of: name) == .audio
    }

    private var shown: Binding<Overlays.OpenedPhoto?> {
        Binding(get: { overlays.openedPhoto.flatMap { Self.isVoice($0, store) ? $0 : nil } },
                set: { overlays.openedPhoto = $0 })
    }

    func body(content: Content) -> some View {
        content.sheet(item: shown) { opened in
            VoiceSheet(opened: opened)
                .presentationDetents([.height(300)])
                .presentationDragIndicator(.visible)
        }
    }
}

struct VoiceSheet: View {
    let opened: Overlays.OpenedPhoto
    @EnvironmentObject private var shell: Shell
    @EnvironmentObject private var store: DayStore

    private var url: URL? {
        if let url = opened.url { return url }
        let links = store.photos
        return links.indices.contains(opened.index) ? store.photoURL(links[opened.index]) : nil
    }

    var body: some View {
        AttachmentViewer(
            url: url,
            onRemove: opened.url == nil && store.canEditDiary ? { remove($0) } : nil,
            close: { shell.overlays.openedPhoto = nil },
            // Под делом плана голос открыт по месту (`url`) — расшифровка
            // ложится в запись только у голоса из ряда или из текста.
            onTranscript: store.canEditDiary && link != nil
                ? { store.addTranscript($0, after: link ?? "") } : nil)
    }

    /// Ссылка на запись: из текста — своя, из полоски — по месту в ней.
    private var link: String? {
        if let l = opened.link { return l }
        guard opened.url == nil else { return nil }
        return store.photos.indices.contains(opened.index) ? store.photos[opened.index] : nil
    }

    private func remove(_ delete: Bool) {
        shell.overlays.openedPhoto = nil
        shell.say(store.removeAttachment(at: opened.index, delete: delete))
    }
}

/// Кнопка, которая срабатывает в миг касания, а не когда палец отпустили
/// (P565). Обычная кнопка iPhone ждёт отпускания — и раздел начинал ехать
/// с опозданием.
struct TouchDownStyle: ButtonStyle {
    let action: () -> Void

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .contentShape(Rectangle())
            .onChange(of: configuration.isPressed) { _, pressed in
                guard pressed, TouchDown.takePress() else { return }
                action()
            }
    }
}

enum TouchDown {
    /// Когда кнопка сработала от касания и ещё не отпущена.
    static var pressed: Date?
    /// Когда кнопка сработала от отпускания, а касания ещё не видела (P1432).
    static var released: Date?

    /// Срабатывать ли кнопке от касания. Нет, если она только что сработала
    /// от отпускания (P1432): телефон замешкался, короткое касание пришло
    /// вместе с отпусканием, и отпускание успело первым.
    static func takePress() -> Bool {
        defer { released = nil }
        if let released, Date().timeIntervalSince(released) < 0.6 {
            DeckTrail.mark("кнопка: касание после отпускания пропущено")
            return false
        }
        pressed = Date()
        return true
    }

    /// Срабатывать ли кнопке при отпускании. Нет, если она уже сработала
    /// от касания этого же пальца (P578): прежде мерили 0,6 с от касания —
    /// подержал палец дольше или телефон замешкался, и кнопка срабатывала
    /// дважды; у «Дня» второе срабатывание уводило на сегодня. Касания не
    /// было (VoiceOver) — срабатывает сама. Давнее касание, после которого
    /// отпускания не пришло (палец ушёл с кнопки), не в счёт.
    static func takeRelease() -> Bool {
        defer { pressed = nil }
        if let pressed, Date().timeIntervalSince(pressed) <= 10 { return false }
        released = Date()
        DeckTrail.mark("кнопка: сработала от отпускания")
        return true
    }
}

/// Рамка без нижней стороны (P744): всё, что ниже, может выходить под
/// нижнюю строку.
struct OpenBelow: Shape {
    func path(in r: CGRect) -> Path {
        Path(CGRect(x: r.minX, y: r.minY, width: r.width, height: r.height + 400))
    }
}

/// Лента страниц (разделы, месяцы календаря) под пальцем (P800).
/// Толчок — когда страница перевалила за середину, перемена — когда лента
/// встала. Прежде её место читали прямо в виде, и он перестраивался посреди
/// хода: лента подтягивала новую страницу к краю рывком, в миг толчка.
/// Здесь место читается только в откликах, и вид посреди хода не трогается.
struct PageWatch<ID: Hashable>: ViewModifier {
    @Binding var at: ID?
    /// Эту страницу не отмечать толчком (уже открыта кнопкой).
    let skip: (ID) -> Bool
    /// Какой толчок: у разделов — потвёрже, у месяцев — лёгкий.
    let feel: () -> Void
    let landed: (ID) -> Void
    /// Замерять кадры листания (P1019) — у ленты разделов.
    let watch: Bool

    final class Seen { var last: AnyHashable? }
    @State private var seen = Seen()

    init(at: Binding<ID?>, skip: @escaping (ID) -> Bool = { _ in false },
         feel: @escaping () -> Void = { Feel.light() }, landed: @escaping (ID) -> Void,
         watch: Bool = false) {
        _at = at
        self.skip = skip
        self.feel = feel
        self.landed = landed
        self.watch = watch
    }

    func body(content: Content) -> some View {
        if #available(iOS 18, *) {
            content
                .onScrollTargetVisibilityChange(idType: ID.self, threshold: 0.5) { ids in
                    guard let id = ids.first else { return }
                    if let last = seen.last, last != AnyHashable(id), !skip(id) { feel() }
                    seen.last = AnyHashable(id)
                }
                .onScrollPhaseChange { _, now in
                    // Черта между разделами — только на ходу (P1164).
                    if watch { PageSeam.Moving.shared.on = now != .idle }
                    // Палец лёг — отклик будится заранее (P829).
                    if now == .interacting { Feel.warm() }
                    if watch {
                        if now == .interacting { FrameWatch.shared.start("листают пальцем") }
                        if now == .decelerating { FrameWatch.shared.start("отпустили листание") }
                    }
                    // Где лента встала — в след (P1028): по замерам автора
                    // к 338 после полоски карты лента листалась 0,7 с и
                    // раздел не менялся, а на экране был календарь.
                    if watch, now == .idle { DeckTrail.mark("лента разделов встала: \(at.map { "\($0)" } ?? "нигде")") }
                    if now == .idle, let at { landed(at) }
                }
        } else {
            content.onChange(of: at) { old, now in
                guard let now else { return }
                if old != nil && old != now && !skip(now) { feel() }
                landed(now)
            }
        }
    }
}

/// Черта между соседними разделами ленты (P818): тонкая линия и лёгкая тень
/// на левом соседе. Стоит за левым краем раздела — и в покое ложилась на
/// правый край открытого раздела: лист казался заваленным вправо (автор по
/// 393). С P1164 видна только, пока лента едет, и плавно тает, когда встала.
/// Касаний не ловит.
struct PageSeam: View {
    /// Едет ли лента разделов: читает только черта — экран не перерисовывается.
    final class Moving: ObservableObject {
        static let shared = Moving()
        @Published var on = false
    }

    @ObservedObject private var moving = Moving.shared

    var body: some View {
        HStack(spacing: 0) {
            LinearGradient(colors: [.clear, .black.opacity(0.12)],
                           startPoint: .leading, endPoint: .trailing)
                .frame(width: 8)
            Rectangle()
                .fill(Look.ink.opacity(0.35))
                .frame(width: 1)
        }
        .offset(x: -9)
        .opacity(moving.on ? 1 : 0)
        .animation(.easeInOut(duration: Motion.change), value: moving.on)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// Сдвиг ленты разделов за пальцем у края карты (P857).
final class SidePull: ObservableObject {
    @Published var x: CGFloat = 0
    /// Скорость пальца и ширина страницы в миг отпускания.
    var speed: CGFloat = 0
    var width: CGFloat = 0
}

/// Сдвиг читается только здесь — экран целиком не перерисовывается.
struct PullShift: ViewModifier {
    @ObservedObject var pull: SidePull
    func body(content: Content) -> some View {
        content.offset(x: pull.x)
    }
}

/// Картотека под листом проступает по мере тяги (P858): в покое её нет —
/// так легче телефону, — а с первыми точками хода место справа от корешка
/// плавно рассеивается и из него выходят карточки.
struct RibbonFade: ViewModifier {
    @ObservedObject var ribbon: Ribbon
    /// Карточка раскрывается (P995): лента стоит под растущей схемой, пока
    /// та не закроет её целиком.
    @ObservedObject var unfold: Unfold
    let live: Bool
    let card: Bool
    /// Тянут не сегодняшний лист (P907): картотека под ним не проступает и
    /// не едет следом — лист закроется в карточку, и она откроется уже на
    /// месте (автор: «за листом зачем-то тянется картотека; убрать лишнее
    /// движение»).
    var quiet = false
    /// Открыт прошедший или будущий день (P1027, автор: «открытая карточка
    /// лежит поверх картотеки — почему справа от корешка белый фон?»):
    /// справа от корешка видны карточки, что лежат под ним, а не стол.
    /// Лист тянут и он садится в карточку — карточки остаются на месте
    /// (P1028, автор по 338: «справа от корешка сверху на время белая
    /// вставка, потом снова фон»; уточняет P907 и P1027: прежде с началом
    /// тяги уходили за 0,15 с и проступали снова, когда лента вставала).
    /// Уходят, только если лента поедет к карточке дня (`restless`).
    var beside = false

    func body(content: Content) -> some View {
        let moving = ribbon.deck.isPulled || ribbon.deck.isLanding
        let calm = beside && !(moving && ribbon.restless)
        // Лента едет назад к дню (P1182, автор по видео 398: «окошко справа
        // от корешка лишний раз меняет цвет — мелькание»): карточки в окне
        // таяли на последних 90 точках, когда лист уже тормозит, — их
        // корешки и тени темнели и гасли у глаз. Назад — тают на последних
        // 45 % экрана, пока лист летит; при тяге из покоя — проступают за
        // первые 90 точек, как прежде (P858).
        let reach: CGFloat = ribbon.deck.isPulled ? 90 : max(90, ribbon.height * 0.45)
        let shown: Double = unfold.from != nil || calm ? 1
            : !live || quiet ? 0 : card ? 1 : Double(min(1, abs(ribbon.y) / reach))
        // Проступают из-под стола (P1188, автор по видео 399: «в верхней
        // части фона ненужное потемнение»): прозрачность ложилась на каждую
        // карточку по отдельности, и сквозь верхние карточки просвечивали
        // края, тени и надписи нижних — стопка серела, пока не проявится.
        // Теперь лента непрозрачна, а над ней тает бумага стола.
        content
            .opacity(shown > 0 ? 1 : 0)
            .overlay { Desk().opacity(1 - shown).allowsHitTesting(false) }
            .animation(.easeOut(duration: Motion.tap), value: calm)
            // После поворота iPad — когда лента встала на место (P1462).
            .overlay {
                Desk().opacity(ribbon.turning ? 1 : 0).allowsHitTesting(false)
                    .animation(ribbon.turning ? nil : .easeOut(duration: Motion.change), value: ribbon.turning)
            }
            // Под садящейся карточкой проступает, когда лента встала (P913,
            // P923): ступени посадки «летит» и «ждёт ленту». Лента стоит на
            // месте (P1028) — ей проступать незачем, она и не уходила.
            .animation(.easeInOut(duration: Motion.change)) { $0.opacity(ribbon.deck.isVeiled && !calm ? 0 : 1) }
    }
}

/// Где «Сегодня» и где за него взяться (P860, P896): лист «Сегодня» с
/// экрана не уходит. Со стороны прошлого — корешок внизу, со стороны
/// будущего — низ листа у верха с именем, датой и днём недели; карточки
/// заходят под него (P896, автор: «надо отказаться от кольцевого положения
/// сегодняшнего листа»; отменяет кольцо P876 и P884). Открыт не сегодняшний
/// день — или он закрыт в карточку — «Сегодня» лежит над ним сам по себе:
/// у прошедшего корешком снизу (P862), у будущего низом листа сверху.
/// Касание или тяга к середине — в день.
struct TodayPeek: View {
    @ObservedObject var ribbon: Ribbon
    /// Картотеку тянут или она открыта.
    let live: Bool
    /// Лента открыта и стоит — за лист можно взяться.
    let open: Bool
    /// Не сегодняшний день закрыт в карточку.
    let card: Bool
    /// На листе — сегодняшний день.
    let todaySheet: Bool
    /// На листе — будущий день.
    let future: Bool
    /// Лист «Сегодня» встаёт в открытый день (P924): 1 — снизу, −1 — сверху,
    /// 0 — нет. Встаёт тот же лист, что стоял корешком или полоской (P1323).
    var rise = 0
    /// Насколько он лёг (P926).
    let move: RiseMove
    let size: CGSize
    /// Сказать оболочке, торчит ли полоска снизу (P1291).
    var onLow: (Bool) -> Void = { _ in }
    /// Лист «Сегодня» в открытой картотеке тянут за край (P1423).
    var carry: ((TodayGrip.Carry) -> Void)? = nil
    let go: () -> Void
    /// Сколько под страницей до низа окна — под нижней строкой (P1124).
    @Environment(\.barBelow) private var below

    var body: some View {
        let lifting = rise != 0
        let low = TodaySpot.sheetLow(size.height)
        // «Сегодня» сам по себе — когда на листе не сегодня или листа нет.
        let alone = card || !todaySheet
        // С какой стороны: будущее — сверху, прошлое — снизу.
        let above = future || (card && ribbon.deck.folding == .future)
        let aloneTop = alone && above
        let aloneBottom = alone && !above
        let shown = FollowRibbon.shown(live ? ribbon.y : 0, height: size.height)
        let sheet = todaySheet && !card && live
        let sheetLow = sheet && ribbon.y > 0 && shown >= low - 0.5
        // Лист «Сегодня» уходит вверх: надпись едет на его низу (P893).
        let rising = sheet && ribbon.y < 0
        let sheetHigh = rising && shown <= TodaySpot.sheetHigh(size.height) + 0.5
        // Лист держат пальцем за край (P1423) — хватка остаётся, пока он
        // идёт за пальцем, иначе касание оборвалось бы.
        let gripLow = (aloneBottom && (open || !live)) || (open && sheetLow) || ribbon.grip > 0
        let gripHigh = (aloneTop && (open || !live)) || (open && sheetHigh) || ribbon.grip < 0
        // Тянуть рукой — только сам лист «Сегодня» в ленте; «Сегодня» сам
        // по себе поднимается, как прежде, по отпусканию.
        let pull = (open && (sheetLow || sheetHigh)) || ribbon.grip != 0 ? carry : nil
        let topY = aloneTop ? TodaySpot.stripAlone
            : TodaySpot.strip(onSheetAt: shown, height: size.height)
        // Надпись на низу поднимаемого листа — со второй половины пути и
        // плавно (P1237, автор по 408: «не должна появляться в самом
        // начале, внизу»; прежде — за первые 80 точек хода).
        let way = rising ? min(1, max(0, shown / min(-1, TodaySpot.sheetHigh(size.height)))) : 0
        let late = min(1, max(0, (way - 0.5) / 0.35))
        let topShown: Double = aloneTop ? (lifting ? 0 : 1) : rising ? Double(late * late * (3 - 2 * late)) : 0
        // Сам лист «Сегодня» (P1323) — внизу корешком, у верха низом листа.
        // Поверх листа в ленте, пока тот стоит там же (`sheetLow`,
        // `sheetHigh`, P1319): открыли карточку — лист в ленте ушёл, а этот
        // тот же, на том же месте, подмены нет. Тронули лист — этот уходит
        // без хода: под ним тот же лист на том же месте.
        let standLow = ((aloneBottom || sheetLow) && !lifting) || rise > 0
        let standHigh = ((aloneTop || sheetHigh) && !lifting) || rise < 0
        ZStack(alignment: .topLeading) {
            ZStack(alignment: .topLeading) {
                if standLow {
                    TodayStand(side: 1, rising: rise > 0, size: size, move: move)
                        .transition(.opacity)
                }
                if standHigh {
                    TodayStand(side: -1, rising: rise < 0, size: size, move: move)
                        .transition(.opacity)
                }
            }
            // Сам по себе — проступает и тает (P859, P893); поверх листа в
            // ленте и при подъёме в день — без хода.
            .animation(.easeOut(duration: Motion.big), value: aloneBottom)
            .animation(.easeOut(duration: Motion.big), value: aloneTop)
            // Низ листа «Сегодня» в ленте, что уходит вверх, — полоска с
            // затёртым краем (P1131, P1238) — рисует сам лист в своём слое
            // (`FollowRibbon`, P1344): прежде она была здесь, отдельно от
            // листа, и в начале хода между ними проступала гладкая бумага.
            // На листе, который уходит вверх, — только надпись на его чистом
            // нижнем поле, без своей бумаги и черты (P907); сама по себе —
            // полоской низа листа.
            TodayTop()
                .frame(width: size.width, height: FollowRibbon.peekTop)
                .offset(y: topY)
                .opacity(topShown)
                .animation(.easeOut(duration: Motion.big), value: aloneTop)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
            if gripLow {
                // За всю торчащую полосу, а не только за корешок (P1271,
                // автор: «нажимаешь на правую часть страницы, которая
                // торчит, — не реагирует; любое касание за торчащую часть
                // должно поднимать её»).
                // И ниже страницы, до низа окна (P1273, автор по 418: «в том
                // числе правее и левее нижней строки» — на iPad лёжа строка
                // уже экрана, и по бокам от неё видна та же полоса). Сама
                // строка лежит поверх и нажимается. Над плечом справа от
                // корешка — не полоса, а открытый день с «＋» (P1285).
                TodayGrip(up: true, carry: pull, go: go)
                    .frame(width: size.width, height: FollowRibbon.peekBottom + below)
                    .offset(y: low)
            } else if gripHigh {
                // Справа вверху — шестерёнка настроек: полоска до неё.
                TodayGrip(up: false, carry: pull, go: go)
                    .frame(width: max(0, size.width - 70), height: FollowRibbon.peekTop)
            }
        }
        .frame(width: size.width, height: size.height, alignment: .topLeading)
        .onChange(of: gripLow, initial: true) { _, now in onLow(now) }
        // Где «Сегодня» — для робота (P1312, корешок прыгал вверх-вниз).
        .onChange(of: "\(alone) \(above) \(sheet) \(sheetLow) \(rising) \(card) \(todaySheet) \(future) \(live) \(open) \(lifting) \(Int(size.height))", initial: true) { _, _ in
            Trace.note("корешок: " + (aloneBottom ? "снизу сам" : aloneTop ? "сверху сам" : sheet ? (rising ? "на листе вверху" : "на листе внизу") : "нет")
                       + " · лист \(todaySheet ? "сегодня" : future ? "будущий" : "прошлый")\(card ? ", садится" : "")"
                       + " · картотека \(live ? "да" : "нет")\(open ? ", открыта" : "")"
                       + " · y \(Int(ribbon.y)) · высота \(Int(size.height))")
        }
    }
}

/// Надпись на низу листа «Сегодня» у верха экрана (P896): «Сегодня» крупно,
/// под ним дата и день недели — как в шапке листа. Бумагу с краем под ней
/// рисует сам лист своим низом (P1352; прежде здесь же была отдельная
/// полоска бумаги с затёртым краем — P1190, P1347).
struct TodayTop: View {
    var body: some View {
        let today = DayStore.today()
        VStack(alignment: .leading, spacing: 0) {
            Text(DayPage.title(for: today))
                .font(.system(size: 19, weight: .semibold))
                .tracking(-0.2)
                .foregroundStyle(Look.ink)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            (Text(Ru.headDate(today))
                .foregroundColor(Look.inkSoft)
             + Text(",  " + Ru.weekday(today))
                .foregroundColor(Ru.dayColor(today))
                .tracking(0.4))
                .font(Look.sans(12))
                .lineLimit(1)
                .minimumScaleFactor(0.75)
        }
        .padding(.leading, 22)
        .padding(.bottom, 7)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
    }
}

/// Полоса часов и батареи над «Сегодня», когда он у верха экрана (P1172,
/// автор: «верхняя часть должна быть одним цветом с корешком сегодняшнего
/// дня, чтобы было впечатление, что всё это корешок»). Те же условия, что у
/// полоски `TodayPeek`: «Сегодня» сам по себе сверху — сразу; лист «Сегодня»
/// уходит вверх — проступает за первые 80 точек хода, как надпись на нём.
struct TodayCrown: View {
    @ObservedObject var ribbon: Ribbon
    let live: Bool
    let card: Bool
    let todaySheet: Bool
    let future: Bool

    var body: some View {
        let alone = card || !todaySheet
        let above = future || (card && ribbon.deck.folding == .future)
        let rising = todaySheet && !card && live && ribbon.y < 0
        let shown: Double = alone && above ? 1 : rising ? Double(min(1, -ribbon.y / 80)) : 0
        Ru.tint(DayStore.today())
            .frame(height: 120)
            .frame(maxHeight: .infinity, alignment: .top)
            .opacity(shown)
            .animation(.easeOut(duration: Motion.big), value: alone && above)
            .allowsHitTesting(false)
    }
}

/// Закрытый день летит на место своей карточки (P1015, P1468): снимок листа
/// в контуре, который переходит от листа к карточке. Запись растворяется в
/// начале пути, и только потом на чистой бумаге проступает карточка: двух
/// текстов вместе не видно (видео автора 29.12).
struct FoldGhost: View {
    @ObservedObject var fold: FoldUp
    /// Старая бумага — у прошедшего дня.
    let aged: Bool
    let size: CGSize

    private static func ease(_ x: CGFloat) -> CGFloat {
        let x = min(1, max(0, x))
        return x * x * (3 - 2 * x)
    }

    var body: some View {
        if let move = fold.move {
            let r = move.rect
            let p = min(1, max(0, move.p))
            let full = max(1, size.width)
            let s = r.width / full
            let grow = max(1, full / max(1, fold.cardWidth))
            let height = r.height / max(s, 0.01)
            FoldSchema(shape: MorphFolder(t: 1 - p, grow: grow, height: height), aged: aged)
                .frame(width: full, height: height)
                .overlay(alignment: .topLeading) {
                    if let band = fold.band {
                        Image(uiImage: band)
                            .resizable()
                            .frame(width: full, height: band.size.height * full / max(1, band.size.width))
                            .opacity(Double(1 - Self.ease(p / 0.35)))
                    }
                }
                .modifier(FlightMask(t: 1 - p, grow: grow, card: fold.card,
                                     cardShown: Double(Self.ease((p - 0.35) / 0.45)),
                                     at: 0, height: height, picture: fold.card.map { $0.size.height * grow },
                                     shade: 0.16 * Double(min(1, p * 5, (1 - p) * 5)),
                                     notch: fold.notch))
                .scaleEffect(s, anchor: .topLeading)
                .offset(x: r.minX, y: r.minY)
                .frame(width: size.width, height: size.height, alignment: .topLeading)
                .opacity(fold.fading ? 0 : 1)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
    }
}

/// Синяя вспышка вокруг карточки (P1468): контур её видимой части — с
/// корешком и вырезом под корешок следующей. Ход ведёт система: пока
/// приложение строит день, вспышка не замирает.
struct CardGlowView: UIViewRepresentable {
    @ObservedObject var glow: CardGlow

    func makeUIView(context: Context) -> Canvas { Canvas() }
    func updateUIView(_ view: Canvas, context: Context) { view.show(glow.spot) }

    final class Canvas: UIView {
        private var shown: Int?
        private let lines = CardGlow.strokes.map { _ in CAShapeLayer() }

        init() {
            super.init(frame: .zero)
            isUserInteractionEnabled = false
            isAccessibilityElement = false
            layer.opacity = 0
            for (line, stroke) in zip(lines, CardGlow.strokes) {
                line.fillColor = nil
                line.lineWidth = stroke.width
                line.lineJoin = .round
                layer.addSublayer(line)
            }
        }

        required init?(coder: NSCoder) { nil }

        func show(_ spot: CardGlow.Spot?) {
            guard spot?.id != shown else { return }
            shown = spot?.id
            layer.removeAnimation(forKey: "glow")
            guard let spot else { return }
            let rect = spot.rect
            var path = Search.card.path(in: rect).cgPath
            if spot.notch > 1 {
                let next = Search.card.path(in: CGRect(x: rect.minX, y: rect.maxY - spot.notch,
                                                       width: rect.width, height: rect.height)).cgPath
                path = path.subtracting(next)
            }
            let blue = UIColor(Look.dateBlue).resolvedColor(with: traitCollection)
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            for (line, stroke) in zip(lines, CardGlow.strokes) {
                line.path = path
                line.strokeColor = blue.withAlphaComponent(stroke.alpha).cgColor
            }
            CATransaction.commit()
            let flash = CAKeyframeAnimation(keyPath: "opacity")
            let ease = CAMediaTimingFunction(name: .easeInEaseOut)
            switch spot.kind {
            case .tap:
                // Коротко: вспыхнул и гаснет, пока карточка трогается.
                flash.values = [0, 1, 0]
                flash.keyTimes = [0, 0.25, 1]
                flash.timingFunctions = [CAMediaTimingFunction(name: .easeOut), ease]
                flash.duration = 0.36 * Motion.stretch
            case .landed:
                flash.values = [0, 1, 1, 0]
                flash.keyTimes = [0, 0.2, 0.35, 1]
                flash.timingFunctions = [ease, ease, ease]
                flash.duration = 0.75 * Motion.stretch
            }
            layer.add(flash, forKey: "glow")
        }
    }
}

/// Место дня на экране — для раскрытия карточки (P1011): по нему рамка
/// карточки переводится в окно. Пока карточка раскрывается, картотеку под
/// ней не трогают (P998).
struct UnfoldGhost: View {
    @ObservedObject var unfold: Unfold
    let size: CGSize

    var body: some View {
        Color.clear
            .frame(width: size.width, height: size.height)
            .contentShape(Rectangle())
            .allowsHitTesting(unfold.from != nil)
            .onGeometryChange(for: CGRect.self) { proxy in
                proxy.frame(in: .global)
            } action: { [unfold] frame in
                unfold.area = frame
            }
            .accessibilityHidden(true)
    }
}

/// Лист дня, пока карточка раскрывается (P1165): виден окном с карточку,
/// уменьшен до её ширины и стоит в гнезде; окно подскакивает на высоту
/// корешка, потом растёт вверх (до верха листа) и вниз (до низа места)
/// разом, а лист в нём растёт до своей ширины — верх листа всё время у
/// верха окна. Контур переходит от карточки к листу, снимок карточки тает.
/// Остальное время не обрезано ничем, и обёртки те же — вид листа не
/// пересобирается.
struct UnfoldVeil: ViewModifier {
    @ObservedObject var unfold: Unfold
    @ObservedObject var flight: RiseMove

    private static func ease(_ x: CGFloat) -> CGFloat {
        let x = min(1, max(0, x))
        return x * x * (3 - 2 * x)
    }

    func body(content: Content) -> some View {
        let card = unfold.card
        let flying = card != nil && unfold.from != nil
        let p = flying ? flight.p : 1
        let g = max(1, unfold.grow)
        let from = unfold.from ?? .zero
        // Подскок — первая четверть хода, рост — остальное.
        let hop = Self.ease(p / Unfold.hop)
        let e = Self.ease((p - Unfold.hop) / (1 - Unfold.hop))
        let start = from.minY - Search.tabHeight * hop
        let s = flying ? 1 / g + (1 - 1 / g) * e : 1
        let x = flying ? from.minX * (1 - e) : 0
        let top = start + (unfold.top - start) * e
        // Низ — до низа бумаги листа, а не места дня (P1180, автор по 398:
        // «под карточкой будущего светлая полоса другого цвета, чем
        // подложка»): бумага листа уходит под нижнюю строку на
        // `DayPage.reach` (P1124), и окно, остановленное на месте дня,
        // оставляло под листом полосу ленты, а в конце хода лист дорастал.
        let floor = unfold.area.height + DayPage.reach
        // Подскок не открывает гнездо (P1233, автор по 408: «под
        // карточкой повтор той же карточки»; отменяет P1226): окно растёт
        // вверх на корешок, а низ остаётся на низе гнезда — ни стола, ни
        // самой карточки под ним.
        let grown = start + from.height + (floor - start - from.height) * e
        let bottom = flying ? max(grown, from.maxY) : grown
        let y = flying ? top - s * unfold.top : 0
        // Сколько листа видно в окне — в точках самого листа.
        let band = max(unfold.height, (bottom - top) / s)
        // Снимок карточки тает в начале роста — верх листа проступает на
        // ней, а не сменяет её.
        let q = Self.ease((e - 0.1) / 0.5)
        return content.clipShape(TopBand(bottom: flying ? unfold.top + band : nil))
            .modifier(FlightMask(t: e, grow: g, card: card, cardShown: Double(1 - q),
                                 at: unfold.top, height: band, picture: unfold.height, on: flying,
                                 shade: 0.16 * Double(min(1, p * 5, (1 - p) * 5)),
                                 // Подскочила над корешком передней — вырез
                                 // под него закрывается бумагой листа.
                                 notch: unfold.notch * (1 - hop)))
            .scaleEffect(s, anchor: .topLeading)
            .offset(x: x, y: y)
    }
}

/// Лист, пока закрывается (P1015): летит его снимок — самого листа нет.
struct FoldVeil: ViewModifier {
    @ObservedObject var fold: FoldUp
    let landing: Bool

    func body(content: Content) -> some View {
        content
            .opacity(landing && fold.gone ? 0 : 1)
    }
}

/// Полоса от верха до `bottom`; `nil` — без края.
struct TopBand: Shape {
    let bottom: CGFloat?

    func path(in rect: CGRect) -> Path {
        let far: CGFloat = 100_000
        guard let bottom else {
            return Path(CGRect(x: -far, y: -far, width: far * 2 + rect.width, height: far * 2 + rect.height))
        }
        return Path(CGRect(x: -far, y: -far, width: far * 2 + rect.width, height: far + bottom))
    }
}

/// Лист «Сегодня», когда на месте дня не он (P1323, шаг 3 основы P1319):
/// корешком внизу, низом у верха — и оттуда же встаёт в день (P924, автор
/// по 290: «надо, чтобы сразу поднимался экран сегодняшнего дня»; P926 —
/// ход по кадрам). Прежде это были три разных рисунка: корешок сам по себе
/// (`TodayTab`), полоска сама по себе и встающий лист (`TodayRise`), — и,
/// сменяя друг друга и сам лист, они меняли вид (P1318). Теперь это сам
/// лист, нарисованный тем же кодом, что соседняя страница при
/// перелистывании (P114), на тех же местах, что лист в ленте (`TodaySpot`).
/// Лёг — под ним день сменился на сегодня, и этот лист убран: подмены не
/// видно.
struct TodayStand: View {
    /// Где стоит: 1 — корешком внизу; −1 — низом листа у верха.
    let side: Int
    /// Встаёт в день — насколько лёг, по кадрам (P926).
    let rising: Bool
    let size: CGSize
    @ObservedObject var move: RiseMove

    var body: some View {
        let start: CGFloat = side > 0 ? TodaySpot.sheetLow(size.height)
            : TodaySpot.sheetHigh(size.height)
        let left: CGFloat = rising ? 1 - move.p : 1
        let strip = TodaySpot.strip(onSheetAt: 0, height: size.height)
        // Корешком внизу — без плана и дневника: под нижней строкой чистая
        // бумага; встаёт — они проступают за первую треть хода.
        let filled = side > 0 ? (rising ? Double(min(1, move.p * 3)) : 0) : 1
        // У верха — своим низом, как поднятый лист (P1320, P1352): лист
        // короче, нижнее поле закрыто бумагой под надпись. Встаёт — бумага
        // поля тает вместе с надписью, и запись под ней проступает.
        DayPage(date: DayStore.today(), live: false, filled: filled,
                paper: side < 0 ? (short: true, cover: rising ? left : 1) : (short: false, cover: 0))
            .frame(width: size.width, height: size.height)
            .mask(alignment: .top) {
                Rectangle().frame(width: 10_000,
                                  height: side < 0 ? max(0, strip + FollowRibbon.peekTop) : 100_000)
            }
            .overlay(alignment: .topLeading) {
                if side < 0 {
                    // Встаёт — на нём та же надпись, что была на полоске, она
                    // уезжает вместе с ним и тает. Стоит — надпись рисует
                    // `TodayPeek`.
                    if rising {
                        TodayTop()
                            .frame(width: size.width, height: FollowRibbon.peekTop)
                            .offset(y: strip)
                            .opacity(Double(left))
                    }
                }
            }
            .offset(y: start * left)
            .frame(width: size.width, height: size.height, alignment: .topLeading)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}

/// За что взяться (P860): касание — в день; тяга от края к середине — тоже.
struct TodayGrip: View {
    let up: Bool
    /// Ловить всем прямоугольником, без контура корешка — у нижней строки
    /// (P1291).
    var whole = false
    /// Лист тянут рукой (P1423): он идёт за пальцем, решает лента. Нет —
    /// «Сегодня» поднимается само, когда палец отпустили.
    var carry: ((Carry) -> Void)? = nil
    let go: () -> Void

    /// Что делает палец, который держит лист.
    enum Carry {
        case began
        /// Сдвиг от места касания по высоте.
        case moved(CGFloat)
        /// Отпустили: сдвиг и скорость по высоте.
        case ended(CGFloat, CGFloat)
        /// Касание сорвала система.
        case lost
    }

    @GestureState private var touching = false
    @State private var carrying = false

    var body: some View {
        // Снизу — ровно по контуру корешка (P1285, автор по 421: «при
        // нажатии на плюс поднимается страница „Сегодня“»): справа от
        // корешка полоса ниже, и над её плечом — «＋» открытого дня;
        // прямоугольник во всю ширину накрывал его.
        Color.clear
            .contentShape(up && !whole ? AnyShape(DayPage.folder) : AnyShape(Rectangle()))
            .onTapGesture { go() }
            .gesture(DragGesture(minimumDistance: 10)
                .updating($touching) { _, now, _ in now = true }
                .onChanged { drag in
                    guard let carry, carrying || abs(drag.translation.height) >= abs(drag.translation.width) else { return }
                    if !carrying {
                        carrying = true
                        carry(.began)
                    }
                    carry(.moved(drag.translation.height))
                }
                .onEnded { drag in
                    if carrying {
                        carrying = false
                        carry?(.ended(drag.translation.height, drag.velocity.height))
                        return
                    }
                    // Быстрый короткий взмах — тоже (P1105, тестировщик по 371:
                    // «поднимается только при медленном плавном движении, на
                    // классический быстрый не реагирует»): в счёт и путь, куда
                    // палец летел, как у смахивания листа (P1074).
                    let pulled = up ? -drag.translation.height : drag.translation.height
                    let flung = up ? -drag.predictedEndTranslation.height : drag.predictedEndTranslation.height
                    if pulled > 30 || (pulled > 12 && flung > 80) { go() }
                })
            // Касание сорвалось без «отпустили» — лист назад к краю. После
            // такта: «отпустили» приходит в том же такте, что сброс.
            .onChange(of: touching) { _, now in
                guard !now, carrying else { return }
                DispatchQueue.main.async {
                    guard carrying else { return }
                    carrying = false
                    carry?(.lost)
                }
            }
            .accessibilityElement()
            .accessibilityLabel(T("Вернуться в день", "Back to the day"))
            .accessibilityAddTraits(.isButton)
    }
}

/// Замер смены раздела (P1019, видео автора к 333: с карты в «Дневник» и
/// обратно первый кадр хода прыгает на треть экрана). С мига касания,
/// отпускания или конца листания 0,7 с считаются показанные кадры: через
/// сколько показан первый, какой был самым долгим и сколько всего. Одной
/// строкой в след «Замеров».
final class FrameWatch: NSObject {
    static let shared = FrameWatch()
    private var link: CADisplayLink?
    private var label = ""
    private var began: CFTimeInterval = 0
    private var last: CFTimeInterval = 0
    private var first: CFTimeInterval?
    private var worst: CFTimeInterval = 0
    private var frames = 0

    /// Начать замер; прежний, если шёл, записывается как есть.
    func start(_ what: String) {
        if link != nil { finish() }
        label = what
        began = CACurrentMediaTime()
        last = began
        first = nil
        worst = 0
        frames = 0
        let link = CADisplayLink(target: self, selector: #selector(tick))
        link.add(to: .main, forMode: .common)
        self.link = link
    }

    @objc private func tick() {
        let now = CACurrentMediaTime()
        if first == nil { first = now - began } else { worst = max(worst, now - last) }
        last = now
        frames += 1
        if now - began > 0.7 { finish() }
    }

    private func finish() {
        link?.invalidate()
        link = nil
        DeckTrail.mark(String(format: "раздел, %@: первый кадр через %.2f с, самый долгий кадр %.2f с, кадров %ld за %.2f с",
                              label, first ?? -1, worst, frames, last - began))
    }
}

/// Сделать со следующего кадра экрана (P1020): после того как показан кадр
/// с тяжёлой перестройкой. Ход, начатый в тот же такт, что смена раздела,
/// показывал первый кадр через 0,05–0,09 с — уже на трети пути.
final class NextFrame: NSObject {
    private var link: CADisplayLink?
    private var action: (() -> Void)?

    static func run(_ action: @escaping () -> Void) {
        let one = NextFrame()
        one.action = action
        let link = CADisplayLink(target: one, selector: #selector(tick))
        one.link = link
        link.add(to: .main, forMode: .common)
    }

    @objc private func tick() {
        link?.invalidate()
        link = nil
        let act = action
        action = nil
        act?()
    }
}
