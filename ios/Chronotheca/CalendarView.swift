import SwiftUI
import UIKit

/// Календарь: год и месяц. «Список» перешёл в картотеку будущего (P773).
///
/// Первое касание даты разворачивает дела этого дня, второе открывает день.
/// Так можно заглянуть в дату, не теряя места, где стоишь.
struct CalendarView: View {

    /// Где стоит календарь (P1254): во весь экран (телефон, iPad стоя);
    /// большой частью трёх частей iPad — сетка по центру, дела под ней
    /// (P1409, вместо дел справа P1214); маленькой частью слева внизу —
    /// месяц и дела выбранного дня строками.
    enum Mode { case plain, wide, small }

    var mode: Mode = .plain

    enum Kind: String, CaseIterable, Identifiable {
        case year = "Год", month = "Месяц"
        var id: String { rawValue }
        /// Название на языке приложения; `rawValue` хранится в настройках
        /// и не меняется (P355).
        var title: String {
            switch self {
            case .year: return T("Год", "Year")
            case .month: return T("Месяц", "Month")
            }
        }
    }

    @EnvironmentObject private var store: DayStore
    @EnvironmentObject private var archive: Archive
    @EnvironmentObject private var vault: Vault
    @EnvironmentObject private var shell: Shell
    /// Высота нижней строки под календарём (P1130): стол и дела дня уходят
    /// под кальку. Читается здесь: внутрь рамки `PageHost` окружение не идёт.
    @Environment(\.barBelow) private var below

    /// Вид запоминается между заходами. Оставленный прежде «Список» (его
    /// больше нет, P773) открывается «Месяцем».
    @AppStorage("calendar.kind") private var stored = Kind.month.rawValue
    private var kind: Kind { Kind(rawValue: stored) ?? .month }
    @State private var shown: Date = CalendarView.previewStart ?? DayStore.today()
    /// Для снимков CI (P723): месяц недельной давности — в первые дни
    /// месяца на снимке иначе не было бы прошедших дней. Календарь собран
    /// заранее, поэтому месяц ставится, когда его открывают.
    static var previewStart: Date?
    @State private var selected: String? = Vault.stamp(DayStore.today())
    /// Месяц или год, что стоит вверху ленты календаря (P784): по нему
    /// название в шапке, его ставят стрелки и «домой».
    @State private var top: Date?
    /// Вид сменили, лента собирается заново (P840): пока она не встала на
    /// нужный месяц (год), её промежуточные остановки — не выбор человека.
    @State private var switching = false
    /// «Месяц»: просьба полосе перевернуть месяц — от стрелок и «домой»
    /// (P1071). Сама полоса со своим ходом — `MonthPager`.
    @State private var turnAsk = TurnAsk(id: 0, step: 0)
    /// Где полоса «Месяца» сейчас (P1424): за ней едет листок дел. Здесь —
    /// только ссылка: за ходом следит один листок, а не весь календарь.
    @State private var move = MonthMove()
    /// Размер числа в месяцах «Года»: 14 точек, лёжа на iPad — по высоте
    /// экрана (P1228).
    @State private var yearDot: CGFloat = 14

    /// Ширина колонки календаря на широком iPad — шапка и переключатель
    /// той же ширины (P1228); иначе — во всю ширину.
    private var column: CGFloat? {
        mode == .wide && shell.calendarColumn > 0 ? shell.calendarColumn : nil
    }

    private var cal: Calendar { Prefs.calendar }

