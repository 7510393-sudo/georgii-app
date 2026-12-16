import XCTest
@testable import Chronotheca

/// Рукопись пером (P1328, P1363): где лежит, что не затирается, что
/// уходит в корзину парой.
final class HandwritingTests: XCTestCase {

    private var root: URL!
    private let fm = FileManager.default
    private let day = Vault.date(from: "2026-12-14")!

    override func setUp() {
        super.setUp()
        root = fm.temporaryDirectory.appendingPathComponent("рукопись-\(UUID().uuidString)")
        try? fm.createDirectory(at: root, withIntermediateDirectories: true)
    }

    override func tearDown() {
        try? fm.removeItem(at: root)
        super.tearDown()
    }

    private func saved(_ outcome: Handwriting.Outcome) -> Handwriting.Read? {
        if case .saved(let read) = outcome { return read }
        XCTFail("рукопись не легла: \(outcome)")
        return nil
    }

    func testРукописьЛожитсяПаройВПапкуРукописей() throws {
        let read = try XCTUnwrap(saved(Handwriting.save(picture: Data([1]), strokes: Data([2]),
                                                        over: nil, date: day, root: root)))
        XCTAssertTrue(read.link.hasPrefix("../../Handwriting/2026/2026-12-14_"), read.link)
        XCTAssertTrue(read.link.hasSuffix(".png"), read.link)
        XCTAssertTrue(Handwriting.isLink(read.link))
        let picture = try XCTUnwrap(Handwriting.url(of: read.link, root: root))
        XCTAssertEqual(try Data(contentsOf: picture), Data([1]))
        XCTAssertEqual(try Data(contentsOf: Handwriting.strokes(of: picture)), Data([2]))
        XCTAssertEqual(Handwriting.load(read.link, root: root)?.strokes, Data([2]))
    }

    func testСвояНетронутаяРукописьПереписывается() throws {
        let first = try XCTUnwrap(saved(Handwriting.save(picture: Data([1]), strokes: Data([2]),
                                                         over: nil, date: day, root: root)))
        let again = try XCTUnwrap(saved(Handwriting.save(picture: Data([3]), strokes: Data([4]),
                                                         over: first, date: day, root: root)))
        XCTAssertEqual(again.link, first.link)
        XCTAssertEqual(Handwriting.load(again.link, root: root)?.strokes, Data([4]))
    }

    /// Рукопись поправили в другом месте (другой iPad, «Сверить») — своя
    /// ложится рядом, чужая остаётся (P182).
    func testЧужаяПравкаНеЗатирается() throws {
        let first = try XCTUnwrap(saved(Handwriting.save(picture: Data([1]), strokes: Data([2]),
                                                         over: nil, date: day, root: root)))
        let picture = try XCTUnwrap(Handwriting.url(of: first.link, root: root))
        let strokes = Handwriting.strokes(of: picture)
        try Data([9]).write(to: strokes)
        try fm.setAttributes([.modificationDate: Date().addingTimeInterval(60)], ofItemAtPath: strokes.path)
        let mine = try XCTUnwrap(saved(Handwriting.save(picture: Data([5]), strokes: Data([6]),
                                                        over: first, date: day, root: root)))
        XCTAssertNotEqual(mine.link, first.link)
        XCTAssertEqual(try Data(contentsOf: strokes), Data([9]))
        XCTAssertEqual(Handwriting.load(mine.link, root: root)?.strokes, Data([6]))
    }

    func testСнимокНеРукопись() {
        XCTAssertFalse(Handwriting.isLink("../../Photos/2026/2026-12-14_10.00.00.png"))
        XCTAssertFalse(Handwriting.isLink("../../Handwriting/2026/2026-12-14_10.00.00.drawing"))
        XCTAssertEqual(Handwriting.link(in: ["../../Photos/2026/a.heic", "../../Handwriting/2026/b.png"]),
                       "../../Handwriting/2026/b.png")
    }

    func testСсылкаНаружуНеЧитается() {
        XCTAssertNil(Handwriting.url(of: "../../../Handwriting/2026/x.png", root: root))
    }

    func testШтрихиСпутникКартинкиРукописи() throws {
        let read = try XCTUnwrap(saved(Handwriting.save(picture: Data([1]), strokes: Data([2]),
                                                        over: nil, date: day, root: root)))
        let picture = try XCTUnwrap(Handwriting.url(of: read.link, root: root))
        XCTAssertEqual(Handwriting.companion(of: picture)?.lastPathComponent,
                       Handwriting.strokes(of: picture).lastPathComponent)
        let photo = root.appendingPathComponent("Photos/2026/a.png")
        XCTAssertNil(Handwriting.companion(of: photo))
    }
}
