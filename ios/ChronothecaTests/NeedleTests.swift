import XCTest
@testable import Chronotheca

/// Поиск по словам (P1478).
final class NeedleTests: XCTestCase {

    func testМелкиеРазличияНеМешают() {
        XCTAssertTrue(Needle("cafe").all(in: ["Le Café Noir"]))
        XCTAssertTrue(Needle("café").all(in: ["cafe"]))
        XCTAssertTrue(Needle("елка").all(in: ["Ёлка во дворе"]))
        XCTAssertTrue(Needle("don't").all(in: ["I don’t know"]))
    }

    func testСловаВЛюбомПорядкеИВРазныхСтроках() {
        XCTAssertTrue(Needle("море вечер").all(in: ["Вечером дошли", "до моря и море шумело"]))
        XCTAssertFalse(Needle("море зима").all(in: ["Вечером дошли до моря", "море"]))
        XCTAssertTrue(Needle("море зима").any(in: "зима"))
        XCTAssertTrue(Needle("  ").isEmpty)
    }
}
