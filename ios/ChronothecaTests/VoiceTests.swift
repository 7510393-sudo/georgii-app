import XCTest
@testable import Chronotheca

/// Расшифровка голоса складывается без повторов (P1471), вложения
/// выглядывают из-под клавиатуры (P1473).
final class VoiceTests: XCTestCase {

    private func text(_ pieces: [String]) -> String {
        var out = Transcribe.Pieces()
        for piece in pieces { out.take(piece) }
        return out.text
    }

    /// Запись автора 29.12: растущая фраза без времени легла в дневник всеми
    /// своими шагами — «Тра Трали Трали-вали Трали-вали запись…».
    func testGrowingPhraseOnce() {
        XCTAssertEqual(text(["Тра", "Трали", "Трали-вали", "Трали-вали запись", "Диктофон", "Запись",
                             "Запись диктофон", "Запись диктофон тра", "Запись диктофон трали",
                             "Запись диктофон трали-вали", "Запись диктофон трали-вали"]),
                       "Трали-вали запись Диктофон Запись диктофон трали-вали")
    }

    /// Слово по ходу поправлено — фраза та же.
    func testCorrectedPhraseStaysOne() {
        XCTAssertEqual(text(["Завтра", "Завтра иду", "Завтра идём в", "Завтра идём в лес"]), "Завтра идём в лес")
        XCTAssertEqual(text(["Мы пошли в лес", "И мы пошли в лес"]), "И мы пошли в лес")
    }

    /// Пауза — новая фраза, прежняя остаётся (P380): и по времени, и когда
    /// iPhone сам сказал, что фраза кончилась, — даже если слова те же.
    func testPauseKeepsBoth() {
        var timed = Transcribe.Pieces()
        timed.take("Первое дело", start: 0.4, end: 1.6)
        timed.take("Второе", start: 4, end: 4.5)
        timed.take("Второе дело", start: 4, end: 5)
        XCTAssertEqual(timed.text, "Первое дело Второе дело")
        var shut = Transcribe.Pieces()
        shut.take("Да")
        shut.take("Да", start: 0.2, end: 0.6, closed: true)
        shut.take("Да")
        shut.take("Да, конечно", start: 3, end: 4, closed: true)
        shut.take("Да, конечно", start: 3, end: 4, final: true)
        XCTAssertEqual(shut.text, "Да Да, конечно")
    }

    /// Пустой последний ответ ничего не стирает.
    func testEmptyFinalKeepsText() {
        var pieces = Transcribe.Pieces()
        pieces.take("Запись", closed: true)
        pieces.take("", final: true)
        XCTAssertEqual(pieces.text, "Запись")
    }

    func testStripLift() {
        // Клавиатуры нет — ряд на своём месте.
        XCTAssertEqual(PeekLine.lift(top: 700, gap: 300, line: nil, room: 26), 0)
        // Под клавиатурой, над ним пусто — до черты.
        XCTAssertEqual(PeekLine.lift(top: 700, gap: 300, line: 500, room: 26), 200)
        // Текст близко — вплотную к нему не подходит.
        XCTAssertEqual(PeekLine.lift(top: 700, gap: 100, line: 500, room: 26), 74)
        XCTAssertEqual(PeekLine.lift(top: 700, gap: 26, line: 500, room: 26), 0)
        // И так виден — не едет.
        XCTAssertEqual(PeekLine.lift(top: 400, gap: 300, line: 500, room: 26), 0)
    }
}
