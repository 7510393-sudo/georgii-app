import SwiftUI

/// Что сейчас на экране и что поверх него.
///
/// Отдельно от данных: здесь нет ничего, что стоило бы записать в файл.
/// Закроется приложение — потеряется только то, на какой вкладке человек был,
/// и это не потеря.
final class Shell: ObservableObject {

    /// Разделы внизу: сегодня, календарь, карта, поиск (P239).
    enum Screen { case today, calendar, map, search }


    @Published var screen: Screen = .today

    /// Что-то несут пальцем (P799) — разделы вбок не листаются.
    @Published var holding = false
    /// Режим письма пером (P1333, iPad): всё, кроме полосы пера и её
    /// кнопок, не отвечает на касания — рука лежит на экране.
    @Published var penWriting = false
    /// Высота поднятого листа пера (P1348): столько низа экрана он закрыл.
    @Published var penRoom: CGFloat = 0
    @Published var tab: DayTab = .plan

    /// Над каким делом плана несут снимок или точку из дневника или из
    /// полоски (P409): дело обведено синим, под ним расступается место.
    struct PlanHover: Equatable {
        let id: UUID
        let photo: Bool
    }
    @Published var planHover: PlanHover?
    /// Событие Календаря, над которым несут вложение из записи или снизу
    /// страницы, — оно подсвечивается, как дело (P651).
    @Published var eventHover: String?

    /// Снимки для сборки: облачко «…помнишь?» не показывается (P408).
    @Published var hideCloud = false

    /// Снимок «А вот когда-то…» для App Store: листок облачка открыт (P530).
    /// Счётчик, а не да/нет: экран для снимка ставится трижды, и записи к
    /// первому разу могут быть ещё не прочитаны.
    @Published var previewRemember = 0

    /// Снимки для App Store (P530): без стрелок шага над страницей — на
    /// дневнике они ложатся на строку плана.
    static let appStoreShots = Vault.isPreview
        && ProcessInfo.processInfo.environment["CHRONOTHECA_APPSTORE"] == "1"

    /// Листки и окна поверх «Дня» (P963): своё состояние — открытие
    /// настроек, недели, окна «Время» или снимка не пересчитывает ни
    /// «День», ни картотеку; смотрит его сама оболочка экрана.
    let overlays = Overlays()

    /// Что на карте (P932): своё состояние — его смотрит одна карта, и
    /// смена спутника или списка мест не пересчитывает «День».
    let map = MapState()

