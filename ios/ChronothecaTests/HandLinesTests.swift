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

    // MARK: - Дописали в прочитанную строку (P1460)

    private func row(_ seeds: [UInt32], paragraph: Bool = false) -> HandInk.Row {
        var row = HandInk.Row(paragraph: paragraph)
        for s in seeds {
            row.strokes.append([HandInk.Dot(x: Float(s) * 50, y: 20, t: 0)])
            row.seeds.append(s)
            row.lefts.append(CGFloat(s) * 50)
            row.rights.append(CGFloat(s) * 50 + 30)
        }
        return row
    }

    private let first = HandLines.Known(seeds: [1, 2, 4], text: "Новая на 49 сборке.")
    private let third = HandLines.Known(seeds: [11, 12], text: "А также!")

    /// Снимок автора: «1» дописана в «49», а «Сейчас» — в конец той же
    /// строки; дальше — новая строка.
    func testAddedStrokesReadInPlace() {
        let diary = "14:32 Новая на 49 сборке. А также!"
        let rows = [row([1, 2, 3, 4]), row([11, 12, 13]), row([21])]
        let jobs = HandLines.plan(rows, read: [1, 2, 4, 11, 12], known: [first, third],
                                  drawn: [1, 2, 3, 4, 11, 12, 13, 21], diary: diary)
        XCTAssertEqual(jobs.map(\.step), [.again(first.text), .again(third.text), .new])
        let out = HandLines.write(jobs, said: ["Новая на 491 сборке.", "А также! Сейчас пошлю", "свои каракули"],
                                  diary: diary, known: [first, third], stamp: { nil })
        XCTAssertEqual(out.diary, "14:32 Новая на 491 сборке. А также! Сейчас пошлю свои каракули")
        XCTAssertEqual(out.known.count, 3)
        XCTAssertTrue(out.left.isEmpty)
    }

    /// Поправленное человеком не переписывается; продолжение — через пробел.
    func testEditedLineIsNotReplaced() {
        let diary = "Старая на 49 сборке."
        let jobs = HandLines.plan([row([1, 2, 4, 5])], read: [1, 2, 4], known: [first],
                                  drawn: [1, 2, 4, 5], diary: diary)
        XCTAssertEqual(jobs.map(\.step), [.more])
        XCTAssertEqual(jobs.first?.ask.row.seeds, [5])
        let out = HandLines.write(jobs, said: ["Дальше"], diary: diary, known: [first], stamp: { nil })
        XCTAssertEqual(out.diary, "Старая на 49 сборке. Дальше")
    }

    /// Пока читали, запись поправили — она остаётся, а штрихи прочтут потом.
    func testChangedWhileReading() {
        let jobs = HandLines.plan([row([1, 2, 3, 4])], read: [1, 2, 4], known: [first],
                                  drawn: [1, 2, 3, 4], diary: first.text)
        let out = HandLines.write(jobs, said: ["Новая на 491 сборке."], diary: "Моё", known: [first], stamp: { nil })
        XCTAssertEqual(out.diary, "Моё")
        XCTAssertTrue(out.left.contains(3))
    }

    /// Тот же текст стоит в записи дважды или внутри слова — не угадать.
    func testOnlyOneWholePlace() {
        XCTAssertNil(HandLines.once("да", in: "да и да"))
        XCTAssertNil(HandLines.once("да", in: "вода"))
        XCTAssertNotNil(HandLines.once("да", in: "ну да, вот"))
    }

    /// Первая рукопись после записи — с новой строки, как прежде.
    func testNewWritingStartsItsOwnLine() {
        let jobs = HandLines.plan([row([1]), row([2]), row([3], paragraph: true)], read: [], known: [],
                                  drawn: [1, 2, 3], diary: "Утро.")
        // Отметка времени бывает одна: дальше час не прошёл.
        var stamps = ["15:00 "]
        let out = HandLines.write(jobs, said: ["Раз", "два.", "Три"], diary: "Утро.", known: [], stamp: { stamps.popLast() })
        XCTAssertEqual(out.diary, "Утро.\n15:00 Раз два.\nТри")
    }
}
