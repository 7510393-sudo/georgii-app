import Foundation
import EventKit
import CoreGraphics

// Нижний слой (P970): без экрана; цвет календаря — CGColor, SwiftUI-цвет делает экран (P972).

/// События Календаря iPhone в плане дня (P376).
///
/// События живут в Календаре, а не в нашей папке: в файл плана они не
/// копируются — иначе копия разойдётся с Календарём, когда событие
/// перенесут или удалят. Время, повтор и напоминание берутся из Календаря;
/// звонит сам Календарь, второе напоминание мы не ставим.
///
/// В файл плана попадает только то, что сделал человек: «сделано» и
/// «убрано из плана этого дня» — строкой вида
/// `- [x] 10:00 Стоматолог (calendar #k3f9a2c1)`. Такая строка читается
/// глазами и в любом редакторе, а приложение не считает её своим делом.
enum DayEvents {

    static let store = EKEventStore()

    static let onKey = "prefs.calendarEvents"
    static let holidaysKey = "prefs.calendarHolidays"

    /// Показывать события Календаря — по умолчанию да.
    static var on: Bool { UserDefaults.standard.object(forKey: onKey) as? Bool ?? true }
    /// Праздники и дни рождения — по умолчанию нет.
    static var holidays: Bool { UserDefaults.standard.bool(forKey: holidaysKey) }

    static var status: EKAuthorizationStatus { EKEventStore.authorizationStatus(for: .event) }
    static var allowed: Bool { status == .fullAccess }

    /// Спросить доступ один раз — iPhone сам задаёт вопрос.
    static func ask(_ done: @escaping (Bool) -> Void) {
        store.requestFullAccessToEvents { ok, _ in
            DispatchQueue.main.async { done(ok) }
        }
    }

    // MARK: - События дня

    struct Item: Identifiable, Equatable {
        /// Короткий постоянный ключ события — по нему отметка в файле.
        let key: String
        let title: String
        /// «10:00»; у события на весь день — нет.
        let time: String?
        /// Когда напомнит Календарь.
        let bell: String?
        let repeats: Bool
        let color: CGColor
        let start: Date
        var id: String { key }
    }

    /// События этого дня из Календаря, по времени: сперва на весь день.
    static func items(for day: Date) -> [Item] {
        if faked { return fakeItems(for: day) }
        guard on, allowed, !Vault.isPreview else { return [] }
        let cal = Calendar.current
        let start = cal.startOfDay(for: day)
        guard let end = cal.date(byAdding: .day, value: 1, to: start) else { return [] }
        let calendars = store.calendars(for: .event).filter { holidays || !isHolidays($0) }
        guard !calendars.isEmpty else { return [] }
        let found = store.events(matching: store.predicateForEvents(withStart: start, end: end,
                                                                     calendars: calendars))
        var used: [String: Int] = [:]
        let list = found.map { e -> Item in
            var key = key(of: e)
            // Два события с одним ключом в один день — второму номер.
            used[key, default: 0] += 1
            if let n = used[key], n > 1 { key += "\(n)" }
            return Item(key: key,
                        title: title(of: e),
                        time: e.isAllDay || e.startDate < start ? nil : clock(e.startDate),
                        bell: bell(of: e),
                        repeats: e.hasRecurrenceRules,
                        color: e.calendar.cgColor,
                        start: e.startDate)
        }
        return list.sorted { a, b in
            switch (a.time, b.time) {
            case (nil, nil): return a.title < b.title
            case (nil, _): return true
            case (_, nil): return false
            default: return a.start < b.start
            }
        }
    }

    private static func title(of e: EKEvent) -> String {
        e.title?.isEmpty == false ? e.title! : T("Без названия", "No title")
    }

    private static var faked: Bool {
        Vault.isUITest && ProcessInfo.processInfo.environment["CHRONOTHECA_FAKE_EVENTS"] == "1"
    }

    /// Два события на каждый день — только роботу (P1248): в симуляторе
    /// Календарь пуст, а перенос событий проверять надо.
    private static func fakeItems(for day: Date) -> [Item] {
        let cal = Calendar.current
        let start = cal.startOfDay(for: day)
        let color = CGColor(red: 0.2, green: 0.5, blue: 0.9, alpha: 1)
        return [("Dentist", 10, "robot0010"), ("Team call", 15, "robot0015")].map { title, hour, key in
            Item(key: key, title: title, time: String(format: "%02d:00", hour), bell: nil, repeats: false,
                 color: color, start: cal.date(byAdding: .hour, value: hour, to: start) ?? start)
        }
    }

