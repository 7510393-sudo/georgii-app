import SwiftUI
import UIKit

/// Страница дня: сверху план, ниже дневник — одним листом (P408).
///
/// Прежде это были две вкладки, и «как прошло» писали на одной, не видя
/// задуманного на другой. Теперь задуманное стоит над тем, что из него
/// вышло, и страница едет целиком: одна прокрутка на план и дневник.
///
/// Бумага двух сортов: под планом — в клетку, под дневником — гладкая
/// (P245). Граница — заголовок «Дневник».
///
/// Открытый день и соседние собираются из неё одинаково: стоит им
/// разойтись хоть на строку — и при перелистывании текст прыгает (P114).
struct DaySheet<Plan: View, Diary: View>: View {

    /// Куда сдвинут лист — бокам страницы (P737).
    @Environment(\.pageScroll) private var pageScroll
    /// Сколько низа экрана закрыл лист пера (P1348): столько места под
    /// концом записи, чтобы её можно было поднять над ним.
    @Environment(\.penRoom) private var penRoom
    /// Высота нижней строки под страницей (P1124): лист уходит под кальку.
    @Environment(\.barBelow) private var below

    let date: Date
    /// Приложение открыли заново или вернулись после паузы (P346):
    /// меняется — страница встаёт на своё место. У соседних не меняется.
    var home = 0
    /// Просьба встать на план или на дневник (P424): меняется — страница
    /// встаёт. Перелистнули назад, глядя в дневник, — новая страница
    /// открывается на дневнике; вперёд и из календаря — на плане.
    var land = 0
    var landDiary = false
    /// Больше половины окна занял дневник — или снова план (P424).
    var onDiary: ((Bool) -> Void)?
    /// Что сидит над заголовком «Дневник» — облачко «…помнишь?» открытого
    /// дня (P436). У соседних страниц нет.
    var diaryMark: AnyView? = nil
    /// Полоска вложений — конец самой страницы, под погодой, в самом низу
    /// (P502): едет со страницей, а не стоит у нижней строки.
    var strip: AnyView? = nil
    /// Тянут страницу дальше её края (P769): 1 — вниз за верх, -1 — вверх
    /// за низ. Только у открытого дня; у соседних нет.
    var onPull: ((Int) -> Void)? = nil
    /// Пока тянут (P772): на сколько точек и в какую сторону; 0 — отпустили,
    /// не дотянув, или палец вернулся.
    var onPullMove: ((CGFloat, Int) -> Void)? = nil

    @ViewBuilder let plan: () -> Plan
    @ViewBuilder let diary: () -> Diary

    @State private var keyboard: CGFloat = 0
    /// Место под ушедшей клавиатурой, которое ещё держит страницу (P446).
    @State private var hold: CGFloat = 0
    /// Сама прокрутка листа — чтобы, когда клавиатура ушла, плавно опустить
    /// страницу на место (P457).
    @State private var scroller = SheetScroller()
    /// Тяга за край листа — к картотеке (P769).
    @StateObject private var pull = EdgePull()
    /// Где стоит запись — на случай поворота iPad (P1446).
    @State private var place = SheetPlace()

    private static var top: String { "страница-верх" }
    private static var diaryTop: String { "страница-дневник" }
    static var space: String { "лист" }
    private static var window: String { "окно-листа" }
    /// Строка вложений лежит поверх низа страницы, полупрозрачная (P424):
    /// столько места под концом записи, чтобы её можно было поднять из-под
    /// строки.
    static var stripRoom: CGFloat { 46 }

    /// Прошедший день — внизу поверх листа торчит корешок «Сегодня»
    /// (P862): конец записи — погода, шаги — поднят над ним. Лист не короче:
    /// его низ по-прежнему под нижней строкой. У будущего «Сегодня» сверху
    /// (P896) — места внизу не нужно.
    private var tabRoom: CGFloat {
        Calendar.current.compare(date, to: DayStore.today(), toGranularity: .day) == .orderedAscending
            ? FollowRibbon.peekBottom : 0
    }

