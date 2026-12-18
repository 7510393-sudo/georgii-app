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

    func testEmpty() {
        XCTAssertTrue(HandInk.lines([]).centers.isEmpty)
    }
}