    /// Открыть карту на точке из текста.
    func showPoint(_ point: GeoPoint) {
        UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder),
                                        to: nil, from: nil, for: nil)
        map.focus = point
        // iPad лёжа (P1439): точку показывает маленькая карта; нужна крупнее
        // — касаются самой карты.
        if !spread { screen = .map }
    }

    /// Только для снимков: показать вместо открытой страницы ту же страницу,
    /// нарисованную соседским способом. Так две росписи можно сличить
    /// пиксель в пиксель, а не рассуждать о них по памяти.
    @Published var probingSide = false


    /// Просьбы открытой странице (P965): вернуться на сегодня, встать на
    /// план или дневник, на самый верх, открыть вложение по кнопке над
    /// клавиатурой. Их смотрит одна страница.
    let asks = PageAsks()

    /// Перелистнуть день — пальцем или стрелкой шапки (P424, P441, P443).
    /// Больше половины окна занимает дневник — новая страница на заголовке
    /// «Дневник», и назад, и вперёд; иначе — на плане. У будущего дня
    /// дневника нет — он на плане сам (`diaryOpen`).
    func turn(_ step: Int, _ store: DayStore) {
        asks.landOnDiary = lookingAtDiary
        asks.landing += 1
        store.move(by: step)
    }
    /// Открытая страница сейчас больше дневник, чем план (P424).
    var lookingAtDiary = false
    /// Где верх нижней строки разделов на экране — по нему листок настроек
    /// кончается над ней (P424).
    @Published var barTop: CGFloat = 0

    /// Вернулись после долгой паузы: всё открытое поверх убирается, на
    /// экране «Сегодня», вкладка — та, что выбрана в настройках (P346).
    /// Следующая смена экрана — сразу, без хода плашки (P583): виджет,
    /// напоминание, возвращение после паузы. Человек должен сразу увидеть
    /// «День», а не прежний экран, на который потом наезжает плашка.
    var instant = false

    func startOver(_ store: DayStore) {
        if screen != .today { instant = true }
        overlays.roller = nil
        overlays.openedPhoto = nil
        var still = Transaction()
        still.disablesAnimations = true
        withTransaction(still) {
            overlays.showingSettings = false
            overlays.settingsPull = nil
            screen = .today
            // Картотека закрыта и лента у дня (P1040, автор: «включаешь
            // первый запуск — страница „Сегодня“ перестаёт уезжать вверх или
            // вниз»): если настройки открыли из картотеки, она оставалась
            // открытой под новым днём, и тянуть лист было нельзя.
            if deck.isLive {
                go(.closeNow)
                ribbon.release()
                ribbon.park()
            }
        }
        tab = .plan
        if !store.isToday { store.go(to: DayStore.today()) }
        asks.freshStart += 1
        homeAsk &+= 1
    }

    /// Просьба трём частям iPad (P1408): большим — «Сегодня». Большую часть
    /// там ставит только нижняя строка (P1261), и после паузы на большом
    /// оставался календарь.
    @Published var homeAsk = 0

    /// Где закрыли приложение: экран, вкладка, день и какое было «сегодня»
    /// (P686). Открываясь вновь — после запуска или фона, — приложение
    /// встаёт там же; если «сегодня» сменилось, то на «День» сегодняшний.
    func rememberLeft(_ store: DayStore) {
        let d = UserDefaults.standard
        d.set(["today", "calendar", "map", "search"][[Screen.today, .calendar, .map, .search].firstIndex(of: screen) ?? 0],
              forKey: "left.screen")
        d.set(tab.rawValue, forKey: "left.tab")
        d.set(Vault.stamp(store.date), forKey: "left.day")
        d.set(Vault.stamp(DayStore.today()), forKey: "left.today")
        d.set(Date().timeIntervalSince1970, forKey: "left.at")
    }

    /// После скольких минут без приложения оно открывается на сегодняшнем
    /// дне, даже если сутки не сменились (P1232; полчаса вместо 4 часов —
    /// P1375, автор: «после получаса надо, чтобы открывалась сегодняшняя
    /// страница»).
    static let awayMinutes: Double = 30

    /// Сутки сменились и «День» уже сегодняшний: больше не новые (P711).
    func noteToday() {
        UserDefaults.standard.set(Vault.stamp(DayStore.today()), forKey: "left.today")
        UserDefaults.standard.removeObject(forKey: "left.at")
    }

    /// Новые сутки с тех пор, как закрыли, — или приложения не было
    /// дольше `awayMinutes` (P1232, автор: «открывает поутру — если была
    /// открыта страничка с предыдущим днём, должна быть с сегодняшним»).
    /// Нет сведений — нет.
    func newDaySinceLeft() -> Bool { Self.newDaySinceLeft() }

    static func newDaySinceLeft() -> Bool {
        let d = UserDefaults.standard
        guard let t = d.string(forKey: "left.today") else { return false }
        if t != Vault.stamp(DayStore.today()) { return true }
        let at = d.double(forKey: "left.at")
        return at > 0 && Date().timeIntervalSince1970 - at >= Self.awayMinutes * 60
    }

    /// Новые сутки или полчаса без приложения — на миг запуска (P1416).
    /// Запомнено, пока его не стёр `noteToday`: приложение становится
    /// активным раньше первого экрана, и при возвращении в строй отметка
    /// «новый день» стиралась — а следом первый экран спрашивал её и
    /// открывал вчерашний (или тот, что смотрели последним) день.
    private let awayAtLaunch = Shell.newDaySinceLeft()

    /// Холодный запуск: встать там, где закрыли (P686).
    func restoreLeft(_ store: DayStore) {
        guard !Vault.isPreview, !awayAtLaunch, !newDaySinceLeft() else { return }
        let d = UserDefaults.standard
        if let raw = d.string(forKey: "left.tab"), let t = DayTab(rawValue: raw) { tab = t }
        if let st = d.string(forKey: "left.day"), let day = Vault.date(from: st), day != store.date {
            store.go(to: day)
        }
        let target: Screen
        switch d.string(forKey: "left.screen") {
        case "calendar": target = .calendar
        case "map": target = .map
        case "search": target = .search
        default: target = .today
        }
        if target != .today {
            instant = true
            screen = target
            // Лента — не плашка в стопке, а продолжение дня (P777).
            go(.place(open: target == .search))
        }
    }

    /// Просьба календарю вернуться к нынешнему месяцу или году. Поднимается из меню календаря; выполняет сам календарь.
    @Published var calendarHome = false
    /// «Дневник» — маленький экран iPad лёжа (P1439): без «＋», пера и «⋯».
    @Published var daySmall = false
    /// Широкий iPad (P1212, P1214): приложение — колонкой, а дела дня
    /// календаря — справа от неё.
    @Published var spread = false
    /// Ширина колонки календаря на широком iPad (P1228): сетка месяца или
    /// года с переключателем; дела дня справа — всё остальное окно.
    @Published var calendarColumn: CGFloat = 0

    /// Лента картотеки (P777): прошлое, место дня, будущее — одной
    /// прокруткой. Сама не публикуется: её сдвиги смотрит только день.
    let ribbon = Ribbon()
    /// Что на экране в разделе «День» — одним значением (P921, `Deck`).
    /// Лежит у ленты: ступени посадки смотрят её виды. Меняет только
    /// `go(_:)`; тянут ли лист, открыта ли картотека, с какой стороны,
    /// садится ли карточка — всё читается из него (P928).
    var deck: Deck { ribbon.deck }

    /// Строка поиска и где искать (P964): своё состояние — каждую букву
    /// смотрит одна картотека, а не всё, что смотрит на оболочку.
    let search = SearchState()

    /// Насколько страница «Дня» поднята над клавиатурой поиска (P931):
    /// считает строка поиска (`SearchBar.pageLift`, P969), поднимает оболочка.
    @Published var searchLift: CGFloat = 0
    /// Насколько лист и корешок «Сегодня» при этом остаются внизу (P1288):
    /// клавиатура закрывает корешок, над ней он не едет.
    @Published var searchSpine: CGFloat = 0
    /// Полоска «Сегодня» торчит снизу и за неё можно взяться (P1291): тогда
    /// и страница по бокам от нижней строки и под ней поднимает «Сегодня».
    @Published var todayLow = false

    /// Короткие сообщения человеку (P933): своё состояние — показ и уход
    /// сообщения не пересчитывают экран.
    let notices = Notices()

    /// Сказать человеку, почему ничего не произошло.
    func say(_ text: String, for seconds: Double = 2.3) {
        notices.say(text, for: seconds)
    }

    /// Писать в день нельзя (P1105): своя причина, а не чужая — запись едет
    /// из iCloud, архив новее приложения, день впереди. Окна покупки здесь
    /// больше нет: план правится и в бесплатной части (P1306).
    func closed(_ reason: String) {
        say(reason)
    }

    /// Коснулись дневника мимо его текста — пустого места или заголовка
    /// (P1457). Будущий день — дневника ещё нет: касание уходит в план
    /// (P1063). Иначе — курсор в конец записи (P1110).
    func touchDiary(_ store: DayStore) {
        if store.isFuture {
            guard store.canEditPlan else { return closed(store.closedReason) }
            asks.newTask += 1
        } else {
            guard store.canEditDiary else { return closed(store.closedReason) }
            DiaryEditor.active?.focusEnd()
        }
    }

    /// Открыть экран, названный в переменной окружения, — для снимков.
    ///
    /// Нужно, чтобы у каждой сборки был снимок каждого экрана, а не одного.
    /// Иначе про интерфейс приходится рассуждать по памяти, а память врёт.
    ///
    /// Ставится ещё дважды, через полторы и через четыре секунды: с 101-й
    /// снимки календаря, поиска, меню, настроек и соседних дней выходили
    /// страницей «Сегодня» — что-то при запуске возвращало приложение на
    /// неё раньше, чем снималось (P448). Повтор делает снимки надёжными;
    /// всё, что он ставит, — те же значения, второй раз ничего не сдвигает.
    /// Тяга листа для снимка (P1341) — уже начата.
    private var liftHeld = false
    /// Тяга листа для снимка: сколько точек (P1341).
    static let previewLift = Notification.Name("preview.lift")

    func openRequestedScreen(_ store: DayStore) {
        guard Vault.isPreview,
              let name = ProcessInfo.processInfo.environment["CHRONOTHECA_SCREEN"]
        else { return }
        applyScreen(name, store)
        for delay in [1.5, 4.0] {
            DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
                self?.applyScreen(name, store)
            }
        }
    }

    private func applyScreen(_ name: String, _ store: DayStore) {
        let cal = Calendar.current
        let today = DayStore.today()
        func day(_ k: Int) -> Date { cal.date(byAdding: .day, value: k, to: today) ?? today }
        // Облачко «…помнишь?» — только на своих снимках: на снимке плана
        // его нет, иначе открытая страница не сойдётся с соседской
        // (P114, P408).
        hideCloud = !["remember", "diary"].contains(name)
        // Мультфильм — только на своём снимке (P1057).
        Intro.shared.endPreview()
        switch name {
        case "diary":     tab = .diary
        case "calendar":  CalendarView.previewStart = day(-7); screen = .calendar
        case "search", "searchdeep": screen = .search
        case "settings":  overlays.showingSettings = true
        case "map":       screen = .map
        case "mappoint":  screen = .map; map.previewPoint += 1
        // Окно «Время» (P874) — у первого дела с временем, иначе у первого.
        case "roller":
            let first = store.tasks.first { $0.time != nil } ?? store.tasks.first
            if let first, overlays.roller?.id != first.id { overlays.roller = .init(id: first.id) }
        case "remember":  tab = .diary; previewRemember += 1
        // Дни — от сегодняшнего, а не шагом: повтор не уводит дальше.
        case "past":      if store.date != day(-1) { store.go(to: day(-1)) }
        case "editing":
            if store.date != day(-1) { store.go(to: day(-1)) }
            store.setEditing(.plan, true)
        case "future":
            if store.date != day(1) { store.go(to: day(1)) }
            tab = .diary
        // Будущий день с точкой под делом — проверке касаний (P1457).
        case "futurepoint":
            if store.date != day(1) { store.go(to: day(1)) }
            if let i = store.planRows.firstIndex(where: \.isTask),
               !store.planRows.contains(where: { $0.verbatim?.contains("geo:") == true }) {
                store.planRows.insert(.verbatim("[Boston Manor](geo:51.49520,-0.32460)"), at: i + 1)
            }
        case "side":      probingSide = true
        case "intro":     Intro.shared.showStillForPreview()
        // Первый запуск — «Начать» и «Где хранить записи» (P1072): прежний
        // снимок голого запуска давно показывал окно покупки.
        case "welcome":   overlays.trialWelcome = true
        // Окно покупки — снимок для проверки Apple (P1144).
        case "purchase":
            Task { @MainActor in
                Purchase.preview = true
                Purchase.shared.open()
            }
        case "filefuture":
            // Картотека будущего (P771, P773): вместо снимка «Списка»
            // календаря, которого больше нет.
            screen = .search
        default: break
        }
        // Лист «Сегодня» чуть подняли пальцем и держат (P1341, видео автора
        // по 441: шов у низа листа в начале подъёма): «lift12» — на 12
        // точек. Тяга — тем же путём, что от пальца (`DaySheet`), после
        // последней расстановки экрана выше, и не отпускается.
        // «pastlift120» — то же у вчерашнего листа (P1352: свой низ у
        // прошлого и будущего).
        if name.hasPrefix("pastlift"), store.date != day(-1) { store.go(to: day(-1)) }
        let liftTail = name.hasPrefix("pastlift") ? name.dropFirst(8) : name.hasPrefix("lift") ? name.dropFirst(4) : nil
        if let liftTail, let points = Double(liftTail) {
            if !liftHeld {
                liftHeld = true
                // Первые движения могут уйти на то, чтобы поставить ленту
                // под день (`Ribbon.begin`), — поэтому движений с запасом.
                for k in 0...30 {
                    DispatchQueue.main.asyncAfter(deadline: .now() + 5.0 + Double(k) * 0.05) {
                        NotificationCenter.default.post(name: Self.previewLift, object: nil,
                                                        userInfo: ["amount": CGFloat(points) * CGFloat(min(10, max(1, k))) / 10])
                    }
                }
            }
            return
        }
        // Для снимков — сразу, без хода (P799: разделы — лента вбок).
        instant = true
        go(.place(open: screen == .search, name == "filefuture" ? .future : .past))
    }

}

