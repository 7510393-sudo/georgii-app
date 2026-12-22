import XCTest
@testable import Chronotheca

/// Знаки препинания по штрихам (P1433). Размеры — с рукописи автора: строка
/// 42 точки, буквы около 16, запятая — хвостик около 16, точка — 2–6.
final class HandMarksTests: XCTestCase {
    private let line: Float = 42

    private func stroke(_ p: [(Float, Float)]) -> [HandInk.Dot] {
        p.enumerated().map { HandInk.Dot(x: $1.0, y: $1.1, t: $0 * 10) }
    }

    /// Слово скорописью: волна высотой 16 вокруг середины строки.
    private func word(_ a: Float, _ b: Float) -> [HandInk.Dot] {
        stroke(stride(from: a, through: b, by: 3).enumerated().map { i, x in (x, [13, 21, 29, 21][i % 4]) })
    }

    private func dot(_ x: Float) -> [HandInk.Dot] { stroke([(x, 29), (x + 1, 31)]) }
    private func comma(_ x: Float) -> [HandInk.Dot] { stroke([(x, 27), (x - 3, 34), (x - 8, 43)]) }

    func testDotAndCommaTold() {
        let marks = HandMarks.find([word(0, 100), comma(112), word(130, 250), dot(258), word(280, 330)], line: line)
        XCTAssertEqual(marks.map(\.kind), [.comma, .dot])
        XCTAssertFalse(marks.last?.last ?? true)
    }

    func testMarksAboveAreNotStops() {
        // Точки над «ё», чёрточка дефиса, перекладина «т» — не знаки.
        let marks = HandMarks.find([word(0, 100), stroke([(50, 4), (51, 5)]), stroke([(56, 4), (57, 5)]),
                                    stroke([(104, 21), (116, 21)]), stroke([(20, 8), (34, 7)]),
                                    word(120, 200)], line: line)
        XCTAssertEqual(marks, [])
    }

    func testBang() {
        let stem = stroke([(214, -4), (210, 8), (205, 21)])
        let marks = HandMarks.find([word(0, 200), stem, dot(201)], line: line)
        XCTAssertEqual(marks.map(\.kind), [.bang])
    }

    func testEllipsisStays() {
        let marks = HandMarks.find([word(0, 200), dot(208), dot(216), dot(224)], line: line)
        XCTAssertEqual(marks.map(\.kind), [.other])
        XCTAssertEqual(HandMarks.apply(marks, to: "Вот и всё...", fresh: true), "Вот и всё...")
    }

    /// Строки со снимка автора: что прочёл Google и что написано.
    func testAuthorsLines() {
        func m(_ k: HandMarks.Kind, _ at: Float, last: Bool = false) -> HandMarks.Mark {
            HandMarks.Mark(kind: k, at: at, last: last)
        }
        XCTAssertEqual(HandMarks.apply([m(.comma, 0.48), m(.dot, 0.93)],
                                       to: "Проверка распознования, оценки и расшифровки, это", fresh: true),
                       "Проверка распознования, оценки и расшифровки. Это")
        XCTAssertEqual(HandMarks.apply([m(.dot, 0.17), m(.comma, 0.56), m(.bang, 0.99, last: true)],
                                       to: "сложно, но я надеюсь, что все получится?", fresh: false),
                       "сложно. Но я надеюсь, что все получится!")
    }

    func testMissedStopAtTheEnd() {
        XCTAssertEqual(HandMarks.apply([HandMarks.Mark(kind: .dot, at: 0.99, last: true)],
                                       to: "всё готово", fresh: true), "Всё готово.")
    }

    func testNumbersAndShortWordsStay() {
        XCTAssertEqual(HandMarks.apply([], to: "купил 3,5 кг и т. д. на ул. мира", fresh: false),
                       "купил 3,5 кг и т. д. на ул. мира")
        XCTAssertTrue(HandMarks.ended("Готово.»"))
        XCTAssertFalse(HandMarks.ended("ещё не"))
        XCTAssertTrue(HandMarks.ended(""))
    }
}
