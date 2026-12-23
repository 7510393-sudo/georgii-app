import XCTest
@testable import Chronotheca

/// Одно дело правили на двух устройствах — остаётся более позднее
/// изменение, а новые дела не пропадают (P1448).
final class EditLogTests: XCTestCase {

    private let day = "2026-12-28"

    private func rows(_ body: String) -> [PlanRow] { Plan.rows(from: body) }

    /// Память двух устройств: каждое записало свою правку общего дня.
    private func memory(_ base: String, phone: (String, Double), pad: (String, Double)) -> EditLog {
        var a = EditLog(), b = EditLog()
        a.note(day, was: rows(base), now: rows(phone.0), at: phone.1)
        b.note(day, was: rows(base), now: rows(pad.0), at: pad.1)
        XCTAssertEqual(a.union(b), b.union(a), "итог зависит от того, кто складывает")
        return a.union(b)
    }

    private func both(_ base: String, phone: (String, Double), pad: (String, Double)) -> String {
        let log = memory(base, phone: phone, pad: pad)
        let one = Plan.body(from: log.merge(rows(phone.0), with: rows(pad.0), day: day))
        let two = Plan.body(from: log.merge(rows(pad.0), with: rows(phone.0), day: day))
        XCTAssertEqual(Set(one.components(separatedBy: "\n")), Set(two.components(separatedBy: "\n")),
                       "на двух устройствах вышло разное")
        return one
    }

    func testПобеждаетБолееПозднееВремя() {
        let было = "- [ ] 09:00 Английский"
        XCTAssertEqual(both(было, phone: ("- [ ] 15:00 Английский", 5000), pad: ("- [ ] 11:00 Английский", 9000)),
                       "- [ ] 11:00 Английский")
        XCTAssertEqual(both(было, phone: ("- [ ] 15:00 Английский", 9000), pad: ("- [ ] 11:00 Английский", 5000)),
                       "- [ ] 15:00 Английский")
    }

    /// День на iPad записан позже, но время дела там не меняли.
    func testДописанноеПозжеНеВозвращаетСтароеВремя() {
        let вместе = both("- [ ] 09:00 Английский",
                          phone: ("- [ ] 15:00 Английский", 5000),
                          pad: ("- [ ] 09:00 Английский\n- [ ] Купить хлеб", 9000))
        XCTAssertEqual(вместе, "- [ ] 15:00 Английский\n- [ ] Купить хлеб")
    }

    func testРазныеПоляОстаютсяОба() {
        XCTAssertEqual(both("- [ ] 09:00 Английский",
                            phone: ("- [ ] 15:00 Английский", 5000), pad: ("- [x] 09:00 Английский", 9000)),
                       "- [x] 15:00 Английский")
        // Отметку сняли позже, чем поставили.
        XCTAssertEqual(both("- [x] Хлеб", phone: ("- [ ] Хлеб", 9000), pad: ("- [x] 10:00 Хлеб", 5000)),
                       "- [ ] 10:00 Хлеб")
    }

    func testПовторОстаётсяОднимДелом() {
        XCTAssertEqual(both("- [ ] 09:00 Бассейн (every week #abc123)",
                            phone: ("- [ ] 10:00 Бассейн (every week #abc123)", 5000),
                            pad: ("- [ ] 09:00 Бассейн с Анной (remind 08:30) (every week #abc123)", 9000)),
                       "- [ ] 10:00 Бассейн с Анной (remind 08:30) (every week #abc123)")
    }

    func testУдалённоеНеВозвращаетсяАПравленоеОстаётся() {
        let было = "- [ ] Хлеб\n- [ ] Молоко"
        XCTAssertEqual(both(было, phone: ("- [ ] Молоко", 5000), pad: ("- [ ] Хлеб\n- [ ] Молоко\n- [ ] Сыр", 9000)),
                       "- [ ] Молоко\n- [ ] Сыр")
        // На другом устройстве его меняли — остаётся.
        XCTAssertTrue(both(было, phone: ("- [ ] Молоко", 9000), pad: ("- [ ] 12:00 Хлеб\n- [ ] Молоко", 5000))
            .contains("- [ ] 12:00 Хлеб"))
    }

    func testПереименованноеНеЗадваивается() {
        XCTAssertEqual(both("- [ ] Нотариус", phone: ("- [ ] Нотариус на Бейкер-стрит", 5000),
                            pad: ("- [ ] Нотариус\n- [ ] Сыр", 9000)),
                       "- [ ] Нотариус на Бейкер-стрит\n- [ ] Сыр")
    }

    /// Памяти нет: обычные дела — оба, повтор — один, из более свежего дня.
    func testБезПамяти() {
        let пусто = EditLog()
        let дела = пусто.merge(rows("- [ ] 09:00 Врач"), with: rows("- [ ] 10:00 Врач"), day: day, from: "iPad")
        XCTAssertEqual(Plan.body(from: дела), "- [ ] 09:00 Врач\n- [ ] 10:00 Врач (iPad)")
        let а = rows("- [ ] 09:00 Бассейн (every week #abc123)")
        let б = rows("- [ ] 10:00 Бассейн (every week #abc123)")
        XCTAssertEqual(пусто.merge(а, with: б, day: day, from: "iPad", newer: true), б)
        XCTAssertEqual(пусто.merge(а, with: б, day: day, from: "iPad", newer: false), а)
    }