    var body: some View {
        VStack(spacing: 0) {
            // Заголовок «Календарь» заменён на название месяца/года и
            // стрелки — тем же местом, что строка поиска на карте и на
            // экране «Поиск» (P334).
            nav(for: shown)
                .modifier(CalendarColumn(width: column))

            // Маленькой частью (P1254) — без переключателя: только месяц.
            if mode != .small {
                HStack(spacing: 6) {
                    ForEach(Kind.allCases) { k in
                        Button { choose(k) } label: {
                            Text(k.title)
                                .font(Look.sans(13))
                                .foregroundStyle(kind == k ? Look.planBg : Look.inkSoft)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 6)
                                .background(kind == k ? Look.accent : .clear,
                                            in: RoundedRectangle(cornerRadius: 8))
                                .overlay(RoundedRectangle(cornerRadius: 8)
                                    .strokeBorder(kind == k ? Look.accent : Look.rule))
                        }
                        .accessibilityHint(kind == k ? homeHint(k) : "")
                        .accessibilityIdentifier("kind.\(k.rawValue)")
                    }
                }
                .padding(.horizontal, 12)
                .padding(.top, 12)
                .padding(.bottom, 10)
                // Переключатель — шириной с календарь, а не с окно (P1228).
                .modifier(CalendarColumn(width: column))
            }

            // Месяцы или годы — одной лентой сверху вниз (P784, вместо
            // листания вбок): вбок — свайп между разделами.
            PageHost {
                stream
                    .environmentObject(store)
                    .environmentObject(archive)
                    .environmentObject(shell)
            }
        }
        .onAppear {
            DayEvents.forgetCache()
            if top == nil { top = period(shown) }
            if mode == .small { selected = Vault.stamp(store.date) }
        }
        .onChange(of: shell.screen) { _, now in
            guard now == .calendar, let start = CalendarView.previewStart else { return }
            CalendarView.previewStart = nil
            shown = start
            top = period(start)
        }
        // Сменили вид — лента встаёт на тот же месяц или его год.
        .onChange(of: stored) { _, _ in
            // Месяц и год — те, что были до смены вида (P840): лента, собранная
            // заново, вставала по прежнему сдвигу на чужой месяц и успевала его
            // запомнить — «Месяц» открывался не тем месяцем и годом.
            stay()
        }
        // Маленький календарь отмечает день, открытый на большом экране
        // (P1439, автор: «открываю лист какого-то дня в картотеке —
        // автоматически в маленьком экране на календаре отмечается этот день»).
        // Календарь стал маленьким, а день уже открыт, — отмечает его тоже:
        // iPad повернули или экраны поменялись местами (P1442). Листали
        // большой к другому месяцу — он там и останется.
        .onChange(of: mode) { _, now in
            guard now == .small else { return }
            let day = period(store.date)
            guard period(shown) == day || period(shown) == period(DayStore.today()) else { return }
            selected = Vault.stamp(store.date)
            if period(shown) != day {
                shown = day
                top = day
            }
        }
        .onChange(of: store.date) { _, date in
            guard mode == .small else { return }
            withAnimation(.easeOut(duration: Motion.change)) { selected = Vault.stamp(date) }
            let steps = periods(to: date)
            if steps != 0 { lead(to: date, steps: steps) }
        }
        // Просьба из меню календаря: та же дорога домой, что у кнопки вида.
        .onChange(of: shell.calendarHome) { _, want in
            guard want else { return }
            shell.calendarHome = false
            // Домой — и на сегодняшний день (P576: второе нажатие на
            // «Календарь»).
            selected = Vault.stamp(DayStore.today())
            goHome(asked: true)
        }
    }

    /// Лента встаёт на тот же месяц или год: сменили вид или повернули iPad.
    private func stay() {
        let keep = shown
        switching = true
        top = period(keep)
        // Ещё раз, когда лента уже собрана заново из месяцев (лет) (P822).
        DispatchQueue.main.async {
            shown = keep
            top = period(keep)
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) {
                shown = keep
                switching = false
            }
        }
    }

    /// Календарь (P784): «Месяц» — полоса с сеткой и ниже дела выбранного
    /// дня (P1067, P1068); «Год» — лента годов друг под другом, двадцать
    /// назад и пять вперёд. Что стоит — то в шапке.
    private var stream: some View {
        GeometryReader { geo in
            // «Месяц» (P1067, автор по записи экрана: «следующие месяцы
            // появляются щелчком, скачком, будто подскакивают снизу»):
            // листается только полоса высотой с сетку месяца — месяцы лежат
            // вплотную, и следующий въезжает сразу за текущим. Прежде страница
            // была во весь экран: под сеткой — пустой низ, и при ходе вниз
            // сначала въезжала пустота, а сетка нового месяца появлялась
            // наверху в самом конце хода. Список дел выбранного дня — ниже
            // полосы, на месте. «Год» — по-прежнему страницей на экран.
            // Лёжа сетка на десятую меньше, чем влезает по высоте (P1221,
            // автор по 406: «слишком большой отсек для месяца»).
            // Лёжа — чуть крупнее, почти по высоте (P1252, автор по 412:
            // «в горизонтальном положении чуть больше места для календаря»;
            // прежде на десятую меньше, P1221). Стоя на iPad — та же доля,
            // что лёжа: полоса месяца чуть больше половины высоты, сетка по
            // ней, по середине (P1252: «в вертикальном календарь слишком
            // большой, как детская игрушка»). Телефон — во всю ширину.
            // Большой частью трёх частей iPad лёжа — так же, как стоя: сетка
            // по центру, дела под ней (P1409, автор по 465: «календарь по
            // центру, а плашку — внизу, как было раньше»; вместо дел справа
            // P1214).
            let upright = Self.pad && mode != .small && kind == .month
            // Маленькой частью (P1254) — месяц целиком по высоте части.
            let small = mode == .small && kind == .month
            let gridWidth = upright
                // Стоя — крупнее (P1276, автор по 418: «можно позволить себе
                // сделать его чуть больше»; прежде 0,56 высоты).
                // Лёжа — почти как прежде, когда дела стояли справа (P1411,
                // автор по 467: «календарь в полтора раза меньше, чем был»;
                // 0,64 высоты, как стоя, — P1409): 0,85 высоты, дела под
                // сеткой — невысоким листком, дальше прокруткой.
                ? min(geo.size.width, widthFitting(height: geo.size.height * (mode == .wide ? 0.85 : 0.64)))
                : small ? min(geo.size.width, smallWidth(height: geo.size.height - 4 - Self.smallList))
                : geo.size.width
            // Маленький — полоса ровно по сетке, под ней дела (P1266).
            let strip = small ? min(geo.size.height, Self.smallStrip(width: gridWidth))
                : kind == .month ? min(geo.size.height, monthHeight(width: gridWidth)) : geo.size.height
            // «Год» лёжа (P1228, автор: «слишком большие плашки месяцев и
            // слишком маленькие цифры»): четыре месяца в ряд, три ряда, и
            // цифры — такие, чтобы год влез по высоте; плашки — по цифрам.
            let cell = mode == .wide ? yearCell(height: geo.size.height - below, width: geo.size.width) : 14
            let yearWidth = mode == .wide ? Self.yearWidth(cell: cell) : geo.size.width
            // Колонка календаря — по центру: по ней шапка и переключатель.
            let wideColumn = mode == .wide ? (kind == .month ? gridWidth + 24 : yearWidth) : 0
            VStack(spacing: 0) {
                if kind == .month {
                    monthPager(height: strip)
                        .frame(width: gridWidth)
                        .frame(maxWidth: .infinity, alignment: .center)
                } else {
                    years.frame(width: yearWidth, height: strip)
                        .frame(maxWidth: .infinity, alignment: .center)
                }
                if kind == .month {
                    // Без черты над делами (P1402): границу держит листок.
                    Color.clear.frame(height: small ? 5 : 8)
                    // Дела дня — своей прокруткой в остатке экрана (P792).
                    // До низа экрана, под кальку (P1130): в покое конец
                    // списка — над ней, при прокрутке он уходит под неё.
                    // Листок — своего месяца (P1424, автор по 478: «когда
                    // листаешь, дни залезают под плашку с делами»): едет
                    // вместе с ним и тает с первых точек хода; прежде стоял
                    // на месте, и чужой месяц проезжал под ним.
                    // Маленький календарь iPad — тот же листок с корешком
                    // (P1431): дела — по одной строке (P1266), без выбора —
                    // сегодняшние; лишние — прокруткой.
                    // Листок есть всегда (P1438): у соседних месяцев — свои,
                    // пустые, и въезжают вместе с ними.
                    let home = listMonth
                    ZStack(alignment: .top) {
                        ForEach(sheetMonths, id: \.self) { month in
                            ScrollView {
                                // По ширине сетки (P1411): корешок листка
                                // стоит под столбцом своего дня.
                                CalendarDayList(stamp: month == home
                                                ? selected ?? (small ? Vault.stamp(DayStore.today()) : nil) : nil,
                                                open: open, compact: small,
                                                cell: (gridWidth - 6 - 6) / 7, names: header)
                                    .frame(width: gridWidth)
                                    .frame(maxWidth: .infinity)
                                    .padding(.bottom, small ? 12 : 12 + below)
                            }
                            .scrollBounceBehavior(.basedOnSize)
                            .modifier(SheetRide(move: move, home: month, shown: period(shown),
                                                height: strip, cal: cal))
                            // Листок — вплотную под последней неделей (P1407,
                            // автор: «сразу видеть две области»): полоса держит
                            // шесть недель, у месяца в пять — лист встаёт на
                            // место пустой недели.
                            .padding(.top, -lift(month, width: gridWidth, small: small))
                        }
                    }
                    .frame(maxHeight: .infinity, alignment: .top)
                    .padding(.bottom, small ? 0 : -below)
                }
            }
            // Ширина колонки — корню, под место дел справа (P1228); цифры
            // «Года» — плашкам месяцев.
            .onChange(of: wideColumn, initial: true) { _, w in
                if shell.calendarColumn != w { shell.calendarColumn = w }
            }
            .onChange(of: cell, initial: true) { _, c in
                if yearDot != c { yearDot = c }
            }
            // Экран другого размера (повернули iPad) — страница года другой
            // высоты, и лента вставала бы между годами (P1446).
            .onChange(of: geo.size) { _, _ in
                if kind == .year { stay() }
            }
        }
        // Тот же тёплый стол, что под поиском (P755) — и под калькой до
        // низа экрана (P1130): прежде он кончался по верху прежней нижней
        // строки, ниже был другой цвет и черта у левого края.
        .background(alignment: .top) { Desk().padding(.bottom, -below) }
    }

    /// Ширина сетки, при которой полоса «Месяца» — высотой `height`
    /// (обратное `monthHeight`, P1214).
    private static let pad = UIDevice.current.userInterfaceIdiom == .pad

    private func widthFitting(height: CGFloat) -> CGFloat {
        let words: CGFloat = 70 * Look.grow
        return max(280, (height - 10 - words - 6) / 6 * 7 + 12)
    }

    /// Высота маленького календаря в трёх частях (P1260, автор: «клетки не
    /// должны быть меньше телефонных»): шапка со стрелками (54), строка дней
    /// недели, шесть недель клеток во всю ширину колонки и воздух над полосой
    /// «домой». По ней корень отмеряет календарю низ колонки, карте — остальное.
    /// Под сеткой — дела дня в три строки (P1266): шапка в одну строку
    /// (P1265) и отсек выше на 7 мм.
    static func smallHeight(width: CGFloat) -> CGFloat {
        (54 + smallStrip(width: width) + smallList + 16).rounded(.up)
    }

    /// Полоса маленького месяца — ровно по сетке: строка дней недели и
    /// шесть недель клеток (`monthGrid`: поля по 3 точки, промежуток в точку).
    static func smallStrip(width: CGFloat) -> CGFloat {
        let cell = (width - 6 - 6) / 7
        return (20 * Look.grow + cell * 6 + 6 + 6).rounded(.up)
    }

    /// Место под дела в маленьком календаре: три строки (P1266) и корешок
    /// листка над ними (P1431).
    static var smallList: CGFloat { 8 + 3 * 20 * Look.grow + CalendarDayList.tabHeight }

    /// Маленький календарь в трёх частях (P1259): строка дней недели без
    /// сводки под сеткой — шесть недель влезают в окно под картой.
    private func smallWidth(height: CGFloat) -> CGFloat {
        let words: CGFloat = 34 * Look.grow
        return max(200, (height - 10 - words - 6) / 6 * 7 + 12)
    }

    /// Число в месяце «Года» лёжа (P1228): три ряда по четыре месяца
    /// влезают по высоте; не шире, чем позволяет окно. Плашка месяца:
    /// поля 6 + название 16 + промежуток 4 + шесть недель + поля 6.
    private func yearCell(height: CGFloat, width: CGFloat) -> CGFloat {
        let byHeight = (height - 4 - 6 - 20 - 2 * 16 - 3 * (6 + 16 + 4 + 10 + 6)) / 18
        let byWidth = (width - 154) / 28
        return min(26, max(14, min(byHeight, byWidth))).rounded(.down)
    }

    /// Ширина колонки «Года» лёжа: четыре плашки по семь чисел и поля.
    private static func yearWidth(cell: CGFloat) -> CGFloat {
        4 * (7 * cell + 6 * 2 + 12) + 3 * 10 + 28
    }

    /// Насколько поднять дела под сеткой (P1407): пустые недели полосы и
    /// запас под строкой дней недели сверх её самой.
    /// Корешок листка — в нескольких точках под сеткой (P1424).
    /// У маленького полоса ровно по сетке — запаса под строкой нет (P1431).
    private func lift(_ month: Date, width: CGFloat, small: Bool) -> CGFloat {
        let cell = (width - 6 - 6) / 7
        let count = MonthGrid.cells(of: month, calendar: cal, firstWeekday: cal.firstWeekday).count
        let rows = (count + 6) / 7
        let spare = small ? 0 : max(0, 58 * Look.grow - 3)
        return CGFloat(max(0, 6 - rows)) * (cell + 1) + spare
    }

    /// Высота полосы «Месяца»: шесть недель квадратных клеток, строка дней
    /// недели и сводка — у всех месяцев одна, лента не дёргается (P792).
    private func monthHeight(width: CGFloat) -> CGFloat {
        let cell = (width - 6 - 6) / 7
        let words: CGFloat = 70 * Look.grow
        return 10 + words + cell * 6 + 6
    }

    /// «Месяц» листается своим ходом (P1068) — в отдельной полосе
    /// (`MonthPager`, P1071): календарь лежит в рамке, которая при каждой
    /// правке подменяет своё содержимое целиком, и ход, заведённый снаружи,
    /// в ней не играл — месяц менялся скачком, снимки клеток слетали.
    private func monthPager(height h: CGFloat) -> some View {
        MonthPager(shown: $shown, move: move, ask: turnAsk, height: h,
                   token: "\(selected ?? "")|\(archive.revision)|\(Vault.stamp(DayStore.today()))|\(Look.grow)|\(UserDefaults.standard.string(forKey: Prefs.calendarTint) ?? "")|\(UserDefaults.standard.bool(forKey: Prefs.plainPast))",
                   period: { period($0) }, shift: { shift($0, by: $1) },
                   grid: { AnyView(monthGrid(of: $0)) })
            // Три месяца клеток со снимками — не перерисовывать от каждой
            // правки экрана (смена раздела, картотека): только когда
            // поменялось то, что в них видно (P1071; на 358 смена раздела
            // показывала первый кадр через 0,3–0,4 с, на 334 — через 0,07).
            .equatable()
    }

    /// Перевернуть «Месяц» стрелкой или «домой».
    private func turn(by step: Int) {
        turnAsk = TurnAsk(id: turnAsk.id + 1, step: step)
    }

    private var years: some View {
        let list = periods()
        return ScrollView {
            LazyVStack(spacing: 0) {
                ForEach(list, id: \.self) { p in
                    section(p)
                }
            }
            .scrollTargetLayout()
        }
        // Один месяц (год) на экран (P792): лента встаёт страницами, не
        // останавливается посередине между двумя месяцами.
        .scrollTargetBehavior(.paging)
        .scrollPosition(id: $top, anchor: .top)
        // Сменился месяц — толчок в руку (P792); шапка меняется, когда
        // лента встала (P800: менялась на ходу, и месяц прыгал на строки).
        .modifier(PageWatch(at: $top) { now in
            guard !switching else { return }
            let keep = keepMonth(now)
            if shown != keep { shown = keep }
        })
    }

    /// Встал год — месяц остаётся прежним (P822): прежде `shown` становился
    /// 1 января этого года, и «Месяц» открывался январём — так год, долистанный
    /// до 2020-го, ставил и месяц на январь 2020-го (проверка движения P821).
    private func keepMonth(_ landed: Date) -> Date {
        guard kind == .year else { return landed }
        let month = cal.component(.month, from: shown)
        return cal.date(from: DateComponents(year: cal.component(.year, from: landed),
                                             month: month, day: 1)) ?? landed
    }

    /// Начала лет ленты «Года» — от нынешнего, двадцать назад и пять вперёд.
    private func periods() -> [Date] {
        let home = period(DayStore.today())
        return (-20...5).compactMap { cal.date(byAdding: .year, value: $0, to: home) }
    }

    /// Один год ленты — ровно на экран (P792). «Месяц» листается своей
    /// полосой (`MonthPager`, P1068), лента — только у «Года» (расчистка
    /// P1075). Высота у всех страниц одна, и ленте не приходится угадывать
    /// её на ходу — не дёргается. Своего названия у страницы нет (P1007):
    /// год уже написан в шапке со стрелками.
    private func section(_ p: Date) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Color.clear.frame(height: 4)
            yearGrid(of: p)
            Spacer(minLength: 0)
        }
        .containerRelativeFrame(.vertical, alignment: .top)
        .clipped()
    }

    /// Месяцы, чьи листки сейчас нужны: тот, что на экране, и соседние (P1438).
    private var sheetMonths: [Date] {
        (-1...1).compactMap { cal.date(byAdding: .month, value: $0, to: period(shown)) }
    }

    /// Чьи дела на листке — месяц выбранного дня; ничего не выбрано — нынешний.
    private var listMonth: Date {
        period(selected.flatMap { Vault.date(from: $0) } ?? DayStore.today())
    }

    /// Кнопка вида работает дважды. Первое нажатие переключает вид. Нажатие
    /// на уже выбранный вид возвращает в сегодняшний месяц или год: та же
    /// кнопка, которой человек сюда пришёл, уводит его обратно домой. Долгое
    /// нажатие на стрелке делает то же самое, но о нём нужно знать заранее,
    /// а по названию вида понятно и без подсказки (решение P135).
    private func choose(_ k: Kind) {
        guard kind == k else { stored = k.rawValue; return }
        goHome()
    }

    /// Вернуться к нынешнему месяцу или году — лента едет к нему (P784).
    private func goHome(asked: Bool = false) {
        let steps = periods(to: DayStore.today())
        // Мы и так дома — двигать нечего: ничто не должно шевелиться зря.
        // Но если просили из меню, молчать нельзя: человек решит, что
        // кнопка не сработала.
        guard steps != 0 else {
            if asked {
                shell.say(kind == .year ? T("Это и есть нынешний год", "This is the current year")
                                        : T("Это и есть нынешний месяц", "This is the current month"))
            }
            return
        }
        lead(to: DayStore.today(), steps: steps)
        shell.say(kind == .year ? T("Вернулись на этот год", "Back to this year")
                                : T("Вернулись на этот месяц", "Back to this month"))
    }

    /// Сколько месяцев (лет) от того, что стоит, до этого дня.
    private func periods(to date: Date) -> Int {
        let unit: Calendar.Component = kind == .year ? .year : .month
        let c = cal.dateComponents([unit], from: period(shown), to: period(date))
        return (kind == .year ? c.year : c.month) ?? 0
    }

    private func lead(to date: Date, steps: Int) {
        if kind == .month {
            // Дальний месяц — полоса сперва без хода ставит соседа, потом
            // один ход: траектория та же, что у пальца (P1068).
            turn(by: steps)
        } else {
            withAnimation(.easeInOut(duration: Motion.big)) { top = period(date) }
        }
    }

    private func homeHint(_ k: Kind) -> String {
        k == .year ? T("Нажмите ещё раз, чтобы вернуться на этот год", "Tap again to go back to this year")
                   : T("Нажмите ещё раз, чтобы вернуться на этот месяц", "Tap again to go back to this month")
    }

    private func shift(_ date: Date, by n: Int) -> Date {
        let unit: Calendar.Component = kind == .year ? .year : .month
        return cal.date(byAdding: unit, value: n, to: date) ?? date
    }

    private func nav(for date: Date) -> some View {
        let toward = towardToday(from: date)
        return HStack {
            arrow("‹", lit: toward < 0, label: kind == .year ? T("Предыдущий год", "Previous year")
                                                            : T("Предыдущий месяц", "Previous month"))
            Spacer()
            Text(kind == .year ? String(cal.component(.year, from: date))
                               : Ru.monthTitle(date))
                .font(Look.sans(16, weight: .semibold))
                .foregroundStyle(Look.ink)
                // Для проверки движения (P821): что в шапке после листания.
                .accessibilityIdentifier("calendarTitle")
            Spacer()
            arrow("›", lit: toward > 0, label: kind == .year ? T("Следующий год", "Next year")
                                                            : T("Следующий месяц", "Next month"))
        }
        // Отступ от уголков шестерёнки и точек — тот же, что у строки
        // поиска на карте и на экране «Поиск» (P334).
        // Маленький календарь (P1265, снимок 416: «December 2026» ломался
        // в две строки) — уголков над ним нет, поля узкие, название в строку.
        .padding(.leading, mode == .small ? 8 : Corner.size + 8)
        .padding(.trailing, mode == .small ? 8 : Corner.size + 8)
        .padding(.top, DayPage.airAbove)
        .padding(.bottom, 8)
        .lineLimit(1)
    }

    /// Стрелка. Та, что смотрит в сторону сегодняшнего месяца, горит: уйдя
    /// на июнь, человек видит, что «сейчас» — справа, и не гадает, в какую
    /// сторону возвращаться.
    ///
    /// Нажатие — шаг. Долгого нажатия нет (P626): в сегодняшний месяц ведёт
    /// «День» внизу.
    private func arrow(_ sign: String, lit: Bool, label: String) -> some View {
        let step = sign == "‹" ? -1 : 1
        return Text(sign)
            .font(.system(size: 22, weight: lit ? .semibold : .regular))
            .foregroundStyle(lit ? Look.accent : Look.inkFaint)
            .frame(width: 40, height: 34)
            .background(lit ? Look.accent.opacity(0.1) : .clear,
                        in: RoundedRectangle(cornerRadius: 8))
            // У маленького календаря стрелок нет (P1439): он только показывает.
            .opacity(mode == .small ? 0 : 1)
            .contentShape(Rectangle())
            .onTapGesture {
                if kind == .month {
                    turn(by: step)
                } else {
                    withAnimation(.easeInOut(duration: Motion.big)) { top = shift(period(shown), by: step) }
                }
            }
            .accessibilityLabel(label)
    }

    /// В какой стороне сегодняшний месяц: −1 слева, +1 справа, 0 — мы на нём.
    private func towardToday(from date: Date) -> Int {
        let here = period(date), now = period(DayStore.today())
        if here < now { return 1 }
        if here > now { return -1 }
        return 0
    }

    private func period(_ date: Date) -> Date {
        let parts: Set<Calendar.Component> = kind == .year ? [.year] : [.year, .month]
        return cal.date(from: cal.dateComponents(parts, from: date)) ?? date
    }

    // MARK: - Год

    private func yearGrid(of date: Date) -> some View {
        let year = cal.component(.year, from: date)
        // Лёжа на iPad — четыре в ряд (P1228).
        return LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10),
                                        count: mode == .wide ? 4 : 3),
                         spacing: 16) {
            ForEach(1...12, id: \.self) { m in
                Button {
                    shown = cal.date(from: DateComponents(year: year, month: m, day: 1)) ?? shown
                    stored = Kind.month.rawValue
                } label: {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(Ru.monthNames[m - 1].capitalized)
                            .font(Look.sans(yearDot > 14 ? 13 : 11, weight: .medium))
                            .foregroundStyle(Look.ink)
                        // Всегда шесть недель по высоте: панельки одинаковые,
                        // а не короче у месяцев в четыре-пять недель (P525).
                        miniMonth(year: year, month: m)
                            .frame(height: 6 * yearDot + 5 * 2, alignment: .top)
                    }
                    .padding(6)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    // Прошедший месяц — на бумаге прошлого с рельефом (P684).
                    .background {
                        if monthIsPast(year: year, month: m) {
                            // Кромка — у целого листа под рваным (P728).
                            ZStack {
                                OldPaper(seed: m, base: Ru.pastTint)
                                RoundedRectangle(cornerRadius: 10, style: .continuous)
                                    .strokeBorder(Scheme.current.rim, lineWidth: 1)
                            }
                            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                        } else {
                            // Будущее — ровным краем (P1406).
                            FreshPaper(base: Ru.pastTint, corner: 10)
                        }
                    }
                }
                .buttonStyle(MonthPanelStyle())
            }
        }
        .padding(.horizontal, 14)
        .padding(.bottom, 20)
    }

    /// Месяц в годе — панелька: при касании чуть проседает и светлеет тень (P521).
    private struct MonthPanelStyle: ButtonStyle {
        func makeBody(configuration: Configuration) -> some View {
            let down = configuration.isPressed
            return configuration.label
                .background(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        // Цвет «сегодня» гаммы, светлее к верху (P757): прежде
                        // жёлтые плашки во всех гаммах.
                        .fill(Scheme.current.today)
                        .overlay(LinearGradient(colors: [.white.opacity(0.35), .black.opacity(0.04)],
                                                startPoint: .top, endPoint: .bottom)
                            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous)))
                        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .strokeBorder(Scheme.current.rim, lineWidth: 1))
                        .shadow(color: .black.opacity(down ? 0.06 : 0.16),
                                radius: down ? 1 : 3, x: down ? 0.5 : 2, y: down ? 0.5 : 2)
                )
                .scaleEffect(down ? 0.96 : 1)
                .brightness(down ? -0.03 : 0)
                .animation(.easeOut(duration: Motion.tap), value: down)
        }
    }

    /// Месяц целиком позади — до нынешнего месяца (P684).
    private func monthIsPast(year: Int, month: Int) -> Bool {
        let first = cal.date(from: DateComponents(year: year, month: month, day: 1)) ?? Date()
        let nowFirst = cal.date(from: cal.dateComponents([.year, .month], from: DayStore.today())) ?? Date()
        return first < nowFirst
    }

    private func miniMonth(year: Int, month: Int) -> some View {
        let c = cal
        let first = c.date(from: DateComponents(year: year, month: month, day: 1)) ?? Date()
        let cells = MonthGrid.cells(of: first, calendar: c, firstWeekday: c.firstWeekday)
        let today = Vault.stamp(DayStore.today())
        // Числа — по номеру клетки, без календаря на каждую (P827).
        let lead = cells.firstIndex { $0 != nil } ?? 0
        let rows = stride(from: 0, to: cells.count, by: 7).map { start in
            Array(start..<min(start + 7, cells.count))
        }

        // Крупнее прежнего — цифры было плохо видно (P319). Простые ряды
        // вместо ленивой сетки (P827): у сотен клеток страницы «Года» ленивая
        // сетка заново решала, что показывать, при каждом появлении.
        return VStack(alignment: .leading, spacing: 2) {
            ForEach(rows, id: \.first) { row in
                HStack(spacing: 2) {
                    ForEach(row, id: \.self) { i in
                        if let day = cells[i] {
                            dayDot(number: i - lead + 1, stamp: Vault.stamp(day), today: today)
                        } else {
                            Color.clear.frame(width: yearDot, height: yearDot)
                        }
                    }
                }
            }
        }
        .frame(maxWidth: .infinity)
    }

    /// Число в маленьком месяце «Года».
    private func dayDot(number: Int, stamp: String, today: String) -> some View {
        let filled = archive.day(stamp)?.hasSomething == true
        // День с записью — чёткий кружок с тонкой рамкой и плотной цифрой, а
        // не бледное серое пятно (P499): издали год читается ровно.
        let fill: Color = stamp == today ? Look.accent : (filled ? Look.accent.opacity(0.12) : .clear)
        let ink: Color = stamp == today ? .white : (filled ? Look.accent : Look.inkFaint)
        let ring: Color = stamp != today && filled ? Look.accent.opacity(0.8) : .clear
        return Text("\(number)")
            .font(.system(size: (yearDot * 0.64).rounded(), weight: filled ? .semibold : .regular))
            .frame(width: yearDot, height: yearDot)
            .foregroundStyle(ink)
            .background(fill, in: Circle())
            .overlay(Circle().strokeBorder(ring, lineWidth: 1))
    }

    // MARK: - Месяц

    /// Клетки квадратные, почти вплотную (P1058, автор: «квадратные
    /// окошечки, без лишнего промежутка между кадрами; закругление
    /// оставить»): снимок дня в клетке — кадриком, а не полоской. Сетка от
    /// этого выше прежней, место списку дел внизу — меньше.
    private func monthGrid(of date: Date) -> some View {
        let cells = MonthGrid.cells(of: date, calendar: cal, firstWeekday: cal.firstWeekday)
        let today = Vault.stamp(DayStore.today())

        return VStack(spacing: 0) {
            // Промежуток в точку и поля по 3 точки у краёв экрана (P1061):
            // место — снимкам дней. Сетка рисуется вся сразу (P1080, автор:
            // «перескок рядов, когда месяц встал»): прежняя «ленивая» сетка
            // рисовала ряд, только когда он показывался, — у въезжающего
            // месяца верхние ряды запаздывали и съезжали на место.
            VStack(spacing: 1) {
                HStack(spacing: 1) {
                    ForEach(Array(header.enumerated()), id: \.offset) { i, name in
                        Text(name.uppercased())
                            .font(Look.sans(10, weight: .semibold))
                            .tracking(0.8)
                            .foregroundStyle(Ru.dayColor(dateOfWeekday(i)))
                            .frame(maxWidth: .infinity)
                    }
                }
                .padding(.bottom, 3)
                ForEach(Array(stride(from: 0, to: cells.count, by: 7)), id: \.self) { row in
                    HStack(spacing: 1) {
                        // Последняя неделя — тоже семь мест, клетки той же ширины.
                        ForEach(row..<row + 7, id: \.self) { i in
                            if i < cells.count, let day = cells[i] {
                                cell(day, today: today)
                            } else {
                                Color.clear.aspectRatio(1, contentMode: .fit).frame(maxWidth: .infinity)
                            }
                        }
                    }
                }
            }
            .padding(.horizontal, 3)

            Spacer(minLength: 0)
        }
    }

    /// Клетка дня. Сегодняшний обведён, выбранный залит: «сегодня» и «то, на
    /// что я смотрю» должны различаться с одного взгляда.
    private func cell(_ date: Date, today: String) -> some View {
        let stamp = Vault.stamp(date)
        let isToday = stamp == today
        let isSelected = stamp == selected
        let shot = isToday ? nil : snapshot(stamp, date)
        let past = !isToday && Ru.isPast(date)
        // Нет снимка и кадра — что ещё есть в дне (P1137): голос, точка,
        // файл, иначе исписанный листок; совсем пустой — чистая бумага.
        let paper = past && shot == nil ? face(stamp) : nil

        // Сегодняшний день залит — он есть всегда и ни от чего не зависит.
        // Выбранный обведён лёгким ободком: внимание можно переставить, и
        // оно не должно выглядеть весомее самого дня.
        return Button { pick(stamp, date) } label: {
            // Число — в правом нижнем углу (P1058); точки дел — слева на
            // той же высоте, только у сегодня и будущего: у прошлого их нет.
            ZStack(alignment: .bottomTrailing) {
                Text("\(cal.component(.day, from: date))")
                    // Цифры плотнее, сегодняшняя — крупнее и жирнее всех
                    // (P247), белая; синим залита вся клетка, а не кружок
                    // под цифрой (P442, прежде P431).
                    .font(Look.sans(isToday ? 16 : 14.5, weight: isToday ? .bold : .medium))
                    .foregroundStyle(isToday || shot != nil ? Color.white : Look.ink)
                    // На снимке — белая с тенью, и у выходных тоже (P1056).
                    .shadow(color: .black.opacity(shot != nil ? 0.7 : 0), radius: 2, y: 0.5)
                    .padding(.trailing, 6)
                    .padding(.bottom, 3)
            }
            // Угол — у всей клетки: без него у прошлого, где точек нет,
            // число вставало посередине.
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
            .aspectRatio(1, contentMode: .fit)
            // Точки — по размеру клетки (P1403, автор: «на телефоне
            // достаточно большие, а на iPad остались маленькими —
            // непропорционально»): на телефоне клетка около 56 точек и
            // точка 3,5, на большой клетке iPad — крупнее. Поверх готовой
            // клетки: мерка размера клетку не раздвигает.
            .overlay {
                if !past {
                    GeometryReader { geo in
                        dots(count: entries(stamp, date).count, light: isToday,
                             size: max(3.5, geo.size.width * 3.5 / 56))
                            .padding(.leading, 6)
                            .padding(.bottom, 8)
                            .frame(width: geo.size.width, height: geo.size.height, alignment: .bottomLeading)
                    }
                }
            }
            // Клетка — того же цвета, что страница этого дня: сегодня
            // абрикосовое, прошлое голубеет, будущее зеленеет (P245).
            // Прошедший день — на бумаге с рельефом, как его страница (P684),
            // со своим износом и травмами края (P723).
            .background {
                // Износ края — только у прошлого (P1406, автор: «будущие
                // так же состарены, это сбивает»; отменяет износ будущего
                // в абрикосе, P1178): будущее — та же бумага с ровным краем.
                if past {
                    // Износ — по числу месяца, один набор на все месяцы и годы (P798):
                    // готовая бумага берётся из запаса, а не рисуется на ходу.
                    OldPaper(seed: cal.component(.day, from: date), base: tint(date))
                        .overlay {
                            if let shot { CalendarShot(url: shot.url, video: shot.video) }
                            else if let paper { CalendarFace(face: paper, seed: cal.component(.day, from: date)) }
                        }
                        .clipShape(RoundedRectangle(cornerRadius: 8))
                } else if isToday {
                    RoundedRectangle(cornerRadius: 8).fill(Look.accent)
                } else {
                    FreshPaper(base: tint(date), corner: 8)
                }
            }
            // Выбранный день — заметной рамкой (P1100, автор: «рамка очень
            // незаметная и теряется в пестроте картинки»): синяя 3 точки, на
            // снимке под ней ещё белая — читается на любом кадре.
            .overlay {
                // Выразительнее (P1276, автор по 418: «контур просто
                // теряется»): синяя 4 точки, под ней белая на любой клетке,
                // и мягкое синее свечение вокруг.
                if isSelected {
                    ZStack {
                        RoundedRectangle(cornerRadius: 8)
                            .strokeBorder(Look.accent, lineWidth: 4)
                            .shadow(color: Look.accent.opacity(0.6), radius: 4)
                        RoundedRectangle(cornerRadius: 5)
                            .inset(by: 4)
                            .strokeBorder(Color.white.opacity(0.95), lineWidth: 1.5)
                    }
                    .transition(.opacity)
                }
            }
            .animation(.easeOut(duration: Motion.tap), value: isSelected)
            // Касание — по всей клетке (P1100, автор: «превью дня реагирует
            // только после 5–6 прикосновений»): бумага прошедшего дня и снимок
            // касаний не ловят, и клетка отзывалась, только если попасть в
            // само число.
            .contentShape(RoundedRectangle(cornerRadius: 8))
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("cell.\(stamp)")
    }

    /// Кадрик прошедшего дня (P1056, автор: «как в Diarium»): первый снимок
    /// дня, иначе кадр первого видео; голос, файлы, места — нет, клетка
    /// бумажная. Снимок ещё в iCloud — тоже бумага: календарь не тянет
    /// файлы из облака.
    private func snapshot(_ stamp: String, _ date: Date) -> (url: URL, video: Bool)? {
        guard Ru.isPast(date), let day = archive.day(stamp) else { return nil }
        let link = day.attachments.first { Diary.kind(of: $0) == .photo }
            ?? day.attachments.first { Diary.kind(of: $0) == .video }
        guard let link, let url = vault.mediaURL(link, for: date),
              FileManager.default.fileExists(atPath: url.path) else { return nil }
        return (url, Diary.kind(of: link) == .video)
    }

    /// Что показать на бумаге прошедшего дня без снимка и кадра (P1137,
    /// автор: «множество дней оказываются как бы пустыми… хотя там голосовая
    /// запись, геоточка или просто запись»): голос, иначе точка, иначе файл,
    /// иначе написанный текст; пустой день — `nil`, чистая бумага.
    private func face(_ stamp: String) -> DayFace? {
        guard let day = archive.day(stamp) else { return nil }
        let links = day.attachments.filter { !Diary.isPoint($0) }
        if links.contains(where: { Diary.kind(of: $0) == .audio }) { return .voice }
        if !day.points.isEmpty || day.place != nil { return .point }
        if links.contains(where: { Diary.kind(of: $0) == .file }) { return .file }
        if !day.preview.isEmpty || !day.title.isEmpty { return .ink }
        return nil
    }

    /// Дела дня вместе с событиями Календаря iPhone — как на странице дня
    /// (P376): сперва события, потом свои дела. Прежде календарь показывал
    /// только свои дела, и события были видны лишь на самой странице (P428).
    private func entries(_ stamp: String, _ date: Date) -> [PlanRow] {
        CalendarDayList.entries(stamp, date, archive)
    }

    /// Точек столько, сколько дел, но не больше пяти (P1252, прежде трёх):
    /// по ним видно, насколько день занят, не открывая его. Цвет — `inkSoft`
    /// (P1252, автор: «точки на будущем практически не видно»; прежде
    /// `inkFaint`).
    private func dots(count: Int, light: Bool, size: CGFloat) -> some View {
        HStack(spacing: size * 0.43) {
            ForEach(0..<min(count, 5), id: \.self) { _ in
                Circle()
                    .fill(light ? Look.planBg : Look.inkSoft)
                    .frame(width: size, height: size)
            }
        }
        .frame(height: size)
    }

    private func dateOfWeekday(_ i: Int) -> Date {
        // 5 января 2026 — понедельник, 4-е — воскресенье.
        let first = cal.date(from: DateComponents(year: 2026, month: 1,
                                                  day: cal.firstWeekday == 1 ? 4 : 5)) ?? Date()
        return cal.date(byAdding: .day, value: i, to: first) ?? first
    }

    /// Заголовок недели — с выбранного первого дня (P290).
    private var header: [String] {
        cal.firstWeekday == 1 ? [Ru.weekHeader.last ?? ""] + Array(Ru.weekHeader.dropLast()) : Ru.weekHeader
    }

    /// Цвет клетки дня — как выбрано в настройках (P290): цветом гаммы или без цвета (P498).
    private func tint(_ date: Date) -> Color { Ru.tint(date) }

    // MARK: - Касания

    private func pick(_ stamp: String, _ date: Date) {
        // Листали месяц, а не выбирали день (P1425).
        guard !move.dragging else { return }
        if selected == stamp {
            open(date)
        } else { selected = stamp }
    }

    private func open(_ date: Date) {
        store.go(to: date)
        shell.tab = .plan
        // Из календаря — всегда на план (P424).
        shell.asks.landOnDiary = false
        shell.asks.landing += 1
        shell.screen = .today
    }
}

