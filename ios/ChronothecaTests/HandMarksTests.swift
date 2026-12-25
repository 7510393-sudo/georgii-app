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
        stroke(stride(from: a, through: b, by: 3).enumerated().map { i, x in (x, [13, 17, 21, 25, 29, 25, 21, 17][i % 8]) })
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

    /// Слова по 10 точек на букву с промежутком 25 — и знаки между ними.
    private func written(_ sizes: [Int], signs: [Int: Character], scale: Float = 1) -> [[HandInk.Dot]] {
        var out: [[HandInk.Dot]] = []
        var x: Float = 0
        for (i, n) in sizes.enumerated() {
            let end = x + Float(n) * 10
            out.append(word(x, end))
            if signs[i] == "." { out.append(dot(end + 6)) }
            if signs[i] == "," { out.append(comma(end + 8)) }
            x = end + 25
        }
        return out.map { dots in
            var big = dots.map { HandInk.Dot(x: $0.x * scale, y: $0.y * scale, t: $0.t) }
            // Крупное письмо — та же частота точек, что у пера.
            if scale > 1 {
                for (a, b) in zip(big, big.dropFirst()).reversed() {
                    let at = big.firstIndex { $0.x == b.x && $0.y == b.y } ?? 0
                    big.insert(HandInk.Dot(x: (a.x + b.x) / 2, y: (a.y + b.y) / 2, t: a.t), at: at)
                }
            }
            return big
        }
    }

    /// Снимок автора (P1461): «смыслов. Интересно, что он» Google прочёл
    /// без знаков.
    func testMissedMarksInside() {
        let ink = written([7, 9, 3, 2], signs: [0: ".", 1: ","])
        let text = HandMarks.insert(ink, line: line, into: "смыслов интересно что он")
        XCTAssertEqual(text, "смыслов. интересно, что он")
        XCTAssertEqual(HandMarks.apply(HandMarks.find(ink, line: line), to: text, fresh: false),
                       "смыслов. Интересно, что он")
        // Один знак Google увидел — второй раз он не ставится.
        XCTAssertEqual(HandMarks.insert(ink, line: line, into: "смыслов интересно, что он"),
                       "смыслов. интересно, что он")
    }

    /// Мельче и крупнее — те же знаки: размеры считаются от букв.
    func testSmallAndLargeHand() {
        for scale: Float in [0.6, 1.6] {
            let ink = written([7, 9, 3, 2], signs: [0: ".", 1: ","], scale: scale)
            XCTAssertEqual(HandMarks.find(ink, line: line).map(\.kind), [.dot, .comma], "масштаб \(scale)")
            XCTAssertEqual(HandMarks.insert(ink, line: line, into: "смыслов интересно что он"),
                           "смыслов. интересно, что он", "масштаб \(scale)")
        }
    }

    /// Слов прочитано не столько, сколько написано, — ничего не вставляется.
    func testUnsureStaysAsRead() {
        let ink = written([7, 9, 3, 2], signs: [0: ".", 1: ","])
        for text in ["смыслов инте ресно что он", "смыслов интересночто он"] {
            XCTAssertEqual(HandMarks.insert(ink, line: line, into: text), text)
        }
    }
}
