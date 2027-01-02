import Foundation

/// Пометка серии в строке дела (P359).
struct Repeat: Equatable {
    enum Every: String, CaseIterable {
        // «Каждый день» — для привычек (P378).
        case day, week, month, year

        /// Как это сказать на кнопке.
        var title: String {
            switch self {
            case .day:   return T("каждый день", "every day")
            case .week:  return T("каждую неделю", "every week")
            case .month: return T("каждый месяц", "every month")
            case .year:  return T("каждый год", "every year")
            }
        }
    }

    var every: Every
    var series: String
}

/// Серия повторяющегося дела: с какого дня, как часто, по какой день уже
/// вписана в файлы и каким дело пишется дальше.
struct Series: Codable, Equatable {
    var id: String
    var every: String
    /// День, от которого считаются повторы, — ГГГГ-ММ-ДД.
    var anchor: String
    /// По какой день повторы уже вписаны.
    var until: String
    var time: String?
    var bell: String?
    var text: String
    /// Дни, куда вписать не вышло — файл ещё в iCloud или был открыт;
    /// приложение попробует снова. У остановленной серии — дни, откуда
    /// дело ещё не убрано (P1340).
    var missed: [String]?
    /// Серию остановили («этот и все следующие»), но убрать дело вышло не
    /// из всех дней (P1340, автор: «часть пропала, часть осталась»): прежде
    /// такие дни забывались — серия уходила из списка, а дело оставалось
    /// в файлах навсегда. Теперь серия остаётся в списке остановленной, её
    /// не дописывают, а оставшиеся дни чистят при каждом возвращении.
    var stopped: Bool?

    var kind: Repeat.Every { Repeat.Every(rawValue: every) ?? .week }

    /// То, что меняют «этот и все следующие», — полями памяти о правках.
    var fields: [String: String] {
        ["title": text.trimmingCharacters(in: .whitespaces), "time": time ?? "", "bell": bell ?? ""]
    }
}

/// Повторяющиеся дела (P359).
///
/// Повтор — не правило внутри приложения, а настоящая строка дела в файле
/// каждого будущего дня, на год вперёд: откройте папку на Mac — дела там.
/// Приложение дописывает год вперёд, пока им пользуются.
///
/// Писать в файлы будущих дней — новое для приложения, поэтому правила
/// те же, что везде (P182, P183): файл читается напрямую; не прочитался
/// (ещё в iCloud) — день пропускается и пробуется снова позже; перед
/// записью файл читается ещё раз — его не поправили, пока мы его собирали.
/// В день, открытый на экране, фоном не пишется никогда: там правит
/// человек, и его правку не перебить.
enum Repeats {

    static let fileName = "repeats.json"
    /// На сколько дней вперёд вписываются повторы.
    static let horizon = 365

    /// Ежедневное дело — на месяц вперёд, а не на год: иначе одна привычка
    /// заводила бы 365 файлов. Месяц дописывается, пока приложением
    /// пользуются (P378).
    static func horizon(for kind: Repeat.Every) -> Int { kind == .day ? 31 : horizon }

    // MARK: - Список серий

    private static func url(_ vault: Vault) -> URL? {
        vault.folder(.service)?.appendingPathComponent(fileName)
    }

    static func load(_ vault: Vault) -> [Series] { list(vault) ?? [] }