    var body: some View {
        GeometryReader { outer in
            ScrollView {
                ScrollViewReader { proxy in
                    VStack(spacing: 0) {
                        VStack(alignment: .leading, spacing: 0) {
                            // Чуть ниже середины своей полосы: у верхнего края
                            // страница тает под шапкой, и буквы не должны
                            // попадать в эту дымку (P441).
                            SheetHeading(title: T("План", "Plan"), drop: 6)
                                .id(Self.top)
                            plan()
                        }
                        // Под планом — клетка, она закрывает гладкую бумагу
                        // дневника, лежащую под всей страницей.
                        .background(Ru.tint(date).overlay(PageTexture(tab: .plan, space: Self.space, aged: Ru.aged(date))))
                        VStack(alignment: .leading, spacing: 0) {
                            SheetHeading(title: T("Дневник", "Diary"))
                                .id(Self.diaryTop)
                                .background(DiaryTopMark())
                                // Облачко «…помнишь?» сидит над заголовком,
                                // у правого края (P436): низом на его верху.
                                .overlay(alignment: .topTrailing) {
                                    if let diaryMark {
                                        diaryMark.alignmentGuide(.top) { $0[.bottom] - 6 }
                                    }
                                }
                                .zIndex(1)
                            diary()
                        }
                        .background {
                            if onDiary != nil {
                                GeometryReader { g in
                                    Color.clear.preference(key: DiaryShare.self,
                                                           value: g.frame(in: .named(Self.window)).minY)
                                }
                            }
                        }
                        // Короткая страница — погода и лента внизу экрана, над
                        // строкой кнопок (P574). Дневник больше не растягивается
                        // на всё окно, чтобы план уходил за верхний край
                        // (отменено P426): лента тогда оказывалась под нижней
                        // строкой, её почти не было видно (снимки автора).
                        .frame(maxHeight: .infinity, alignment: .top)
                    }
                    // Место под строкой вложений — всегда, и с клавиатурой
                    // (P432): прежде оно пропадало, пока клавиатура открыта,
                    // и возвращалось скачком, когда она уходила, — низ
                    // страницы прыгал на эти 36 точек (около 6 мм) вниз и
                    // обратно (видео автора).
                    // И ещё на высоту нижней строки (P1124): лист уходит под
                    // кальку и просвечивает сквозь неё, а в покое конец
                    // записи — над ней, как прежде.
                    .padding(.bottom, Self.stripRoom + tabRoom + below)
                    .frame(minHeight: outer.size.height + below, alignment: .top)
                    // Поднят лист пера — конец записи можно поднять над ним
                    // (P1348). Место — под страницей, после её высоты:
                    // раскладка не меняется, погода и шаги на листе не
                    // отзываются (P1396, автор: «никак не должны реагировать»).
                    .padding(.bottom, max(0, penRoom - tabRoom - below))
                    // Страница не оттягивается пальцем за край (P445):
                    // клавиатуру смахивали вниз — короткая страница ехала за
                    // пальцем на пару сантиметров и, когда клавиатура уходила,
                    // прыгала обратно (запись экрана автора). Это и был
                    // «скачок».
                    .background(NoBounce(box: scroller, pull: onPull == nil || penRoom > 0 ? nil : pull))
                    // Лист пера поднялся (P1348) — конец записи встаёт над
                    // ним; пополнилась расшифровкой — тоже. Пока пишут, лист
                    // дня сам не едет.
                    .onChange(of: penRoom > 0) { _, now in
                        if now { toPenEnd(after: Motion.big) }
                    }
                    .onReceive(NotificationCenter.default.publisher(for: Pen.grew)) { _ in
                        if penRoom > 0 { toPenEnd(after: 0.06) }
                    }
                    // Где лист и какой он высоты без места под клавиатуру —
                    // по ним место отпускается, когда клавиатура ушла (P446).
                    .background(GeometryReader { g in
                        Color.clear.preference(key: SheetBox.self, value: g.frame(in: .named(Self.window)))
                            // Где верх листа — бокам страницы (P737): они
                            // едут вместе с листом.
                            .onChange(of: g.frame(in: .named(Self.window)).minY, initial: true) { _, y in
                                pageScroll?.scrolled(to: y)
                                if onPull != nil { place.stir(scroller, Vault.stamp(date)) }
                            }
                    })
                    // Место под клавиатуру: без него строку, в которой пишут,
                    // некуда поднять (P166, P175). Ровно столько, сколько
                    // клавиатура закрывает саму страницу: прежде отводилась
                    // вся её высота, хотя низ экрана и так занят разделами, —
                    // и страница, поднятая до конца, висела над клавиатурой
                    // с зазором в несколько строк (P413).
                    // Строка вложений — конец самой страницы (P496) и своё
                    // место уже имеет, но клавиатура её больше не несёт на
                    // себе: место под клавиатуру — полностью, иначе страница
                    // кончается погодой, а полоска остаётся под клавиатурой
                    // (замечание автора к 121).
                    // Пока клавиатура поднята, полоски на странице не видно
                    // (P547), и её место под лентой превью не нужно: лента
                    // встаёт прямо над строкой кнопок (P554, снимок автора —
                    // зазор был около 1,5 см). Место под полоской вычитается
                    // из места под клавиатуру, а не из листа: когда
                    // клавиатура уходит, длина листа та же — ничто не прыгает.
                    .padding(.bottom, max(covered(outer, keyboard), hold))
                    // Касание, которого никто на странице не взял, убирает
                    // курсор (P1458).
                    .background(Color.clear.contentShape(Rectangle()).onTapGesture { hideKeyboard() })
                    // Бумага листа — и под местом для клавиатуры (P744): прежде
                    // оно было пустым, и страница, вытянутая до конца при
                    // открытой клавиатуре, открывала под собой нижнюю строку
                    // (снимок автора). Низ страницы с затёртым краем — под
                    // клавиатурой. Мерка листа без этого места (`SheetBox`)
                    // снята выше и не меняется.
                    .background(Ru.tint(date).overlay(PageTexture(tab: .diary, space: Self.space, aged: Ru.aged(date))))
                    // Клетка и волокно отсчитываются от самого листа, а не
                    // от экрана: тянешь план — клетка едет с текстом (P412).
                    .coordinateSpace(name: Self.space)
                    .onAppear {
                        goHome(proxy)
                        settle(proxy, fresh: true)
                        if onPull != nil { place.opened(scroller, Vault.stamp(date)) }
                    }
                    .onChange(of: home) { _, _ in goHome(proxy) }
                    .onChange(of: land) { _, _ in settle(proxy, fresh: false) }
                }
            }
            // Прокрутка — до самого низа экрана, под нижнюю строку (P1124):
            // прежде страница обрезалась невидимой чертой по её верху.
            .frame(height: outer.size.height + below, alignment: .top)
            .coordinateSpace(name: Self.window)
            // Строка кнопок вложений — только в двух местах (P573, вместо
            // P546): над нижней строкой разделов — поверх страницы, не
            // уезжая с ней, — и над клавиатурой, её приставкой. Пока
            // клавиатура поднята, эта прячется. Место под ней у листа есть
            // всегда (`stripRoom`): конец записи и лента превью не уходят
            // под строку.
            .overlay(alignment: .bottom) {
                if let strip {
                    // Выше края страницы (P511), ещё на 8 точек (P619): «＋»
                    // сливалась с нижней строкой.
                    strip
                        .frame(height: KeyboardBar.attachHeight)
                        .padding(.bottom, Self.stripRoom - KeyboardBar.attachHeight + 8 + below)
                        .opacity(keyboard > 0 ? 0 : 1)
                        .allowsHitTesting(keyboard == 0)
                }
            }
            // Клавиатура ушла — место под ней остаётся, пока страница стоит
            // ниже, чем позволил бы лист без него: иначе iPhone подтягивает
            // страницу вниз одним рывком (запись экрана автора, P446).
            // Запоминается, пока клавиатура ещё открыта: в миг её ухода
            // место уже на месте, и лист не становится короче ни на кадр.
            .onChange(of: keyboard) { _, now in
                if now > 0 {
                    hold = max(0, covered(outer, now))
                } else if hold > 0 {
                    release()
                }
            }
            // Прокрутили вверх — лишнее место отпускается ровно настолько,
            // насколько оно больше не нужно: ничто не прыгает.
            .onPreferenceChange(SheetBox.self) { box in
                guard keyboard == 0, hold > 0 else { return }
                let needed = max(0, -box.minY + outer.size.height + below - box.height)
                if needed < hold { hold = needed }
            }
            .onChange(of: date) { _, now in
                hold = 0
                if onPull != nil { place.opened(scroller, Vault.stamp(now)) }
            }
            // Пока пишут, лист за край не тянется: палец занят текстом.
            .onChange(of: keyboard, initial: true) { _, now in pull.enabled = now == 0 }
            .onAppear {
                pull.commit = onPull
                pull.progress = onPullMove
            }
            // Снимок начала подъёма (P1341): тяга от проверки — как от пальца.
            .onReceive(NotificationCenter.default.publisher(for: Shell.previewLift)) { note in
                guard Vault.isPreview, let amount = note.userInfo?["amount"] as? CGFloat else { return }
                onPullMove?(amount, -1)
            }
            .onPreferenceChange(DiaryShare.self) { top in
                onDiary?(top < (outer.size.height - Self.stripRoom) / 2)
            }
            // Клавиатуру смахивают пальцем — строка над ней едет с ней сама,
            // она часть клавиатуры (P546; P545 отменён).
            .scrollDismissesKeyboard(.interactively)
            // Вложения выглядывают из-под клавиатуры на четверть (P1473).
            .environment(\.peekLine, peekLine)
            // Ход плавный и один: клавиатура и страница едут вместе.
            .animation(.easeOut(duration: Motion.change), value: keyboard)
        }
        .keyboardHeight($keyboard)
    }