/// Замер замираний экрана для проверок (P573): только когда приложение
/// запустила проверка и назвала файл. Раз в 50 мс из стороннего потока
/// спрашиваем главный: ответил позже чем через 250 мс — экран стоял;
/// записываем, сколько и на каком разделе. Робот проверок сам медлителен
/// на больших экранах — по этому файлу видно, что медлит именно
/// приложение.
enum LagWatch {
    private static var screen = "?"
    static func note(_ now: Shell.Screen) { screen = "\(now)" }

    static func start() {
        guard Vault.isUITest,
              let path = ProcessInfo.processInfo.environment["CHRONOTHECA_TRACE"], !path.isEmpty
        else { return }
        let url = URL(fileURLWithPath: path)
        let thread = Thread {
            while true {
                let asked = Date()
                let answered = DispatchSemaphore(value: 0)
                var place = "?"
                DispatchQueue.main.async {
                    place = screen
                    answered.signal()
                }
                answered.wait()
                let stood = Date().timeIntervalSince(asked)
                if stood > 0.25 {
                    let line = String(format: "%@ экран стоял %.2f с (%@)\n",
                                      ISO8601DateFormatter().string(from: asked), stood, place)
                    if let handle = try? FileHandle(forWritingTo: url) {
                        handle.seekToEndOfFile()
                        handle.write(Data(line.utf8))
                        try? handle.close()
                    } else {
                        try? line.write(to: url, atomically: true, encoding: .utf8)
                    }
                }
                Thread.sleep(forTimeInterval: 0.05)
            }
        }
        thread.start()
    }
}

