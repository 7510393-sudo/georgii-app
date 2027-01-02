import CoreLocation
import XCTest
@testable import Chronotheca

/// Чужие метки в шапке остаются при правке дня (P1476), а перенос из других
/// дневников не удваивает, не теряет и не путает дни (P1477).
final class ForeignMetaTests: XCTestCase {

    private var folder: URL!
    private var vault: Vault!
    private let fm = FileManager.default

    override func setUp() {
        super.setUp()
        folder = fm.temporaryDirectory.appendingPathComponent("foreign-\(UUID().uuidString)")
        try? fm.createDirectory(at: folder, withIntermediateDirectories: true)
        ImportLog.home = folder.appendingPathComponent("log")
        Pending.home = folder.appendingPathComponent("pending")
        PendingMedia.home = folder.appendingPathComponent("media")
        vault = archive("one")
    }

    override func tearDown() {
        vault.forget()
        ImportLog.home = nil
        Pending.home = nil
        PendingMedia.home = nil
        try? fm.removeItem(at: folder)
        super.tearDown()
    }

    private func archive(_ name: String) -> Vault {
        let root = folder.appendingPathComponent(name)
        try? fm.createDirectory(at: root, withIntermediateDirectories: true)
        let v = Vault()
        v.adopt(root)
        v.acceptProposal()
        return v
    }

    private func put(_ text: String, at url: URL) {
        try? fm.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? Data(text.utf8).write(to: url)
    }

    private func words(_ v: Vault, _ stamp: String) -> String {
        v.read(.diary, for: Vault.date(from: stamp)!)
    }

    // MARK: - Шапка

    func testСписокМетокОстаётсяСловоВСлово() {
        let text = "---\n# примечание\ndate: 2024-05-17\ntags:\n  - работа\n- дом\nmood: 5\n---\n\nТекст\n"
        XCTAssertEqual(DayFile(text: text).text, text)
    }

    func testПравкаДняНеСтираетЧужиеМетки() {
        let day = Vault.date(from: "2024-05-17")!
        put("---\ndate: 2024-05-17\ntags:\n  - работа\nmood: 5\n---\n\nБыло.\n", at: vault.file(.diary, for: day)!)
        put("---\ndate: 2024-05-17\nsource: obsidian\n---\n\n- [ ] Дело\n", at: vault.file(.planner, for: day)!)
        let store = DayStore(vault: vault, date: day)
        store.diaryText += "\nСтало."
        store.planRows[0].text = "Другое дело"
        store.save()
        for _ in 0..<2 {
            let diary = vault.read(.diary, for: day), plan = vault.read(.planner, for: day)
            XCTAssertTrue(diary.contains("Стало."))
            XCTAssertTrue(diary.contains("tags:\n  - работа\n"), diary)
            XCTAssertTrue(diary.contains("mood: 5\n"))
            XCTAssertTrue(plan.contains("Другое дело"))
            XCTAssertTrue(plan.contains("source: obsidian\n"))
            // И ещё раз — после перечитывания с диска.
            store.load()
            store.diaryText += "\nЕщё."
            store.save()
        }
    }

    func testМестоХранитЧужоеВШапке() {
        let text = "---\nname: Дом\nplace: 51.50000, -0.10000\nicon: home\ntags: семья\n---\n\nТекст\n"
        XCTAssertTrue(Place(text: text, file: "Дом.md")!.fileText.contains("tags: семья\n"))
    }

    // MARK: - Перенос

    func testДатыВРазныхВидах() {
        for s in ["2024-05-17", "20240517", "2024-5-17", "17-05-2024", "17.05.2024", "05-17-2024",
                  "May 17, 2024", "17 May 2024", "Friday 17th May 2024"] {
            XCTAssertEqual(TextImport.stamp(anyIn: s, monthFirst: false), "2024-05-17", s)
        }
        XCTAssertEqual(TextImport.stamp(anyIn: "05/06/2024", monthFirst: true), "2024-05-06")
        XCTAssertEqual(TextImport.stamp(anyIn: "05/06/2024", monthFirst: false), "2024-06-05")
        XCTAssertNil(TextImport.stamp(anyIn: "31-02-2024", monthFirst: false))
        XCTAssertNil(TextImport.stamp(anyIn: "Заметка 12"))
    }