    /// Клавиатура ушла (P457): страница плавно опускается так, чтобы её низ
    /// — полоска вложений — лёг на своё место над нижней строкой, и только
    /// потом место под клавиатурой отпускается. Прежде (P446) место
    /// оставалось, и конец записи висел посреди экрана над пустой бумагой
    /// (запись экрана автора); а если отпустить его сразу, iPhone подтягивает
    /// страницу одним рывком.
    private func release() {
        guard let view = scroller.view else { hold = 0; return }
        let inset = view.adjustedContentInset
        let natural = view.contentSize.height - hold
        let lowest = max(-inset.top, natural - view.bounds.height + inset.bottom)
        guard view.contentOffset.y > lowest + 0.5 else { hold = 0; return }
        UIView.animate(withDuration: Motion.big, delay: 0, options: [.curveEaseOut, .allowUserInteraction]) {
            view.contentOffset.y = lowest
        } completion: { _ in
            hold = 0
        }
    }

    /// Конец записи — над листом пера (P1348). Пока лист держат пальцами —
    /// не трогать.
    /// Конец записи — над листом пера, на строку выше его верха (P1348).
    /// Страница едет, только если последняя строка под листом, и ровно
    /// настолько (P1396): прежде она уезжала до самого низа, и погода
    /// с шагами поднимались вслед за листом.
    private func toPenEnd(after delay: Double) {
        DispatchQueue.main.asyncAfter(deadline: .now() + delay) {
            guard let view = scroller.view, !view.isTracking, let window = view.window,
                  let bottom = Self.textBottom(in: view, window: window) else { return }
            let sheetTop = window.bounds.height - penRoom
            let need = bottom + 12 - sheetTop
            guard need > 0.5 else { return }
            let inset = view.adjustedContentInset
            let most = max(-inset.top, view.contentSize.height - view.bounds.height + inset.bottom)
            let end = min(view.contentOffset.y + need, most)
            guard end - view.contentOffset.y > 0.5 else { return }
            UIView.animate(withDuration: Motion.big, delay: 0, options: [.curveEaseOut, .allowUserInteraction]) {
                view.contentOffset.y = end
            }
        }
    }

