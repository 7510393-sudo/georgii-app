import Foundation

/// Когда какое дело меняли (P1448, автор: «сделай приоритет позднего
/// изменения для всех дел»).
///
/// Один день правили на двух устройствах — у каждого дела побеждает то,
/// что изменили позже: время, название повтора, напоминание, отметка. По
/// времени файла этого не решить: день целиком новее там, где в него просто
/// дописали хлеб. Поэтому про каждое дело помнится, когда и что в нём
/// меняли, что было до того, когда дело завели и когда убрали.
///
/// Помнится само значение, а не только час: по нему видно, чья версия файла
/// какая, — кто её сохранил, iCloud говорит не всегда. Значение, которого в
/// памяти нет (правили в редакторе на Mac, память ещё не приехала),
/// неизвестно откуда — тогда ничего не решается наугад.
struct EditLog: Codable, Equatable {

    /// Одно поле дела: что в нём теперь, с какого часа и что было прежде.
    struct Mark: Codable, Equatable {
        var at: Double
        var value: String
        var past: [String] = []
    }

    /// Одно дело одного дня.
    struct Trace: Codable, Equatable {
        /// Завели.
        var born: Double?
        /// Убрали (или переименовали — прежнего названия больше нет).
        var gone: Double?
        /// Каким дело было, когда его убрали, и до того: поле — значения.
        var seen: [String: [String]]?
        var fields: [String: Mark] = [:]
    }

    /// День («2026-12-23») — дело — след. Под `rule` — повторы целиком.
    var days: [String: [String: Trace]] = [:]

    /// «Этот и все следующие»: изменение самого повтора, а не одного дня.
    static let rule = "*"
    /// С какого дня действует изменение повтора.
    static let since = "from"
    /// Дело, которое завели и тут же убрали, следа не оставляет: иначе след
    /// оставляло бы каждое недописанное название.
    static let brief: Double = 600

    // MARK: - Какое это дело и что в нём

    /// Дело узнаётся по метке повтора, а обычное — по названию.
    static func key(_ row: PlanRow) -> String? {
        guard row.isTask else { return nil }
        if let r = row.repeats { return ruleKey(r.series) }
        let title = row.text.trimmingCharacters(in: .whitespaces)
        return title.isEmpty ? nil : "t:" + title
    }

    static func ruleKey(_ series: String) -> String { "#" + series }

    static let names = ["time", "bell", "done", "title", "more", "every"]

    static func fields(_ row: PlanRow) -> [String: String] {
        ["time": row.time ?? "", "bell": row.bell ?? "", "done": row.done ? "1" : "0",
         "title": row.text.trimmingCharacters(in: .whitespaces),
         "more": row.details.joined(separator: "\n"),
         "every": row.repeats?.every.rawValue ?? ""]
    }

    /// Дела по ключам; `twice` — названия, которых в дне несколько: какое
    /// из них какое, не узнать, и их не трогают.
    static func index(_ rows: [PlanRow]) -> (one: [String: PlanRow], twice: Set<String>) {
        var one: [String: PlanRow] = [:]
        var twice: Set<String> = []
        for row in rows {
            guard let k = key(row) else { continue }
            if one[k] != nil { twice.insert(k) } else { one[k] = row }
        }
        for k in twice { one[k] = nil }
        return (one, twice)
    }

    // MARK: - Запомнить

