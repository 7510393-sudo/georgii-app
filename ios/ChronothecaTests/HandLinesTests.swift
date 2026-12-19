import XCTest
@testable import Chronotheca

/// Строки рукописи для расшифровки (P1399): высокая буква на границе
/// клеток не уходит в строку выше.
final class HandLinesTests: XCTestCase {

    func testTallLetterStaysInItsLine() {
        let l = Pen.line
        // Первая строка сидит на границе клеток (середина — ровно на 1 клетке),
        // «об» с высокой «б» — выше; вторая строка — на клетку ниже.
        let first: [CGFloat] = [l * 0.8, l * 1.0, l * 1.05, l * 0.95, l * 1.1, l * 1.2]
        let second: [CGFloat] = [l * 2.0, l * 2.1, l * 1.95, l * 2.2]
        let (of, centers) = HandInk.lines(first + second)
        XCTAssertEqual(centers.count, 2)
        XCTAssertEqual(Set(of.prefix(first.count)), [0])
        XCTAssertEqual(Set(of.suffix(second.count)), [1])
    }

    func testDotsAboveJoinTheLine() {
        let l = Pen.line
        // Точки над «ё» далеко над строкой — не отдельная строка.
        let (of, centers) = HandInk.lines([l * 3, l * 3.05, l * 2.95, l * 3.1, l * 2.6])
        XCTAssertEqual(centers.count, 1)
        XCTAssertEqual(Set(of), [0])
    }

    func testBridgedLinesSplit() {
        let l = Pen.line
        // Две строки, между ними хвосты снизу и высокие буквы сверху —
        // разрыва больше трети строки нет (P1413), но строк две.
        let first: [CGFloat] = [l * 0.95, l * 1.0, l * 1.05, l * 1.2, l * 1.3, l * 1.4]
        let second: [CGFloat] = [l * 1.6, l * 1.7, l * 1.85, l * 2.0, l * 2.05]
        let (of, centers) = HandInk.lines(first + second)
        XCTAssertEqual(centers.count, 2)
        XCTAssertEqual(Set(of.prefix(first.count)), [0])
        XCTAssertEqual(Set(of.suffix(second.count)), [1])
    }

    func testFixIsFoundBetweenSameWords() {
        // Расшифровка и запись после правки (P1415): «Алкада» поправили на
        // «Айпада», «реду метат» в конце — на «результат».
        let heard = HandWords.split("версии для айфона и Алкада последнее что я делал вполне хороший реду метат")
        let diary = HandWords.split("Утро. Версии для айфона и Айпада. Последнее, что я делал… Вполне хороший результат.")
        let found = HandWords.pairs(heard, diary)
        XCTAssertTrue(found.contains { $0.0 == "алкада" && $0.1 == "айпада" })
        XCTAssertTrue(found.contains { $0.0 == "реду метат" && $0.1 == "результат" })
    }

    func testEmpty() {
        XCTAssertTrue(HandInk.lines([]).centers.isEmpty)
    }
}
