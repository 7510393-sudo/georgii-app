import XCTest
@testable import Chronotheca

/// «Сверить», шаг 1 (P1206): правило, что куда идёт при сверке двух архивов.
final class SyncPlanTests: XCTestCase {

    private func e(_ hash: String) -> Sync.Entry { Sync.Entry(hash: hash, size: 1) }
    private let day = "Diary/2026/2026-12-06.md"
    private let photo = "Photos/2026/2026-12-06_08.15.30.heic"

    func testОдинаковоеНеТрогается() {
        XCTAssertEqual(Sync.plan(mine: [day: e("a")], theirs: [day: e("a")], base: [:]), [])
    }

    func testНовоеЗдесьУходитТуда() {
        XCTAssertEqual(Sync.plan(mine: [day: e("a")], theirs: [:], base: [:]), [.send(day)])
    }

    func testНовоеТамПриходитСюда() {
        XCTAssertEqual(Sync.plan(mine: [:], theirs: [photo: e("p")], base: [:]), [.receive(photo)])
    }

    func testПравилиТолькоТам() {
        XCTAssertEqual(Sync.plan(mine: [day: e("a")], theirs: [day: e("b")], base: [day: "a"]), [.receive(day)])
    }

    func testПравилиТолькоЗдесь() {
        XCTAssertEqual(Sync.plan(mine: [day: e("b")], theirs: [day: e("a")], base: [day: "a"]), [.send(day)])
    }

    func testДеньПравилиНаОбоих() {
        XCTAssertEqual(Sync.plan(mine: [day: e("b")], theirs: [day: e("c")], base: [day: "a"]), [.merge(day)])
    }

    func testПерваяСверкаРазныеДни() {
        // Прошлой сверки нет — непонятно, кто новее: складываем, ничего не теряя.
        XCTAssertEqual(Sync.plan(mine: [day: e("b")], theirs: [day: e("c")], base: [:]), [.merge(day)])
    }

    func testВложениеНаОбоих() {
        XCTAssertEqual(Sync.plan(mine: [photo: e("b")], theirs: [photo: e("c")], base: [photo: "a"]), [.keepBoth(photo)])
    }

    func testТамУдалили() {
        XCTAssertEqual(Sync.plan(mine: [day: e("a")], theirs: [:], base: [day: "a"]), [.trashHere(day)])
    }

    func testЗдесьУдалили() {
        XCTAssertEqual(Sync.plan(mine: [:], theirs: [day: e("a")], base: [day: "a"]), [.trashThere(day)])
    }

    func testТамУдалилиАЗдесьПравили() {
        // Правка дороже удаления: правленое отправляется, а не уходит в корзину.
        XCTAssertEqual(Sync.plan(mine: [day: e("b")], theirs: [:], base: [day: "a"]), [.send(day)])
    }

    func testУдалилиНаОбоих() {
        XCTAssertEqual(Sync.plan(mine: [:], theirs: [:], base: [day: "a"]), [])
    }

    func testНепрочитанноеНеТрогается() {
        // Файл здесь ещё в облаке: не брать поверх него и не убирать (P182).
        XCTAssertEqual(Sync.plan(mine: [:], theirs: [day: e("a")], base: [:], unreadMine: [day]), [])
        XCTAssertEqual(Sync.plan(mine: [day: e("a")], theirs: [:], base: [day: "a"], unreadTheirs: [day]), [])
    }

    func testТекстИВложение() {
        XCTAssertTrue(Sync.isText(day))
        XCTAssertTrue(Sync.isText("Planner/2026/2026-12-06.md"))
        XCTAssertTrue(Sync.isText("Places/Дом.md"))
        XCTAssertFalse(Sync.isText(photo))
        XCTAssertFalse(Sync.isText("Documents/2026/2026-12-06_08.00.00.md"))
    }