    /// Низ самого нижнего поля текста страницы — в точках окна.
    private static func textBottom(in view: UIView, window: UIWindow) -> CGFloat? {
        var best: CGFloat?
        var stack: [UIView] = [view]
        while let v = stack.popLast() {
            if v is UITextView, !v.isHidden, v.alpha > 0.01 {
                let y = v.convert(v.bounds, to: window).maxY
                best = max(best ?? y, y)
                continue
            }
            stack.append(contentsOf: v.subviews)
        }
        return best
    }

    /// Где на экране встаёт верх вложений, пока открыта клавиатура (P1473):
    /// на четверть превью выше самих клавиш, в прозрачной строке с «＋».
    private var peekLine: CGFloat? {
        guard keyboard > 0 else { return nil }
        let safe = AppWindow.current?.safeAreaInsets.bottom ?? 0
        let keys = AppWindow.bounds.height - keyboard - safe + KeyboardBar.accessoryHeight
        // 8 — поле ряда над самими превью (`PhotoStrip`).
        return keys - PhotoStrip.side / 4 - 8
    }

    /// Сколько страницы закрыто клавиатурой вместе с полоской вложений над
    /// ней.
    private func covered(_ outer: GeometryProxy, _ keyboard: CGFloat) -> CGFloat {
        guard keyboard > 0 else { return 0 }
        let safe = UIApplication.shared.connectedScenes
            .compactMap { ($0 as? UIWindowScene)?.keyWindow?.safeAreaInsets.bottom }
            .first ?? 0
        let top = AppWindow.bounds.height - keyboard - safe
        return max(0, outer.frame(in: .global).maxY - top - Self.tuck)
    }

    /// Сколько места под лентой превью не нужно, пока поднята клавиатура
    /// (P554): место спрятанной полоски и воздух над строкой кнопок — без
    /// двух точек зазора.
    private static var tuck: CGFloat {
        stripRoom + (KeyboardBar.attachRoom - KeyboardBar.attachHeight - 4) - 2
    }

    /// Встать на место — один раз на каждое открытие приложения: к началу
    /// страницы (P346). К концу записи страница больше не едет сама (P607,
    /// отменяет P402: правило P113 — ничто не движется помимо воли).
    private func goHome(_ proxy: ScrollViewProxy) {
        guard home > 0, home != SheetMemory.homed else { return }
        SheetMemory.homed = home
        DispatchQueue.main.async { proxy.scrollTo(Self.top, anchor: .top) }
    }

    /// Встать на план или на дневник по просьбе (P424). Новая страница
    /// встаёт по просьбе один раз; соседняя, у которой своей просьбы нет
    /// (`land == 0`), — сразу туда, куда встанет открытая.
    ///
    /// Просьба помнится вместе с днём (P445): прежде — одним номером, и
    /// уходящая страница успевала «исполнить» его за новую — новая страница
    /// считала, что уже встала, и оставалась на плане.
    private func settle(_ proxy: ScrollViewProxy, fresh: Bool) {
        let key = "\(land)|\(Vault.stamp(date))"
        if fresh {
            if land > 0 {
                guard key != SheetMemory.landed else { return }
            } else if !landDiary {
                return
            }
        }
        if land > 0 { SheetMemory.landed = key }
        // Будущий день — всегда с плана (P443): вперёд чаще планируют, хотя
        // дневник открыт и там (P1459).
        let target = landDiary && date <= DayStore.today() ? Self.diaryTop : Self.top
        // Ещё раз, когда страница нового дня уже разложена: первая прокрутка
        // могла прийтись на прежнюю раскладку.
        DispatchQueue.main.async { proxy.scrollTo(target, anchor: .top) }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { proxy.scrollTo(target, anchor: .top) }
    }
}