    /// День записан: чем он отличается от прежнего.
    mutating func note(_ day: String, was: [PlanRow], now: [PlanRow], at: Double) {
        let a = Self.index(was), b = Self.index(now)
        var list = days[day] ?? [:]
        for k in Set(a.one.keys).union(b.one.keys) where !a.twice.contains(k) && !b.twice.contains(k) {
            switch (a.one[k], b.one[k]) {
            case let (old?, new?):
                var t = list[k] ?? Trace()
                if Self.change(&t, Self.fields(old), Self.fields(new), at: at) { list[k] = t }
            case let (nil, new?):
                // Стёрли и тут же набрали снова — то же дело, след прежний.
                guard var t = list[k], let gone = t.gone, at - gone < Self.brief else {
                    list[k] = Trace(born: at)
                    continue
                }
                // Час удаления не стирается, а перекрывается: стёртый, он
                // возвращался из файла памяти или с другого устройства — и
                // живое дело при сложении дня пропадало бы.
                for (name, value) in Self.fields(new) {
                    guard let last = t.fields[name]?.value ?? t.seen?[name]?.first, last != value else { continue }
                    let past = [last] + (t.fields[name]?.past ?? [])
                    t.fields[name] = Mark(at: at, value: value, past: Self.trim(past, except: value))
                }
                t.born = at
                list[k] = t
            case let (old?, nil):
                var t = list[k] ?? Trace()
                if let born = t.born, t.gone == nil, at - born < Self.brief {
                    list[k] = nil
                    continue
                }
                let last = Self.fields(old)
                t.gone = at
                t.seen = Dictionary(uniqueKeysWithValues: last.map { name, value in
                    (name, Array(Set([value] + (t.fields[name]?.past ?? []))).sorted())
                })
                list[k] = t
            case (nil, nil):
                break
            }
        }
        days[day] = list.isEmpty ? nil : list
    }

    /// Повтор поменяли «этот и все следующие» — с дня `since`.
    mutating func noteRule(_ series: String, was: [String: String], now: [String: String],
                           since: String, at: Double) {
        var t = days[Self.rule]?[Self.ruleKey(series)] ?? Trace()
        guard Self.change(&t, was, now, at: at) else { return }
        t.fields[Self.since] = Mark(at: at, value: since)
        days[Self.rule, default: [:]][Self.ruleKey(series)] = t
    }

    /// Повтор убрали — с дня `since`.
    mutating func noteRuleGone(_ series: String, since: String, at: Double) {
        var t = days[Self.rule]?[Self.ruleKey(series)] ?? Trace()
        t.gone = at
        t.fields[Self.since] = Mark(at: at, value: since)
        days[Self.rule, default: [:]][Self.ruleKey(series)] = t
    }

    private static func change(_ t: inout Trace, _ old: [String: String], _ new: [String: String],
                               at: Double) -> Bool {
        var changed = false
        for (name, value) in new {
            guard let before = old[name], before != value else { continue }
            let past = [before] + (t.fields[name]?.past ?? [])
            t.fields[name] = Mark(at: at, value: value, past: trim(past, except: value))
            changed = true
        }
        return changed
    }

    private static func trim(_ past: [String], except value: String) -> [String] {
        var out: [String] = []
        for p in past where p != value && !out.contains(p) { out.append(p) }
        return Array(out.prefix(12))
    }

    // MARK: - Сложить память двух устройств

    func union(_ other: EditLog) -> EditLog {
        var out = self
        for (day, list) in other.days {
            for (k, t) in list {
                guard let mine = out.days[day]?[k] else {
                    out.days[day, default: [:]][k] = t
                    continue
                }
                out.days[day]?[k] = Self.union(mine, t)
            }
        }
        return out
    }

    private static func union(_ a: Trace, _ b: Trace) -> Trace {
        var out = a
        out.born = [a.born, b.born].compactMap { $0 }.max()
        if (b.gone ?? 0) > (a.gone ?? 0) {
            out.gone = b.gone
            out.seen = b.seen
        }
        for (name, theirs) in b.fields {
            guard let mine = a.fields[name] else { out.fields[name] = theirs; continue }
            // Часы равны — выбор не должен зависеть от того, кто складывает.
            let later = (theirs.at, theirs.value) > (mine.at, mine.value) ? theirs : mine
            let past = mine.past + theirs.past + [mine.value, theirs.value]
            out.fields[name] = Mark(at: later.at, value: later.value, past: trim(past, except: later.value))
        }
        return out
    }

