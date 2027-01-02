import Foundation
import CoreLocation

/// Половина дня: план или дневник (P970; прежде `Shell.Tab`). Лежит в
/// нижнем слое: по ней хранилище знает, чей файл правят и куда класть в корзину.
enum DayTab: String, CaseIterable, Identifiable {
    case plan = "План"
    case diary = "Дневник"
    var id: String { rawValue }

    /// Чей это файл в папке записей — для корзины (P300).
    var vaultFolder: Vault.Folder { self == .diary ? .diary : .planner }
}


/// Один день: файл плана и файл дневника.
///
/// Держит ровно то, что сейчас на экране, и ничего сверх того. Уходя со дня,
/// пишет на диск; приходя на день — читает с диска. Никакой своей копии данных.
final class DayStore: ObservableObject {

    /// Положили снимок — весть для подсказок экрана (P970: нижний слой о
    /// подсказках не знает, он только сообщает).
    static let photoAdded = Notification.Name("chronotheca.photoAdded")

    /// День в прошлом: план такого дня выцветает целиком (решение P16),
    /// а дневник остаётся контрастным в любом возрасте.
    var isPast: Bool { date < DayStore.today() }

    /// День ещё не наступил.
    var isFuture: Bool { date > DayStore.today() }
    var isToday: Bool { date == DayStore.today() }

    /// План правится в любой день — и в прошедший тоже, теми же жестами,
    /// что сегодняшний (P381: «Править этот день» убрано). Нельзя только,
    /// пока файл плана не скачан из iCloud.
    /// План правится и в бесплатной части (P1306, отменяет «только в полной»
    /// P1132): предел там — на новые дела, `canAddTask`.
    var canEditPlan: Bool { !away.contains(.planner) && !Vault.newer }

    /// Своих дел в бесплатной части — три в день (P1306). События Календаря
    /// iPhone не строки плана и не считаются; дела, пришедшие переносом,
    /// повтором или из другого места, видны и отмечаются все — закрыто
    /// только добавление четвёртого здесь.
    static let freeTasks = 3

    /// Можно завести ещё одно дело.
    var canAddTask: Bool {
        canEditPlan && (Plus.open || tasks.filter { !PlanRow.blank($0) }.count < Self.freeTasks)
    }

    /// Дневник живёт назад: вчерашнее дописывают и через неделю (решение P63).
    /// И вперёд (P1459): письмо себе, мысли к поездке. Ряд вложений внизу
    /// страницы лежит в том же файле (P961) и правится вместе с записью.
    var canEditDiary: Bool { !away.contains(.diary) && !Vault.newer }

    /// Файлов-вложений у дня: ряд внизу и вложения в тексте, без точек
    /// (P1134) — считается по самому файлу дня, без своих счётчиков.
    var fileCount: Int {
        var links = photos
        for link in Self.attachmentLinks(in: diaryText) where !links.contains(link) { links.append(link) }
        // Рукопись пером — не вложение бесплатной части: её пишут на самом
        // листе пера (P1363).
        return links.filter { !Diary.isPoint($0) && !Handwriting.isLink($0) }.count
    }

    /// Можно положить ещё одно вложение: в полной части — сколько угодно, в
    /// бесплатной — одно в сутки (P1134).
    var canAttach: Bool { canEditDiary && (Plus.open || fileCount == 0) }

    /// Файлы дня, которые лежат, но не прочитались — чаще всего ещё не
    /// скачаны из iCloud. Писать в такой день нельзя: пустая страница на
    /// экране не значит пустой файл на диске (решение P182).
    @Published private(set) var away: Set<Vault.Folder> = []

    /// Запись изменили в другом месте, пока она была открыта здесь, и правки
    /// оказались с обеих сторон. Своя правка положена рядом; человеку надо
    /// сказать, где она (решение P183).
    @Published var conflict: String?

    /// «Править этот день» — открывает прошедший день плана для правки.
    /// Включается вручную в меню страницы и гаснет при уходе со дня — чтобы
    /// нельзя было забыть его включённым.
    ///
    /// Прежде это был режим изменений для любого дня и обеих вкладок
    /// (P211). Теперь перенос, порядок, удаление и отметка «сделано» —
    /// долгим нажатием, без всякого режима (P362), и режим остался только
    /// там, где он и правда что-то открывает: в прошедшем плане.
    @Published var editingTabs: Set<DayTab> = []

    func setEditing(_ tab: DayTab, _ on: Bool) {
        if on, tab == .plan, isPast { editingTabs.insert(tab) } else if !on { editingTabs.remove(tab) }
    }

    /// Почему в этот день писать нельзя.
    var closedReason: String {
        if away.isEmpty, Vault.newer { return Vault.newerReason }
        return T("Запись ещё едет из iCloud — как только доедет, можно писать.",
                 "This entry is still on its way from iCloud — you can write as soon as it arrives.")
    }

    /// Заголовок дня: ближние дни зовутся по имени, дальние — днём недели.
    var title: String {
        let n = Calendar.current.dateComponents([.day], from: DayStore.today(), to: date).day ?? 0
        switch n {
        case -2: return T("Позавчера", "Two days ago")
        case -1: return T("Вчера", "Yesterday")
        case  0: return T("Сегодня", "Today")
        case  1: return T("Завтра", "Tomorrow")
        case  2: return T("Послезавтра", "In two days")
        default: return Ru.weekday(date).capitalized
        }
    }

    /// Через столько без правки дневник ставит новую отметку времени.
    static let stampGap: TimeInterval = 60 * 60

    @Published var date: Date
    @Published var planRows: [PlanRow] = [] {
        didSet { notePlanChange(from: oldValue) }
    }

    // MARK: Шаг назад и вперёд в плане (P261)

    /// Прежние состояния плана — для «шага назад», и отменённые — для
    /// «шага вперёд». Только открытый день и пока он открыт.
    @Published private(set) var planBack: [[PlanRow]] = []
    @Published private(set) var planAhead: [[PlanRow]] = []
    /// Чтение с диска и сами шаги в историю не пишутся.
    private var quietPlan = false
    private var planTouched = Date.distantPast

    /// Правка плана — в историю. Буквы, набранные без остановки, — один
    /// шаг, а не по шагу на букву.
    private func notePlanChange(from old: [PlanRow]) {
        guard !quietPlan, old != planRows else { return }
        let now = Date()
        if now.timeIntervalSince(planTouched) > 1.2 {
            planBack.append(old)
            if planBack.count > 60 { planBack.removeFirst() }
            stepped(.plan)
        }
        planTouched = now
    }

    // MARK: Шаг назад и вперёд по всей странице (P408)

    /// План и дневник — одна страница: стрелка шага отменяет последнюю
    /// правку, где бы она ни была. Какая сторона правилась в каком
    /// порядке — здесь; сами прежние состояния — в своих стопках.
    private var backOrder: [DayTab] = []
    private var aheadOrder: [DayTab] = []

    /// Новая правка: шаги вперёд больше некуда делать — ни в плане, ни в
    /// дневнике.
    private func stepped(_ tab: DayTab) {
        backOrder.append(tab)
        if backOrder.count > 120 { backOrder.removeFirst() }
        planAhead = []
        diaryAhead = []
        aheadOrder = []
    }

    var canUndo: Bool {
        (!planBack.isEmpty && canEditPlan) || (!diaryBack.isEmpty && canEditDiary)
    }
    var canRedo: Bool {
        (!planAhead.isEmpty && canEditPlan) || (!diaryAhead.isEmpty && canEditDiary)
    }

    /// Шаг назад — там, где правили последним.
    func undo() {
        while let tab = backOrder.popLast() {
            if tab == .plan, !planBack.isEmpty { undoPlan(); aheadOrder.append(.plan); return }
            if tab == .diary, !diaryBack.isEmpty { undoDiary(); aheadOrder.append(.diary); return }
        }
        // Порядок потерян (стопки обрезались) — что осталось.
        if !diaryBack.isEmpty { undoDiary(); aheadOrder.append(.diary) }
        else if !planBack.isEmpty { undoPlan(); aheadOrder.append(.plan) }
    }

    /// Шаг вперёд — то, что отменили последним.
    func redo() {
        while let tab = aheadOrder.popLast() {
            if tab == .plan, !planAhead.isEmpty { redoPlan(); backOrder.append(.plan); return }
            if tab == .diary, !diaryAhead.isEmpty { redoDiary(); backOrder.append(.diary); return }
        }
        if !diaryAhead.isEmpty { redoDiary(); backOrder.append(.diary) }
        else if !planAhead.isEmpty { redoPlan(); backOrder.append(.plan) }
    }

    func undoPlan() {
        guard canEditPlan, let back = planBack.popLast() else { return }
        quietPlan = true
        planAhead.append(planRows)
        planRows = back
        quietPlan = false
        planTouched = .distantPast
        save()
    }

    func redoPlan() {
        guard canEditPlan, let ahead = planAhead.popLast() else { return }
        quietPlan = true
        planBack.append(planRows)
        planRows = ahead
        quietPlan = false
        planTouched = .distantPast
        save()
    }

