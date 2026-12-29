import XCTest
@testable import Chronotheca

/// Таблица переходов картотеки (P921, `docs/71` §3): что разрешено и куда
/// ведёт. Чего в таблице нет — отбрасывается, состояние прежнее (P923).
final class DeckTests: XCTestCase {

    private func walk(_ events: [Deck.Event], from start: Deck = .day) -> (deck: Deck, listed: Bool) {
        var deck = start
        var listed = true
        for event in events {
            let next = Deck.step(deck, event)
            deck = next.to
            listed = listed && next.listed
        }
        return (deck, listed)
    }

    func testСегодняТянутИОтпускаютЗаПорогом() {
        let past = walk([.pull(.past, today: true), .released])
        XCTAssertEqual(past.deck, .file(.past))
        XCTAssertTrue(past.listed)
        let future = walk([.pull(.past, today: true), .pull(.future, today: true), .released])
        XCTAssertEqual(future.deck, .file(.future))
        XCTAssertTrue(future.listed)
    }

    func testНеДотянули() {
        let back = walk([.pull(.past, today: true), .pullBack])
        XCTAssertEqual(back.deck, .day)
        XCTAssertTrue(back.listed)
    }

    func testКарточкаСадитсяПоСтупеням() {
        let fold = Deck.Event.fold(card: "2026-11-01", .past)
        let done = walk([.pull(.future, today: false), fold, .aimed, .stood, .landed])
        // Сторона — где карточка, а не куда тянули лист.
        XCTAssertEqual(done.deck, .file(.past))
        XCTAssertTrue(done.listed)
        let half = walk([.pull(.past, today: false), fold, .aimed])
        XCTAssertEqual(half.deck, .landing(card: "2026-11-01", .past, .waiting))
    }

    func testСтупеньНеПерескакивает() {
        let fold = Deck.Event.fold(card: "2026-11-20", .future)
        // Лента ещё не наведена, а «встала» уже пришло — не по таблице.
        let early = walk([.pull(.past, today: false), fold, .stood])
        XCTAssertFalse(early.listed)
        XCTAssertEqual(early.deck, .landing(card: "2026-11-20", .future, .flying))
        // Села, не встав.
        XCTAssertFalse(walk([.pull(.past, today: false), fold, .landed]).listed)
        // Досадить разом можно с любой ступени (предохранитель, «Сегодня»).
        let cut = walk([.pull(.past, today: false), fold, .cutShort])
        XCTAssertTrue(cut.listed)
        XCTAssertEqual(cut.deck, .file(.future))
    }

    func testТянутьВоВремяПосадкиНельзя() {
        let fold = Deck.Event.fold(card: "2026-11-01", .past)
        let pulled = walk([.pull(.past, today: false), fold, .pull(.past, today: true)])
        XCTAssertFalse(pulled.listed)
        // Отброшенное событие состояния не меняет.
        XCTAssertEqual(pulled.deck, .landing(card: "2026-11-01", .past, .flying))
        // Сегодняшний лист в карточку не закрывается.
        XCTAssertFalse(walk([.pull(.past, today: true), fold]).listed)
        // Открытую картотеку за лист не тянут.
        XCTAssertFalse(Deck.step(.file(.past), .pull(.past, today: true)).listed)
        XCTAssertFalse(Deck.file(.past).canPull)
        XCTAssertTrue(Deck.day.canPull)
    }

    func testКартотекаБезТягиИНазад() {
        XCTAssertEqual(Deck.step(.day, .place(open: true, .future)).to, .file(.future))
        XCTAssertEqual(Deck.step(.day, .place(open: true)).to, .file(.past))
        // Уже открытую картотеку постановка без тяги не переворачивает.
        XCTAssertEqual(Deck.step(.file(.future), .place(open: true)).to, .file(.future))
        let card = walk([.place(open: true), .openCard])
        XCTAssertEqual(card.deck, .day)
        XCTAssertTrue(card.listed)
        let today = walk([.place(open: true), .backInDay])
        XCTAssertEqual(today.deck, .day)
        XCTAssertTrue(today.listed)
        // Другой раздел закрывает картотеку из любого состояния.
        XCTAssertTrue(Deck.step(.landing(card: "x", .past, .waiting), .closeNow).listed)
    }

    /// «Сегодня» с открытого листа — сразу день, без посадки (P924).
    func testСегодняСОткрытогоЛистаБезПосадки() {
        let today = Deck.step(.day, .today)
        XCTAssertTrue(today.listed)
        XCTAssertEqual(today.to, .day)
        // Из картотеки и во время посадки такого события нет.
        XCTAssertFalse(Deck.step(.file(.past), .today).listed)
        XCTAssertFalse(Deck.step(.landing(card: "x", .past, .flying), .today).listed)
        XCTAssertFalse(Deck.step(.pulling(.past, today: false), .today).listed)
    }