/// Где лист в окне и какой он высоты без места под клавиатуру (P446).
private struct SheetBox: PreferenceKey {
    static let defaultValue: CGRect = .zero
    static func reduce(value: inout CGRect, nextValue: () -> CGRect) { value = nextValue() }
}

/// Где верх дневника в окне — по нему видно, что занимает экран (P424).
private struct DiaryShare: PreferenceKey {
    static let defaultValue: CGFloat = .infinity
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = nextValue() }
}

/// Для какого открытия страница уже встала на место.
private enum SheetMemory {
    static var homed = -1
    static var landed = ""
}

/// Заголовок части страницы — «План» или «Дневник» (P408): прописными, в
/// разрядку, как прежние корешки вкладок; на 15% крупнее и без черт по
/// бокам (P412), и ещё на 30% (P424). Ростом ровно в две клетки листа
/// (P413).
struct SheetHeading: View {
    let title: String
    /// Насколько буквы ниже середины полосы; сама полоса той же высоты —
    /// строки плана остаются на линиях клетки (P413, P441).
    var drop: CGFloat = 0

    var body: some View {
        Text(title.uppercased())
            .font(Look.sans(22.4, weight: .semibold))
            .tracking(1.8)
            .foregroundStyle(Look.inkSoft)
            .lineLimit(1)
            .offset(y: drop)
            .padding(.horizontal, 16)
            .frame(maxWidth: .infinity)
            .frame(height: GridSnap.cell * 2)
            // Писать в заголовке негде — касание убирает курсор (P1458);
            // прежде заголовок касания не слышал.
            .contentShape(Rectangle())
            .onTapGesture { hideKeyboard() }
            .accessibilityAddTraits(.isHeader)
    }
}

/// Строка плана — целое число клеток листа (P413): высота округляется до
/// клеток вверх (недобор в три точки прощается — его съедают поля), а
/// содержимое стоит посередине. Клетка листа отсчитывается от верха плана,
/// и так промежутки между плашками ложатся ровно на её линии.
struct GridSnap: Layout {
    static let cell: CGFloat = PageTexture.cell
    /// Прижать к верху своих клеток, а не ставить посередине: ряд вложений
    /// стоит вплотную к плашке своего дела, запас — снизу (P651).
    var top = false

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        guard let child = subviews.first else { return .zero }
        let size = child.sizeThatFits(ProposedViewSize(width: proposal.width, height: nil))
        return CGSize(width: proposal.width ?? size.width, height: Self.snap(size.height))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews,
                       cache: inout ()) {
        guard let child = subviews.first else { return }
        let size = child.sizeThatFits(ProposedViewSize(width: bounds.width, height: nil))
        child.place(at: CGPoint(x: bounds.minX, y: top ? bounds.minY : bounds.midY),
                    anchor: top ? .topLeading : .leading,
                    proposal: ProposedViewSize(width: bounds.width, height: size.height))
    }

    static func snap(_ h: CGFloat) -> CGFloat {
        guard h > 0.5 else { return 0 }
        return max(1, ((h - 3) / cell).rounded(.up)) * cell
    }
}

/// Прокрутка листа, найденная по месту (P457).
final class SheetScroller {
    weak var view: UIScrollView?
    /// Кто записал прокрутку последним: у собранного позже номер больше.
    private(set) var by = 0
    /// Прокрутка нашлась или сменилась.
    var changed: (() -> Void)?

    fileprivate func found(_ scroll: UIScrollView, by finder: Int) {
        guard finder >= by else { return }
        by = finder
        guard view !== scroll else { return }
        view = scroll
        changed?()
    }

    /// Страница собирается заново: прежняя прокрутка больше не своя, даже
    /// если её вид ещё гаснет на экране (P1449).
    func drop() {
        by += 1
        view = nil
    }
}

/// Место, на котором стоит открытая запись (P1446, автор: «при повороте
/// меняется только расположение, но не место, на котором открыты экраны»).
/// iPad повернули — страница собирается заново, строки в ней переносятся
/// иначе, и прежний сдвиг показал бы другое. Поэтому помнится само место:
/// какой по счёту текст у верха экрана и какая его доля уже ушла за верх.
final class SheetPlace {
    private struct Spot {
        let stamp: String
        /// Который из текстов страницы и сколько их всего; −1 — текстов нет.
        let index: Int
        let count: Int
        /// Доля текста за верхом экрана; без текстов — доля всей прокрутки.
        let share: CGFloat
    }
    private static var last: Spot?
    private static var held: Spot?
    private static var heldAt: CFTimeInterval = 0

    private var stirred: CFTimeInterval = 0
    private var waits = false
    /// Страница сама встаёт на место — это не выбор человека.
    private var landing = false