    @Published var diaryTitle: String = ""
    /// Текст записи. Не `@Published` (P1370): на этот предмет подписаны
    /// около 30 видов — календарь, карта, лента разделов, — и каждая буква
    /// при наборе пересчитывала их все. Перемена извне (загрузка дня, шаг
    /// назад, расшифровка, вложение) сообщается сразу; набор в поле
    /// (`typeDiary`) — сразу, только если запись стала пустой или
    /// непустой, а остальное — одним сообщением, когда пальцы замерли.
    /// Сам текст всегда свежий: сохранение и все, кто его читают, видят
    /// последнюю букву.
    var diaryText: String = "" {
        willSet { if !typingDiary { objectWillChange.send() } }
        didSet { noteDiaryChange(from: DiarySnap(text: oldValue, answers: answers)) }
    }
    private var typingDiary = false
    private var diaryCatchUp: DispatchWorkItem?

    /// Набор в поле записи (P1370): поле уже показывает этот текст, и
    /// пересчитывать ради него весь экран не нужно.
    func typeDiary(_ text: String) {
        guard text != diaryText else { return }
        let wasEmpty = diaryText.isEmpty
        typingDiary = true
        diaryText = text
        typingDiary = false
        settlePhotos()
        scheduleSave()
        diaryCatchUp?.cancel()
        if wasEmpty != text.isEmpty {
            objectWillChange.send()
            return
        }
        let item = DispatchWorkItem { [weak self] in self?.objectWillChange.send() }
        diaryCatchUp = item
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4, execute: item)
    }

    // MARK: Шаг назад и вперёд в дневнике (P312)

    /// То же самое, что шаг назад и вперёд в плане (P261), но для текста
    /// записи. Только открытый день и пока он открыт.
    /// Запись и ответы «Как прошло?» — одна тетрадь, один шаг (P439).
    struct DiarySnap: Equatable {
        var text: String
        var answers: [String: String]
    }
    @Published private(set) var diaryBack: [DiarySnap] = []
    @Published private(set) var diaryAhead: [DiarySnap] = []
    private var quietDiary = false
    private var diaryTouched = Date.distantPast

    /// Правка записи — в историю. Буквы, набранные без остановки, — один
    /// шаг, а не по шагу на букву.
    private func noteDiaryChange(from old: DiarySnap) {
        guard !quietDiary, old != DiarySnap(text: diaryText, answers: answers) else { return }
        let now = Date()
        if now.timeIntervalSince(diaryTouched) > 1.2 {
            diaryBack.append(old)
            if diaryBack.count > 60 { diaryBack.removeFirst() }
            stepped(.diary)
        }
        diaryTouched = now
    }

    func undoDiary() {
        guard canEditDiary, let back = diaryBack.popLast() else { return }
        quietDiary = true
        diaryAhead.append(DiarySnap(text: diaryText, answers: answers))
        keepAttachments(from: diaryText, to: back.text)
        diaryText = back.text
        answers = back.answers
        quietDiary = false
        diaryTouched = .distantPast
        save()
    }

    /// Шаг назад или вперёд убирает из текста снимок, голос или файл —
    /// они возвращаются в полоску, а не пропадают со страницы (P380):
    /// бросок из полоски в текст и его отмена — одна пара шагов.
    private func keepAttachments(from old: String, to new: String) {
        let gone = DayStore.attachmentLinks(in: old).filter {
            !DayStore.attachmentLinks(in: new).contains($0) && !photos.contains($0)
        }
        photos.append(contentsOf: gone)
    }

    /// Все вложения записи: своей строкой, рядом и посреди фразы.
    static func attachmentLinks(in text: String) -> [String] {
        var out: [String] = []
        for line in text.components(separatedBy: "\n") {
            for link in Diary.links(in: line) + Diary.anywhere(in: line).map(\.link) where !out.contains(link) {
                out.append(link)
            }
        }
        return out
    }

    func redoDiary() {
        guard canEditDiary, let ahead = diaryAhead.popLast() else { return }
        quietDiary = true
        diaryBack.append(DiarySnap(text: diaryText, answers: answers))
        keepAttachments(from: diaryText, to: ahead.text)
        diaryText = ahead.text
        answers = ahead.answers
        quietDiary = false
        diaryTouched = .distantPast
        save()
    }

    @Published var answers: [String: String] = [:] {
        didSet { noteDiaryChange(from: DiarySnap(text: diaryText, answers: oldValue)) }
    }
    /// Ссылки на фотографии дня, как они записаны в файле (P200).
    @Published var photos: [String] = []
    /// Где человек был в этот день — «широта, долгота» в шапке дневника
    /// (A9, P207). Ставится только его рукой, кнопкой на карте.
    @Published var place: String?
    /// Погода, когда отмечено место: «+12°, туман» (P208).
    @Published var weather: String?

    /// Когда дневник правили в последний раз. Лежит в шапке файла, чтобы
    /// отметка времени вела себя одинаково и после перезапуска приложения.
    private var lastEdit: Date?

    private let vault: Vault

    init(vault: Vault, date: Date = DayStore.today()) {
        self.vault = vault
        self.date = date
        load()
    }

    static func today(_ now: Date = Date()) -> Date {
        // День начинается в полночь (P915; прежде граница суток
        // настраивалась, P17).
        Calendar.current.startOfDay(for: now)
    }

    // MARK: - Дела

    /// Дела дня — без строк, которые приложение не разбирало.
    var tasks: [PlanRow] { planRows.filter { $0.isTask } }

    func index(of id: UUID) -> Int? { planRows.firstIndex { $0.id == id } }

    func addTask() -> UUID? {
        guard canAddTask else { return nil }
        let row = PlanRow.task("")
        planRows.append(row)
        return row.id
    }

    // MARK: - События Календаря (P376)

    /// Записать отметку события: сделано или убрано из плана этого дня.
    /// Строка с тем же ключом заменяется, иначе добавляется в конец.
    func setMark(_ mark: DayEvents.Mark) {
        guard canEditPlan else { return }
        if let i = planRows.firstIndex(where: { $0.verbatim.flatMap(DayEvents.Mark.parse)?.key == mark.key }) {
            planRows[i].verbatim = mark.line
        } else {
            planRows.append(.verbatim(mark.line))
        }
        save()
    }

    /// Строки плана — в новом порядке (P1248): дела и события Календаря
    /// ставят пальцем между любыми строками, со всем, что под ними.
    func arrange(_ order: [PlanItem], events: [DayEvents.Shown]) {
        guard canEditPlan else { return }
        planRows = PlanOrder.arranged(planRows, order: order, events: events)
        save()
    }

    /// Перенести дело в план другого дня (P383) — вместе со снимками и
    /// точками под ним. Сперва дело вписывается в файл того дня, и только
    /// когда запись удалась, уходит отсюда: при сбое дело остаётся на
    /// месте, а не пропадает. Перенос трогает два файла, поэтому «шаг
    /// назад» после него начинается заново: иначе он вернул бы дело сюда,
    /// не убрав его оттуда, — и дело стало бы двумя.
    func moveTask(_ id: UUID, to day: Date) -> Bool {
        guard canEditPlan, let i = index(of: id), planRows[i].isTask,
              !Calendar.current.isDate(day, inSameDayAs: date) else { return false }
        var end = i + 1
        while end < planRows.count, let line = planRows[end].verbatim,
              Plan.isAttachmentRow(line) {
            end += 1
        }
        var block = Array(planRows[i..<end])
        // В другой день дело уходит само по себе, без серии: повтор
        // остаётся в своих днях.
        block[0].repeats = nil
        guard Repeats.add(block, on: day, vault: vault) else { return false }
        quietPlan = true
        planRows.removeSubrange(i..<end)
        quietPlan = false
        planBack = []
        planAhead = []
        save()
        return true
    }

    func delete(_ id: UUID) {
        guard canEditPlan, let i = index(of: id) else { return }
        // Дело из серии — спросить: только этот день или и следующие (P359).
        if planRows[i].repeats != nil {
            seriesAsk = SeriesAsk(row: id, delete: true)
            return
        }
        planRows.remove(at: i)
        save()
    }

    // MARK: - Повторяющиеся дела (P359)

    /// Вопрос «только этот день или этот и все следующие».
    struct SeriesAsk: Identifiable {
        let id = UUID()
        let row: UUID
        let delete: Bool
    }
    @Published var seriesAsk: SeriesAsk?

    /// Каким дело серии было, когда день читали или когда о нём спросили в
    /// последний раз: по нему видно, что его поправили.
    private var seriesSeen: [UUID: PlanRow] = [:]
    /// Как дело называлось, когда по нему искали ответ «Как прошло?».
    private var named: [UUID: String] = [:]

    /// Дело переименовали — его ответ «Как прошло?» идёт за ним (P1484):
    /// ответ в файле привязан к названию и прежде терялся из виду.
    func renamed(_ id: UUID) {
        guard let i = index(of: id) else { return }
        let old = named[id] ?? "", now = planRows[i].text
        named[id] = now
        guard canEditDiary, old != now, !Repeats.blank(old), !Repeats.blank(now),
              let said = answers[old], !said.isEmpty, (answers[now] ?? "").isEmpty,
              !planRows.contains(where: { $0.isTask && $0.text == old }) else { return }
        var moved = answers
        moved[now] = said
        moved[old] = nil
        answers = moved
    }

    private func noteSeries() {
        named = Dictionary(planRows.map { ($0.id, $0.text) }, uniquingKeysWith: { a, _ in a })
        seriesSeen = Dictionary(uniqueKeysWithValues:
            planRows.filter { $0.repeats != nil }.map { ($0.id, $0) })
    }

    /// Дальний край: на год вперёд от сегодня или от открытого дня, что
    /// позже.
    private func seriesHorizon(_ every: Repeat.Every) -> Date {
        let cal = Calendar.current
        let base = max(cal.startOfDay(for: Date()), date)
        return cal.date(byAdding: .day, value: Repeats.horizon(for: every), to: base) ?? base
    }

    /// Поставить делу повтор: оно само встанет в файлы будущих дней на год
    /// вперёд. Возвращает, во сколько дней вписано.
    @discardableResult
    func startSeries(_ id: UUID, every: Repeat.Every) -> Int {
        // Новый повтор — в полной части (P1308): иначе три дела в день
        // обходились бы повтором в другие дни.
        guard canEditPlan, Plus.open, let was = index(of: id) else { return 0 }
        if planRows[was].repeats != nil { stopSeries(id) }
        guard let i = index(of: id) else { return 0 }
        let row = planRows[i]
        let series = Repeats.newID()
        planRows[i].repeats = Repeat(every: every, series: series)
        save()
        var s = Series(id: series, every: every.rawValue, anchor: Vault.stamp(date),
                       until: Vault.stamp(date), time: row.time, bell: row.bell,
                       text: row.text, missed: nil)
        Repeats.extend(&s, through: seriesHorizon(every), vault: vault, open: date)
        ReadyPages.shared.forget()
        NotificationCenter.default.post(name: Repeats.changed, object: nil)
        // Список не прочитался — не пишем поверх (P427): дела в файлах дней
        // уже стоят, без списка их только не будут дописывать дальше.
        if let list = Repeats.list(vault) { Repeats.save(list + [s], vault) }
        noteSeries()
        syncUpcomingReminders()
        return Repeats.written(s, after: date).count - (s.missed?.count ?? 0)
    }

    /// Перестать повторять: будущие повторы уходят из файлов, этот день
    /// остаётся обычным делом.
    func stopSeries(_ id: UUID) {
        guard canEditPlan, let i = index(of: id), let r = planRows[i].repeats else { return }
        dropFuture(r.series)
        planRows[i].repeats = nil
        save()
        noteSeries()
        syncUpcomingReminders()
    }

    /// Убрать будущие повторы серии и саму серию.
    private func dropFuture(_ series: String) {
        let list = Repeats.list(vault)
        // Дни берутся и из списка серий, и из самих файлов: списка могло не
        // оказаться (не перенесли с архивом, ещё в iCloud) — тогда прежде
        // удалялся только этот день (P427).
        var days = Set(Repeats.scan(series, after: date, vault: vault))
        if let s = list?.first(where: { $0.id == series }) {
            days.formUnion(Repeats.written(s, after: date))
        }
        // Не вышло где-то — не забывать (P1340): серия остаётся в списке
        // остановленной, и эти дни дочищаются при возвращении.
        let left = Repeats.clear(series, from: Array(days), vault: vault, open: date)
        Edits.shared.noteRuleGone(vault.root, series, since: Vault.stamp(date))
        guard var list else { return }
        if left.isEmpty {
            guard list.contains(where: { $0.id == series }) else { return }
            list.removeAll { $0.id == series }
        } else if let k = list.firstIndex(where: { $0.id == series }) {
            list[k].stopped = true
            list[k].missed = left.map(Vault.stamp)
        } else {
            list.append(Series(id: series, every: Repeat.Every.day.rawValue, anchor: Vault.stamp(date),
                               until: Vault.stamp(date), time: nil, bell: nil, text: "",
                               missed: left.map(Vault.stamp), stopped: true))
        }
        Repeats.save(list, vault)
    }

    /// Дело серии поправили — название, время, напоминание. Спросить,
    /// только ли здесь (P359).
    func checkSeries(_ id: UUID) {
        guard let i = index(of: id), planRows[i].repeats != nil,
              let seen = seriesSeen[id] else { return }
        let now = planRows[i]
        guard now.text != seen.text || now.time != seen.time || now.bell != seen.bell else { return }
        // Повтор поставили делу без названия, а назвали потом (P1315):
        // название сразу во все дни серии, без вопроса — «только этот
        // день» оставлял на будущих днях пустые дела.
        if Repeats.blank(seen.text), !Repeats.blank(now.text) {
            answerSeries(SeriesAsk(row: id, delete: false), all: true)
            return
        }
        seriesAsk = SeriesAsk(row: id, delete: false)
    }

    /// Ответ на вопрос: `all` — этот день и все следующие. Вопрос
    /// передаётся сам: окно вопроса могло уже закрыться и забыть его.
    func answerSeries(_ ask: SeriesAsk, all: Bool) {
        seriesAsk = nil
        guard canEditPlan, let i = index(of: ask.row), let r = planRows[i].repeats else { return }
        if ask.delete {
            planRows.remove(at: i)
            save()
            if all { dropFuture(r.series) }
        } else if all {
            let row = planRows[i]
            var list = Repeats.list(vault)
            let k = list?.firstIndex(where: { $0.id == r.series })
            var days = Set(Repeats.scan(r.series, after: date, vault: vault))
            if let list, let k { days.formUnion(Repeats.written(list[k], after: date)) }
            for day in days.sorted() {
                _ = Repeats.edit(r.series, on: day, vault: vault) { rows, j in
                    rows[j].text = row.text
                    rows[j].time = row.time
                    rows[j].bell = row.bell
                }
            }
            ReadyPages.shared.forget()
            NotificationCenter.default.post(name: Repeats.changed, object: nil)
            // Каким повтор был: по списку, а нет его — по этому же делу до
            // правки (P1448).
            let before = k.flatMap { list?[$0].fields } ?? seriesSeen[row.id].map(EditLog.fields)
            if let before {
                let now = EditLog.fields(row).filter { ["title", "time", "bell"].contains($0.key) }
                Edits.shared.noteRule(vault.root, r.series, was: before, now: now, since: Vault.stamp(date))
            }
            if let k, list != nil {
                list![k].text = row.text
                list![k].time = row.time
                list![k].bell = row.bell
                Repeats.save(list!, vault)
            }
        }
        noteSeries()
        syncUpcomingReminders()
    }

    /// Строки дела и всего, что стоит прямо под ним (P628).
    func blockIDs(of id: UUID) -> [UUID] {
        guard let i = index(of: id) else { return [] }
        return planRows[i..<blockEnd(of: i)].map(\.id)
    }

    /// Где кончается дело вместе с тем, что стоит прямо под ним: снимки и
    /// точки. Отметки событий Календаря и прочие строки — уже не его.
    private func blockEnd(of i: Int) -> Int {
        var end = i + 1
        while end < planRows.count, let line = planRows[end].verbatim,
              Plan.isAttachmentRow(line) {
            end += 1
        }
        return end
    }

    /// Переставить строку-точку или снимок между делами — на столько
    /// видимых строк, на сколько её протащили (P226). Невидимые строки
    /// файла остаются, где были.
    /// Строки плана, которые видно на странице и между которыми ходят
    /// точки и снимки: дела, снимки и точки — по порядку.
    var shownRowIDs: [UUID] { shownIndices.map { planRows[$0].id } }

    private var shownIndices: [Int] {
        planRows.indices.filter { k in
            planRows[k].isTask || planRows[k].verbatim.map {
                Diary.picture(in: $0) != nil || Geo.point(in: $0) != nil
            } ?? false
        }
    }

    func moveLine(_ id: UUID, by steps: Int) {
        guard canEditPlan, steps != 0, let i = index(of: id) else { return }
        let shown = shownIndices
        guard let p = shown.firstIndex(of: i) else { return }
        let q = min(max(p + steps, 0), shown.count - 1)
        guard q != p else { return }
        let row = planRows.remove(at: i)
        var target = shown[q]
        if target > i { target -= 1 }
        planRows.insert(row, at: steps > 0 ? target + 1 : target)
        save()
    }

    /// День словами — чтобы поделиться им в сообщении или письме (P249).
    /// Строки-вложения не передаются: это пути в папке, другому человеку
    /// они ничего не скажут; точки — словами и координатами.
    func shareText() -> String {
        var out = Ru.weekday(date).capitalized + ", " + Ru.longDate(date)
        // Вместе с событиями Календаря — как на странице (P1483).
        let events = DayEvents.shown(DayEvents.cachedItems(for: date), marks: DayEvents.marks(in: planRows))
        let plan = PlanOrder.rows(planRows, events: events).filter { !$0.text.isEmpty }
        if !plan.isEmpty {
            out += T("\n\nПлан:\n", "\n\nPlan:\n") + plan.map { row in
                (row.done ? "✓ " : "• ") + (row.time.map { Clock.show($0) + " " } ?? "") + row.text
            }.joined(separator: "\n")
        }
        let went = plan.compactMap { row -> String? in
            guard let said = answers[row.text].map({ Diary.worded($0) }), !said.isEmpty else { return nil }
            return Geo.stripped(row.text) + ": " + said
        }
        if !went.isEmpty { out += "\n\n" + T("Как прошло?", "How did it go?") + "\n" + went.joined(separator: "\n") }
        let lines = diaryText.components(separatedBy: "\n").compactMap { line -> String? in
            if !Diary.links(in: line).isEmpty { return nil }
            if let point = Geo.point(in: line) { return "📍 " + point.label }
            return line
        }
        let text = lines.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
        if !diaryTitle.isEmpty || !text.isEmpty {
            out += T("\n\nДневник", "\n\nDiary")
            if !diaryTitle.isEmpty { out += " — " + diaryTitle }
            out += ":\n" + text
        }
        return out
    }

    // MARK: - Дни

    func go(to newDate: Date) {
        prune()
        save()
        // Уходим с дня, который не записался: причина — дальше с нами (P900).
        if let why = failed.values.first { owedElsewhere = why }
        editingTabs = []
        weatherAsked = false
        planBack = []
        planAhead = []
        diaryBack = []
        diaryAhead = []
        backOrder = []
        aheadOrder = []
        date = Calendar.current.startOfDay(for: newDate)
        retries = 0
        load()
    }

    func move(by days: Int) {
        go(to: Calendar.current.date(byAdding: .day, value: days, to: date) ?? date)
    }

    /// Пустые дела — при уходе со дня; брошенное пустое дело на открытом
    /// дне убирает сам план, когда курсор из него ушёл (P1410).
    func prune() {
        // Дело с одним временем или напоминанием — уже дело (P406).
        // Только если есть что убирать (P491): `removeAll` даже вхолостую
        // сообщал экрану об изменении — на каждом касании внизу всё
        // перерисовывалось до смены раздела.
        if planRows.contains(where: PlanRow.blank) { planRows.removeAll(where: PlanRow.blank) }
    }

    // MARK: - Отметка времени в дневнике

    /// Человек набрал текст в конце записи. Час до новой отметки времени
    /// считается только от этого (P519): правка плана, ответов «Как
    /// прошло?», вложений и прежних строк в счёт не идёт.
    func noteWriting() { lastEdit = Date() }

    /// Отметка времени для первой буквы новой строки — один раз (P403):
    /// когда запись пуста или с последнего набора прошёл час (P520). Прежде
    /// её ещё «взводило» открытие поля — вместе с переносом курсора в конец
    /// (отменено P607).
    func takeStamp() -> String? {
        guard let stamp = peekStamp() else { return nil }
        lastEdit = Date()
        return stamp
    }

    /// Отметка времени, если пора её ставить, — без пометки «писали»: для
    /// надиктованной строки, чьё время рисуется сразу и вписывается после
    /// диктовки (P869, P1042, P1073). Пометка — когда напишут.
    func peekStamp() -> String? {
        guard canEditDiary else { return nil }
        let stale = lastEdit.map { Date().timeIntervalSince($0) > DayStore.stampGap } ?? true
        guard stale else { return nil }
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        // Дописывая прошедший день — с датой, когда писал (P227, P232).
        // 12 часов — «09:41 PM» (P602): две цифры часа, как и у 24-х, —
        // по ним отметка узнаётся в тексте.
        f.dateFormat = (Clock.twelve ? "hh:mm a" : "HH:mm") + (isToday ? "" : " dd.MM.yy")
        return f.string(from: Date()) + " "
    }

    /// Строка «Здоровья» — касанием, в конец записи (P378).
    func addHealthLine(_ line: String) {
        guard canEditDiary else { return }
        let body = diaryText.trimmingCharacters(in: .whitespacesAndNewlines)
        diaryText = (body.isEmpty ? "" : body + "\n\n") + "♥ " + line
        save()
    }

    /// Расшифровка голоса (P378): под строкой записи, если она в тексте;
    /// иначе — новым абзацем в конце записи.
    func addTranscript(_ text: String, after link: String) {
        guard canEditDiary else { return }
        let line = Diary.line(link)
        var lines = diaryText.components(separatedBy: "\n")
        if let i = lines.firstIndex(where: { $0.trimmingCharacters(in: .whitespaces) == line }) {
            lines.insert(text, at: i + 1)
            diaryText = lines.joined(separator: "\n")
        } else {
            let body = diaryText.trimmingCharacters(in: .whitespacesAndNewlines)
            diaryText = (body.isEmpty ? "" : body + "\n\n") + text
        }
        save()
    }

    /// Положить фотографию в папку и сослаться на неё из ряда внизу
    /// страницы — в файле дневника (P961).
    ///
    /// В закрытый день и в день, который ещё не скачан из iCloud, её не
    /// положить (P182, P200).
    @discardableResult
    func addPhoto(_ data: Data, camera: Bool = false) -> Bool {
        guard canAttach, let link = vault.addPhoto(data, for: date) else { return false }
        if camera { CameraShots.mark(link) }
        attach(link)
        NotificationCenter.default.post(name: DayStore.photoAdded, object: nil)
        return true
    }

    /// Положить голос или документ в его папку и сослаться на него из файла
    /// дня — там же, где лежат фотографии (P209).
    @discardableResult
    func addAttachment(_ data: Data, to kind: Vault.Folder, name: String) -> Bool {
        guard canAttach,
              let link = vault.addAttachment(data, to: kind, name: name, for: date)
        else { return false }
        attach(link)
        return true
    }

    /// Корень папки записей — для рукописи пера (P1363).
    var handRoot: URL? { vault.root }

    /// Рукопись пера — в ряд вложений дня, раз (P1363).
    func attachHand(_ link: String) {
        guard canEditDiary, !photos.contains(link) else { return }
        attach(link)
    }

    /// Рукопись пера ещё на странице: в ряду вложений или в тексте записи.
    func hasHand(_ link: String) -> Bool {
        photos.contains(link) || Self.attachmentLinks(in: diaryText).contains(link)
    }

    /// В ряд внизу страницы (P665) — в файле дневника, и в будущем дне тоже
    /// (P961).
    private func attach(_ link: String) {
        photos.append(link)
        save()
    }

    /// Убрать вложение из ряда внизу страницы; сам файл остаётся в папке.
    /// Удалить файл — `removeAttachment(delete: true)`: в корзину на 30 дней
    /// (P371).
    func removePhoto(at index: Int) {
        guard canEditDiary, photos.indices.contains(index) else { return }
        photos.remove(at: index)
        save()
    }

    /// Убрать вложение со страницы и, если просят, удалить сам файл — в
    /// корзину на 30 дней (P371). Возвращает, что сказать человеку.
    func removeAttachment(at index: Int, delete: Bool) -> String {
        guard canEditDiary, photos.indices.contains(index) else { return closedReason }
        let link = photos[index]
        removePhoto(at: index)
        // У точки нет файла — она просто уходит со страницы (P588).
        if Diary.isPoint(link) { return T("Точка убрана со страницы.", "The place is removed from the page.") }
        return trashed(link, from: .diary, delete: delete)
    }

    /// Крестик у снимка под делом плана (P623): он уходит из плана, файл
    /// остаётся в папке или идёт в корзину на 30 дней. Что сказать — в ответе.
    func removePlanRowPhoto(_ link: String, delete: Bool) -> String {
        guard canEditPlan else { return closedReason }
        guard takeOutPlanPhoto(link) else { return "" }
        save()
        // У точки нет файла — она просто уходит со страницы (P588).
        if Diary.isPoint(link) { return T("Точка убрана со страницы.", "The place is removed from the page.") }
        return trashed(link, from: .plan, delete: delete)
    }

    /// Что сказать, когда вложение ушло со страницы: файл остался в папке
    /// или ушёл в корзину на 30 дней (P371).
    private func trashed(_ link: String, from tab: DayTab, delete: Bool) -> String {
        guard delete else {
            return T("Убрано со страницы. Сам файл остался в папке.", "Removed from the page. The file stays in the folder.")
        }
        switch FileTrash.put(link, from: date, tab: tab == .plan ? "plan" : "diary", vault: vault) {
        case .trashed:
            return T("Файл в корзине на 30 дней. Вернуть — Настройки → Корзина.",
                     "The file is in the trash for 30 days. Restore it in Settings → Trash.")
        case .stillUsed(let day):
            return T("Убрано со страницы. Файл нужен ещё в записи за \(day) — он остался в папке.",
                     "Removed from the page. The file is still used on \(day), so it stays in the folder.")
        case .failed:
            return T("Убрано со страницы. Файл удалить не вышло — он остался в папке.",
                     "Removed from the page. The file could not be deleted — it stays in the folder.")
        }
    }

    /// Снимок, брошенный из полоски в текст, уходит из полоски: он теперь
    /// стоит на своём месте в записи, и дважды его показывать незачем (P204).
    func settlePhotos() {
        // И в ответах «Как прошло?»: снимок встал в строку ответа (P407).
        let said = answers.values.filter { $0.contains("](") }
        // Точка без названия — `geo:…` без скобок (P588).
        guard !photos.isEmpty, diaryText.contains("](") || diaryText.contains("geo:") || !said.isEmpty
        else { return }
        let placed = photos.filter { link in
            diaryText.contains(Diary.line(link)) || said.contains { $0.contains(Diary.line(link)) }
        }
        guard !placed.isEmpty else { return }
        photos.removeAll { placed.contains($0) }
    }


    /// День дополнен версией с другого устройства (P570) — растёт, чтобы
    /// экран сказал об этом.
    @Published var syncNotice = 0

    /// Записать точку — как всё новое, в ленту внизу страницы (P588): в
    /// ленту дневника, а в день, который ещё не наступил, — в ленту плана.
    /// Оттуда её переносят туда, где ей место. Прежде точка вставала сразу
    /// на место курсора — в текст, в дело, в ответ (P213, P240, P276, P407).
    @discardableResult
    func writePoint(_ point: GeoPoint) -> Bool {
        guard canEditDiary else { return false }
        attach(Geo.pointLine(point))
        return true
    }

    /// Убрать из открытого дня все точки в этом месте (P985: своё место
    /// удаляют «и из дневника») — из ленты, из текста, из рядов плана.
    /// Сколько убрано.
    @discardableResult
    func removePoints(at spot: CLLocationCoordinate2D) -> Int {
        let here: (GeoPoint) -> Bool = { Geo.same($0.at, spot) }
        var count = 0
        if canEditDiary {
            let kept = photos.filter { link in
                guard Diary.isPoint(link), let point = Geo.point(in: link) else { return true }
                return !here(point)
            }
            if kept.count != photos.count {
                count += photos.count - kept.count
                photos = kept
            }
        }
        if canEditDiary {
            let (text, n) = Geo.removing(here, from: diaryText)
            if n > 0 {
                diaryText = text
                count += n
            }
        }
        if canEditPlan {
            var rows = planRows
            var emptied: Set<Int> = []
            var n = 0
            for r in rows.indices {
                guard let line = rows[r].verbatim else { continue }
                let (text, got) = Geo.removing(here, from: line)
                guard got > 0 else { continue }
                n += got
                if text.trimmingCharacters(in: .whitespaces).isEmpty {
                    emptied.insert(r)
                } else {
                    rows[r].verbatim = text
                }
            }
            if n > 0 {
                planRows = rows.enumerated().filter { !emptied.contains($0.offset) }.map(\.element)
                count += n
            }
        }
        if count > 0 { save() }
        return count
    }

    /// Снимок в ряду под делом — на другое место в том же ряду (P409).
    /// `slot` — перед каким снимком встать (по ряду до переноса).
    func reorderPlanPhoto(_ link: String, in row: UUID, to slot: Int) {
        guard canEditPlan, let r = index(of: row), let line = planRows[r].verbatim else { return }
        var links = Plan.items(in: line)
        guard let from = links.firstIndex(of: link) else { return }
        let to = min(max(slot > from ? slot - 1 : slot, 0), links.count - 1)
        guard to != from else { return }
        links.remove(at: from)
        links.insert(link, at: to)
        planRows[r].verbatim = links.map(Diary.line).joined(separator: " ")
        save()
    }

    /// Снимок или точка — в ряд под делом, за теми, что там уже есть; нет
    /// ряда — заводится новый (P630).
    private func addToPhotoRow(_ line: String, under task: UUID) {
        guard let i = index(of: task) else { return }
        let at = i + 1
        if at < planRows.count, let row = planRows[at].verbatim, Plan.isPhotoRow(row) {
            planRows[at].verbatim = row.trimmingCharacters(in: .whitespaces) + " " + line
        } else {
            planRows.insert(.verbatim(line), at: at)
        }
    }

    /// Вложение или точка из записи дневника — в план, под дело (P409).
    /// Снимок — в ряд снимков под делом, точка — своей строкой. `false` —
    /// не встало, и в записи оно остаётся.
    @discardableResult
    func textToPlan(_ piece: String, under task: UUID) -> Bool {
        guard canEditPlan, index(of: task) != nil else { return false }
        let line = piece.trimmingCharacters(in: .whitespaces)
        if let link = Diary.picture(in: line), Diary.kind(of: link) == .photo {
            addToPhotoRow(line, under: task)
        } else if Geo.point(in: line) != nil {
            // Точка — в тот же ряд, одним местом (P630).
            addToPhotoRow(line, under: task)
        } else if !Diary.objects(in: line).isEmpty {
            // Голос и файл — в тот же ряд, что снимок (стадия 3): тот же
            // квадрат, те же действия.
            addToPhotoRow(line, under: task)
        } else {
            return false
        }
        save()
        return true
    }

    /// Вставить точку в текст там, где стоит курсор, — прямо в строку,
    /// отделив пробелами (P259). Возвращает текст и место курсора за
    /// вставкой.
    static func insert(_ line: String, into text: String, at caret: Int?) -> (String, Int) {
        // Точка, снимок, голос — всегда своей строкой (P380): строку не
        // рвут пополам, точка встаёт следующей строкой за абзацем, где
        // стоит курсор; пустая строка под курсором занимается ею самой.
        let ns = text as NSString
        guard let caret, caret >= 0, caret <= ns.length else {
            let body = text.replacingOccurrences(of: "\\s+$", with: "",
                                                 options: .regularExpression)
            let out = body + (body.isEmpty ? "" : "\n") + line
            return (out, (out as NSString).length)
        }
        let para = ns.paragraphRange(for: NSRange(location: min(caret, ns.length), length: 0))
        var end = para.location + para.length
        if end > para.location, ns.character(at: end - 1) == 10 { end -= 1 }
        let content = ns.substring(with: NSRange(location: para.location, length: end - para.location))
        if content.trimmingCharacters(in: .whitespaces).isEmpty {
            let out = ns.replacingCharacters(in: NSRange(location: para.location,
                                                         length: end - para.location), with: line)
            return (out, para.location + (line as NSString).length)
        }
        let out = ns.replacingCharacters(in: NSRange(location: end, length: 0), with: "\n" + line)
        return (out, end + 1 + (line as NSString).length)
    }

    /// Снимок плана — под дело (P358): в строку снимков сразу под ним, в
    /// ряд с теми, что уже там. Откуда бы его ни взяли — из полоски или
    /// из-под другого дела, — там он больше не стоит.
    func putPlanPhoto(_ link: String, under id: UUID) {
        guard canEditPlan, takeOutPlanPhoto(link) else { return }
        place(link, under: id)
    }

    /// Поставить вложение в ряд сразу под делом (или завести такой ряд).
    private func place(_ link: String, under id: UUID) {
        guard let i = index(of: id) else { return }
        let next = i + 1
        if next < planRows.count, let line = planRows[next].verbatim, Plan.isPhotoRow(line) {
            planRows[next].verbatim = line.trimmingCharacters(in: .whitespaces) + " " + Diary.line(link)
        } else {
            planRows.insert(.verbatim(Diary.line(link)), at: next)
        }
        save()
    }

    /// Снимок плана — под событие Календаря (P625). Событие не наше дело и в
    /// файле не живёт, но его отметка — строка `- [ ] … (calendar #ключ)` —
    /// уже может там стоять; нет — она заводится, и снимки ложатся сразу под
    /// ней, в ряд с теми, что там есть.
    func putPlanPhoto(_ link: String, underEvent mark: DayEvents.Mark) {
        guard canEditPlan, takeOutPlanPhoto(link) else { return }
        place(link, underEvent: mark)
    }

    /// Поставить вложение в ряд сразу под отметкой события.
    private func place(_ link: String, underEvent mark: DayEvents.Mark) {
        let at: Int
        if let i = planRows.firstIndex(where: { $0.verbatim.flatMap(DayEvents.Mark.parse)?.key == mark.key }) {
            at = i
        } else {
            planRows.append(.verbatim(mark.line))
            at = planRows.count - 1
        }
        let next = at + 1
        if next < planRows.count, let line = planRows[next].verbatim, Plan.isPhotoRow(line) {
            planRows[next].verbatim = line.trimmingCharacters(in: .whitespaces) + " " + Diary.line(link)
        } else {
            planRows.insert(.verbatim(Diary.line(link)), at: next)
        }
        save()
    }

    /// Вложение из записи дневника — под событие Календаря (стадия 3). Как
    /// `putPlanPhoto(_:underEvent:)`, но строка уже готова: из записи ничего
    /// не вынимаем.
    func textToEvent(_ piece: String, underEvent mark: DayEvents.Mark) -> Bool {
        guard canEditPlan else { return false }
        let line = piece.trimmingCharacters(in: .whitespaces)
        guard !Diary.objects(in: line).isEmpty else { return false }
        let at: Int
        if let i = planRows.firstIndex(where: { $0.verbatim.flatMap(DayEvents.Mark.parse)?.key == mark.key }) {
            at = i
        } else {
            planRows.append(.verbatim(mark.line))
            at = planRows.count - 1
        }
        let next = at + 1
        if next < planRows.count, let row = planRows[next].verbatim, Plan.isPhotoRow(row) {
            planRows[next].verbatim = row.trimmingCharacters(in: .whitespaces) + " " + line
        } else {
            planRows.insert(.verbatim(line), at: next)
        }
        save()
        return true
    }

    /// Ряд снимков, что стоит сразу под отметкой этого события.
    func eventPhotoRow(_ key: String) -> PlanRow? {
        Plan.under(key, in: planRows)
    }

    /// Ключ события, под которым стоит этот ряд снимков; `nil` — не под событием.
    func eventOwner(of row: UUID) -> String? {
        guard let i = index(of: row), i > 0, let line = planRows[i].verbatim, Plan.isPhotoRow(line)
        else { return nil }
        return planRows[i - 1].verbatim.flatMap(DayEvents.Mark.parse)?.key
    }

    /// Снимок из-под дела — назад в полоску плана внизу (P358).
    /// Снимок из полоски внизу страницы — под дело плана (P408): полоска
    /// одна, в неё ложится всё новое, а под дело снимок переносят пальцем.
    func stripPhotoToPlan(_ link: String, under id: UUID) {
        guard canEditPlan, canEditDiary, index(of: id) != nil,
              let k = photos.firstIndex(of: link) else { return }
        photos.remove(at: k)
        place(link, under: id)
    }

    /// Вложение снизу страницы — под событие Календаря (P647), как под дело.
    func stripToEvent(_ link: String, underEvent mark: DayEvents.Mark) {
        guard canEditPlan, canEditDiary, let k = photos.firstIndex(of: link) else { return }
        photos.remove(at: k)
        place(link, underEvent: mark)
    }

    /// Точка из ленты — своей строкой под дело (P588): после самого дела и
    /// того, что уже стоит под ним.
    func stripPointToPlan(_ link: String, under id: UUID) {
        guard canEditPlan, canEditDiary, index(of: id) != nil,
              let k = photos.firstIndex(of: link) else { return }
        photos.remove(at: k)
        addToPhotoRow(Diary.line(link), under: id)
        save()
    }

    /// Снимок из-под дела — вниз: в ряд внизу страницы, в файл дневника, как
    /// всякое новое вложение (P623) — и в будущем дне тоже (P961).
    func returnPlanPhoto(_ link: String) {
        guard canEditPlan, canEditDiary, !photos.contains(link), takeOutPlanPhoto(link) else { return }
        photos.append(link)
        save()
    }

    /// Убрать снимок оттуда, где он стоит в плане. `false` — его там нет.
    private func takeOutPlanPhoto(_ link: String) -> Bool {
        for r in planRows.indices {
            guard let line = planRows[r].verbatim else { continue }
            let links = Plan.items(in: line)
            guard links.contains(link) else { continue }
            let rest = links.filter { $0 != link }
            if rest.isEmpty {
                planRows.remove(at: r)
            } else {
                planRows[r].verbatim = rest.map(Diary.line).joined(separator: " ")
            }
            return true
        }
        return false
    }

    /// Точку из заголовка дня — назад в текст записи, в конец (P358).
    func pointFromTitle(_ line: String) {
        guard canEditDiary, let r = diaryTitle.range(of: line) else { return }
        diaryTitle.removeSubrange(r)
        diaryTitle = diaryTitle.replacingOccurrences(of: "  ", with: " ")
            .trimmingCharacters(in: .whitespaces)
        diaryText = DayStore.insert(line, into: diaryText, at: nil).0
        save()
    }

    /// «Вниз» — в ряд внизу страницы, туда же, куда ложится новое вложение
    /// (P665; прежде — в конец текста, P620).
    func moveToEnd(_ link: String) {
        guard canEditDiary, cutFromDiary(link) else { return }
        photos.append(link)
        save()
    }

    /// Крестик у вложения в записи: оно уходит из текста, файл — в
    /// корзину на 30 дней или остаётся в папке (P409, P371).
    func deleteFromDiary(_ link: String, delete: Bool) -> String {
        guard canEditDiary else { return closedReason }
        guard cutFromDiary(link) else { return "" }
        save()
        if Diary.isPoint(link) { return T("Точка убрана со страницы.", "The place is removed from the page.") }
        return trashed(link, from: .diary, delete: delete)
    }

    /// Вынуть вложение из текста записи или из ответа «Как прошло?».
    /// `false` — его там нет.
    private func cutFromDiary(_ link: String) -> Bool {
        // Из ответа «Как прошло?» — вместе с пробелом перед ним (P407).
        if !diaryText.contains(Diary.line(link)),
           let hit = answers.first(where: { $0.value.contains(Diary.line(link)) }) {
            answers[hit.key] = hit.value.replacingOccurrences(of: " " + Diary.line(link), with: "")
                .replacingOccurrences(of: Diary.line(link), with: "")
                .trimmingCharacters(in: .whitespaces)
            return true
        }
        // Снимок ищется где угодно: своей строкой, в ряду (P348) или
        // посреди фразы (P357). Уходит вместе с одним пробелом или переводом
        // строки рядом — остальное остаётся как было.
        let ns = diaryText as NSString
        // Голос и файл стоят своей строкой `[имя](…)` (P377).
        let whole = ns.range(of: Diary.line(link))
        guard var cut = Diary.anywhere(in: diaryText).first(where: { $0.link == link })?.range
            ?? (whole.location == NSNotFound ? nil : whole)
        else { return false }
        let before = cut.location > 0 ? ns.character(at: cut.location - 1) : 10
        let after = NSMaxRange(cut) < ns.length ? ns.character(at: NSMaxRange(cut)) : 10
        if before == 10, after == 10 {
            if NSMaxRange(cut) < ns.length {
                cut.length += 1
            } else if cut.location > 0 {
                cut.location -= 1
                cut.length += 1
            }
        } else if after == 32 {
            cut.length += 1
        } else if before == 32 {
            cut.location -= 1
            cut.length += 1
        }
        diaryText = ns.replacingCharacters(in: cut, with: "")
            .replacingOccurrences(of: "\n{3,}", with: "\n\n", options: .regularExpression)
        return true
    }

    /// Записать погоду там, где человек сейчас. Только в сегодняшний день:
    /// погода — это «как было, когда писал», а не справка о прошлом (P208).
    /// Погода сегодняшнего дня — сама, без кнопки (P280). Её раньше
    /// приносила «геоточка»; кнопки нет (P264) — и погода пропала. Место
    /// нужно для погоды: iPhone один раз спросит разрешение; запретили —
    /// погоды нет, и больше не спрашиваем.
    func fetchWeatherIfNeeded() {
        // Погода — в полной части (P1306): записанная раньше видна и так.
        guard Prefs.weatherOn, Plus.open, isToday, canEditDiary, weather == nil, !weatherAsked else { return }
        let status = CLLocationManager().authorizationStatus
        guard status != .denied, status != .restricted else {
            weatherTrouble = T("Приложению не разрешено знать, где вы, — а погода нужна для "
                + "места. Настройки \(Device.word) → RollingDays → Геопозиция → «При использовании».",
                "The app may not know where you are, and weather needs a place. "
                + "\(Device.word) Settings → RollingDays → Location → “While Using the App”.")
            return
        }
        weatherAsked = true
        Locator.shared.current { [weak self] location in
            guard let self else { return }
            guard let location else {
                self.weatherTrouble = T("\(Device.word) не сказал, где вы сейчас. Попробую снова, "
                    + "когда вернётесь в приложение.",
                    "The \(Device.word) did not say where you are. I will try again when you come back.")
                self.weatherAsked = false
                return
            }
            self.noteWeather(at: location)
        }
    }
    private var weatherAsked = false

    /// Почему погоды нет — показывается в настройках под строкой «Погода»
    /// (P354). Пусто — всё в порядке или ещё не спрашивали.
    @Published var weatherTrouble: String?

    func noteWeather(at location: CLLocation) {
        guard isToday, canEditDiary else { return }
        let day = date
        Task { [weak self] in
            let got = await WeatherNote.now(at: location)
            await MainActor.run {
                guard let self else { return }
                switch got {
                case .success(let words):
                    self.weatherTrouble = nil
                    guard self.date == day else { return }
                    self.weather = words
                    self.save()
                case .failure(let error):
                    // Не вышло — спросим снова при следующем возвращении в
                    // приложение, а не никогда.
                    self.weatherTrouble = WeatherNote.explain(error)
                    self.weatherAsked = false
                }
            }
        }
    }

    /// Переставить вложение в полоске — перетаскиванием вбок в режиме
    /// изменений (P210).
    func movePhoto(from: Int, to: Int) {
        guard canEditDiary, from != to,
              photos.indices.contains(from), photos.indices.contains(to) else { return }
        photos.insert(photos.remove(at: from), at: to)
        save()
    }

    /// Все снимки дня одним рядом (P564): сначала стоящие в записи — по
    /// порядку, потом лента. Открытый снимок листается по нему вбок.
    var dayPhotos: [String] {
        var out: [String] = []
        for link in DayStore.attachmentLinks(in: diaryText) + photos
        where Diary.kind(of: link) == .photo && !out.contains(link) {
            out.append(link)
        }
        return out
    }


    /// Где лежит фотография дня.
    func photoURL(_ link: String) -> URL? { vault.mediaURL(link, for: date) }

    // MARK: - Диск

    // Что лежало на диске, когда день читали или писали в последний раз, и
    // как приложение тогда же видело этот день. По первому узнаётся чужая
    // правка, по второму — своя (решения P182, P183).
    private var seen: [Vault.Folder: String] = [:]
    /// Какой день прочитан последним (P991): свой файл того же дня
    /// перечитывать в поле не надо.
    private var loadedDate: Date?
    /// Куда писать след перечитывания (P991): «Замеры» живут в верхнем слое,
    /// нижний на них не смотрит (P970) — приложение подставляет сюда своё.
    static var trace: (String) -> Void = { _ in }
    private var loadedRoot: URL?
    private var mine: [Vault.Folder: String] = [:]
    private var retries = 0

    /// `merge` — две версии дня с разных устройств сперва сложить в одну
    /// (P570). Есть ли они, узнаётся в стороне (`lookForConflicts`, P807).
    func load(merge: Bool = false) {
        if merge {
            let mergedPlan = vault.mergeConflicts(.planner, for: date)
            let mergedDiary = vault.mergeConflicts(.diary, for: date)
            if mergedPlan || mergedDiary { syncNotice += 1 }
        }
        let plan = vault.reading(.planner, for: date)
        let diaryFile = vault.reading(.diary, for: date)
        var gone: Set<Vault.Folder> = []
        if plan == .away { gone.insert(.planner) }
        if diaryFile == .away { gone.insert(.diary) }
        away = gone
        // Недописанное с прошлого раза (P900): день показывается таким,
        // каким его писали, и запись в папку пробуется снова.
        var shown: [Vault.Folder: String] = [.planner: plan.text, .diary: diaryFile.text]
        var owed: Set<Vault.Folder> = []
        failed = [:]
        if Pending.any, let root = vault.root {
            for folder in [Vault.Folder.planner, .diary] where !gone.contains(folder) {
                guard let draft = Pending.draft(folder, date: date, root: root) else { continue }
                let disk = shown[folder] ?? ""
                if disk == draft.text {
                    Pending.drop(folder, date: date)
                } else if disk == draft.base {
                    shown[folder] = draft.text
                    owed.insert(folder)
                } else if let name = vault.writeAside(draft.text, folder: folder, for: date) {
                    // Файл с тех пор изменили в другом месте — своё рядом (P183).
                    Pending.drop(folder, date: date)
                    conflict = name
                }
            }
        }
        // Другие дни — заодно.
        settleOthers()

        // Файл тот же, что приложение само последний раз записало или
        // прочло (P991): чужой правки нет, а на экране — то же или новее
        // (набранное после записи). Перечитывать его в поле нельзя: поле
        // переписывалось поверх набора, и пропадали буквы, пробелы и
        // диктовка (замеры автора по 315: «поле переписано из записи»
        // посреди набора). Чужую правку и другой день — читаем как прежде.
        func own(_ folder: Vault.Folder, _ reading: String) -> Bool {
            loadedDate == date && loadedRoot == vault.root && !gone.contains(folder) && !owed.contains(folder)
                && reading == seen[folder] && shown[folder] == reading
        }
        let ownPlan = own(.planner, plan.text)
        let ownDiary = own(.diary, diaryFile.text)
        foreign = [.planner: DayFile(text: shown[.planner] ?? "").foreign(besides: Self.planKeys),
                   .diary: DayFile(text: shown[.diary] ?? "").foreign(besides: Self.diaryKeys)]
        loadedDate = date
        loadedRoot = vault.root
        DayStore.trace("день перечитан" + (merge ? " (вторая версия)" : "")
                        + (ownDiary ? " · запись своя, поле не трогали" : " · запись из файла"))

        if !ownPlan {
            quietPlan = true
            planRows = Plan.rows(from: DayFile(text: shown[.planner] ?? "").body)
            quietPlan = false
        }
        noteSeries()

        if !ownDiary {
            let file = DayFile(text: shown[.diary] ?? "")
            // План читается первым, поэтому названия дел уже известны — по ним
            // ответы «Как прошло?» разбираются без догадок (P155).
            let diary = Diary(body: file.body, known: planRows.map(\.text))
            diaryTitle = file.value("title") ?? ""
            // Загрузка с диска — не правка человека: как и план строкой выше,
            // в историю шага назад/вперёд не попадает (P327). Без этого первое
            // открытие дня (пустая запись до чтения файла) само вставало в
            // историю, и один шаг назад стирал всё написанное.
            quietDiary = true
            diaryText = Diary.rows(diary.text)
            answers = diary.answers
            quietDiary = false
            photos = diary.photos
            place = file.value("place")
            weather = file.value("weather")
            lastEdit = file.value("edited").flatMap(DayStore.moment(from:))
        }

        seen = [.planner: plan.text, .diary: diaryFile.text]
        // Свой файл не перечитан — «своим» остаётся то, что и правда легло
        // на диск: набранное после записи ещё должно записаться (P991).
        let wrote = mine
        mine = [.planner: planFile().text, .diary: diaryFileNow().text]
        if ownPlan { mine[.planner] = wrote[.planner] }
        if ownDiary { mine[.diary] = wrote[.diary] }
        // Недописанное — ещё не на диске: «своим» его не считаем, и запись
        // пойдёт сразу.
        if !owed.isEmpty {
            for folder in owed { mine[folder] = nil }
            DispatchQueue.main.async { [weak self] in self?.save() }
        }
        if away.isEmpty { retries = 0 } else { waitForCloud() }
        retryIfUnsaved()
        if !merge { lookForConflicts() }
        // Следом, не задерживая открытый день.
        ReadyPages.shared.warm(around: date, vault: vault)
    }

    /// Есть ли у открытого дня вторая версия с другого устройства (P570) —
    /// спрашивается в стороне от экрана (P807): вопрос идёт через iCloud и
    /// держал открытие каждого дня, на большом архиве — секундами. Нашлась
    /// — как при возвращении в приложение: сперва своя правка на диск,
    /// потом обе версии в одну и день перечитывается.
    private func lookForConflicts() {
        let day = date
        let files = [vault.file(.planner, for: day), vault.file(.diary, for: day)].compactMap { $0 }
        guard !files.isEmpty else { return }
        DispatchQueue.global(qos: .utility).async { [weak self] in
            let found = files.contains { NSFileVersion.unresolvedConflictVersionsOfItem(at: $0)?.isEmpty == false }
            guard found else { return }
            DispatchQueue.main.async {
                guard let self, self.date == day else { return }
                self.save()
                self.load(merge: true)
            }
        }
    }

    /// Сверить открытый день с диском.
    ///
    /// Зовётся, когда человек возвращается в приложение, и пока запись
    /// докачивается из iCloud. Сначала своё — записать, потом чужое —
    /// перечитать: так своя правка не пропадёт, а чужая не затрётся.
    func refresh() {
        guard vault.root != nil else { return }
        save()
        // Недописанное других дней — до папки, раз мы снова здесь (P900).
        settleOthers()
        let stale = [Vault.Folder.planner, .diary].contains { folder in
            let now = vault.reading(folder, for: date)
            if now == .away { return false }
            return away.contains(folder) || now.text != (seen[folder] ?? "")
        }
        // Пока приложение стояло, iCloud мог принести вторую версию дня —
        // её ищет `load`, а если перечитывать нечего — поиск отдельно (P807).
        if stale { load() } else {
            lookForConflicts()
            if !away.isEmpty { waitForCloud() }
        }
    }

    /// Пока файл дня едет из iCloud, заглядывать за ним каждые две секунды.
    private func waitForCloud() {
        guard retries < 60 else { return }
        retries += 1
        let day = date
        DispatchQueue.main.asyncAfter(deadline: .now() + 2) { [weak self] in
            guard let self, self.date == day, !self.away.isEmpty else { return }
            self.refresh()
        }
    }

    private var pendingSave: DispatchWorkItem?
    /// Растёт с каждой записью дня на диск: соседние страницы перечитывают
    /// свои дни, чтобы не показывать устаревшее (P439).
    @Published private(set) var savedTick = 0

    /// Запись не на каждую букву: иначе файл в iCloud переписывается
    /// десятки раз в минуту. Полсекунды тишины — и день на диске.
    func scheduleSave() {
        pendingSave?.cancel()
        let item = DispatchWorkItem { [weak self] in self?.save() }
        pendingSave = item
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5, execute: item)
    }

    func save() {
        pendingSave?.cancel()
        pendingSave = nil
        guard vault.root != nil else { return }
        // Оба файла собираются до записи: если один из них изменили в другом
        // месте и день придётся перечитать, правка во втором не должна
        // пропасть вместе с перечитыванием.
        let plan = planFile()
        let diary = diaryFileNow()
        let a = write(plan, to: .planner, keep: false)
        // Заголовок дня — это уже запись, даже если под ним пока нет ни строчки.
        let b = write(diary, to: .diary, keep: !diaryTitle.isEmpty || place != nil || weather != nil)
        if a || b { load() }
        retryIfUnsaved()
        // Готовая страница этого дня устарела (P679).
        ReadyPages.shared.forget(date)
        savedTick += 1
        // Напоминания дня — по тому, что теперь в плане (P260). Недокачанный
        // план не трогаем: пустой список снял бы настоящие напоминания.
        if !away.contains(.planner) { Reminders.sync(day: date, rows: planRows) }
        // Дела сегодняшнего дня — виджету (P382).
        if isToday, !away.contains(.planner) { WidgetShare.publish(day: date, rows: planRows) }
        // Сегодня записали — вечернее «запишите день» не придёт (P444).
        if isToday, Reminders.eveningHour >= 0 { Reminders.evening(todayWritten: todayWritten) }
    }

    /// В сегодняшнем дневнике есть хоть что-то: запись или ответ «Как прошло?».
    private var todayWritten: Bool {
        !diaryText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            || answers.values.contains { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
    }

    /// Чтение ближайших дней — в стороне от экрана и по очереди.
    private static let bellQueue = DispatchQueue(label: "chronotheca.bells", qos: .utility)

    /// Расставить напоминания на два месяца вперёд (P1480, прежде — две
    /// недели) — по файлам: колокольчик могли поставить на другом устройстве
    /// или в редакторе на Mac. Заодно — дела сегодняшнего дня виджету, даже
    /// если открыт другой день (P1483). `bells` — колокольчики есть.
    func syncUpcomingReminders(bells: (() -> Void)? = nil) {
        guard vault.root != nil else { return }
        let vault = vault
        let today = DayStore.today()
        Self.bellQueue.async {
            let cal = Calendar.current
            var days: [(Date, [PlanRow])] = []
            var away: [Date] = []
            for k in 0..<Reminders.ahead {
                guard let day = cal.date(byAdding: .day, value: k, to: today) else { continue }
                let reading = vault.reading(.planner, for: day)
                if reading == .away { away.append(day); continue }
                days.append((day, Plan.rows(from: DayFile(text: reading.text).body)))
            }
            Reminders.spread(days, away: away)
            let any = days.contains { $0.1.contains { $0.isTask && !$0.done && $0.bell != nil } }
            let now = days.first { $0.0 == today }?.1
            DispatchQueue.main.async {
                if let now { WidgetShare.publish(day: today, rows: now) }
                if any { bells?() }
            }
        }
    }

    /// Человек вернулся в приложение: сверить день с диском заново.
    func comeBack(newDay: Bool) {
        // Календарь могли поправить, пока приложение стояло (P1483).
        DayEvents.forgetCache()
        retries = 0
        // Пока приложение стояло, дни могли поправить в другом месте (P679).
        ReadyPages.shared.forget()
        // Сутки сменились, пока приложение стояло, — на настоящее сегодня
        // (P330); иначе остаёмся на открытом дне (P686).
        if newDay { go(to: DayStore.today()) } else { refresh() }
        // Вечерние напоминания — на неделю вперёд от нынешнего дня (P444).
        planEvening()
    }

    /// Расставить вечерние «запишите день» заново (P444); выключены — снять.
    func planEvening() {
        Reminders.evening(todayWritten: isToday && todayWritten)
    }

    /// План дня таким, каким он ляжет в файл.
    /// Чужие строки шапки открытого дня (P1476): метки из Obsidian и прочее.
    /// Прежде шапка собиралась заново из своих ключей, и при первой правке
    /// дня они стирались.
    private var foreign: [Vault.Folder: [MetaLine]] = [:]
    private static let planKeys = ["date"]
    private static let diaryKeys = ["date", "title", "place", "weather", "edited"]

    private func planFile() -> DayFile {
        var plan = DayFile(body: Plan.body(from: planRows))
        plan.set("date", Vault.stamp(date))
        plan.meta += foreign[.planner] ?? []
        return plan
    }

    /// Дневник дня таким, каким он ляжет в файл.
    private func diaryFileNow() -> DayFile {
        let order = tasks.map(\.text)
        var diary = DayFile(body: Diary(answers: answers, text: diaryText,
                                     photos: photos).body(order: order))
        diary.set("date", Vault.stamp(date))
        // В файл — без пробелов по краям: пробел в конце заголовка живёт
        // только пока его набирают (P529).
        let title = diaryTitle.trimmingCharacters(in: .whitespaces)
        if !title.isEmpty { diary.set("title", title) }
        if let place { diary.set("place", place) }
        if let weather { diary.set("weather", weather) }
        if let lastEdit { diary.set("edited", DayStore.moment(lastEdit)) }
        diary.meta += foreign[.diary] ?? []
        return diary
    }

    /// Записать день — но никогда не поверх того, чего приложение не видело.
    ///
    /// Три правила, и каждое закрывает свою дыру:
    ///
    /// 1. Файл не прочитался (ещё в iCloud) — не пишем вовсе. Пустая
    ///    страница на экране не значит пустой файл на диске (P182).
    /// 2. Файл изменили в другом месте, пока он был открыт здесь, — не
    ///    затираем. Своей правки нет — перечитываем чужую; есть — кладём
    ///    свою рядом и перечитываем чужую (P183).
    /// 3. Ничего не менялось — не переписываем: лишняя запись в iCloud
    ///    плодит версии и столкновения.
    ///
    /// Пустой день не оставляет следов: файл заводится, только когда в нём
    /// что-то есть. Иначе пролистывание недели вперёд засеяло бы папку
    /// десятком пустых файлов — а папка не наша, чтобы её засорять.
    ///
    /// `keep` — для того, что живёт в шапке, а не в тексте: день, у которого
    /// есть только заголовок, всё равно записан человеком и пропасть не должен.
    ///
    /// Возвращает `true`, если на диске оказалось не то, что приложение
    /// видело, и день надо перечитать.
    @discardableResult
    private func write(_ file: DayFile, to folder: Vault.Folder, keep: Bool) -> Bool {
        // Архив новее приложения — не писать и не класть в страховку (P953).
        guard !away.contains(folder), !Vault.newer else { return false }
        let ours = file.text
        guard ours != mine[folder] else { return false }

        let now = vault.reading(folder, for: date)
        if now == .away {
            away.insert(folder)
            waitForCloud()
            return false
        }
        if now.text != (seen[folder] ?? "") {
            // Та же правка пришла с другой стороны — делить нечего.
            if now.text == ours {
                seen[folder] = ours
                mine[folder] = ours
                return false
            }
            // Своя правка кладётся рядом. Не легла — день не перечитываем,
            // иначе она пропадёт: пусть остаётся на экране до следующей попытки.
            guard let name = vault.writeAside(ours, folder: folder, for: date) else {
                // И рядом не легла — в страховку (P900).
                failed[folder] = vault.problem ?? T("папка сейчас не открывается", "the folder won’t open right now")
                if let root = vault.root {
                    Pending.keep(ours, base: seen[folder] ?? "", folder: folder, date: date, root: root)
                }
                return false
            }
            failed[folder] = nil
            Pending.drop(folder, date: date)
            conflict = name
            return true
        }

        let empty = file.body.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        if empty && !keep && now.text.isEmpty { return false }
        vault.write(ours, to: folder, for: date)
        if let why = vault.problem {
            // Не записалось (P900): текст — в страховку внутри приложения,
            // на странице — строка, запись пробуется снова.
            failed[folder] = why
            if let root = vault.root {
                Pending.keep(ours, base: seen[folder] ?? "", folder: folder, date: date, root: root)
            }
        } else {
            // Что и когда поменяли в делах — помнится (P1448).
            if folder == .planner {
                Edits.shared.note(vault.root, day: Vault.stamp(date),
                                  was: Plan.rows(from: DayFile(text: now.text).body),
                                  now: Plan.rows(from: file.body))
            }
            seen[folder] = ours
            mine[folder] = ours
            failed[folder] = nil
            Pending.drop(folder, date: date)
        }
        return false
    }

    /// Какие файлы дня сейчас не записываются — и почему (P900).
    private var failed: [Vault.Folder: String] = [:] { didSet { noteUnsaved() } }
    /// Недописанное есть у других дней — оно лежит в страховке.
    private var owedElsewhere: String? { didSet { noteUnsaved() } }
    private func noteUnsaved() {
        let now = failed.values.first ?? owedElsewhere
        if now != unsaved { unsaved = now }
    }
    /// Запись дня не дошла до папки: причина — для строки на странице.
    /// Текст на экране цел и лежит в страховке; запись пробуется снова.
    @Published private(set) var unsaved: String?
    /// Недописанное с прошлого раза дошло до папки — сказать (P900).
    @Published var settledNotice = 0
    private var retrySave: DispatchWorkItem?

    /// Довести до папки недописанное других дней; что осталось — помнить,
    /// чтобы строка на странице не гасла, пока текст лежит в страховке.
    private func settleOthers() {
        guard let root = vault.root else { return }
        // Вложения, не дошедшие до папки (P904).
        if !settlingMedia, !PendingMedia.items(root: root).isEmpty {
            settlingMedia = true
            let got = PendingMedia.settle(vault, open: date) { [weak self] link, _ in
                // Прежде положенное «в план» — тоже в ряд дневника (P961).
                self?.attach(link)
            }
            settlingMedia = false
            if got > 0 { settledNotice += 1 }
        }
        let media = !PendingMedia.items(root: root).isEmpty
        guard Pending.any || media else {
            if owedElsewhere != nil { owedElsewhere = nil }
            return
        }
        if Pending.settle(vault, except: date) > 0 { settledNotice += 1 }
        let left = media || Pending.all(root: root).contains { $0.stamp != Vault.stamp(date) }
        let why = left ? (owedElsewhere ?? vault.problem
                          ?? T("папка сейчас не открывается", "the folder won’t open right now")) : nil
        if why != owedElsewhere { owedElsewhere = why }
    }

    private var settlingMedia = false

    /// Голос или снимок не лёг в папку (P904) — оставить у себя и доложить,
    /// когда папка вернётся. `false` — оставить не вышло или день закрыт
    /// для правки.
    func keepForLater(_ data: Data, kind: Vault.Folder, name: String) -> Bool {
        guard canEditDiary, let root = vault.root,
              PendingMedia.keep(data, kind: kind, name: name, date: date,
                                tab: "diary", root: root)
        else { return false }
        owedElsewhere = vault.problem ?? T("папка сейчас не открывается", "the folder won’t open right now")
        retryIfUnsaved()
        return true
    }

    /// Пока запись не проходит — пробовать каждые пять секунд, не дожидаясь
    /// следующей буквы.
    private func retryIfUnsaved() {
        retrySave?.cancel()
        retrySave = nil
        guard unsaved != nil else { return }
        let day = date
        let item = DispatchWorkItem { [weak self] in
            guard let self, self.date == day, self.unsaved != nil else { return }
            self.settleOthers()
            self.save()
        }
        retrySave = item
        DispatchQueue.main.asyncAfter(deadline: .now() + 5, execute: item)
    }

    /// То, что действительно лежит на диске — а не то, что помнит приложение.
    /// Нужно, чтобы проверять обещание: файлы источник, приложение только окно.
    func onDisk() -> String {
        let p = vault.read(.planner, for: date)
        let d = vault.read(.diary, for: date)
        return "\(Vault.Folder.planner.rawValue)\n\n\(p.isEmpty ? "(файла нет)\n" : p)\n"
             + "\(Vault.Folder.diary.rawValue)\n\n\(d.isEmpty ? "(файла нет)\n" : d)"
    }

    // MARK: - Мгновения

    private static let momentFormat = "yyyy-MM-dd'T'HH:mm"

    static func moment(_ date: Date) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = momentFormat
        return f.string(from: date)
    }

    static func moment(from text: String) -> Date? {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = momentFormat
        return f.date(from: text)
    }
}