/// Что-то несут пальцем — дело, событие, снимок (P799): пока несут, разделы
/// не листаются вбок. Сообщают план и запись; слушает оболочка.
enum Hold {
    static var report: ((Bool) -> Void)?
}

/// Где вид на экране — для переноса пальцем (P833). Свайп вбок между
/// разделами двигает весь «День» по горизонтали каждый кадр; прежде каждое
/// дело, полоска, точка и заголовок на каждом кадре заново записывали своё
/// место, а точки ещё и перерисовывались — свайп шёл двадцатью кадрами в
/// секунду вместо шестидесяти («дискретность», видео автора к 252). Теперь
/// место записывается, только когда меняется высота или размер: по
/// горизонтали после свайпа всё встаёт туда же, где было.
extension View {
    func trackFrame(appear: @escaping (CGRect) -> Void,
                    change: @escaping (CGRect) -> Void,
                    gone: @escaping () -> Void = {}) -> some View {
        modifier(FrameTrack(appear: appear, change: change, gone: gone))
    }
}

private struct FrameTrack: ViewModifier {
    let appear: (CGRect) -> Void
    let change: (CGRect) -> Void
    let gone: () -> Void
    final class Last { var rect: CGRect? }
    @State private var last = Last()

    func body(content: Content) -> some View {
        content
            .onGeometryChange(for: CGRect.self) { proxy in
                proxy.frame(in: .global)
            } action: { now in
                guard let before = last.rect else {
                    last.rect = now
                    appear(now)
                    return
                }
                guard abs(before.minY - now.minY) > 0.5 || before.size != now.size else { return }
                last.rect = now
                change(now)
            }
            .onDisappear {
                last.rect = nil
                gone()
            }
    }
}