    func testПутиСнаружиНеПринимаются() {
        XCTAssertTrue(Sync.isSafe(day))
        XCTAssertTrue(Sync.isSafe("Places/Дом.md"))
        XCTAssertFalse(Sync.isSafe("../Diary/2026/x.md"))
        XCTAssertFalse(Sync.isSafe("Diary/../../x.md"))
        XCTAssertFalse(Sync.isSafe("/etc/passwd"))
        XCTAssertFalse(Sync.isSafe("Trash/Files/x.md"))
        XCTAssertFalse(Sync.isSafe("System/chronotheca.json"))
        XCTAssertFalse(Sync.isSafe("Diary/2026/.hidden"))
        XCTAssertFalse(Sync.isSafe("Diary"))
        XCTAssertFalse(Sync.isSafe("Diary//x.md"))
    }

    func testДневникСПометкойУстройства() {
        let здесь = "---\ndate: 2026-12-06\n---\n\n08:15 Утро.\n"
        let там = "---\ndate: 2026-12-06\n---\n\n08:15 Утро.\n\n21:00 Вечер на iPad.\n"
        let вместе = Sync.merge(здесь, with: там, from: "iPad", diary: true)
        XCTAssertTrue(вместе.contains("(iPad)\n21:00 Вечер на iPad."), вместе)
        XCTAssertEqual(вместе.components(separatedBy: "08:15 Утро.").count, 2, "общая строка задвоилась")
    }

    func testНазваниеДняНеПропадает() {
        // Разные названия на двух устройствах (P1270): другое — под пометкой.
        let здесь = "---\ndate: 2026-12-06\ntitle: Туман\n---\n\n08:15 Утро.\n"
        let там = "---\ndate: 2026-12-06\ntitle: Первый снег\n---\n\n08:15 Утро.\n\n21:00 Вечер.\n"
        let вместе = Sync.merge(здесь, with: там, from: "iPad", diary: true)
        XCTAssertEqual(DayFile(text: вместе).value("title"), "Туман")
        XCTAssertTrue(вместе.contains("(iPad)\nПервый снег\n21:00 Вечер."), вместе)
        // Только название другое — оно всё равно переносится.
        let тамБезСтрок = "---\ndate: 2026-12-06\ntitle: Первый снег\n---\n\n08:15 Утро.\n"
        XCTAssertTrue(Sync.merge(здесь, with: тамБезСтрок, from: "iPad", diary: true).contains("(iPad)\nПервый снег"))
        // Своего названия нет — берётся чужое, без задвоения в тексте.
        let безНазвания = "---\ndate: 2026-12-06\n---\n\n08:15 Утро.\n"
        let взяли = Sync.merge(безНазвания, with: там, from: "iPad", diary: true)
        XCTAssertEqual(DayFile(text: взяли).value("title"), "Первый снег")
        XCTAssertFalse(взяли.contains("(iPad)\nПервый снег"), взяли)
    }

    func testПланСПометкойУстройства() {
        let здесь = "---\ndate: 2026-12-06\n---\n- [ ] Позвонить\n"
        let там = "---\ndate: 2026-12-06\n---\n- [ ] Позвонить\n- [ ] Купить хлеб\n  чёрный\n"
        let вместе = Sync.merge(здесь, with: там, from: "iPad", diary: false)
        XCTAssertTrue(вместе.contains("- [ ] Купить хлеб (iPad)"), вместе)
        XCTAssertTrue(вместе.contains("\n" + Plan.indent + "чёрный"), "продолжение дела пропало или помечено")
        XCTAssertFalse(вместе.contains("чёрный (iPad)"))
    }

    func testОписьАрхива() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("sync-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: root) }
        let dir = root.appendingPathComponent("Diary/2026")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        try Data("день".utf8).write(to: dir.appendingPathComponent("2026-12-06.md"))
        try Data().write(to: dir.appendingPathComponent(".2026-12-05.md.icloud"))
        let trash = root.appendingPathComponent("Trash/Files")
        try FileManager.default.createDirectory(at: trash, withIntermediateDirectories: true)
        try Data("старое".utf8).write(to: trash.appendingPathComponent("x.md"))
        let (files, unread) = Sync.manifest(of: root)
        XCTAssertEqual(Set(files.keys), [day])
        XCTAssertEqual(files[day]?.hash, Sync.hash(Data("день".utf8)))
        XCTAssertEqual(unread, ["Diary/2026/2026-12-05.md"])
    }
}
