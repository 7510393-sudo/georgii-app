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
        .task(id: order) {
            guard !plainPast else { return }
            art = await PageTexture.aged(order)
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
            onRemove: opened.url == nil && store.canEditStrip ? { remove($0) } : nil,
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
                guard pressed else { return }
                TouchDown.pressed = Date()
                action()
            }
    }
}

enum TouchDown {
    /// Когда кнопка сработала от касания и ещё не отпущена.
    static var pressed: Date?

    /// Срабатывать ли кнопке при отпускании. Нет, если она уже сработала
    /// от касания этого же пальца (P578): прежде мерили 0,6 с от касания —
    /// подержал палец дольше или телефон замешкался, и кнопка срабатывала
    /// дважды; у «Дня» второе срабатывание уводило на сегодня. Касания не
    /// было (VoiceOver) — срабатывает сама. Давнее касание, после которого
    /// отпускания не пришло (палец ушёл с кнопки), не в счёт.
    static func takeRelease() -> Bool {
        defer { pressed = nil }
        guard let pressed else { return true }
        return Date().timeIntervalSince(pressed) > 10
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
    /// Лист «Сегодня» уже поднимается с открытого дня (P924): его корешок
    /// и полоска — на нём самом, свои здесь не нужны.
    var lifting = false
    let size: CGSize
    /// Сказать оболочке, торчит ли полоска снизу (P1291).
    var onLow: (Bool) -> Void = { _ in }
    let go: () -> Void
    /// Сколько под страницей до низа окна — под нижней строкой (P1124).
    @Environment(\.barBelow) private var below

    var body: some View {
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
        let gripLow = (aloneBottom && (open || !live)) || (open && sheetLow)
        let topY = aloneTop ? TodaySpot.stripAlone
            : TodaySpot.strip(onSheetAt: shown, height: size.height)
        // Надпись на низу поднимаемого листа — со второй половины пути и
        // плавно (P1237, автор по 408: «не должна появляться в самом
        // начале, внизу»; прежде — за первые 80 точек хода).
        let way = rising ? min(1, max(0, shown / min(-1, TodaySpot.sheetHigh(size.height)))) : 0
        let late = min(1, max(0, (way - 0.5) / 0.35))
        let topShown: Double = aloneTop ? (lifting ? 0 : 1) : rising ? Double(late * late * (3 - 2 * late)) : 0
        // Низ поднимаемого листа — полоска со своей бумагой и затёртым
        // скруглённым краем (P1131; P1184: срез самого листа ровный и под
        // ней). Вся — с первой точки хода (P1238; отменяет проступание
        // P1187): срез листа сразу под ней, другого низа у листа нет.
        let foot: Double = rising ? 1 : 0
        ZStack(alignment: .topLeading) {
            TodayTop(part: .paper,
                     sheet: (at: TodaySpot.strip(onSheetAt: 0, height: size.height), page: size.height))
                .frame(width: size.width, height: FollowRibbon.peekTop)
                .offset(y: topY)
                // Сама по себе полоска — та же подложка, что низ поднятого
                // листа (P1318, видео автора по 434: открыли завтрашнюю
                // карточку — полоска сменилась своей, с другой кромкой).
                .opacity(aloneTop ? (lifting ? 0 : 1) : foot)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
            TodayTab(ribbon: ribbon, width: size.width, shown: (aloneBottom || sheetLow) && !lifting)
                .frame(width: size.width)
                .offset(y: low)
                // И поверх самого листа, пока он стоит корешком внизу (P1319):
                // открыли карточку прошлого — лист ушёл, а корешок тот же,
                // подмены нет. Тронули лист — корешок уходит без хода: под
                // ним тот же корешок листа на том же месте.
                .opacity((aloneBottom || sheetLow) && !lifting ? 1 : 0)
                .animation(.easeOut(duration: Motion.big), value: aloneBottom)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
            // На листе, который уходит вверх, — только надпись на его чистом
            // нижнем поле, без своей бумаги и черты (P907); сама по себе —
            // полоской низа листа.
            TodayTop(part: .label)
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
                TodayGrip(up: true, go: go)
                    .frame(width: size.width, height: FollowRibbon.peekBottom + below)
                    .offset(y: low)
            } else if (aloneTop && (open || !live)) || (open && sheetHigh) {
                // Справа вверху — шестерёнка настроек: полоска до неё.
                TodayGrip(up: false, go: go)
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

/// Низ листа «Сегодня» у верха экрана (P896, вместо полоски в 44 точки
/// P860/P865): тот же цвет и обвод, скруглённый низ; «Сегодня» крупно, под
/// ним дата и день недели — как в шапке листа.
struct TodayTop: View {
    /// Что рисовать (P1319): бумагу с краем — низ листа «Сегодня» (P1131),
    /// или надпись над ней. Прежде была и третья полоска — бумага с надписью
    /// сама по себе, нарисованная иначе, чем низ листа; сменяя его, она
    /// давала скачок и другую кромку (P1318) — убрана.
    enum Part { case paper, label }
    let part: Part
    /// Полоска — низ листа (P1190, автор по 400: «нижняя кромка выглядит
    /// заплаткой: и фактура страницы другая, и кромка словно случайно
    /// подобранная»): `at` — где её верх на листе, `page` — высота страницы
    /// листа. Фактура, затёртые бока и следы рук — с того же места, что у
    /// листа, и полоска продолжает его без шва.
    var sheet: (at: CGFloat, page: CGFloat) = (0, 0)
    private var bare: Bool { part == .label }
    @Environment(\.colorScheme) private var scheme
    @AppStorage(Prefs.plainPast) private var plainPast = false
    // periphery:ignore - не читается, но перерисовывает кромку, когда заготовки краёв готовы
    @ObservedObject private var shop = PaperShop.shared

    var body: some View {
        let today = DayStore.today()
        let shape = UnevenRoundedRectangle(bottomLeadingRadius: 16, bottomTrailingRadius: 16)
        ZStack(alignment: .bottomLeading) {
            // Бумага — та же, что у листа (P1187, автор по 399: «нижняя
            // кромка не похожа на бока качеством края и отсутствием фактуры
            // бумаги»): цвет дня и волокно дневника, а не ровная заливка.
            if bare { Color.clear } else {
                Ru.tint(today).overlay(PageTexture(tab: .diary, shift: sheet.at, aged: Ru.aged(today)))
            }
            // Затёртая кромка — под надписью, а не поверх (P1186).
            if !bare && worn(today) { wear(shape, seed: PageTexture.seed(today)) }
            if part == .label {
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
            }
        }
        // Фактура отсчитывается от верха полоски (с `sheet` — от верха листа).
        .coordinateSpace(name: PageTexture.space)
        .clipShape(shape)
        // Сверху черты нет (P1172): над полоской — полоса часов того же
        // цвета, и вместе они один корешок «Сегодня».
        .overlay {
            if !bare && !worn(today) {
                shape.stroke(DayPage.edge, lineWidth: 1)
                    .mask(Rectangle().padding(.top, 1))
            }
        }
    }

    /// Со старой бумагой лист «Сегодня» затёрт по краю (P1178) — и полоска
    /// его низа тоже (P1183, автор по 398: «страница „Сегодня“, когда она
    /// торчит сверху в оформлении старой бумаги, тоже должна быть обработана
    /// по краю»).
    private func worn(_ today: Date) -> Bool {
        Ru.aged(today) && !plainPast && scheme != .dark
    }

    /// Кромка — та же, что у открытого листа (P1186, автор: «нижнюю
    /// кромку „Сегодня“ переделай, сейчас она сделана кое-как»; вместо
    /// трёх жёстких обводок с пунктиром P1183, которые ложились рваной
    /// полосой «кирпичиками»): рельеф бумаги, картинки затёртых боков и
    /// низа (`PageTexture.sideEdge`, `footEdge`), следы рук у нижних углов и
    /// мягкий износ по контуру (`EdgeWear`), как у низа листа (`PageSides`);
    /// бумага с фактурой — та же, что у листа (P1187).
    /// Кусок края — по дню, как у листа. Бока к верху сходят на нет: выше
    /// полоски — полоса часов без износа.
    private func wear(_ shape: UnevenRoundedRectangle, seed: Int) -> some View {
        // Какой край слева и перевёрнут ли он — как у листа (`PageSides`).
        let swap = seed & 1 == 1
        let flip: CGFloat = (seed >> 1) & 1 == 1 ? -1 : 1
        return ZStack {
            HStack(spacing: 0) {
                if let left = swap ? PageTexture.sideEdgeRight : PageTexture.sideEdge {
                    side(left, from: seed &* 389, flip: flip)
                }
                Spacer(minLength: 0)
                if let right = swap ? PageTexture.sideEdge : PageTexture.sideEdgeRight {
                    side(right, from: seed &* 577 &+ 211, flip: flip)
                        .scaleEffect(x: -1)
                }
            }
            if let foot = PageTexture.footEdge {
                let length = foot.size.width
                let shift = CGFloat(abs(seed &* 263) % max(1, Int(length)))
                GeometryReader { geo in
                    Image(uiImage: foot).resizable(resizingMode: .tile)
                        .frame(width: geo.size.width + length, height: PageTexture.footDepth)
                        .offset(x: -shift)
                }
                .frame(height: PageTexture.footDepth)
                .clipped()
                .mask(LinearGradient(stops: PageSides.fade(full: 3, gone: 15, depth: PageTexture.footDepth),
                                     startPoint: .bottom, endPoint: .top))
                // Не выше полоски: без нижней границы рамка росла до высоты
                // картинки (P1186 — полоска растягивалась на весь экран).
                .frame(minHeight: 0, maxHeight: .infinity, alignment: .bottom)
                .clipped()
            }
            GeometryReader { geo in
                // Следы рук листа (`PageSides`) — там же, где у листа: их
                // низ на полоске, и без них на ней обрывались.
                PageTexture.thumbSmudge(radius: 95, opacity: 0.20)
                    .position(x: geo.size.width, y: sheet.page - sheet.at)
                PageTexture.thumbSmudge(radius: 70, opacity: 0.11)
                    .position(x: 0, y: sheet.page - sheet.at - 6)
                PageTexture.thumbSmudge(radius: 40, opacity: 0.14)
                    .position(x: geo.size.width, y: geo.size.height)
                PageTexture.thumbSmudge(radius: 32, opacity: 0.09)
                    .position(x: 0, y: geo.size.height)
            }
            // У низа листа износ — только у низа и нижних углов (P1190): по
            // верху полоски он просвечивал тёмной полосой поперёк листа.
            EdgeWear(shape: shape, depth: 12)
                .mask(LinearGradient(stops: [.init(color: .clear, location: 0.45),
                                             .init(color: .black, location: 0.85)],
                                     startPoint: .top, endPoint: .bottom))
        }
        .clipShape(shape)
        // Одной картинкой (P1186): размытый край, пересчитанный на каждом
        // кадре, пока полоска едет с листом, давал замирания экрана (замер
        // проверок: в 6 раз чаще; как у схемы карточки, P1000).
        .drawingGroup()
        .allowsHitTesting(false)
    }

    /// Затёртый бок — кусок картинки края с места `from`, только у самого
    /// края (как у листа: в полную силу до 3 точек, к 15 — ноль).
    private func side(_ picture: UIImage, from: Int, flip: CGFloat) -> some View {
        let length = picture.size.height
        let start = CGFloat(abs(from) % max(1, Int(length)))
        // Тот же кусок края, что у листа на этой высоте (`PageSides.strip`):
        // у листа кусок едет с прокруткой страницы.
        let dy = (PageScroll.todayY - start).truncatingRemainder(dividingBy: length)
        var lift = (dy - length - sheet.at).truncatingRemainder(dividingBy: length)
        if lift > 0 { lift -= length }
        return VStack(spacing: 0) {
            ForEach(0..<2, id: \.self) { _ in
                Image(uiImage: picture)
                    .resizable()
                    .frame(width: PageTexture.sideDepth, height: length)
                    .scaleEffect(x: 1, y: flip)
            }
        }
        .offset(y: lift)
        .frame(width: PageTexture.sideDepth, alignment: .top)
        // Высота — полоски, не картинки (две по 1200 точек): без нижней
        // границы рамка росла до высоты картинки, и полоска «Сегодня»
        // вставала во весь экран (снимки «Завтра» и картотеки будущего).
        .frame(minHeight: 0, maxHeight: .infinity, alignment: .top)
        .clipped()
        .mask(LinearGradient(stops: PageSides.fade(full: 3, gone: 15, depth: PageTexture.sideDepth),
                             startPoint: .leading, endPoint: .trailing))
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

/// Схема карточки (P886, автор: «не нужно рисовать карточку со всем
/// текстом — как только смахивают открытую страницу прошлого или будущего,
/// она после виброотклика плавно превращается в схематичное изображение
/// карточки, уменьшается и вставляется в нужное место картотеки; это
/// изображение для всех карточек одинаковое»; вместо сжатия самого листа
/// P883). Пустой контур карточки цвета бумаги: в миг закрытия он во весь
/// лист — лист над ним тает, — потом сжимается в рамку карточки в ряду и
/// тает над ней.
struct FoldGhost: View {
    @ObservedObject var ribbon: Ribbon
    /// Ступени посадки: схема видна, пока летит.
    @ObservedObject var landing: Landing
    /// Полоса свёрнутого листа (P1015) — летит вместо схемы.
    @ObservedObject var fold: FoldUp
    let size: CGSize

    var body: some View {
        // День закрывается в карточку — с какой он стороны от «Сегодня».
        let side = ribbon.deck.folding
        let folding = side != nil
        let top = FollowRibbon.shown(ribbon.deck.isLive ? ribbon.y : 0, height: size.height, stick: ribbon.stick)
        // Будущий лист начинается под полоской «Сегодня» — и схема с него же (P913).
        let under: CGFloat = side == .future ? FollowRibbon.futureTop : 0
        let start = CGRect(x: 0, y: top + under, width: size.width, height: size.height - under)
        let r = ribbon.foldTo ?? start
        if let band = fold.band {
            // Полоса свёрнутого листа летит в гнездо и сужается до карточки
            // (P1015) — одна вещь от листа до карточки (P1034): контур
            // переходит от листа к карточке, на ней проступает снимок самой
            // карточки, и в гнезде её сменяют в один кадр, без таяния.
            let full = size.width
            let cardWidth = fold.cardWidth > 0 ? fold.cardWidth : r.width
            let span = max(1, full - cardWidth)
            let p = min(1, max(0, (full - r.width) / span))
            let s = r.width / max(1, full)
            let height = band.size.height
            // Видно окно снимка высотой с рамку (P1167): лист съезжается
            // сверху и снизу разом, а не сжимается картинкой.
            let window = min(height, r.height / max(s, 0.01))
            let cardBand = fold.card.map { $0.size.height * full / cardWidth }
            let q = min(1, max(0, (p - 0.15) / 0.7))
            Image(uiImage: band)
                .resizable()
                .frame(width: full, height: height)
                .modifier(FlightMask(t: 1 - p, grow: max(1, full / cardWidth), card: fold.card,
                                     cardShown: Double(q * q * (3 - 2 * q)),
                                     at: 0, height: window, picture: cardBand, top: -fold.lift,
                                     shade: 0.16 * Double(min(1, p * 5, (1 - p) * 5)),
                                     notch: fold.notch))
                .scaleEffect(s, anchor: .topLeading)
                .offset(x: r.minX, y: r.minY)
                .frame(width: size.width, height: size.height, alignment: .topLeading)
                .opacity(folding && !fold.fading ? 1 : 0)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        } else if fold.visible == nil {
            // Снимка полосы нет — летит схема, как прежде. Пока лист
            // сворачивается, схемы нет: виден сам лист.
            schema(r, folding: folding, aged: side == .past || Scheme.current.swapped)
        }
    }

    /// Схема карточки — если снимка полосы нет.
    private func schema(_ r: CGRect, folding: Bool, aged: Bool) -> some View {
        // Из листа к гнезду — одним плавным движением (P895); ход задаёт
        // посадка (P923): по его концу она и узнаёт, что схема долетела.
        FoldSchema(aged: aged)
            .frame(width: r.width, height: r.height)
            .offset(x: r.minX, y: r.minY)
            .frame(width: size.width, height: size.height, alignment: .topLeading)
            // Долетела — дальше садится сама карточка в своём ряду (P895):
            // схема над лентой уходит в тот же кадр, без таяния поверх.
            .opacity(folding && !landing.flown ? 1 : 0)
            // В полёте схема светлеет до той же прозрачности, с какой ляжет
            // на карточку (P906).
            .animation(ribbon.foldTo == nil ? nil : .easeIn(duration: SearchView.flight)) {
                $0.opacity(ribbon.foldTo == nil ? 1 : 0.6)
            }
            .allowsHitTesting(false)
            .accessibilityHidden(true)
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

/// Лист, пока закрывается (P1015): сворачивается вверх — виден только сверху
/// полосой `fold.visible`; полетела полоса — листа нет.
struct FoldVeil: ViewModifier {
    @ObservedObject var fold: FoldUp
    let landing: Bool

    func body(content: Content) -> some View {
        content
            .clipShape(TopBand(bottom: fold.visible.map { (fold.at ?? 0) + fold.under + $0 }))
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

/// «Сегодня» с открытого прошедшего или будущего дня — сразу (P924, автор
/// по 290: «сначала закрывается карточка с тем же мельканием, а потом
/// экран картотеки закрывается сегодняшним днём; надо, чтобы сразу
/// поднимался экран сегодняшнего дня, а всё остальное происходило
/// невидимо»; отменяет «сперва открытый день складывается в карточку»
/// P879). Сегодняшний лист выходит оттуда, где торчит, — корешком снизу
/// или полоской сверху — и ложится поверх открытого дня; нарисован он тем
/// же кодом, что соседняя страница при перелистывании (P114). Лёг — под
/// ним день сменился на сегодня, и этот лист убран: подмены не видно.
struct TodayRise: View {
    /// Откуда: 1 — снизу, корешком; −1 — сверху, низом листа.
    let from: Int
    let size: CGSize
    /// Насколько лист уже лёг: ход по кадрам (P926).
    @ObservedObject var move: RiseMove

    var body: some View {
        let start: CGFloat = from > 0 ? TodaySpot.sheetLow(size.height)
            : TodaySpot.sheetHigh(size.height)
        let left: CGFloat = 1 - move.p
        let strip = TodaySpot.strip(onSheetAt: 0, height: size.height)
        DayPage(date: DayStore.today(), live: false)
            .frame(width: size.width, height: size.height)
            // Сверху лист выходит тем же низом, что у поднятого листа и у
            // полоски самой по себе (P1319): срез на скругление выше низа
            // бумаги, под ним — полоска с затёртым краем (`FollowRibbon`,
            // P1184, P1238). Прежде у встающего листа был свой низ — запас
            // бумаги на 90 точек ниже полоски: в первый кадр «Сегодня»
            // вырастало вниз, поверх завтрашней карточки.
            .mask(alignment: .top) {
                Rectangle().frame(width: 10_000,
                                  height: from < 0 ? max(0, strip + FollowRibbon.peekTop - FollowRibbon.corner)
                                                   : 100_000)
            }
            .overlay(alignment: .topLeading) {
                if from < 0 {
                    TodayTop(part: .paper, sheet: (at: strip, page: size.height))
                        .frame(width: size.width, height: FollowRibbon.peekTop)
                        .offset(y: strip)
                    // На нём та же надпись, что была на полоске, — она
                    // уезжает вместе с ним и тает.
                    TodayTop(part: .label)
                        .frame(width: size.width, height: FollowRibbon.peekTop)
                        .offset(y: strip)
                        .opacity(Double(left))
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
    let go: () -> Void

    var body: some View {
        // Снизу — ровно по контуру корешка (P1285, автор по 421: «при
        // нажатии на плюс поднимается страница „Сегодня“»): справа от
        // корешка полоса ниже, и над её плечом — «＋» открытого дня;
        // прямоугольник во всю ширину накрывал его.
        Color.clear
            .contentShape(up && !whole ? AnyShape(DayPage.folder) : AnyShape(Rectangle()))
            .onTapGesture { go() }
            .gesture(DragGesture(minimumDistance: 10).onEnded { drag in
                // Быстрый короткий взмах — тоже (P1105, тестировщик по 371:
                // «поднимается только при медленном плавном движении, на
                // классический быстрый не реагирует»): в счёт и путь, куда
                // палец летел, как у смахивания листа (P1074).
                let pulled = up ? -drag.translation.height : drag.translation.height
                let flung = up ? -drag.predictedEndTranslation.height : drag.predictedEndTranslation.height
                if pulled > 30 || (pulled > 12 && flung > 80) { go() }
            })
            .accessibilityElement()
            .accessibilityLabel(T("Вернуться в день", "Back to the day"))
            .accessibilityAddTraits(.isButton)
    }
}

/// Корешок «Сегодня» сам по себе (P860) — когда листа нет: прошедший день
/// закрыт в карточку. Тот же контур, цвет, имя и дата, что у шапки листа.
struct TodayTab: View {
    let ribbon: Ribbon
    /// Ширина листа — по ней корешок и место «⋯», как у листа.
    let width: CGFloat
    /// Корешок виден — бока берут сдвиг листа «Сегодня» заново (P1319):
    /// корешок всегда на месте, только скрыт, и сдвиг, взятый при первом
    /// появлении, устаревал.
    var shown = true
    /// Бока листа стоят: корешок сам по себе не прокручивается. Встаёт там
    /// же, где стоял лист «Сегодня» (P1318): иначе бока менялись рисунком,
    /// когда корешок сменял лист.
    @StateObject private var scroll = PageScroll()

    var body: some View {
        let today = DayStore.today()
        ZStack(alignment: .topLeading) {
            // Бумага и затёртый край — те же, что у листа «Сегодня» (P1267,
            // автор по 416: «в режиме старой бумаги корешок сегодняшнего дня
            // внизу становится просто абрикосовым, с него резко пропадает
            // фактурная кромка»): прежде — ровная заливка цвета дня.
            Ru.tint(today).overlay(PageTexture(tab: .diary, aged: Ru.aged(today)))
            // Лист продолжается за низ экрана (`tail`): бока и низ листа с
            // их износом — там, их не видно.
            PageSides(aged: Ru.aged(today), seed: PageTexture.seed(today), scroll: scroll)
            HStack(spacing: 0) {
                // Имя, дата и бледная «⋯» — тем же кодом, что корешок самого
                // листа (`DayTabHead`, P1318, P1319).
                DayTabHead(title: DayPage.title(for: today), date: today,
                           width: DayPage.headWidth(sheet: width)) {
                    DayDots(ribbon: ribbon, live: false)
                }
                .padding(.leading, 14)
                .padding(.top, 4)
                .frame(height: DayPage.headLine + 8)
                Spacer(minLength: 6)
            }
            .padding(.leading, 8)
            .padding(.top, 2)
        }
        .frame(height: FollowRibbon.peekBottom + Self.tail)
        // Фактура отсчитывается от верха корешка — как у листа от его верха.
        .coordinateSpace(name: PageTexture.space)
        .clipShape(DayPage.folder)
        // Край — чёткой линией, как у самого листа (P802).
        .overlay { DayPage.folder.stroke(DayPage.edge, lineWidth: 1) }
        .onAppear { scroll.y = PageScroll.todayY }
        .onChange(of: shown) { _, now in if now { scroll.y = PageScroll.todayY } }
    }

    /// Сколько листа под корешком, за низом экрана: износ низа и бока,
    /// сходящие на нет к низу листа, остаются за краем.
    static let tail: CGFloat = DayPage.reach + 160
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
