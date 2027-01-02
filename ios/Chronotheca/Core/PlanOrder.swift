import Foundation

// Нижний слой (P970): без экрана.

/// Строка плана на странице — дело или событие Календаря (P1248).
///
/// События Календаря управляются так же, как дела: их берут и ставят между
/// любыми строками плана. Новое событие встаёт наверху плана, по времени;
/// поставленное — стоит там, где его строка-отметка в файле
/// (`(calendar #код placed)`).
enum PlanItem: Hashable {
    case task(UUID)
    case event(String)
}

enum PlanOrder {

    /// Строки плана по порядку, как на странице: сперва события, ещё не
    /// поставленные на место (наверху, по времени), затем дела и
    /// поставленные события — в порядке файла.
    static func items(rows: [PlanRow], events: [DayEvents.Shown]) -> [PlanItem] {
        let placed = placed(rows: rows, events: events)
        var out = events.filter { !placed.contains($0.key) }.map { PlanItem.event($0.key) }
        var seen = Set<String>()
        for row in rows {
            if row.isTask {
                out.append(.task(row.id))
            } else if let key = row.verbatim.flatMap(DayEvents.Mark.parse)?.key,
                      placed.contains(key), !seen.contains(key) {
                seen.insert(key)
                out.append(.event(key))
            }
        }
        // Поставленное событие, чья отметка куда-то делась, — наверх, а не
        // в никуда.
        for e in events where placed.contains(e.key) && !seen.contains(e.key) {
            out.insert(.event(e.key), at: 0)
        }
        return out
    }

    /// Дела и события строками, как на странице, — для PDF, «Поделиться» и
    /// виджета (P1483).
    static func rows(_ rows: [PlanRow], events: [DayEvents.Shown]) -> [PlanRow] {
        let tasks = Dictionary(rows.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        let shown = Dictionary(events.map { ($0.key, $0.row) }, uniquingKeysWith: { a, _ in a })
        return items(rows: rows, events: events).compactMap { item in
            switch item {
            case .task(let id): return tasks[id]
            case .event(let key): return shown[key]
            }
        }
    }

    /// Какие события уже поставлены на место. Смотрится и сам файл плана:
    /// сразу после переноса события ещё не перечитаны из Календаря, и без
    /// этого перенесённое возвращалось наверх (P1250).
    static func placed(rows: [PlanRow], events: [DayEvents.Shown]) -> Set<String> {
        let keys = Set(events.map(\.key))
        var out = Set(events.filter(\.placed).map(\.key))
        for mark in DayEvents.marks(in: rows) where mark.placed && keys.contains(mark.key) {
            out.insert(mark.key)
        }
        return out
    }

    /// Номера строк плана: по порядку на странице, с единицы.
    static func numbers(_ items: [PlanItem]) -> [PlanItem: Int] {
        var out: [PlanItem: Int] = [:]
        for (i, item) in items.enumerated() where out[item] == nil { out[item] = i + 1 }
        return out
    }

    /// Файл плана в новом порядке строк (P1248). Строки, которые не дело и
    /// не отметка показанного события (снимки и точки под делом, заметки,
    /// отметки убранных событий), едут с той строкой, под которой стоят;
    /// строки выше первой — остаются наверху. Каждое показанное событие
    /// получает отметку «поставлено» на своём месте: дальше оно не
    /// возвращается наверх само.
    static func arranged(_ rows: [PlanRow], order: [PlanItem],
                         events: [DayEvents.Shown]) -> [PlanRow] {
        let shown = Dictionary(events.map { ($0.key, $0) }, uniquingKeysWith: { a, _ in a })
        var head: [PlanRow] = []
        var pieces: [PlanItem: [PlanRow]] = [:]
        var fileOrder: [PlanItem] = []
        var current: PlanItem?
        for row in rows {
            var item: PlanItem?
            if row.isTask {
                item = .task(row.id)
            } else if let key = row.verbatim.flatMap(DayEvents.Mark.parse)?.key,
                      shown[key] != nil, pieces[.event(key)] == nil {
                item = .event(key)
            }
            if let item {
                current = item
                pieces[item] = [row]
                fileOrder.append(item)
            } else if let current {
                pieces[current, default: []].append(row)
            } else {
                head.append(row)
            }
        }
        var out = head
        var used = Set<PlanItem>()
        for item in order where !used.contains(item) {
            used.insert(item)
            switch item {
            case .task:
                out += pieces[item] ?? []
            case .event(let key):
                var piece = pieces[item] ?? []
                var mark = piece.first?.verbatim.flatMap(DayEvents.Mark.parse)
                if mark == nil, let e = shown[key] {
                    mark = DayEvents.Mark(key: key, done: e.row.done, time: e.row.time, title: e.row.text)
                }
                guard var mark else { continue }
                mark.placed = true
                if piece.isEmpty {
                    piece = [.verbatim(mark.line)]
                } else {
                    piece[0].verbatim = mark.line
                }
                out += piece
            }
        }
        // Чего в новом порядке нет — остаётся, в порядке файла, в конце.
        for item in fileOrder where !used.contains(item) { out += pieces[item] ?? [] }
        return out
    }
}
