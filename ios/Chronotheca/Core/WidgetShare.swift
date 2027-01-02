import Foundation
import WidgetKit

/// Дела сегодняшнего дня — виджету (P382). Виджет не видит папку человека;
/// приложение оставляет ему короткий список в общей папке группы
/// приложений. Группы нет (её заводят на developer.apple.com) — ничего не
/// пишется, виджет показывает дату и входы.
enum WidgetShare {

    static let group = "group.com.kobiashvili.diary"

    struct Shared: Codable {
        struct Task: Codable { var text: String; var time: String?; var done: Bool }
        var day: String
        var tasks: [Task]
    }

    static func publish(day: Date, rows: [PlanRow]) {
        guard let dir = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: group)
        else { return }
        // Пустые дела (только начатые) виджету не нужны (P470). Время — как
        // у телефона, «9:30 PM» или «21:30» (P1006): виджет его только показывает.
        // С событиями Календаря, как на странице (P1483).
        let events = DayEvents.shown(DayEvents.cachedItems(for: day), marks: DayEvents.marks(in: rows))
        let tasks = PlanOrder.rows(rows, events: events).filter { $0.isTask && !$0.text.trimmingCharacters(in: .whitespaces).isEmpty }.map { Shared.Task(text: $0.text, time: $0.time.map(Clock.show), done: $0.done) }
        let shared = Shared(day: Vault.stamp(day), tasks: tasks)
        let coder = JSONEncoder()
        coder.outputFormatting = .sortedKeys
        guard let data = try? coder.encode(shared) else { return }
        let url = dir.appendingPathComponent("today.json")
        // То же самое — виджет не будим.
        guard (try? Data(contentsOf: url)) != data else { return }
        try? data.write(to: url, options: .atomic)
        WidgetCenter.shared.reloadAllTimelines()
    }
}