    /// Список серий — или `nil`, если файл есть, но прочитать его нельзя
    /// (ещё в iCloud, испорчен). Тогда писать список нельзя: новый лёг бы
    /// поверх непрочитанного, и все серии пропали бы (P182, P427).
    static func list(_ vault: Vault) -> [Series]? {
        guard let url = url(vault) else { return nil }
        switch Vault.reading(at: url) {
        case .none: return []
        case .away: return nil
        case .text(let text):
            if text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return [] }
            return try? JSONDecoder().decode([Series].self, from: Data(text.utf8))
        }
    }

    /// Дни после `date`, в файлах которых стоит дело серии `id`. Нужно,
    /// когда серии нет в списке — список не перенесли с архивом или он ещё
    /// в iCloud: тогда «этот и все следующие» удаляли только этот день
    /// (P427). Смотрятся файлы плана на два года вперёд.
    static func scan(_ id: String, after date: Date, vault: Vault) -> [Date] {
        guard let root = vault.root else { return [] }
        let cal = Calendar.current
        let from = cal.startOfDay(for: date)
        let base = Vault.folder(.planner, in: root)
        let fm = FileManager.default
        var out: [Date] = []
        let year = cal.component(.year, from: from)
        for y in year...(year + 2) {
            let folder = base.appendingPathComponent(String(y))
            guard let names = try? fm.contentsOfDirectory(atPath: folder.path) else { continue }
            for name in names where name.hasSuffix(".md") && !name.hasPrefix(".") {
                guard let day = Vault.date(from: String(name.dropLast(3))), day > from,
                      case .text(let text) = Vault.reading(at: folder.appendingPathComponent(name),
                                                           coordinated: false),
                      text.contains(id) else { continue }
                let rows = Plan.rows(from: DayFile(text: text).body)
                if rows.contains(where: { $0.repeats?.series == id }) { out.append(day) }
            }
        }
        return out.sorted()
    }

    @discardableResult
    static func save(_ list: [Series], _ vault: Vault) -> Bool {
        guard let url = url(vault) else { return false }
        let coder = JSONEncoder()
        coder.outputFormatting = [.prettyPrinted, .sortedKeys]
        guard let data = try? coder.encode(list) else { return false }
        return Vault.write(data: data, to: url) == nil
    }

    /// Название пустое — дело «без названия».
    static func blank(_ text: String) -> Bool {
        text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    static func newID() -> String {
        let letters = Array("abcdefghijkmnopqrstuvwxyz23456789")
        return String((0..<6).map { _ in letters[Int.random(in: 0..<letters.count)] })
    }

    // MARK: - Дни повторов

    /// Дни серии строго после `after` и не позже `through`. Месяц и год
    /// считаются от первого дня серии: 31-е в коротком месяце — последний
    /// его день, 29 февраля в обычном году — 28-е.
    static func dates(_ every: Repeat.Every, anchor: Date, after: Date, through: Date) -> [Date] {
        let cal = Calendar.current
        let start = cal.startOfDay(for: anchor)
        let from = cal.startOfDay(for: after)
        let to = cal.startOfDay(for: through)
        var out: [Date] = []
        // Счёт — сразу около `after` (P1481): от первого дня серии повторы
        // кончались на двухтысячном, ежедневные — через пять с половиной лет.
        let gone: Int
        switch every {
        case .day:   gone = cal.dateComponents([.day], from: start, to: from).day ?? 0
        case .week:  gone = (cal.dateComponents([.day], from: start, to: from).day ?? 0) / 7
        case .month: gone = cal.dateComponents([.month], from: start, to: from).month ?? 0
        case .year:  gone = cal.dateComponents([.year], from: start, to: from).year ?? 0
        }
        let first = max(1, gone - 1)
        var k = first
        while k < first + 2000 {
            let next: Date?
            switch every {
            case .day:   next = cal.date(byAdding: .day, value: k, to: start)
            case .week:  next = cal.date(byAdding: .day, value: 7 * k, to: start)
            case .month: next = cal.date(byAdding: .month, value: k, to: start)
            case .year:  next = cal.date(byAdding: .year, value: k, to: start)
            }
            guard let day = next.map(cal.startOfDay(for:)), day <= to else { break }
            if day > from { out.append(day) }
            k += 1
        }
        return out
    }

    // MARK: - Запись в файлы дней

    /// Вписать дело серии в файл дня. `true` — оно там (вписано сейчас или
    /// уже было), `false` — не вышло, попробовать позже.
    static func put(_ s: Series, on date: Date, vault: Vault) -> Bool {
        // Дописывает приложение, а не человек: это не правка (P1448).
        change(on: date, vault: vault, note: false) { rows in
            guard !rows.contains(where: { $0.repeats?.series == s.id }) else { return false }
            var row = PlanRow.task(time: s.time, bell: s.bell, s.text)
            row.repeats = Repeat(every: s.kind, series: s.id)
            rows.append(row)
            return true
        }
    }

    /// Дописать строки в конец плана другого дня — дело, перенесённое
    /// свайпом вправо (P383). `false` — файл того дня не прочитался
    /// (ещё в iCloud) или изменился, пока его собирали: не пишем.
    static func add(_ rows: [PlanRow], on date: Date, vault: Vault) -> Bool {
        change(on: date, vault: vault) { list in
            list.append(contentsOf: rows)
            return true
        }
    }

    /// Поправить в файле дня строку дела серии или убрать её. `false` — не
    /// вышло (файл не прочитался или изменился).
    static func edit(_ id: String, on date: Date, vault: Vault, note: Bool = true,
                     _ apply: @escaping (inout [PlanRow], Int) -> Void) -> Bool {
        change(on: date, vault: vault, note: note) { rows in
            guard let i = rows.firstIndex(where: { $0.repeats?.series == id }) else { return false }
            apply(&rows, i)
            return true
        }
    }

    /// Прочитать файл плана дня, дать поправить строки, записать. `fix`
    /// возвращает `false`, если править нечего, — тогда файл не трогается.
    /// `note` — правка человека: запомнить, что и когда поменяли (P1448).
    private static func change(on date: Date, vault: Vault, note: Bool = true,
                               _ fix: (inout [PlanRow]) -> Bool) -> Bool {
        guard let url = vault.file(.planner, for: date) else { return false }
        let was = Vault.reading(at: url)
        if was == .away { return false }
        var file = DayFile(text: was.text)
        var rows = Plan.rows(from: file.body)
        let before = rows
        guard fix(&rows) else { return true }
        file.body = Plan.body(from: rows)
        if file.value("date") == nil { file.set("date", Vault.stamp(date)) }
        // Ещё раз с диска: файл могли поправить, пока мы его собирали.
        guard Vault.reading(at: url, coordinated: false) == was else { return false }
        guard Vault.write(file.text, to: url) == nil else { return false }
        if note { Edits.shared.note(vault.root, day: Vault.stamp(date), was: before, now: rows) }
        return true
    }

    // MARK: - Списки повторов двух устройств (P1448)

    /// Два списка — в один. Повтор остаётся один, название, время и
    /// напоминание — какими их сделали позже; убранный не возвращается.
    static func merge(_ mine: [Series], with theirs: [Series], log: EditLog) -> [Series] {
        var out: [Series] = []
        for s in mine {
            guard let other = theirs.first(where: { $0.id == s.id }) else {
                if s.stopped == true || !log.ruleGone(s.id) { out.append(s) }
                continue
            }
            var one = s.stopped != true && other.stopped == true ? other : s
            let a = s.fields, b = other.fields
            func later(_ name: String) -> Bool {
                guard let x = a[name], let y = b[name], x != y else { return false }
                return log.second(EditLog.rule, EditLog.ruleKey(s.id), name, x, y) ?? x.isEmpty
            }
            one.text = later("title") ? other.text : s.text
            one.time = later("time") ? other.time : s.time
            one.bell = later("bell") ? other.bell : s.bell
            one.until = max(s.until, other.until)
            let missed = Set((s.missed ?? []) + (other.missed ?? [])).sorted()
            one.missed = missed.isEmpty ? nil : missed
            out.append(one)
        }
        for s in theirs where !mine.contains(where: { $0.id == s.id }) {
            if s.stopped == true || !log.ruleGone(s.id) { out.append(s) }
        }
        return out
    }

    /// Дни, которые другое устройство вписало раньше, чем узнало о правке
    /// повтора: новое время — и туда, а убранный повтор — оттуда. День,
    /// который меняли отдельно и позже, остаётся своим.
    static func catchUp(_ ids: Set<String>, log: EditLog, vault: Vault, open: Date?) {
        let cal = Calendar.current
        for id in ids {
            let key = EditLog.ruleKey(id)
            guard let rule = log.days[EditLog.rule]?[key],
                  let since = rule.fields[EditLog.since].flatMap({ Vault.date(from: $0.value) }) else { continue }
            let days = scan(id, after: max(since, cal.date(byAdding: .day, value: -1, to: Date()) ?? since),
                            vault: vault)
            if rule.gone != nil {
                if !days.isEmpty { _ = clear(id, from: days, vault: vault, open: open) }
                continue
            }
            for day in days {
                if let open, cal.isDate(open, inSameDayAs: day) { continue }
                let own = log.days[Vault.stamp(day)]?[key]?.fields ?? [:]
                _ = change(on: day, vault: vault, note: false) { rows in
                    guard let k = rows.firstIndex(where: { $0.repeats?.series == id }) else { return false }
                    let now = EditLog.fields(rows[k])
                    var fixed = false
                    for name in ["title", "time", "bell"] {
                        guard let mark = rule.fields[name], let value = now[name], value != mark.value,
                              mark.past.contains(value), (own[name]?.at ?? 0) <= mark.at else { continue }
                        let new: String? = mark.value.isEmpty ? nil : mark.value
                        switch name {
                        case "title": rows[k].text = mark.value
                        case "time": rows[k].time = new
                        default: rows[k].bell = new
                        }
                        fixed = true
                    }
                    return fixed
                }
            }
        }
    }

    /// После «Сверить»: принять чужие повторы и память о правках.
    static func absorb(_ theirs: [Series]?, edits: EditLog?, vault: Vault, open: Date? = nil) {
        if let edits { Edits.shared.absorb(edits, vault.root) }
        guard let theirs, let mine = list(vault) else { return }
        let log = Edits.shared.all(vault.root)
        let both = merge(mine, with: theirs, log: log)
        if both != mine { save(both, vault) }
        let ids = Set((mine + theirs).filter { s in
            log.ruleGone(s.id) || mine.first { $0.id == s.id }?.fields != theirs.first { $0.id == s.id }?.fields
        }.map(\.id))
        catchUp(ids, log: log, vault: vault, open: open)
    }

    /// Список повторов правили на двух устройствах без связи — iCloud
    /// спрятал одну его версию; сложить, как день (P570). Спрашивается в
    /// стороне: вопрос идёт через iCloud (P807).
    static func settleVersions(_ vault: Vault) {
        guard let url = url(vault) else { return }
        DispatchQueue.global(qos: .utility).async {
            guard let versions = NSFileVersion.unresolvedConflictVersionsOfItem(at: url), !versions.isEmpty else { return }
            let others = versions.compactMap { v in
                (try? Data(contentsOf: v.url)).flatMap { try? JSONDecoder().decode([Series].self, from: $0) }
            }
            // Прочитались не все — не помечать разобранным, спросить потом.
            guard others.count == versions.count else { return }
            DispatchQueue.main.async {
                guard Self.url(vault) == url, let mine = list(vault) else { return }
                let log = Edits.shared.all(vault.root)
                let both = others.reduce(mine) { merge($0, with: $1, log: log) }
                if both != mine, !save(both, vault) { return }
                for v in versions { v.isResolved = true }
            }
        }
    }

    // MARK: - Серия целиком

    /// Дописать повторы серии до `through`. Дни, куда не вышло, — в
    /// `missed`, и те, что пропущены прежде, — ещё раз. `open` — день,
    /// открытый на экране: в него фоном не пишем.
    static func extend(_ s: inout Series, through: Date, vault: Vault, open: Date?) {
        guard let anchor = Vault.date(from: s.anchor),
              let until = Vault.date(from: s.until) else { return }
        let cal = Calendar.current
        let today = cal.startOfDay(for: Date())
        var missed = (s.missed ?? []).compactMap(Vault.date(from:)).filter { $0 > today }
        missed += dates(s.kind, anchor: anchor, after: until, through: through)
        var still: [String] = []
        for day in missed {
            if let open, cal.isDate(open, inSameDayAs: day) {
                still.append(Vault.stamp(day))
                continue
            }
            if !put(s, on: day, vault: vault) { still.append(Vault.stamp(day)) }
        }
        if through > until { s.until = Vault.stamp(through) }
        s.missed = still.isEmpty ? nil : Array(Set(still)).sorted()
    }

    /// Дописать все серии на год вперёд — при каждом возвращении в
    /// приложение. Обычно писать нечего: год вперёд уже вписан.
    static func extendAll(vault: Vault, open: Date?) {
        settleVersions(vault)
        var list = load(vault)
        guard !list.isEmpty else { return }
        let today = Calendar.current.startOfDay(for: Date())
        let before = list
        // Остановленные серии — дочистить дни, где дело осталось (P1340).
        for k in list.indices where list[k].stopped == true {
            let left = (list[k].missed ?? []).compactMap(Vault.date(from:))
            list[k].missed = clear(list[k].id, from: left, vault: vault, open: open).map(Vault.stamp)
        }
        list.removeAll { $0.stopped == true && ($0.missed ?? []).isEmpty }
        for k in list.indices where blank(list[k].text) && list[k].stopped != true {
            name(&list[k], vault: vault, open: open)
        }
        for k in list.indices where list[k].stopped != true {
            let horizonDay = Calendar.current.date(byAdding: .day, value: horizon(for: list[k].kind),
                                                   to: today) ?? Date()
            extend(&list[k], through: horizonDay, vault: vault, open: open)
        }
        if list != before { save(list, vault) }
    }

    /// Серия без названия, а в её первом дне дело уже названо (P1315):
    /// повтор ставили пустому делу, а назвали его потом «только в этот
    /// день» — на будущих днях стояли пустые дела. Название первого дня
    /// вписывается в будущие дни, где дело серии пустое. Не вышло хоть
    /// где-то (файл в iCloud, день открыт на экране) — серия остаётся
    /// без названия и пробуется при следующем возвращении.
    static func name(_ s: inout Series, vault: Vault, open: Date?) {
        guard let anchor = Vault.date(from: s.anchor),
              let url = vault.file(.planner, for: anchor),
              case .text(let text) = Vault.reading(at: url),
              let row = Plan.rows(from: DayFile(text: text).body)
                  .first(where: { $0.repeats?.series == s.id }),
              !blank(row.text) else { return }
        let cal = Calendar.current
        let today = cal.startOfDay(for: Date())
        var done = true
        for day in written(s, after: today) {
            if let open, cal.isDate(open, inSameDayAs: day) { done = false; continue }
            let ok = edit(s.id, on: day, vault: vault) { rows, j in
                if blank(rows[j].text) { rows[j].text = row.text }
            }
            if !ok { done = false }
        }
        if done { s.text = row.text }
    }

    /// Убрать дело серии из файлов этих дней (P1340). Возвращает дни, где
    /// не вышло: файл ещё в iCloud, его поправили, пока собирали, или день
    /// открыт на экране — там правит человек.
    static func clear(_ id: String, from days: [Date], vault: Vault, open: Date?) -> [Date] {
        let cal = Calendar.current
        var left: [Date] = []
        for day in Set(days).sorted() {
            if let open, cal.isDate(open, inSameDayAs: day) { left.append(day); continue }
            // Двойное дело в одном дне — убираются все его строки.
            var ok = true
            for _ in 0..<8 {
                var found = false
                let done = edit(id, on: day, vault: vault) { rows, k in
                    rows.remove(at: k)
                    found = true
                }
                if !done { ok = false; break }
                if !found { break }
            }
            if !ok { left.append(day) }
        }
        // Дни поправлены не на экране — готовые страницы соседних дней
        // устарели (P679), опись архива тоже.
        ReadyPages.shared.forget()
        NotificationCenter.default.post(name: changed, object: nil)
        return left
    }

    /// Дела в файлах будущих дней поправлены в стороне от открытого дня
    /// (P1340): картотека и календарь перечитывают опись.
    static let changed = Notification.Name("chronotheca.repeats.changed")

    /// Дни серии после `date`, уже вписанные в файлы.
    static func written(_ s: Series, after date: Date) -> [Date] {
        guard let anchor = Vault.date(from: s.anchor),
              let until = Vault.date(from: s.until) else { return [] }
        return dates(s.kind, anchor: anchor, after: date, through: until)
    }
}