/// Что лежит в прошедшем дне без снимка (P1137).
fileprivate enum DayFace { case voice, point, file, ink }

/// Лицо клетки прошедшего дня без снимка (P1137): голос — волна, точка —
/// та же стрелка, что на карте (P989), файл — листок; только текст —
/// исписанный листок: бледные строки чернилами, длина — по числу месяца,
/// чтобы соседние дни не были одинаковыми. Без движения — рисуется сразу.
private struct CalendarFace: View {
    let face: DayFace
    let seed: Int

    var body: some View {
        GeometryReader { g in
            let w = g.size.width
            Group {
                switch face {
                case .ink:
                    VStack(alignment: .leading, spacing: w * 0.1) {
                        ForEach(0..<4, id: \.self) { i in
                            Capsule()
                                .fill(Look.ink.opacity(0.3))
                                .frame(width: w * line(i), height: max(1.4, w * 0.03))
                        }
                    }
                    .padding(.leading, w * 0.14)
                    .padding(.top, w * 0.17)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                case .voice:
                    icon(Image(systemName: "waveform"), w)
                case .point:
                    // Стрелка — на своём месте (P1143, автор: «стрелка словно
                    // направляет куда-то внимание; нужна подставочка, на
                    // которую она показывает»): под остриём — бледный овал
                    // земли, как тень булавки на карте.
                    VStack(spacing: -w * 0.03) {
                        Image(uiImage: GlyphArt.image)
                            .resizable()
                            .scaledToFit()
                            .frame(width: w * 0.32, height: w * 0.32)
                        Ellipse()
                            .fill(Look.ink.opacity(0.22))
                            .frame(width: w * 0.3, height: w * 0.08)
                    }
                    .offset(y: -w * 0.06)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                case .file:
                    icon(Image(systemName: "doc.text"), w)
                }
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private func icon(_ image: Image, _ w: CGFloat) -> some View {
        image
            .font(.system(size: w * 0.32, weight: .regular))
            .foregroundStyle(Look.inkSoft.opacity(0.75))
            .offset(y: -w * 0.08)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    /// Длина строки исписанного листка: последняя короче, как конец абзаца.
    private func line(_ i: Int) -> CGFloat {
        let widths: [CGFloat] = [0.70, 0.58, 0.66, 0.50, 0.72, 0.62]
        let w = widths[(seed + i * 2) % widths.count]
        return i == 3 ? w * 0.55 : w
    }
}

/// Снимок дня во всю клетку месяца (P1056). Читается из папки уменьшенным и
/// держится только в памяти, как превью в тексте: приложение ничего своего
/// не хранит. Проявляется плавно (P893): пока читается — бумага клетки.
/// Видео — его первый кадр и треугольник «играть».
private struct CalendarShot: View {
    let url: URL
    let video: Bool
    @State private var image: UIImage?
    @State private var visible: Bool

    init(url: URL, video: Bool) {
        self.url = url
        self.video = video
        let cached = Photo.cache.object(forKey: url.path as NSString)
        _image = State(initialValue: cached)
        _visible = State(initialValue: cached != nil)
    }

    var body: some View {
        ZStack {
            if let image {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
                    // Низ темнее — белое число читается на любом снимке.
                    .overlay(LinearGradient(colors: [.clear, .black.opacity(0.35)],
                                            startPoint: .center, endPoint: .bottom))
                    .overlay(alignment: .topTrailing) {
                        if video {
                            Image(systemName: "play.fill")
                                .font(.system(size: 6))
                                .foregroundStyle(.white)
                                .padding(2.5)
                                .background(.black.opacity(0.45), in: Circle())
                                .padding(2)
                        }
                    }
                    // Проступает только сам снимок (P1071): прежде общий ход
                    // подхватывал и место клетки, и снимок слетал в неё.
                    .opacity(visible ? 1 : 0)
                    .animation(.easeOut(duration: Motion.change), value: visible)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .clipped()
        .allowsHitTesting(false)
        .task(id: url) {
            guard image == nil else { return }
            let got: UIImage?
            if video {
                got = await Photo.poster(url, side: 160)
            } else {
                let at = url
                got = await Task.detached(priority: .userInitiated) {
                    Photo.load(at, side: Photo.thumbSide)
                }.value
            }
            guard let got else { return }
            Photo.cache.setObject(got, forKey: url.path as NSString)
            var still = Transaction()
            still.disablesAnimations = true
            withTransaction(still) { image = got }
            DispatchQueue.main.async { visible = true }
        }
    }
}



/// Просьба полосе «Месяца» перевернуться (P1071).
struct TurnAsk: Equatable {
    let id: Int
    let step: Int
}

/// Где полоса «Месяца» (P1424): какой месяц стоит и насколько сдвинут.
/// Отдельной коробочкой — при ходе перерисовывается только листок дел.
private final class MonthMove: ObservableObject {
    @Published var here: Date?
    @Published var pull: CGFloat = 0
    /// Полосу ведут пальцем — это не касание дня (P1425). Клетка едет вместе
    /// с пальцем, и отпущенный свайп выбирал день, с которого начался.
    private(set) var dragging = false
    private var drags = 0

    func drag() {
        dragging = true
        drags += 1
    }

    /// Касание клетки приходит в том же такте, что «отпустили», или следом.
    func letGo() {
        drags += 1
        let mine = drags
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { [weak self] in
            guard let self, self.drags == mine else { return }
            self.dragging = false
        }
    }
}

/// Листок дел едет вместе со своим месяцем (P1424).
private struct SheetRide: ViewModifier {
    @ObservedObject var move: MonthMove
    /// Месяц листка.
    let home: Date
    let shown: Date
    let height: CGFloat
    let cal: Calendar

    func body(content: Content) -> some View {
        let away = cal.dateComponents([.month], from: move.here ?? shown, to: home).month ?? 0
        content.modifier(Ride(shift: CGFloat(away) * height + move.pull))
    }

    /// Тает по настоящему сдвигу на каждом кадре, а не по времени хода:
    /// соседний месяц въезжает на то же место, и листок его не закрывает.
    private struct Ride: ViewModifier, Animatable {
        var shift: CGFloat
        var animatableData: CGFloat {
            get { shift }
            set { shift = newValue }
        }

        func body(content: Content) -> some View {
            content
                .opacity(Double(max(0, 1 - abs(shift) / 60)))
                .offset(y: shift)
                .allowsHitTesting(abs(shift) < 1)
        }
    }
}

/// Полоса «Месяца» (P1068, P1071): три месяца вплотную — прежний, нынешний,
/// следующий. Идёт за пальцем по вертикали; отпущенная доезжает мягкой
/// пружиной без отскока, и сосед становится нынешним уже без движения.
/// Сверху и снизу тает в стол. Смахивание вбок сетка не забирает — по нему
/// листаются разделы (P1071, автор по 358: «невозможно сделать свайп на
/// сегодняшний день поверх окошечек месяца»).
private struct MonthPager: View, Equatable {
    @Binding var shown: Date
    /// Куда сказать, где полоса, — листку дел (P1424).
    let move: MonthMove
    let ask: TurnAsk
    let height: CGFloat
    /// Что видно в клетках: выбранный день, правка описи, сегодня, размер
    /// шрифта. Пока это то же, полоса не перерисовывается.
    let token: String
    let period: (Date) -> Date
    let shift: (Date, Int) -> Date
    let grid: (Date) -> AnyView

    static func == (a: MonthPager, b: MonthPager) -> Bool {
        a.shown == b.shown && a.ask == b.ask && a.height == b.height && a.token == b.token
    }

    @State private var pull: CGFloat = 0
    @State private var settling = false
    /// Какой месяц полоса показывает (P1077). Свой, а не `shown` снаружи:
    /// календарь лежит в рамке, и `shown` доходит до полосы на такт позже —
    /// на 359 ход кончался на октябре, а полоса ещё секунды стояла на
    /// ноябре и потом перелетала. Меняется вместе с ходом, наружу —
    /// следом, для шапки и списка дел.
    @State private var own: Date?

    private var current: Date { own ?? period(shown) }

    var body: some View {
        let h = height
        let here = current
        let pages = [-1, 0, 1].map { shift(here, $0) }
        ZStack(alignment: .top) {
            ForEach(Array(pages.enumerated()), id: \.element) { i, p in
                grid(p)
                    .padding(.top, 10)
                    .frame(height: h, alignment: .top)
                    .offset(y: CGFloat(i - 1) * h + pull)
            }
        }
        .frame(height: h, alignment: .top)
        .clipped()
        .mask(
            LinearGradient(stops: [
                .init(color: .clear, location: 0),
                .init(color: .black, location: min(0.5, 18 / max(h, 1))),
                .init(color: .black, location: max(0.5, 1 - 26 / max(h, 1))),
                .init(color: .clear, location: 1),
            ], startPoint: .top, endPoint: .bottom))
        // Ведёт полосу распознаватель iPhone, а не жест SwiftUI (P1076,
        // автор по 359: «по-прежнему нет свайпа с календаря»): тот, даже
        // «одновременный», забирал касание у ленты разделов. Этот начинается,
        // только если палец пошёл по вертикали, — вбок касание целиком
        // достаётся разделам, касания клеток проходят как прежде.
        .background(VerticalPan(
            changed: { dy in
                move.drag()
                guard !settling else { return }
                pull = dy
                move.pull = dy
            },
            ended: { dy, speed in
                move.letGo()
                guard !settling else { return }
                // Как листание страницами у iPhone (P1081, автор: «ты настроил
                // чувствительность так же, как у Apple?»): куда полоса
                // докатилась бы по инерции с обычным замедлением прокрутки
                // (0,998 за тысячную секунды — путь v·0,998/0,002/1000 ≈ v/2),
                // и если дальше половины месяца — переворот.
                let rate: CGFloat = 0.998
                let coast = speed * rate / (1 - rate) / 1000
                let landed = dy + coast
                let step = landed < -h / 2 ? 1 : landed > h / 2 ? -1 : 0
                // Толчок — в миг отпускания, когда ясно, что месяц сменится,
                // а не когда он доехал (P1081, автор: «виброотклик слишком
                // поздно»).
                if step != 0 { Feel.light() }
                turn(by: step)
            }))
        .onChange(of: ask) { _, now in
            guard !settling, now.step != 0 else { return }
            // Дальний месяц — сперва без хода соседом, потом один ход.
            if abs(now.step) > 1 {
                var still = Transaction()
                still.disablesAnimations = true
                let near = shift(current, now.step - (now.step > 0 ? 1 : -1))
                withTransaction(still) {
                    own = near
                    move.here = near
                }
            }
            Feel.light()
            turn(by: now.step > 0 ? 1 : -1)
        }
        // Месяц поменяли снаружи (смена вида, «домой» без хода) — полоса
        // встаёт на него.
        .onChange(of: period(shown)) { _, now in
            guard !settling, own != now else { return }
            var still = Transaction()
            still.disablesAnimations = true
            withTransaction(still) {
                own = now
                move.here = now
            }
        }
    }

    private func turn(by step: Int) {
        Trace.note("месяц: ход \(step), от \(Vault.stamp(current))")
        settling = true
        // Доводка — ровно за 0,45 с (P1077): мягкая пружина без отскока
        // считалась законченной только через секунды, и смена месяца ждала.
        withAnimation(.timingCurve(0.2, 0.8, 0.3, 1, duration: 0.45), completionCriteria: .removed) {
            pull = -CGFloat(step) * height
            move.pull = -CGFloat(step) * height
        } completion: {
            let next = shift(current, step)
            var still = Transaction()
            still.disablesAnimations = true
            withTransaction(still) {
                // Свой месяц и сдвиг — одним тактом: сосед встаёт на место
                // нынешнего, ничего не прыгает.
                if step != 0 {
                    own = next
                    move.here = next
                }
                pull = 0
                move.pull = 0
            }
            settling = false
            if step != 0 { shown = next }
        }
    }
}


/// Вертикальное ведение полосы «Месяца» (P1076): распознаватель iPhone на
/// окне, слушающий только касания внутри своей полосы. Начинается лишь при
/// движении по вертикали, с другими распознавателями уживается — свайп
/// вбок листает разделы, касание клетки выбирает день.
///
/// Распознаватель принадлежит самой полосе (P1079, автор по 360: «после
/// одного свайпа календарь зависает, и после „Сегодня“ тоже»): прежде он
/// был общим, и когда календарь пересобирал полосу после хода, уходящая
/// полоса снимала распознаватель новой — листать было больше нечем.
private struct VerticalPan: UIViewRepresentable {
    var changed: (CGFloat) -> Void
    /// Сдвиг и скорость (точек в секунду) в миг отпускания; отменили — 0, 0.
    var ended: (CGFloat, CGFloat) -> Void

    func makeUIView(context: Context) -> Probe {
        let probe = Probe()
        probe.isUserInteractionEnabled = false
        probe.backgroundColor = .clear
        probe.changed = changed
        probe.ended = ended
        return probe
    }

    func updateUIView(_ probe: Probe, context: Context) {
        probe.changed = changed
        probe.ended = ended
    }

    static func dismantleUIView(_ probe: Probe, coordinator: ()) {
        probe.drop()
    }

    final class Probe: UIView, UIGestureRecognizerDelegate {
        var changed: ((CGFloat) -> Void)?
        var ended: ((CGFloat, CGFloat) -> Void)?
        /// Свой распознаватель — только этой полосы.
        private var pan: UIPanGestureRecognizer?

        override func didMoveToWindow() {
            super.didMoveToWindow()
            drop()
            guard let window else { return }
            let pan = UIPanGestureRecognizer(target: self, action: #selector(moved(_:)))
            pan.delegate = self
            // Повели по вертикали — касание у клетки отменяется, как в
            // прокрутке iPhone (P1078); простое касание выбирает день.
            pan.cancelsTouchesInView = true
            pan.delaysTouchesBegan = false
            pan.delaysTouchesEnded = false
            window.addGestureRecognizer(pan)
            self.pan = pan
            Trace.note("месяц: распознаватель поставлен")
        }

        func drop() {
            if let pan { pan.view?.removeGestureRecognizer(pan) }
            pan = nil
        }

        /// Корень экрана календаря — вид, которым владеет его контроллер.
        private var hostRoot: UIView? {
            var view: UIView? = self
            while let now = view {
                if now.next is UIViewController { return now }
                view = now.superview
            }
            return nil
        }

        @objc private func moved(_ pan: UIPanGestureRecognizer) {
            let t = pan.translation(in: pan.view).y
            switch pan.state {
            case .began: Trace.note("месяц: палец пошёл")
            case .changed: changed?(t)
            case .ended:
                let v = pan.velocity(in: pan.view).y
                Trace.note(String(format: "месяц: отпустили, сдвиг %.0f, скорость %.0f", t, v))
                ended?(t, v)
            case .cancelled, .failed:
                Trace.note("месяц: касание отменено")
                ended?(0, 0)
            default: break
            }
        }

        /// Только в своей полосе, когда она на экране, и по вертикали.
        override func gestureRecognizerShouldBegin(_ g: UIGestureRecognizer) -> Bool {
            guard g === pan else { return super.gestureRecognizerShouldBegin(g) }
            guard let pan = g as? UIPanGestureRecognizer, let window else { return false }
            let at = pan.location(in: self)
            guard bounds.contains(at) else { return false }
            // Под пальцем — сам календарь, а не то, что лежит поверх него
            // (P1084, автор: «когда настройки открыты над календарём,
            // календарь реагирует на свайп, который относится к настройкам»).
            guard let root = hostRoot,
                  let hit = window.hitTest(pan.location(in: window), with: nil),
                  hit.isDescendant(of: root) else {
                Trace.note("месяц: поверх календаря что-то лежит")
                return false
            }
            // Полоса видна целиком — не уехала вбок вместе с разделами.
            let onScreen = convert(bounds, to: nil).intersection(window.bounds)
            guard onScreen.width > bounds.width * 0.9 else {
                Trace.note("месяц: полоса не на экране")
                return false
            }
            let v = pan.velocity(in: self)
            let go = abs(v.y) > abs(v.x)
            Trace.note(String(format: "месяц: начать? в %.0f из %.0f, скорость %.0f/%.0f — %@",
                              at.y, bounds.height, v.x, v.y, go ? "да" : "нет"))
            return go
        }

        func gestureRecognizer(_ g: UIGestureRecognizer,
                               shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool { true }

        /// Ничьего провала не ждать и своим провалом никого не держать.
        func gestureRecognizer(_ g: UIGestureRecognizer,
                               shouldRequireFailureOf other: UIGestureRecognizer) -> Bool { false }

        func gestureRecognizer(_ g: UIGestureRecognizer,
                               shouldBeRequiredToFailBy other: UIGestureRecognizer) -> Bool { false }
    }
}

/// Дела выбранного в календаре дня (P1214): под сеткой месяца, а на
/// широком iPad — справа от колонки. Один вид на оба места.
struct CalendarDayList: View {
    let stamp: String?
    let open: (Date) -> Void
    /// Маленький календарь (P1266): каждое дело — одной строкой.
    var compact = false
    /// Ширина клетки сетки: листок — с корешком ровно такой ширины под
    /// столбцом своего дня (P1424), и в маленьком календаре тоже (P1431).
    let cell: CGFloat
    /// Дни недели, как над сеткой.
    let names: [String]
    /// Высота корешка.
    static var tabHeight: CGFloat { 26 * Look.grow }
    @EnvironmentObject private var archive: Archive

    static func entries(_ stamp: String, _ date: Date, _ archive: Archive) -> [PlanRow] {
        let marks = archive.day(stamp)?.marks ?? []
        let events = DayEvents.shown(DayEvents.cachedItems(for: date), marks: marks).map(\.row)
        return events + archive.tasks(stamp)
    }

    var body: some View {
        ZStack(alignment: .top) { inside }
            // Другой день: корешок переезжает под его столбец, дела
            // сменяются, листок появляется и уходит — одним ходом (P1424).
            .animation(.easeOut(duration: Motion.change), value: stamp)
    }

    /// Листок стоит всегда (P1438, автор: «чтобы внизу плашка была всегда;
    /// нет записей — ровная, без корешка и пустая»): свободный и прошедший
    /// день (о нём дела не показываются, P1276), день не выбран.
    private var inside: some View {
        let date = stamp.flatMap(Vault.date(from:))
        let tasks: [PlanRow]
        if let stamp, let date, !Ru.isPast(date) {
            tasks = CalendarDayList.entries(stamp, date, archive)
        } else {
            tasks = []
        }
        return sheet(tasks, date)
    }

    /// Дела — на своём листке (P1402, автор: «чтобы не шарить глазами по
    /// всей странице, а сразу видеть две области: календарь и список»):
    /// бумага цвета дня, как клетки сетки, с тенью. Касание листка
    /// открывает день (вместо кнопки «Открыть день →», P1277).
    ///
    /// Под сеткой — листок с корешком (P1424, автор: «корешок ровно
    /// повторяет ширину квадратика с датой и перемещается вправо и влево»):
    /// день недели и число на корешке, контур — тот же синий, что у
    /// выбранной клетки.
    private func sheet(_ tasks: [PlanRow], _ date: Date?) -> some View {
        let cal = Prefs.calendar
        let flat = tasks.isEmpty
        let column = date.map { (cal.component(.weekday, from: $0) - cal.firstWeekday + 7) % 7 } ?? 3
        let name = names.indices.contains(column) ? names[column] : ""
        let number = date.map { String(cal.component(.day, from: $0)) } ?? ""
        let left = CGFloat(column) * (cell + 1)
        let high = Self.tabHeight
        let day = name + " " + number
        let lines: [String] = tasks.map { task in
            let time = task.time.map { Clock.show($0) + " " } ?? ""
            return time + task.text
        }
        var tapped: (() -> Void)?
        if let date { tapped = { open(date) } }
        let shape = TabSheet(left: left, rise: flat ? 0 : 1, tab: cell, high: high)
        return rows(tasks)
            // Пустой — высотой с пару строк.
            .frame(minHeight: (compact ? 40 : 60) * Look.grow, alignment: .top)
            .padding(.top, high)
            .overlay(alignment: .topLeading) {
                HStack(alignment: .firstTextBaseline, spacing: 3) {
                    Text(name.uppercased())
                        .font(Look.sans(10, weight: .semibold))
                        .foregroundStyle(date.map(Ru.dayColor) ?? Look.inkSoft)
                    Text(number)
                        .font(Look.sans(14.5, weight: .bold))
                        .foregroundStyle(Look.accent)
                }
                .lineLimit(1)
                .minimumScaleFactor(0.6)
                .padding(.horizontal, 5)
                .frame(width: cell, height: high)
                .offset(x: left, y: 2)
                .opacity(flat ? 0 : 1)
            }
            .background { FreshPaper(base: Ru.tint(date ?? .distantFuture), corner: 0) }
            .overlay { shape.stroke(Look.accent, lineWidth: 5).allowsHitTesting(false) }
            .clipShape(shape)
            .shadow(color: .black.opacity(0.14), radius: 4, y: 1)
            .contentShape(shape)
            .modifier(OpensDay(open: tapped, spoken: ([day] + lines).joined(separator: ", ")))
            .accessibilityIdentifier(flat ? "calendar.sheet.empty" : "calendar.sheet")
            .accessibilityHidden(date == nil)
            .padding(.horizontal, 3)
    }

    /// Касание листка открывает день (P1402).
    private struct OpensDay: ViewModifier {
        /// Пусто — день не выбран, открывать нечего.
        let open: (() -> Void)?
        /// Что прочесть вслух: день и его дела (у пустого — только день).
        let spoken: String

        func body(content: Content) -> some View {
            content
                .onTapGesture { open?() }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(spoken)
                .accessibilityAddTraits(.isButton)
                .accessibilityHint(T("Открыть день", "Open day"))
        }
    }

    private func rows(_ tasks: [PlanRow]) -> some View {
        VStack(alignment: .leading, spacing: compact ? 4 : 8) {
            ForEach(tasks) { task in
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    // Без времени — пусто, а не «--:--» (P1151, как в
                    // плане, P1141); место держится — названия ровно.
                    Text(task.time.map(Clock.show) ?? "--:--")
                        .font(Look.mono(12))
                        .foregroundStyle(Look.inkFaint)
                        .opacity(task.time == nil ? 0 : 1)
                    Text(task.text)
                        .font(Look.sans(13))
                        .foregroundStyle(Look.ink)
                        .opacity(task.done ? 0.45 : 1)
                        .lineLimit(compact ? 1 : nil)
                        .truncationMode(.tail)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, compact ? 10 : 16)
        .padding(.vertical, compact ? 8 : 14)
    }
}

/// Контур листка дел с корешком сверху (P1424). У крайних столбцов бок
/// корешка сливается с боком листка: скругления плеча сходят на нет.
/// Корешок вырастает из ровного края и уходит в него (P1438): `rise` —
/// от нуля (листок ровный) до единицы.
private struct TabSheet: Shape {
    var left: CGFloat
    var rise: CGFloat
    let tab: CGFloat
    let high: CGFloat

    var animatableData: AnimatablePair<CGFloat, CGFloat> {
        get { AnimatablePair(left, rise) }
        set {
            left = newValue.first
            rise = newValue.second
        }
    }

    func path(in rect: CGRect) -> Path {
        let w = rect.width, h = rect.height, r: CGFloat = 8
        let up = max(0, min(1, rise))
        // Углы самого листка: под корешком крайнего столбца их нет, у
        // ровного листка — обычные.
        let from = max(0, min(left, w - tab)), to = min(w, from + tab)
        let nearCorner = max(min(r, from / 2), r * (1 - up))
        let farCorner = max(min(r, (w - to) / 2), r * (1 - up))
        // Плечи и верх корешка — не круче, чем он успел подняться.
        let bend = high * up / 2
        let near = min(r, from / 2, bend), far = min(r, (w - to) / 2, bend), crown = min(r, bend)
        let a = max(from, nearCorner + near), b = min(to, w - farCorner - far)
        let top = high * (1 - up)
        func at(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: rect.minX + x, y: rect.minY + y) }
        var p = Path()
        p.move(to: at(0, high + nearCorner))
        p.addQuadCurve(to: at(nearCorner, high), control: at(0, high))
        p.addLine(to: at(a - near, high))
        p.addQuadCurve(to: at(a, high - near), control: at(a, high))
        p.addLine(to: at(a, top + crown))
        p.addQuadCurve(to: at(a + crown, top), control: at(a, top))
        p.addLine(to: at(b - crown, top))
        p.addQuadCurve(to: at(b, top + crown), control: at(b, top))
        p.addLine(to: at(b, high - far))
        p.addQuadCurve(to: at(b + far, high), control: at(b, high))
        p.addLine(to: at(w - farCorner, high))
        p.addQuadCurve(to: at(w, high + farCorner), control: at(w, high))
        p.addLine(to: at(w, h - r))
        p.addQuadCurve(to: at(w - r, h), control: at(w, h))
        p.addLine(to: at(r, h))
        p.addQuadCurve(to: at(0, h - r), control: at(0, h))
        p.closeSubpath()
        return p
    }
}


/// Шапка и переключатель календаря — шириной с колонку календаря, у левого
/// края (P1228, автор: «кнопка „Год“ и „Месяц“ значительно шире, чем сам
/// календарь»). Без колонки — как прежде, во всю ширину.
private struct CalendarColumn: ViewModifier {
    let width: CGFloat?

    func body(content: Content) -> some View {
        if let width {
            content
                .frame(width: width)
                .frame(maxWidth: .infinity, alignment: .center)
        } else {
            content
        }
    }
}