    func testТекстСоСнимкомИШапкойЛожитсяВСвойДень() {
        let from = folder.appendingPathComponent("obsidian")
        put("---\ndate: 2023-02-03\ntags:\n  - отпуск\nmood: 5\n---\n\nДоехали до самого моря к вечеру.\n![[море.jpg|300]]\n",
            at: from.appendingPathComponent("Море.md"))
        put("снимок", at: from.appendingPathComponent("files/море.jpg"))
        let r = TextImport.run(folder: from, vault: vault) { _, _ in }
        XCTAssertEqual(r?.entries, 1)
        XCTAssertEqual(r?.media, 1)
        XCTAssertEqual(r?.guessed, 0)
        let text = words(vault, "2023-02-03")
        XCTAssertTrue(text.contains("Доехали до самого моря"))
        XCTAssertTrue(text.contains("#отпуск"))
        XCTAssertTrue(text.contains("mood: 5"))
        XCTAssertTrue(text.contains("../../Photos/2023/2023-02-03_import_"), text)
    }

    func testПереносБезДатыСчитается() {
        let from = folder.appendingPathComponent("plain")
        put("Просто заметка без всякого числа.", at: from.appendingPathComponent("Заметка.txt"))
        XCTAssertEqual(TextImport.run(folder: from, vault: vault) { _, _ in }?.guessed, 1)
    }

    private func dayOne() -> URL {
        let from = folder.appendingPathComponent("dayone")
        put(#"{"entries":[{"uuid":"A","creationDate":"2024-05-17T10:00:00Z","timeZone":"UTC","text":"Первая запись."},{"uuid":"B","creationDate":"2024-05-18T10:00:00Z","timeZone":"UTC","text":"Вторая запись."}]}"#,
            at: from.appendingPathComponent("Journal.json"))
        put("[]", at: from.appendingPathComponent("посторонний.json"))
        return from
    }

    private func report(_ v: Vault) -> DayOneImport.Report? {
        try? DayOneImport.run(folder: dayOne(), vault: v) { _, _ in }.get()
    }

    func testПовторПослеОбрываНеУдваивает() {
        XCTAssertEqual(report(vault)?.entries, 2)
        // Список не успел сохраниться вовсе.
        try? fm.removeItem(at: ImportLog.home!)
        let second = report(vault)
        XCTAssertEqual(second?.entries, 0)
        XCTAssertEqual(second?.again, 2)
        XCTAssertEqual(words(vault, "2024-05-17").components(separatedBy: "Первая запись.").count, 2)
    }

    func testСписокПомнитДеньСразу() {
        var log = ImportLog("проба")
        log.add(["A", "B"])
        XCTAssertEqual(ImportLog("проба").done, ["A", "B"])
        log.save()
        XCTAssertEqual(ImportLog("проба").done, ["A", "B"])
    }

    func testВДругуюПапкуПереноситсяЗаново() {
        XCTAssertEqual(report(vault)?.entries, 2)
        let other = archive("two")
        XCTAssertEqual(report(other)?.entries, 2)
        XCTAssertTrue(words(other, "2024-05-18").contains("Вторая запись."))
        // И обратно в первую — без удвоения.
        vault = archive("one")
        XCTAssertEqual(report(vault)?.entries, 0)
    }

    func testСтёртаяЗаписьНеВозвращается() {
        XCTAssertEqual(report(vault)?.entries, 2)
        try? fm.removeItem(at: vault.file(.diary, for: Vault.date(from: "2024-05-17")!)!)
        XCTAssertEqual(report(vault)?.entries, 0)
    }

    func testЗаписьИзОдногоСнимка() {
        let list = JsonImport.entries(from: Data(#"{"id":"1","date_journal":1709595000000,"text":"","photos":["1-a.jpg"]}"#.utf8), app: "Journey")
        XCTAssertEqual(list.count, 1)
        XCTAssertEqual(list.first?.media["1-a.jpg"]?.folder, "photos")
    }
}