    /// Давние дни не помнятся: сверять их уже не с чем.
    func pruned(before day: String) -> EditLog {
        EditLog(days: days.filter { $0.key == Self.rule || $0.key >= day })
    }

    // MARK: - Решить

    /// Чьё значение поля позже: `true` — второе, `false` — первое, `nil` —
    /// неизвестно. Сперва память об этом дне, потом — о самом повторе.
    func second(_ day: String, _ key: String, _ name: String, _ a: String, _ b: String) -> Bool? {
        for d in [day, Self.rule] {
            guard let m = days[d]?[key]?.fields[name] else { continue }
            if m.value == b, m.past.contains(a) { return true }
            if m.value == a, m.past.contains(b) { return false }
        }
        return nil
    }

    /// Дело убрали на одном устройстве, а на другом с тех пор не меняли.
    func dropped(_ day: String, _ row: PlanRow) -> Bool {
        guard let k = Self.key(row), let t = days[day]?[k], let gone = t.gone, let seen = t.seen,
              gone > (t.born ?? 0), !t.fields.values.contains(where: { $0.at > gone }) else { return false }
        return Self.fields(row).allSatisfy { seen[$0.key]?.contains($0.value) == true }
    }

    func ruleGone(_ series: String) -> Bool {
        days[Self.rule]?[Self.ruleKey(series)]?.gone != nil
    }

    // MARK: - Сложить план

    /// Дело и вложения прямо под ним.
    private struct Block {
        var row: PlanRow
        var under: [PlanRow] = []
        var rows: [PlanRow] { [row] + under }
    }

    private static func blocks(_ rows: [PlanRow]) -> [Block] {
        var out: [Block] = []
        for row in rows {
            if let line = row.verbatim, Plan.isAttachmentRow(line), out.last?.row.isTask == true {
                out[out.count - 1].under.append(row)
            } else {
                out.append(Block(row: row))
            }
        }
        return out
    }