    /// Экран сейчас сменит размер — запомнить место до него.
    static func hold() {
        let now = CACurrentMediaTime()
        guard now - heldAt > 0.6 else { return }
        heldAt = now
        held = last
    }

    /// Страницу листают: встанет — снять место.
    func stir(_ box: SheetScroller, _ stamp: String) {
        stirred = CACurrentMediaTime()
        guard !waits, !landing else { return }
        waits = true
        soon(box, stamp)
    }

    private func soon(_ box: SheetScroller, _ stamp: String) {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { [weak self] in
            guard let self else { return }
            if CACurrentMediaTime() - self.stirred < 0.14 { return self.soon(box, stamp) }
            self.waits = false
            guard !self.landing, let view = box.view else { return }
            Self.last = Self.spot(view, stamp)
        }
    }

    /// Страница собрана заново — на прежнее место. Высота текстов известна
    /// не с первого кадра: место уточняется, пока лист не тронули.
    /// Просто открыли день — помнить пока нечего.
    func opened(_ box: SheetScroller, _ stamp: String) {
        let spot = Self.held.flatMap { $0.stamp == stamp ? $0 : nil }
        Self.held = nil
        Self.heldAt = 0
        Self.last = spot
        guard let spot else { return }
        landing = true
        step(box, spot, left: 6, after: 0.02)
    }

    private func step(_ box: SheetScroller, _ spot: Spot, left: Int, after: Double) {
        DispatchQueue.main.asyncAfter(deadline: .now() + after) { [weak self] in
            guard let self else { return }
            let touched = box.view.map { $0.isTracking || $0.isDecelerating } ?? false
            guard left > 0, !touched else {
                self.landing = false
                return
            }
            if let view = box.view, let y = Self.offset(view, spot), abs(view.contentOffset.y - y) > 0.5 {
                view.contentOffset.y = y
            }
            self.step(box, spot, left: left - 1, after: 0.06)
        }
    }

    /// Тексты страницы сверху вниз — их рамки в самой странице.
    private static func texts(_ view: UIScrollView) -> [CGRect] {
        var found: [CGRect] = []
        var stack: [UIView] = view.subviews
        while let v = stack.popLast() {
            if v is UITextView {
                let frame = v.convert(v.bounds, to: view)
                if !v.isHidden, frame.height > 1 { found.append(frame) }
                continue
            }
            stack.append(contentsOf: v.subviews)
        }
        return found.sorted { $0.minY < $1.minY }
    }

    private static func most(_ view: UIScrollView) -> CGFloat {
        max(0, view.contentSize.height + view.adjustedContentInset.bottom - view.bounds.height)
    }

    private static func spot(_ view: UIScrollView, _ stamp: String) -> Spot? {
        let y = view.contentOffset.y
        guard y > 1 else { return nil }
        let all = texts(view)
        if let i = all.firstIndex(where: { $0.maxY > y }) {
            return Spot(stamp: stamp, index: i, count: all.count, share: (y - all[i].minY) / all[i].height)
        }
        let end = most(view)
        return end > 1 ? Spot(stamp: stamp, index: -1, count: all.count, share: y / end) : nil
    }

    private static func offset(_ view: UIScrollView, _ spot: Spot) -> CGFloat? {
        let end = most(view)
        guard end > 1 else { return nil }
        if spot.index < 0 { return min(end, max(0, spot.share * end)) }
        let all = texts(view)
        guard all.count == spot.count, all.indices.contains(spot.index) else { return nil }
        return min(end, max(0, all[spot.index].minY + spot.share * all[spot.index].height))
    }
}

/// Выключает у прокрутки, в которой стоит, оттяжку за край (P445) и
/// запоминает её (P457). Ею же пользуется лента картотеки (P777): её
/// прокрутку ведут вместе с днём.
struct NoBounce: UIViewRepresentable {
    let box: SheetScroller
    var pull: EdgePull? = nil

    func makeUIView(context: Context) -> Finder {
        let finder = Finder()
        finder.box = box
        finder.pull = pull
        return finder
    }
    func updateUIView(_ view: Finder, context: Context) {
        view.box = box
        view.pull = pull
        view.apply()
    }

    final class Finder: UIView {
        private static var made = 0
        /// Прежняя страница, уходя с экрана, не возвращает на своё место
        /// свою прокрутку, если новая уже записала свою (P1449).
        private let born: Int = {
            Finder.made += 1
            return Finder.made
        }()
        var box: SheetScroller?
        var pull: EdgePull?

        override func didMoveToWindow() {
            super.didMoveToWindow()
            apply()
        }

