import XCTest
@testable import Chronotheca

/// «Сверить» целиком, без телефонов (P1208): два «устройства» в одном
/// приложении находят друг друга в сети симулятора, сравнивают код и
/// сверяют два архива по правилу P1206. Если сеть симулятора устройства
/// не свела — проверка пропускается (так и пишет), а не падает.
final class SyncLinkTests: XCTestCase {

    private let fm = FileManager.default
    private var folders: [URL] = []
    private var vaults: [Vault] = []

    override func setUp() {
        super.setUp()
        // Оба «устройства» — одно приложение с одним ключом: прошлую
        // сверку «с самим собой» стереть, чтобы первая была первой.
        let me = SyncKeys.identity().publicKey.rawRepresentation.base64EncodedString()
        SyncBase.forget(me)
        for name in ["А", "Б"] {
            let folder = fm.temporaryDirectory.appendingPathComponent("сверка-\(name)-\(UUID().uuidString)")
            try? fm.createDirectory(at: folder, withIntermediateDirectories: true)
            let vault = Vault()
            vault.adopt(folder)
            vault.acceptProposal()
            folders.append(folder)
            vaults.append(vault)
        }
    }

    override func tearDown() {
        let me = SyncKeys.identity().publicKey.rawRepresentation.base64EncodedString()
        SyncBase.forget(me)
        for vault in vaults { vault.forget() }
        for folder in folders { try? fm.removeItem(at: folder) }
        super.tearDown()
    }

    private func root(_ i: Int) throws -> URL {
        try XCTUnwrap(vaults[i].root, "папка \(i) не завелась")
    }

    private func put(_ text: String, _ path: String, in i: Int) throws {
        let url = try root(i).appendingPathComponent(path)
        try fm.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(text.utf8).write(to: url)
    }

    private func read(_ path: String, in i: Int) throws -> String? {
        let url = try root(i).appendingPathComponent(path)
        return (try? Data(contentsOf: url)).flatMap { String(data: $0, encoding: .utf8) }
    }

    /// Свести два «устройства» и дождаться итога. `nil` — не нашли друг друга.
    private func sync() -> (SyncLink.Phase, SyncLink.Phase)? {
        let a = SyncLink()
        let b = SyncLink()
        a.start(vault: vaults[0]) { }
        b.start(vault: vaults[1]) { }
        defer { a.stop(); b.stop() }
        func over(_ p: SyncLink.Phase) -> Bool {
            switch p {
            case .finished, .mismatch, .failed: return true
            default: return false
            }
        }
        let deadline = Date().addingTimeInterval(60)
        var met = false
        while Date() < deadline {
            RunLoop.main.run(until: Date().addingTimeInterval(0.1))
            for link in [a, b] {
                if case .code(_, false) = link.phase {
                    met = true
                    link.confirm()
                }
                if case .syncing = link.phase { met = true }
            }
            if case .code(let ca, _) = a.phase, case .code(let cb, _) = b.phase {
                XCTAssertEqual(ca, cb, "коды на двух «устройствах» разные")
            }
            if over(a.phase) && over(b.phase) { break }
            // Не нашли друг друга за 20 секунд — сеть симулятора не пускает.
            if !met, Date() > deadline.addingTimeInterval(-40), a.phase == .searching, b.phase == .searching {
                return nil
            }
        }
        print("СВЕРКА: \(a.phase) | \(b.phase)")
        return (a.phase, b.phase)
    }

    func testTwoArchivesSyncBothWays() throws {
        let day1 = "Diary/2026/2026-12-01.md"
        let day2 = "Diary/2026/2026-12-02.md"
        let plan = "Planner/2026/2026-12-03.md"
        let photo = "Photos/2026/12/2026-12-01_09.15.30.jpg"
        try put("Утро у моря.\n", day1, in: 0)
        try put("Вечером дождь.\n", day1, in: 1)
        try put("Второй день.\n", day2, in: 1)
        try put("- [ ] Купить хлеб\n", plan, in: 0)
        try put("снимок", photo, in: 0)

        guard let first = sync() else {
            throw XCTSkip("сеть симулятора не свела два «устройства»")
        }
        guard case .finished = first.0, case .finished = first.1 else {
            return XCTFail("сверка не кончилась: \(first.0) | \(first.1)")
        }
        for i in 0...1 {
            XCTAssertEqual(try read(day2, in: i), "Второй день.\n", "новый день есть на обоих")
            XCTAssertEqual(try read(plan, in: i), "- [ ] Купить хлеб\n", "план есть на обоих")
            XCTAssertEqual(try read(photo, in: i), "снимок", "снимок есть на обоих")
            let both = try XCTUnwrap(read(day1, in: i))
            XCTAssertTrue(both.contains("Утро у моря."), "своё на месте: \(both)")
            XCTAssertTrue(both.contains("Вечером дождь."), "чужое сложено: \(both)")
        }
        XCTAssertEqual(try read(day1, in: 0), try read(day1, in: 1), "сложенный день одинаков на обоих")
        // Вторая сверка опирается на ключ устройства и «прошлую сверку».
        let me = SyncKeys.identity().publicKey.rawRepresentation
        XCTAssertEqual(SyncKeys.identity().publicKey.rawRepresentation, me, "ключ устройства не держится в «Связке ключей»")
        XCTAssertTrue(SyncKeys.knows(me), "устройство не запомнилось")
        XCTAssertFalse(SyncBase.load(me.base64EncodedString()).isEmpty, "прошлая сверка не записалась")

        // Вторая сверка: удалённое на одном уходит в корзину на другом,
        // правленое на одном — едет на другое.
        try fm.removeItem(at: try root(0).appendingPathComponent(day2))
        try put("- [x] Купить хлеб\n", plan, in: 1)
        guard let second = sync() else {
            throw XCTSkip("сеть симулятора не свела два «устройства» во второй раз")
        }
        guard case .finished = second.0, case .finished = second.1 else {
            return XCTFail("вторая сверка не кончилась: \(second.0) | \(second.1)")
        }
        XCTAssertNil(try read(day2, in: 1), "удалённый день ушёл и со второго")
        XCTAssertEqual(try read(plan, in: 0), "- [x] Купить хлеб\n", "отмеченное дело приехало")
        XCTAssertEqual(try read(day1, in: 0), try read(day1, in: 1))
    }
}