    /// Строка файла без отметки «сделано»: событие Календаря, отмеченное
    /// на одном устройстве, — то же событие.
    private static func bare(_ line: String) -> String {
        line.trimmingCharacters(in: .whitespaces)
            .replacingOccurrences(of: #"^- \[[ xX]\] "#, with: "- ", options: .regularExpression)
    }

    /// Строка дела без отметки «сделано» — чтобы узнать точно такое же.
    private static func line(_ row: PlanRow) -> String {
        var plain = row
        plain.done = false
        plain.details = []
        return Plan.body(from: [plain]).trimmingCharacters(in: .whitespaces)
    }

    /// Две версии плана одного дня — в одну. Одно и то же дело остаётся
    /// одно, каждое его поле — каким его сделали позже. Новые дела обеих
    /// версий остаются все; чужие, если устройство известно, — с его
    /// именем (P1158). Дело, про которое нельзя понять, одно это или два,
    /// остаётся в обоих видах.
    ///
    /// `newer` — вторая версия дня сохранена позже (`nil` — неизвестно): для
    /// повторов, которые меняли до того, как приложение стало это помнить.
    func merge(_ mine: [PlanRow], with theirs: [PlanRow], day: String,
               from device: String? = nil, newer: Bool? = nil) -> [PlanRow] {
        let a = Self.index(mine), b = Self.index(theirs)
        let theirBlocks = Self.blocks(theirs)
        var partner: [String: Block] = [:]
        for block in theirBlocks {
            if let k = Self.key(block.row), b.one[k] != nil { partner[k] = block }
        }
        var out: [PlanRow] = []
        var joined: Set<String> = []
        for block in Self.blocks(mine) {
            guard let k = Self.key(block.row), a.one[k] != nil, !b.twice.contains(k) else {
                out += block.rows
                continue
            }
            if let other = partner[k] {
                if let one = fuse(block, other, day: day, key: k, newer: newer) {
                    out += one.rows
                    joined.insert(k)
                } else {
                    out += block.rows
                }
            } else if block.under.isEmpty, dropped(day, block.row) {
                continue
            } else {
                out += block.rows
            }
        }

        var lines = Set(mine.compactMap(\.verbatim).map(Self.bare))
        var tasks = Set(mine.filter(\.isTask).map(Self.line))
        func add(_ rows: [PlanRow]) {
            for row in rows {
                let line = Self.bare(row.verbatim ?? "")
                guard !line.isEmpty, lines.insert(line).inserted else { continue }
                out.append(row)
            }
        }
        for block in theirBlocks {
            guard block.row.isTask else { add(block.rows); continue }
            let k = Self.key(block.row)
            if let k, joined.contains(k) { continue }
            if PlanRow.blank(block.row), block.under.isEmpty { continue }
            if let k, a.one[k] == nil, !a.twice.contains(k), b.one[k] != nil,
               block.under.isEmpty, dropped(day, block.row) { continue }
            // Точно такое же дело здесь есть — только вложения под ним.
            if tasks.insert(Self.line(block.row)).inserted {
                var row = block.row
                // Имя устройства — к названию, а не за метку повтора: за
                // ней метка переставала узнаваться. У повтора его нет.
                if let device, row.repeats == nil { row.text += " (\(device))" }
                out.append(row)
            }
            add(block.under)
        }
        return out
    }

    /// Одно дело из двух его видов; `nil` — времена разные, и какое позже,
    /// неизвестно: пусть остаются оба.
    private func fuse(_ a: Block, _ b: Block, day: String, key: String, newer: Bool?) -> Block? {
        var out = a
        let mine = Self.fields(a.row), theirs = Self.fields(b.row)
        for name in Self.names {
            guard let x = mine[name], let y = theirs[name], x != y else { continue }
            let take: Bool
            if let known = second(day, key, name, x, y) {
                take = known
            } else if name == "done" {
                take = !a.row.done
            } else if name == "more" {
                // Строк под делом не терять: чего нет — дописать.
                out.row.details = a.row.details + b.row.details.filter { !a.row.details.contains($0) }
                continue
            } else if x.isEmpty || y.isEmpty {
                take = x.isEmpty
            } else if a.row.repeats != nil {
                take = newer ?? false
            } else if name == "title" || name == "every" {
                take = false
            } else {
                return nil
            }
            guard take else { continue }
            switch name {
            case "time": out.row.time = b.row.time
            case "bell": out.row.bell = b.row.bell
            case "done": out.row.done = b.row.done
            case "title": out.row.text = b.row.text
            case "more": out.row.details = b.row.details
            default: out.row.repeats = b.row.repeats
            }
        }
        // Вложения — все, что были у обоих.
        let have = Set(a.under.flatMap { Plan.items(in: $0.verbatim ?? "") })
        for row in b.under {
            let more = Plan.items(in: row.verbatim ?? "").filter { !have.contains($0) }
            if !more.isEmpty { out.under.append(.verbatim(more.map(Diary.line).joined(separator: " "))) }
        }
        return out
    }
}

/// Память о правках этого устройства — файлом в архиве, у каждого
/// устройства свой (`System/edits/<код>.json`): в один файл два устройства
/// писали бы разом, и iCloud плодил бы его вторые версии. Читаются все.
final class Edits {

    static let shared = Edits()
    static let folder = "edits"
    /// Сколько дней назад ещё помнится.
    static let keep = 60

    private var logs: [String: EditLog] = [:]
    private var due: Set<String> = []
    private let lock = NSLock()
    private let queue = DispatchQueue(label: "chronotheca.edits", qos: .utility)

    /// Код этого устройства — случайный, только для имени файла.
    private let device: String = {
        let key = "edits.device"
        if let old = UserDefaults.standard.string(forKey: key) { return old }
        let new = String(UUID().uuidString.prefix(8)).lowercased()
        UserDefaults.standard.set(new, forKey: key)
        return new
    }()