/// Учёт привычки (P378): повторяющееся дело — это и есть привычка. Сколько
/// раз подряд оно сделано и сколько из положенных в этом месяце. Считается
/// по файлам дней — сверх них ничего не хранится.
struct HabitStats: Equatable {
    var streak = 0
    var monthDone = 0
    var monthAll = 0
    /// Последние повторы, от давних к свежим: сделано или нет — для ряда
    /// кружков.
    var recent: [Bool] = []

    /// `days` — день → сделано ли дело серии в этот день (дни, где его нет,
    /// не передаются). Сегодня, если ещё не сделано, серию не обрывает.
    static func count(_ days: [Date: Bool], today: Date) -> HabitStats {
        let cal = Calendar.current
        let now = cal.startOfDay(for: today)
        let past = days.filter { $0.key <= now }.sorted { $0.key > $1.key }
        var out = HabitStats()
        for (k, (day, done)) in past.enumerated() {
            if done {
                out.streak += 1
            } else if k == 0 && day == now {
                continue
            } else {
                break
            }
        }
        let month = cal.dateComponents([.year, .month], from: now)
        for (day, done) in past where cal.dateComponents([.year, .month], from: day) == month {
            out.monthAll += 1
            if done { out.monthDone += 1 }
        }
        out.recent = Array(past.prefix(14).reversed().map(\.value))
        return out
    }
}