        /// Стоит внутри листа — первая прокрутка выше по цепочке и есть
        /// прокрутка страницы.
        func apply() {
            DispatchQueue.main.async { [weak self] in
                var node: UIView? = self?.superview
                while let here = node {
                    if let scroll = here as? UIScrollView {
                        scroll.bounces = false
                        // Движение вверх-вниз лист берёт себе, даже когда
                        // весь помещается на экране (P888, автор: «смахиваешь
                        // будущую карточку вверх, палец чуть ушёл вправо — и
                        // открывается карта»): прежде такому листу нечего
                        // было прокручивать, он движение не брал, и его
                        // забирало листание разделов вбок. Оттяжки нет — её
                        // держит `bounces`.
                        scroll.alwaysBounceVertical = true
                        if let self { self.box?.found(scroll, by: self.born) }
                        self?.pull?.attach(to: scroll)
                        return
                    }
                    node = here.superview
                }
            }
        }
    }
}

/// Записывает, где на экране заголовок «Дневник» (P623): по нему плану видно,
/// что снимок отпустили над дневником.
private struct DiaryTopMark: View {
    var body: some View {
        // Без пересчёта на каждом кадре свайпа вбок (P833).
        Color.clear
            .trackFrame(appear: { PlanZones.diaryTop = $0.minY },
                        change: { PlanZones.diaryTop = $0.minY },
                        gone: { PlanZones.diaryTop = nil })
    }
}

/// Тяга листа дальше его края (P769, P772): страница в самом верху, а палец
/// тянет ещё вниз — или в самом низу и тянет вверх. Прокрутка листа не
/// оттягивается (P445): за пальцем едет весь день вместе с прилепленной к
/// нему картотекой (`progress`); на пороге — толчок в руку; отпустили за
/// порогом — картотека доезжает, иначе всё мягко возвращается.
///
/// Свой распознаватель рядом с прокруткой листа: прокрутке он не мешает и
/// касаний не забирает. Вбок не срабатывает — там свайп разделов (P778).
final class EdgePull: NSObject, ObservableObject, UIGestureRecognizerDelegate {
    /// Сколько точек протянуть за край, чтобы открыть картотеку.
    /// Туже прежних 90 (P797: «слишком легко преодолевается»).
    static let threshold: CGFloat = 150

    /// Лист идёт за пальцем с лёгким сопротивлением, без излома (P1303,
    /// автор по 425: «напряжение… дискретность»; вместо «вдвое медленнее до
    /// порога, вровень после» P779, P1074 — в миг порога лист разом
    /// ускорялся вдвое). Доля хода растёт плавно от 0,7 у края до 1 на
    /// пороге и дальше остаётся 1: скорость листа нигде не скачет. На
    /// пороге — толчок в руку.
    static func resisted(_ over: CGFloat) -> CGFloat {
        guard over > 0 else { return 0 }
        guard over < threshold else { return threshold * 0.85 + (over - threshold) }
        let u = over / threshold
        return 0.7 * over + 0.3 * threshold * (u * u * u - u * u * u * u / 2)
    }

    /// Куда палец «докинул» бы лист по инерции (P1303): как у Apple —
    /// скорость × 0,099 (`UIScrollView.DecelerationRate.fast`).
    static func projected(_ speed: CGFloat) -> CGFloat {
        max(0, speed) / 1000 * 0.99 / (1 - 0.99)
    }

    /// Короткое быстрое смахивание тоже закрывает (P1074): решает не
    /// скорость сама по себе, а куда лист долетел бы (P1303) — протянули
    /// хотя бы на столько, и с инерцией выходит за порог.
    static let flickReach: CGFloat = 24

    /// 1 — тянут вниз за верх, -1 — вверх за низ, 0 — не тянут.
    private var dir = 0

    var enabled = true
    var commit: ((Int) -> Void)?
    var progress: ((CGFloat, Int) -> Void)?

    /// Лист, который тянут, — вся его страница: её снимок и летит (P1468).
    private(set) static weak var page: UIView?
    /// С какой скоростью лист отпустили: точек в секунду, вниз — больше нуля.
    private(set) static var speed: CGFloat = 0

    private static func page(of view: UIView) -> UIView? {
        var node: UIView? = view
        while let here = node {
            if here.next is UIPageViewController { return here }
            node = here.superview
        }
        return nil
    }

    private weak var scroll: UIScrollView?
    private weak var recognizer: UIPanGestureRecognizer?
    /// Где был палец, когда лист упёрся в край.
    private var anchor: CGFloat?
    private var last: CGFloat = 0
    private var armed = false
    /// Отказ уже записан в след за это касание.
    private var blockedNoted = false
    /// Касание началось, пока на листе писали.
    private var typingAtStart = false

    /// Ждёт ли букв какое-нибудь поле внутри листа.
    private static func typing(in view: UIView) -> Bool {
        if view.isFirstResponder { return true }
        return view.subviews.contains { typing(in: $0) }
    }