    private func place(_ root: URL) -> URL {
        Vault.folder(.service, in: root).appendingPathComponent(Self.folder)
    }

    private func file(_ root: URL) -> URL { place(root).appendingPathComponent(device + ".json") }

    private static func read(_ url: URL) -> EditLog? {
        guard case .text(let text) = Vault.reading(at: url, coordinated: false) else { return nil }
        return try? JSONDecoder().decode(EditLog.self, from: Data(text.utf8))
    }

    /// Своя память. Под замком.
    private func own(_ root: URL) -> EditLog {
        if let log = logs[root.path] { return log }
        let log = Self.read(file(root)) ?? EditLog()
        logs[root.path] = log
        return log
    }

    private func change(_ root: URL, _ body: (inout EditLog) -> Void) {
        lock.lock()
        let was = own(root)
        var log = was
        body(&log)
        logs[root.path] = log
        let write = log != was && due.insert(root.path).inserted
        lock.unlock()
        // Запись — в стороне и не на каждую правку.
        if write { queue.asyncAfter(deadline: .now() + 1) { [weak self] in self?.save(root) } }
    }

    private func save(_ root: URL) {
        lock.lock()
        due.remove(root.path)
        let log = own(root)
        lock.unlock()
        let url = file(root)
        // Папку убрали — не заводить её заново. Файл ещё в облаке — не
        // писать поверх непрочитанного (P182): допишется в другой раз.
        guard FileManager.default.fileExists(atPath: root.path),
              Vault.reading(at: url, coordinated: false) != .away else { return }
        // Прочитанное сейчас могло быть недоступно, когда память начинали.
        let whole = (Self.read(url).map(log.union) ?? log).pruned(before: Self.oldest())
        let coder = JSONEncoder()
        coder.outputFormatting = [.sortedKeys]
        guard let data = try? coder.encode(whole) else { return }
        Vault.write(data: data, to: url)
    }

    private static func oldest() -> String {
        Vault.stamp(Calendar.current.date(byAdding: .day, value: -keep, to: Date()) ?? Date())
    }

    // MARK: - Запомнить

    func note(_ root: URL?, day: String, was: [PlanRow], now: [PlanRow]) {
        guard let root, was != now else { return }
        change(root) { $0.note(day, was: was, now: now, at: Date().timeIntervalSince1970) }
    }

    func noteRule(_ root: URL?, _ series: String, was: [String: String], now: [String: String], since: String) {
        guard let root else { return }
        change(root) { $0.noteRule(series, was: was, now: now, since: since, at: Date().timeIntervalSince1970) }
    }

    func noteRuleGone(_ root: URL?, _ series: String, since: String) {
        guard let root else { return }
        change(root) { $0.noteRuleGone(series, since: since, at: Date().timeIntervalSince1970) }
    }

    /// Память другого устройства — к своей («Сверить»).
    func absorb(_ other: EditLog, _ root: URL?) {
        guard let root else { return }
        change(root) { $0 = $0.union(other) }
    }

    // MARK: - Прочитать

    /// Память всех устройств, какая сейчас есть.
    func all(_ root: URL?) -> EditLog {
        guard let root else { return EditLog() }
        lock.lock()
        var log = own(root)
        lock.unlock()
        let mine = file(root).lastPathComponent
        let names = (try? FileManager.default.contentsOfDirectory(atPath: place(root).path)) ?? []
        for name in names {
            // Ещё в облаке — попросить, пусть едет.
            let real = Transfer.stubbed(name) ?? name
            guard real.hasSuffix(".json"), !real.hasPrefix("."), real != mine,
                  let other = Self.read(place(root).appendingPathComponent(real)) else { continue }
            log = log.union(other)
        }
        return log.pruned(before: Self.oldest())
    }
}