    /// Что прежде держали флажки, читается из состояния (P928).
    func testИзСостоянияЧитаетсяВсёПрочее() {
        let day = Deck.day
        XCTAssertFalse(day.isLive)
        XCTAssertFalse(day.isOpen)
        XCTAssertNil(day.side)
        let pull = Deck.pulling(.future, today: true)
        XCTAssertTrue(pull.isPulled)
        XCTAssertTrue(pull.isLive)
        XCTAssertFalse(pull.isOpen)
        // «Сегодня» тоже несут рукой: картотека под ним стоит (P1422).
        XCTAssertTrue(pull.isCarried)
        XCTAssertEqual(pull.side, .future)
        // Не сегодняшний лист несут рукой с первой точки тяги.
        XCTAssertTrue(Deck.pulling(.past, today: false).isCarried)
        let file = Deck.file(.past)
        XCTAssertTrue(file.isOpen)
        XCTAssertTrue(file.isFile)
        XCTAssertFalse(file.isLanding)
        XCTAssertFalse(file.isCarried)
        let flying = Deck.landing(card: "x", .future, .flying)
        XCTAssertTrue(flying.isOpen)
        XCTAssertFalse(flying.isFile)
        XCTAssertEqual(flying.folding, .future)
        XCTAssertTrue(flying.isCarried)
        // Картотека под карточкой скрыта, пока лента не встала.
        XCTAssertTrue(flying.isVeiled)
        XCTAssertTrue(Deck.landing(card: "x", .future, .waiting).isVeiled)
        let settling = Deck.landing(card: "x", .future, .settling)
        XCTAssertFalse(settling.isVeiled)
        // Ступень посадки для оболочки — не перемена.
        XCTAssertEqual(flying.coarse, settling.coarse)
        XCTAssertNotEqual(flying.coarse, file.coarse)
    }

    /// Оболочка ведёт состояние сама: отброшенное событие ничего не меняет.
    func testОболочкаВедётСостояние() {
        let shell = Shell()
        XCTAssertTrue(shell.go(.pull(.past, today: false)))
        XCTAssertTrue(shell.ribbon.inHand)
        XCTAssertFalse(shell.go(.released))
        XCTAssertTrue(shell.go(.fold(card: "2026-11-01", .past)))
        XCTAssertEqual(shell.screen, .search)
        XCTAssertFalse(shell.go(.pull(.past, today: true)))
        XCTAssertTrue(shell.go(.cutShort))
        XCTAssertEqual(shell.deck, .file(.past))
        XCTAssertFalse(shell.ribbon.inHand)
        XCTAssertTrue(shell.go(.closeNow))
        XCTAssertEqual(shell.deck, .day)
    }

    /// Чистое состояние ленты не бросает карточку на полпути (P1447): посадка
    /// досаживается, иначе картотека навсегда оставалась «садится».
    func testЧистоеСостояниеДосаживаетКарточку() {
        let ribbon = Ribbon()
        var seated = 0
        _ = ribbon.landing.begin()
        ribbon.landing.hurry = { seated += 1 }
        ribbon.reset()
        XCTAssertEqual(seated, 1)
        XCTAssertNil(ribbon.landing.hurry)
        // Садиться нечему — и досаживать нечего.
        ribbon.reset()
        XCTAssertEqual(seated, 1)
    }

    /// iPad повернули (P1449): прежняя лента ещё гаснет и отдаёт свои рамки,
    /// но верят только новой — и рамки прежней разом забыты.
    func testПрежняяЛентаМолчитПослеПоворота() {
        let ribbon = Ribbon()
        let old = Ribbon.nextList(), new = Ribbon.nextList()
        ribbon.saw("2026-12-25", CGRect(x: 0, y: 60, width: 300, height: 90), list: old)
        XCTAssertNotNil(ribbon.frames["2026-12-25"])
        ribbon.rebuilt(list: new)
        XCTAssertNil(ribbon.frames["2026-12-25"])
        ribbon.saw("2026-12-25", CGRect(x: 0, y: 60, width: 300, height: 90), list: old)
        XCTAssertNil(ribbon.frames["2026-12-25"])
        ribbon.saw("2026-12-25", CGRect(x: 0, y: 900, width: 300, height: 90), list: new)
        ribbon.saw("2026-12-25", nil, list: old)
        XCTAssertEqual(ribbon.frames["2026-12-25"]?.minY, 900)
    }

    /// Медленный поворот iPad (P1470): экран меняет размер в несколько шагов
    /// дольше секунды — верно место до первого из них, а не то, что сняли
    /// уже с новой раскладки.
    func testМедленныйПоворотПомнитПервоеМесто() {
        var held = TurnPlace<String>()
        XCTAssertTrue(held.keep("18", now: 100))
        XCTAssertFalse(held.keep("18", now: 100.3))
        XCTAssertFalse(held.keep("23", now: 101.5))
        XCTAssertEqual(held.place(102), "18")
        // Стояли у «Сегодня» — и это место второй шаг не подменяет.
        held = TurnPlace<String>()
        XCTAssertTrue(held.keep(nil, now: 100))
        XCTAssertFalse(held.keep("23", now: 101.5))
        XCTAssertNil(held.place(102))
        // Долистали пальцем — следующий поворот помнит новое место.
        held.forget()
        XCTAssertNil(held.place(103))
        XCTAssertTrue(held.keep("9", now: 103))
        XCTAssertEqual(held.place(103.1), "9")
        // Давно не поворачивали — место снимается заново.
        XCTAssertNil(held.place(109))
        XCTAssertTrue(held.keep("4", now: 109))
        XCTAssertEqual(held.place(109.1), "4")
    }
}