    /// События дня для календаря: месяц спрашивает сразу о сорока днях, и
    /// каждый раз заново — при каждой перерисовке. Ответ помнится, пока
    /// календарь открыт; открыли заново — спрашиваем Календарь снова.
    private static var cache: [String: [Item]] = [:]

    static func cachedItems(for day: Date) -> [Item] {
        let stamp = Vault.stamp(day)
        if let hit = cache[stamp] { return hit }
        let found = items(for: day)
        cache[stamp] = found
        return found
    }

    static func forgetCache() {
        cache = [:]
        coming = [:]
    }

    // MARK: - Поиск по событиям (P1475)

    /// Событие для поиска: название и время от начала до конца.
    struct Span: Equatable {
        let title: String
        let start: Date
        let end: Date
    }

    /// События вперёд, одним вопросом Календарю: спрашивать о каждом дне
    /// года на каждую букву — долго. Помнится, как и `cache`.
    private static var coming: [String: [Span]] = [:]

    private static func spans(after today: Date, days: Int) -> [Span] {
        let cal = Calendar.current
        guard let from = cal.date(byAdding: .day, value: 1, to: cal.startOfDay(for: today)),
              let to = cal.date(byAdding: .day, value: days, to: from) else { return [] }
        if faked {
            return (0..<days).compactMap { cal.date(byAdding: .day, value: $0, to: from) }
                .flatMap { day in fakeItems(for: day).map { Span(title: $0.title, start: $0.start, end: $0.start) } }
        }
        guard on, allowed, !Vault.isPreview else { return [] }
        let key = "\(Vault.stamp(from)) \(days) \(holidays)"
        if let known = coming[key] { return known }
        let calendars = store.calendars(for: .event).filter { holidays || !isHolidays($0) }
        guard !calendars.isEmpty else { return [] }
        let found = store.events(matching: store.predicateForEvents(withStart: from, end: to, calendars: calendars))
            .map { Span(title: title(of: $0), start: $0.startDate, end: $0.endDate) }
        coming[key] = found
        return found
    }

    /// Дни после `today`, где есть событие со словом `needle`.
    static func days(with needle: Needle, after today: Date, days: Int) -> [Date] {
        self.days(with: needle, in: spans(after: today, days: days), after: today, days: days)
    }

    /// Событие на несколько дней — в каждом из них, как и в плане. Хватает
    /// одного слова из запроса: остальные могут быть в делах того же дня.
    static func days(with needle: Needle, in spans: [Span], after today: Date, days: Int) -> [Date] {
        let cal = Calendar.current
        let now = cal.startOfDay(for: today)
        guard let first = cal.date(byAdding: .day, value: 1, to: now),
              let last = cal.date(byAdding: .day, value: days, to: now) else { return [] }
        var out = Set<Date>()
        for span in spans where needle.any(in: span.title) {
            let begins = cal.startOfDay(for: span.start)
            var day = max(begins, first)
            while day <= last, day < span.end || day == begins {
                out.insert(day)
                guard let next = cal.date(byAdding: .day, value: 1, to: day) else { break }
                day = next
            }
        }
        return out.sorted()
    }

    /// Само событие — чтобы открыть его или удалить.
    static func event(_ key: String, on day: Date) -> EKEvent? {
        guard allowed else { return nil }
        let cal = Calendar.current
        let start = cal.startOfDay(for: day)
        guard let end = cal.date(byAdding: .day, value: 1, to: start) else { return nil }
        let found = store.events(matching: store.predicateForEvents(withStart: start, end: end,
                                                                     calendars: nil))
        let base = key.prefix(8)
        return found.first { DayEvents.key(of: $0) == base }
    }

    /// Праздники, дни рождения и прочие календари-подписки, которые
    /// нельзя править.
    static func isHolidays(_ c: EKCalendar) -> Bool {
        c.type == .birthday || (c.type == .subscription && !c.allowsContentModifications)
    }

    /// Восемь знаков из постоянного имени события. Своя свёртка, а не
    /// `hashValue`: тот меняется от запуска к запуску.
    static func key(of e: EKEvent) -> String {
        short(e.calendarItemExternalIdentifier ?? e.eventIdentifier ?? e.title ?? "")
    }

