import XCTest
@testable import Chronotheca

/// Порядок плана с событиями Календаря между делами (P1248): перестановка
/// не теряет и не удваивает ни одной строки файла.
final class PlanOrderTests: XCTestCase {

    private func shown(_ key: String, placed: Bool = false) -> DayEvents.Shown {
        DayEvents.Shown(key: key, row: .task(time: "10:00", key), color: nil, placed: placed)
    }

    func testNewEventsOnTop() {
        let a = PlanRow.task("A")
        let b = PlanRow.task("B")
        let order = PlanOrder.items(rows: [a, b], events: [shown("dentist1")])
        XCTAssertEqual(order, [.event("dentist1"), .task(a.id), .task(b.id)])
    }

    func testEventBetweenTasksKeepsEveryLine() {
        let a = PlanRow.task("A")
        let photo = PlanRow.verbatim("![](Photos/2026-12-08-1.heic)")
        let note = PlanRow.verbatim("# заметка человека")
        let b = PlanRow.task("B")
        let hidden = PlanRow.verbatim("- [ ] 09:00 Gym (calendar #gym00001 hidden)")
        let rows = [note, a, photo, b, hidden]
        let events = [shown("dentist1")]
        // Событие — между A и B.
        let order: [PlanItem] = [.task(a.id), .event("dentist1"), .task(b.id)]
        let out = PlanOrder.arranged(rows, order: order, events: events)
        let lines = Plan.body(from: out).split(separator: "\n").map(String.init)
        XCTAssertEqual(lines.count, 6, lines.joined(separator: "\n"))
        XCTAssertEqual(lines[0], "# заметка человека")
        XCTAssertTrue(lines[1].hasSuffix("A"))
        XCTAssertEqual(lines[2], "![](Photos/2026-12-08-1.heic)")
        XCTAssertTrue(lines[3].hasSuffix("(calendar #dentist1 placed)"), lines[3])
        XCTAssertTrue(lines[4].hasSuffix("B"))
        XCTAssertEqual(lines[5], "- [ ] 09:00 Gym (calendar #gym00001 hidden)")
        // Прочитанное снова — событие на своём месте.
        let marks = DayEvents.marks(in: out)
        XCTAssertEqual(marks.first?.placed, true)
        let again = PlanOrder.items(rows: out, events: [shown("dentist1", placed: true)])
        XCTAssertEqual(again, [.task(a.id), .event("dentist1"), .task(b.id)])
    }

    /// Сразу после переноса события ещё не перечитаны: порядок берётся из
    /// файла, и событие не возвращается наверх (P1250).
    func testMovedEventStaysBeforeEventsReload() {
        let a = PlanRow.task("A")
        let b = PlanRow.task("B")
        let stale = [shown("dentist1")]
        let wanted: [PlanItem] = [.task(a.id), .event("dentist1"), .task(b.id)]
        let out = PlanOrder.arranged([a, b], order: wanted, events: stale)
        XCTAssertEqual(PlanOrder.items(rows: out, events: stale), wanted)
    }

    func testMarkLineRoundTrip() {
        let line = "- [x] 10:00 Стоматолог (calendar #k3f9a2c1 placed)"
        let mark = DayEvents.Mark.parse(line)
        XCTAssertEqual(mark?.placed, true)
        XCTAssertEqual(mark?.done, true)
        XCTAssertEqual(mark?.line, line)
    }
}