    func attach(to view: UIScrollView) {
        guard scroll !== view else { return }
        if let old = recognizer { old.view?.removeGestureRecognizer(old) }
        let pan = UIPanGestureRecognizer(target: self, action: #selector(moved(_:)))
        pan.delegate = self
        pan.cancelsTouchesInView = false
        pan.delaysTouchesBegan = false
        pan.delaysTouchesEnded = false
        view.addGestureRecognizer(pan)
        scroll = view
        recognizer = pan
    }

    func gestureRecognizer(_ g: UIGestureRecognizer,
                           shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool { true }

    @objc private func moved(_ pan: UIPanGestureRecognizer) {
        guard let view = scroll else { return }
        // Мерить по окну: сам лист едет за пальцем (P772), и в его
        // собственных точках палец почти стоял бы на месте.
        let t = pan.translation(in: view.window ?? view)
        switch pan.state {
        case .began:
            reset()
            blockedNoted = false
            // Касание началось, пока пишут, — оно убирает клавиатуру, лист
            // не тянет до конца касания (P897: длинным движением вниз
            // клавиатура уходила, и то же движение закрывало карточку).
            typingAtStart = !enabled || Self.typing(in: view)
            last = t.y
        case .changed:
            // Вложение несут пальцем — лист держат на месте (`holdPage`), и
            // за край он не тянется (P958, автор к 293: снимок с нижней
            // строки, поднятый вверх, на полпути тащил за собой весь лист —
            // ход пальца вверх у низа листа был и тягой в картотеку).
            guard view.isScrollEnabled else {
                if anchor == nil, !blockedNoted {
                    blockedNoted = true
                    Trace.note("тяга: несут вложение — лист не тянется")
                }
                reset()
                return
            }
            // Пока пишут, лист за край не тянется. Пишут — это поле на листе
            // правда ждёт букв, а не только запомненная высота клавиатуры
            // (P894, автор по 278: «сделал пометки и не могу закрыть
            // свайпом»; высота могла остаться от ушедшей клавиатуры).
            guard !typingAtStart, enabled || !Self.typing(in: view) else {
                if anchor == nil, !blockedNoted {
                    blockedNoted = true
                    Trace.note("тяга: на листе пишут — лист не тянется")
                }
                reset()
                return
            }
            let inset = view.adjustedContentInset
            let top = view.contentOffset.y <= -inset.top + 0.5
            let bottom = view.contentOffset.y >= view.contentSize.height - view.bounds.height + inset.bottom - 0.5
            if anchor == nil {
                // Вбок — это свайп разделов, не тяга.
                if abs(t.x) > abs(t.y) { last = t.y; return }
                if top && t.y > last {
                    anchor = last; dir = 1
                } else if bottom && t.y < last {
                    anchor = last; dir = -1
                }
            }
            last = t.y
            guard let start = anchor else { return }
            let now = (t.y - start) * CGFloat(dir)
            if now <= 0 { reset(); return }
            Self.page = Self.page(of: view)
            progress?(Self.resisted(now), dir)
            let over = now >= Self.threshold
            // Толчок в руку — «отпустишь, и закроется»; закрывается по
            // отпусканию (P1327, как у Apple; отменяет закрытие в миг порога
            // P907): пока палец на экране, можно передумать.
            if over && !armed { Feel.light() }
            armed = over
        case .ended:
            // Решает, куда лист долетел бы по инерции (P1303, P1327), — в обе
            // стороны: за порогом, но палец бросил лист назад — лист
            // возвращается; не дотянули, но толкнули — закрывается.
            var go = 0
            Self.speed = pan.velocity(in: view.window ?? view).y
            if let start = anchor, dir != 0 {
                let reach = (t.y - start) * CGFloat(dir)
                let speed = pan.velocity(in: view.window ?? view).y * CGFloat(dir)
                let lands = reach + (speed >= 0 ? Self.projected(speed) : -Self.projected(-speed))
                if reach >= Self.flickReach, lands >= Self.threshold {
                    if !armed { Feel.light() }
                    go = dir
                }
                // След отпускания (P1404): почему лист закрылся или вернулся.
                Trace.note(String(format: "тяга: отпустили %@ — прошли %.0f, долетит %.0f, порог %.0f — %@",
                                  dir > 0 ? "вниз" : "вверх", reach, lands, Self.threshold,
                                  go != 0 ? "закрыть" : "назад"))
            } else if !typingAtStart {
                Trace.note(String(format: "тяга: отпустили без тяги — край %@, сдвиг %.0f",
                                  view.contentOffset.y <= -view.adjustedContentInset.top + 0.5 ? "верх" : "не верх",
                                  t.y))
            }
            if go != 0 {
                reset(quiet: true)
                commit?(go)
            } else {
                reset()
            }
        default:
            if anchor != nil { Trace.note("тяга: касание прервано (\(pan.state.rawValue)) — лист назад") }
            reset()
        }
    }

    /// `quiet` — картотека доезжает сама, возвращать ничего не нужно.
    private func reset(quiet: Bool = false) {
        let pulling = anchor != nil
        anchor = nil
        armed = false
        dir = 0
        if pulling && !quiet { progress?(0, 0) }
    }
}