    /// Значение, которого никто не помнит (правили на Mac), не затирается.
    func testНеизвестноеНеРешаетсяНаугад() {
        var log = EditLog()
        log.note(day, was: rows("- [ ] 09:00 Врач"), now: rows("- [ ] 10:00 Врач"), at: 9000)
        let вместе = Plan.body(from: log.merge(rows("- [ ] 10:00 Врач"), with: rows("- [ ] 16:00 Врач"), day: day))
        XCTAssertTrue(вместе.contains("10:00 Врач") && вместе.contains("16:00 Врач"), вместе)
    }

    func testОдинаковыеНазванияНеОбъединяются() {
        let два = "- [ ] 09:00 Таблетки\n- [ ] 21:00 Таблетки"
        XCTAssertEqual(both(два, phone: ("- [ ] 08:00 Таблетки\n- [ ] 21:00 Таблетки", 5000), pad: (два, 9000))
            .components(separatedBy: "Таблетки").count - 1, 3)
    }

    func testВложенияОбоихУстройств() {
        let вместе = both("- [ ] 09:00 Врач",
                          phone: ("- [ ] 10:00 Врач\n![](../../Photos/2026/a.jpg)", 9000),
                          pad: ("- [ ] 09:00 Врач\n![](../../Photos/2026/b.jpg)", 5000))
        XCTAssertTrue(вместе.contains("a.jpg") && вместе.contains("b.jpg"), вместе)
        XCTAssertEqual(вместе.components(separatedBy: "Врач").count - 1, 1)
    }

    /// Стёрли и тут же вернули: час удаления уже лежит в файле памяти, и,
    /// сложенный с новой памятью, дела он не убирает. А убрали по-настоящему
    /// — помнится.
    func testСтёртоеИВозвращённоеНеПропадает() {
        let дело = rows("- [ ] 09:00 Врач")
        var log = EditLog()
        log.note(day, was: дело, now: [], at: 5000)
        let файл = log
        log.note(day, was: [], now: дело, at: 5010)
        for память in [log, log.union(файл), файл.union(log)] {
            XCTAssertFalse(память.dropped(day, дело[0]))
            XCTAssertEqual(память.merge(дело, with: rows("- [ ] 09:00 Врач\n- [ ] Сыр"), day: day).count, 2)
        }
        log.note(day, was: дело, now: [], at: 5020)
        XCTAssertTrue(log.union(файл).dropped(day, дело[0]))
    }

    /// Недописанное название следа не оставляет.
    func testНаборНазванияНеКопитСледы() {
        var log = EditLog()
        log.note(day, was: [], now: rows("- [ ] Хл"), at: 5000)
        log.note(day, was: rows("- [ ] Хл"), now: rows("- [ ] Хлеб"), at: 5001)
        XCTAssertEqual(log.days[day].map { Array($0.keys) }, ["t:Хлеб"])
    }

    // MARK: - Списки повторов

    private func series(_ id: String, _ time: String) -> Series {
        Series(id: id, every: "week", anchor: "2026-12-21", until: "2027-12-20", time: time, text: "Бассейн")
    }

    func testПравилоПовтораПозднее() {
        var log = EditLog()
        log.noteRule("abc123", was: series("abc123", "09:00").fields, now: series("abc123", "10:00").fields,
                     since: day, at: 5000)
        let старое = [series("abc123", "09:00")], новое = [series("abc123", "10:00")]
        XCTAssertEqual(Repeats.merge(старое, with: новое, log: log), новое)
        XCTAssertEqual(Repeats.merge(новое, with: старое, log: log), новое)
        XCTAssertEqual(Repeats.merge([], with: новое, log: EditLog()), новое, "новый повтор приезжает")
        log.noteRuleGone("abc123", since: day, at: 9000)
        XCTAssertEqual(Repeats.merge(старое, with: [], log: log), [], "убранный повтор вернулся")
    }

    /// День, вписанный другим устройством по старому правилу, догоняет
    /// правку; день, который меняли отдельно и позже, остаётся своим.
    func testДниДогоняютПравилоПовтора() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("правки-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let vault = Vault()
        vault.adopt(folder)
        vault.acceptProposal()
        defer {
            vault.forget()
            try? FileManager.default.removeItem(at: folder)
        }
        let cal = Calendar.current
        let today = cal.startOfDay(for: Date())
        let one = try XCTUnwrap(cal.date(byAdding: .day, value: 7, to: today))
        let two = try XCTUnwrap(cal.date(byAdding: .day, value: 14, to: today))
        let s = series("abc123", "09:00")
        XCTAssertTrue(Repeats.put(s, on: one, vault: vault))
        XCTAssertTrue(Repeats.put(s, on: two, vault: vault))
        var log = EditLog()
        log.noteRule("abc123", was: s.fields, now: series("abc123", "10:00").fields,
                     since: Vault.stamp(today), at: 5000)
        log.note(Vault.stamp(two), was: rows("- [ ] 10:00 Бассейн (every week #abc123)"),
                 now: rows("- [ ] 09:00 Бассейн (every week #abc123)"), at: 9000)
        Repeats.catchUp(["abc123"], log: log, vault: vault, open: nil)
        XCTAssertTrue(vault.read(.planner, for: one).contains("10:00 Бассейн"))
        XCTAssertTrue(vault.read(.planner, for: two).contains("09:00 Бассейн"))
    }
}