    static func short(_ s: String) -> String {
        var h: UInt64 = 0xcbf29ce484222325
        for b in s.utf8 {
            h ^= UInt64(b)
            h = h &* 0x100000001b3
        }
        let text = String(h, radix: 36)
        return String(String(repeating: "0", count: max(0, 8 - text.count)) + text).suffix(8).lowercased()
    }

    private static func clock(_ d: Date) -> String {
        let c = Calendar.current.dateComponents([.hour, .minute], from: d)
        return String(format: "%02d:%02d", c.hour ?? 0, c.minute ?? 0)
    }

    private static func bell(of e: EKEvent) -> String? {
        guard let alarm = e.alarms?.first else { return nil }
        if let at = alarm.absoluteDate { return clock(at) }
        guard let start = e.startDate else { return nil }
        return clock(start.addingTimeInterval(alarm.relativeOffset))
    }

    // MARK: - Отметки в файле плана

    struct Mark: Equatable {
        var key: String
        var done = false
        var hidden = false
        /// Событие поставили на своё место среди дел (P1248): оно стоит там,
        /// где строка-отметка в файле плана. Без пометки — наверху плана.
        var placed = false
        var time: String?
        var title: String

        private static let tail = #"\s*\(calendar #([a-z0-9]{4,16})( hidden| placed)?\)$"#

        static func parse(_ line: String) -> Mark? {
            guard line.hasPrefix("- [x] ") || line.hasPrefix("- [ ] ") || line.hasPrefix("- [X] "),
                  let range = line.range(of: tail, options: .regularExpression)
            else { return nil }
            let suffix = String(line[range])
            guard let k = suffix.range(of: #"#[a-z0-9]{4,16}"#, options: .regularExpression) else { return nil }
            let from = line.index(line.startIndex, offsetBy: 6)
            var rest = range.lowerBound > from ? String(line[from..<range.lowerBound]) : ""
            var time: String?
            if rest.count >= 5, rest.prefix(5).range(of: #"^\d{2}:\d{2}$"#, options: .regularExpression) != nil {
                time = String(rest.prefix(5))
                rest = String(rest.dropFirst(5)).trimmingCharacters(in: .whitespaces)
            }
            return Mark(key: String(suffix[k].dropFirst()),
                        done: !line.hasPrefix("- [ ]"),
                        hidden: suffix.contains(" hidden"),
                        placed: suffix.contains(" placed"),
                        time: time, title: rest)
        }

        var line: String {
            var out = done ? "- [x] " : "- [ ] "
            if let time { out += time + " " }
            out += title.replacingOccurrences(of: "\n", with: " ")
            out += hidden ? " (calendar #\(key) hidden)"
                : placed ? " (calendar #\(key) placed)" : " (calendar #\(key))"
            return out
        }
    }

    /// Что показать в плане: события Календаря с отметками из файла и те
    /// сделанные, которых в Календаре уже нет, — чтобы прошедший день
    /// помнил, что было сделано.
    struct Shown: Identifiable, Equatable {
        let key: String
        var row: PlanRow
        var color: CGColor?
        /// Стоит на своём месте среди дел (P1248), а не наверху.
        var placed = false
        var id: String { key }

        static func == (a: Shown, b: Shown) -> Bool { a.key == b.key && a.row == b.row && a.placed == b.placed }
    }

    static func shown(_ items: [Item], marks: [Mark]) -> [Shown] {
        var out: [Shown] = []
        var seen = Set<String>()
        for item in items {
            seen.insert(item.key)
            let mark = marks.first { $0.key == item.key }
            if mark?.hidden == true { continue }
            var row = PlanRow.task(time: item.time, bell: item.bell, item.title)
            row.done = mark?.done ?? false
            if item.repeats { row.repeats = Repeat(every: .month, series: "calendar") }
            out.append(Shown(key: item.key, row: row, color: item.color, placed: mark?.placed ?? false))
        }
        for mark in marks where !seen.contains(mark.key) && mark.done && !mark.hidden {
            var row = PlanRow.task(time: mark.time, mark.title)
            row.done = true
            out.append(Shown(key: mark.key, row: row, color: nil, placed: mark.placed))
        }
        return out
    }

    static func marks(in rows: [PlanRow]) -> [Mark] {
        rows.compactMap { $0.verbatim.flatMap(Mark.parse) }
    }
}
