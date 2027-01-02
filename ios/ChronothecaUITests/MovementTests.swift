import XCTest

/// Проверки движения (P552): то, что прежде ломалось незаметно для снимков —
/// ход экрана с клавиатурой, «Сегодня», свайп разделов, лишние строки кнопок.
/// Приложение запускается на образцах дней, как для снимков экрана.
///
/// Снимки экрана с клавиатурой кладутся в папку, которую называет
/// переменная `MOTION_DIR` (в CI — `TEST_RUNNER_MOTION_DIR`): CI переносит
/// их в `docs/motion/`.
final class MovementTests: XCTestCase {

    private var app: XCUIApplication!

    override func setUp() {
        continueAfterFailure = true
    }

    /// Запуск на образцах. Экран снимков ставится ещё раз через 1,5 и 4
    /// секунды (P448) — поэтому трогать приложение только после этого.
    /// `trace` — имя файла следа жестов в папке снимков (P787).
    /// `slow` — медленная лента (P921): замеры ячеек картотеки доходят с
    /// опозданием, как на телефоне.
    private func launch(_ screen: String = "", trace: String = "", slow: Bool = false, noPaper: Bool = false,
                        flight: Bool = false, events: Bool = false) {
        app = XCUIApplication()
        if events { app.launchEnvironment["CHRONOTHECA_FAKE_EVENTS"] = "1" }
        if noPaper { app.launchEnvironment["CHRONOTHECA_NO_PAPER"] = "1" }
        app.launchEnvironment["CHRONOTHECA_PREVIEW"] = "1"
        app.launchEnvironment["CHRONOTHECA_UITEST"] = "1"
        if flight { app.launchEnvironment["CHRONOTHECA_SLOW_FLIGHT"] = "1" }
        if slow { app.launchEnvironment["CHRONOTHECA_SLOW_RIBBON"] = "1" }
        if !screen.isEmpty { app.launchEnvironment["CHRONOTHECA_SCREEN"] = screen }
        if !trace.isEmpty, let dir = ProcessInfo.processInfo.environment["MOTION_DIR"], !dir.isEmpty {
            app.launchEnvironment["CHRONOTHECA_TRACE"] = dir + "/" + trace + ".txt"
        }
        app.launch()
        sleep(5)
    }

    private var openScreen: String {
        app.staticTexts["openScreen"].firstMatch.label
    }

    private func wait(_ seconds: TimeInterval, until check: () -> Bool) -> Bool {
        let end = Date().addingTimeInterval(seconds)
        while Date() < end {
            if check() { return true }
            RunLoop.current.run(until: Date().addingTimeInterval(0.05))
        }
        return check()
    }

    private func note(_ name: String, _ text: String) {
        print("ЗАМЕР \(name): \(text)")
        guard let dir = ProcessInfo.processInfo.environment["MOTION_DIR"], !dir.isEmpty else { return }
        let url = URL(fileURLWithPath: dir).appendingPathComponent("замеры.txt")
        let line = name + ": " + text + "\n"
        if let handle = try? FileHandle(forWritingTo: url) {
            handle.seekToEndOfFile()
            handle.write(Data(line.utf8))
            try? handle.close()
        } else {
            try? line.write(to: url, atomically: true, encoding: .utf8)
        }
    }

    /// Какой день открыт: «today» или число секунд.
    private var openDay: String {
        app.staticTexts["openDay"].firstMatch.label
    }

    private func waitDay(_ check: @escaping (String) -> Bool, _ seconds: TimeInterval = 6) -> Bool {
        let end = Date().addingTimeInterval(seconds)
        while Date() < end {
            if check(openDay) { return true }
            RunLoop.current.run(until: Date().addingTimeInterval(0.25))
        }
        return check(openDay)
    }

    private func raiseKeyboard() -> Bool {
        // Под открытым днём лежит и лист «Сегодня» со своей записью, за
        // нижним краем: нужна та запись, что на экране (P1449).
        let all = app.textViews.matching(identifier: "diaryText")
        let window = app.windows.firstMatch.frame
        func seen() -> XCUIElement? {
            all.allElementsBoundByIndex.first { $0.frame.minY < window.height - 120 && $0.frame.maxY > 60 }
        }
        guard wait(6, until: { seen() != nil }), let text = seen() else {
            print("ЗАМЕР записи на экране нет: \(all.allElementsBoundByIndex.map(\.frame))")
            return false
        }
        text.tap()
        guard app.keyboards.firstMatch.waitForExistence(timeout: 5) else { return false }
        sleep(2)
        return true
    }

    private func save(_ name: String) {
        let shot = XCUIScreen.main.screenshot()
        let keep = XCTAttachment(screenshot: shot)
        keep.name = name
        keep.lifetime = .keepAlways
        add(keep)
        guard let dir = ProcessInfo.processInfo.environment["MOTION_DIR"], !dir.isEmpty else { return }
        try? FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
        try? shot.pngRepresentation.write(to: URL(fileURLWithPath: dir).appendingPathComponent(name + ".png"))
    }

    /// «Сегодня» с прошедшего дня возвращает на сегодня (P548).
    func testTodayReturnsFromPast() {
        launch("past")
        XCTAssertNotEqual(openDay, "today", "образец «вчера» не открылся")
        app.buttons["bottom.today"].firstMatch.tap()
        XCTAssertTrue(waitDay { $0 == "today" }, "«Сегодня» не вернуло на сегодня: \(openDay)")
        save("01-сегодня-после-вчера")
    }

    /// Полоска «Сегодня» снизу поднимается касанием сбоку от нижней строки,
    /// где страница видна мимо кальки (P1273, P1291; автор по 422: «нажимаю
    /// на уровне фиксированной строки — никакой реакции»). И за корешок.
    func testTodayStripBesideBar() {
        for (name, spot) in [("корешок", 1), ("сбоку", 0)] {
            launch("past")
            XCTAssertNotEqual(openDay, "today", "образец «вчера» не открылся")
            let bar = app.buttons["bottom.today"].firstMatch.frame
            let window = app.windows.firstMatch.frame
            let point = spot == 0 ? CGPoint(x: 20, y: bar.midY)
                                  : CGPoint(x: window.width * 0.25, y: bar.minY - 26)
            app.windows.firstMatch.coordinate(withNormalizedOffset: .zero)
                .withOffset(CGVector(dx: point.x, dy: point.y)).tap()
            XCTAssertTrue(waitDay { $0 == "today" }, "касание \(name) (\(point)) не подняло «Сегодня»: \(openDay)")
            save("01-сегодня-касание-\(name)")
            app.terminate()
        }
    }

    /// Раздел помнит, где его оставили (P576): с прошлого дня — на карту и
    /// обратно, день тот же; второе нажатие — на сегодня.
    func testTodayRemembersDay() {
        launch("past", trace: "след-прошлый-день")
        let past = openDay
        XCTAssertNotEqual(past, "today", "образец «вчера» не открылся")
        app.buttons["bottom.map"].firstMatch.tap()
        XCTAssertTrue(wait(6) { openScreen == "map" }, "карта не открылась")
        app.buttons["bottom.today"].firstMatch.tap()
        XCTAssertTrue(wait(6) { openScreen == "today" }, "«Сегодня» не открылось")
        sleep(1)
        XCTAssertEqual(openDay, past, "после карты «Сегодня» не вернуло на прежний день")
        app.buttons["bottom.today"].firstMatch.tap()
        XCTAssertTrue(waitDay { $0 == "today" }, "второе нажатие не вернуло на сегодня: \(openDay)")
    }

    /// Курсор в названии дела (P1325, автор: «не могу поставить курсор в
    /// середину текста, он всегда становится назад, а при повторном нажатии
    /// на строку не переставляет курсор, а убирает клаву»). Касание в
    /// середину первого дела, буква; второе касание в начало, буква. Куда
    /// они встали и осталась ли клавиатура — в замеры; кто кончил правку —
    /// в след приложения.
    func testPlanCaretWhereTapped() {
        launch(trace: "след-курсор")
        let titles = app.textViews.matching(identifier: "planTitle").allElementsBoundByIndex
        guard let title = titles.first(where: { $0.isHittable && (($0.value as? String) ?? "").count > 12 }) else {
            return XCTFail("дело с названием не нашлось")
        }
        let before = (title.value as? String) ?? ""
        title.coordinate(withNormalizedOffset: CGVector(dx: 0.55, dy: 0.25)).tap()
        sleep(2)
        let first = app.keyboards.firstMatch.exists
        if first { app.typeText("Q") }
        sleep(1)
        let once = (title.value as? String) ?? ""
        // Второе касание — в начало второй строки: у первой слева кнопка
        // времени, касание по ней открывает окно времени и убирает
        // клавиатуру по праву (первый прогон робота).
        title.coordinate(withNormalizedOffset: CGVector(dx: 0.2, dy: 0.6)).tap()
        sleep(2)
        let second = app.keyboards.firstMatch.exists
        if second { app.typeText("Z") }
        sleep(1)
        let twice = (title.value as? String) ?? ""
        save("30-курсор-в-деле")
        func spot(_ text: String, _ letter: Character) -> String {
            guard let i = text.firstIndex(of: letter) else { return "нет" }
            return "\(text.distance(from: text.startIndex, to: i)) из \(text.count)"
        }
        note("курсор в деле", "было «\(before.prefix(40))»; первое касание: клавиатура \(first ? "есть" : "нет"), Q на \(spot(once, "Q")); второе: клавиатура \(second ? "есть" : "нет"), Z на \(spot(twice, "Z"))")
        XCTAssertTrue(first, "после касания дела клавиатуры нет")
        XCTAssertTrue(second, "второе касание дела убрало клавиатуру")
        if let q = once.firstIndex(of: "Q") {
            XCTAssertLessThan(once.distance(from: once.startIndex, to: q), once.count - 1,
                              "курсор встал в конец, а не туда, куда коснулись")
        }
    }

    /// Курсор — только там, куда его ставят (P1457–P1459, автор по 490).
    /// Будущий день, под делом — точка: касание заголовка «Дневник» убирает
    /// курсор и пустое дело, касание дневника ставит курсор в дневник —
    /// написанное ложится туда, а не в план. Заодно — что ряд вложений не
    /// сдвигает касания строк под ним.
    func testLeaveEmptyTaskByDiary() {
        launch("futurepoint")
        // Точка — по месту на экране, а не по `isHittable`: поверх неё слой
        // долгого нажатия (`ThumbCarry`), и для робота она «не нажимается».
        func onScreen(_ f: CGRect) -> Bool {
            f.width > 0 && f.midX > 0 && f.midX < app.frame.width && f.midY > 0 && f.midY < app.frame.height
        }
        let places = app.descendants(matching: .any)
            .matching(NSPredicate(format: "label BEGINSWITH 'Place on the map: Boston Manor'"))
        _ = places.firstMatch.waitForExistence(timeout: 8)
        let point = places.allElementsBoundByIndex.first { onScreen($0.frame) }
        save("31-точка-под-делом")
        guard let point else { return XCTFail("точки под делом нет, всего похожих: \(places.count)") }
        let keys = app.keyboards.firstMatch
        let square = point.frame
        func heading() -> CGRect? {
            app.staticTexts.matching(NSPredicate(format: "label ==[c] 'diary'")).allElementsBoundByIndex
                .map(\.frame).first { $0.width > 60 && $0.minY > square.maxY && onScreen($0) }
        }
        func tap(_ y: CGFloat) {
            app.coordinate(withNormalizedOffset: .zero)
                .withOffset(CGVector(dx: app.frame.width * 0.45, dy: y)).tap()
        }
        // Строка следующего дела — между рядом вложений и заголовком.
        func openRow() -> Bool {
            guard let head = heading() else { return false }
            note("точка", "низ \(square.maxY), заголовок дневника \(head)")
            // Плашка нового дела — сразу под рядом вложений, а не посередине.
            tap(square.maxY + (head.minY - square.maxY) * 0.35)
            return keys.waitForExistence(timeout: 5)
        }
        XCTAssertTrue(openRow(), "касание под вложением не открыло новое дело")
        sleep(1)
        save("31-пустое-дело-под-точкой")
        guard let first = heading() else { return XCTFail("заголовка «Дневник» не видно") }
        XCTAssertLessThan(first.midY, keys.frame.minY, "заголовок под клавиатурой")
        tap(first.midY)
        XCTAssertTrue(wait(4) { !keys.exists }, "касание заголовка оставило курсор в пустом деле")
        sleep(1)

        XCTAssertTrue(openRow(), "второй раз новое дело не открылось")
        sleep(1)
        guard let second = heading() else { return XCTFail("заголовка «Дневник» не видно") }
        XCTAssertLessThan(second.midY + 60, keys.frame.minY, "дневник под клавиатурой")
        tap(second.midY + 60)
        sleep(2)
        XCTAssertTrue(keys.exists, "касание дневника будущего дня не поставило курсор")
        guard keys.exists else { return }
        app.typeText("Zebra")
        sleep(1)
        save("32-дневник-будущего-дня")
        let plan = app.textViews.matching(identifier: "planTitle").allElementsBoundByIndex
            .map { ($0.value as? String) ?? "" }
        XCTAssertFalse(plan.contains { $0.contains("Zebra") }, "написанное ушло в план: \(plan)")
        let all = app.textViews.allElementsBoundByIndex.map { ($0.value as? String) ?? "" }
        XCTAssertTrue(all.contains { $0.contains("Zebra") }, "написанного в дневнике нет")
    }

    /// После паузы касание под записью ставит курсор на новую строку, и
    /// первая буква приходит со временем (P1465).
    func testDiaryNewRowAfterPause() {
        launch("diary", trace: "след-новая-строка")
        app.swipeUp()
        sleep(1)
        let field = app.textViews.matching(identifier: "diaryText").allElementsBoundByIndex
            .first { $0.frame.minX >= 0 && $0.frame.maxX <= app.frame.width + 1 && !(($0.value as? String) ?? "").isEmpty }
        guard let field else { return XCTFail("записи на странице нет") }
        let was = (field.value as? String) ?? ""
        let y = min(field.frame.maxY - 16, app.frame.height * 0.82)
        app.coordinate(withNormalizedOffset: .zero)
            .withOffset(CGVector(dx: app.frame.width * 0.6, dy: y)).tap()
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 5), "клавиатура не поднялась")
        sleep(1)
        save("33-новая-строка-после-паузы")
        // Новая строка — над клавиатурой, ещё до первой буквы (P1467).
        let keys = app.keyboards.firstMatch.frame.minY
        note("новая строка видна", "низ записи \(Int(field.frame.maxY)), клавиатура с \(Int(keys))")
        XCTAssertLessThanOrEqual(field.frame.maxY - 16, keys, "строка с курсором — за клавиатурой")
        app.typeText("Zebra")
        sleep(1)
        save("34-время-на-новой-строке")
        let all = app.textViews.matching(identifier: "diaryText").allElementsBoundByIndex
            .map { ($0.value as? String) ?? "" }
        let now = all.first { $0.contains("Zebra") } ?? ""
        note("новая строка", "было …\(was.suffix(24)), стало …\(now.suffix(50))".replacingOccurrences(of: "\n", with: "⏎"))
        XCTAssertNotNil(now.range(of: #"\n\d{2}:\d{2}( [AP]M)? Zebra\s*$"#, options: .regularExpression),
                        "написанное не с новой строки со временем")
    }

    /// С клавиатурой над ней только «＋» (P615, P799: строки разделов нет).
    func testKeyboardKeepsScreen() {
        launch("diary")
        XCTAssertTrue(raiseKeyboard(), "клавиатура не поднялась")
        save("02-клавиатура-дневник")
        // Где приставка и уголки над клавиатурой (P614).
        let why = app.staticTexts["cornerWhy"].firstMatch
        note("уголки", why.exists ? why.label : "нет строки")
        // Разделов над клавиатурой больше нет — только «＋» (P799).
        let keys = app.buttons.matching(identifier: "keys.today").allElementsBoundByIndex
        XCTAssertEqual(keys.count, 0, "разделы над клавиатурой: \(keys.count)")
        let keyboardPlus = app.buttons.matching(identifier: "keyboard.plus").allElementsBoundByIndex
            .filter { $0.isHittable }
        XCTAssertEqual(keyboardPlus.count, 1, "«＋» над клавиатурой: \(keyboardPlus.count)")
        let pagePlus = app.buttons.matching(identifier: "strip.plus").allElementsBoundByIndex
            .filter { $0.isHittable }
        XCTAssertEqual(pagePlus.count, 0, "«＋» страницы виден вместе с клавиатурой")
    }

    /// Лента картотеки (P777) тянется из дня настоящим пальцем: вниз за
    /// верх — прошлое, к дню через порог (P779) — назад в день, вверх за низ —
    /// будущее. Снимки — чтобы видеть стык дня и карточек.
    func testRibbonFromDay() {
        launch(trace: "след-лента")
        XCTAssertEqual(openDay, "today")
        let top = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.2))
        top.press(forDuration: 0.05,
                  thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.6)),
                  withVelocity: .slow, thenHoldForDuration: 0.1)
        XCTAssertTrue(wait(4) { openScreen == "search" }, "лента прошлого не открылась: \(openScreen)")
        sleep(1)
        save("07-лента-прошлое")
        // Карточки у своего конца (P1443): тянут дальше — они стоят, идёт
        // один лист. Где лента до и после — в следе («край „Сегодня“»).
        let stood = cards()
        // К дню — через порог (P779): чуть потянули — лента у стены, день
        // не выехал; дотянули — назад в день.
        let low = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.7))
        low.press(forDuration: 0.05,
                  thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.66)),
                  withVelocity: .slow, thenHoldForDuration: 0.1)
        sleep(1)
        XCTAssertEqual(openScreen, "search", "день выехал без порога")
        save("08-лента-у-стены")
        for card in stood {
            XCTAssertEqual(self.top(of: card.label), card.top, accuracy: 1,
                           "карточка \(card.label) сдвинулась, хотя картотека дошла до конца")
        }
        low.press(forDuration: 0.05,
                  thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.35)),
                  withVelocity: .slow, thenHoldForDuration: 0.1)
        XCTAssertTrue(wait(4) { openScreen == "today" }, "за порогом лента не вернула в день: \(openScreen)")
        sleep(1)
        save("09-лента-снова-день")
        // Будущее — вверх за низ листа: сперва долистать лист до конца.
        for _ in 0..<4 { app.swipeUp() }
        sleep(1)
        let bottom = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.7))
        bottom.press(forDuration: 0.05,
                     thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.3)),
                     withVelocity: .slow, thenHoldForDuration: 0.1)
        XCTAssertTrue(wait(4) { openScreen == "search" }, "лента будущего не открылась: \(openScreen)")
        sleep(1)
        // «Сегодня» у верха — низом листа с датой (P896, вместо кольца P876).
        save("10-лента-будущее")
        // Будущее вниз к сегодня через порог — лист «Сегодня» вытягивается
        // сверху, корешок уходит вниз. Лента могла уйти далеко в будущее —
        // тянуть, пока не дойдёт до сегодня.
        let upper = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.25))
        for _ in 0..<8 where openScreen != "today" {
            upper.press(forDuration: 0.05,
                        thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.85)),
                        withVelocity: .slow, thenHoldForDuration: 0.1)
            _ = wait(2) { openScreen == "today" }
        }
        XCTAssertEqual(openScreen, "today", "будущее вниз не вернуло в день")
        sleep(1)
        save("11-будущее-снова-день")
    }

    /// Край «Сегодня» в открытой картотеке тянут пальцем (P1423, как
    /// открытие P1422): лист идёт за пальцем, карточки стоят. Не дотянули —
    /// лист назад к краю, картотека открыта; за порог — день. Сдвиги ленты
    /// и листа — в следе «след-край».
    func testTodayEdgeCarried() {
        launch(trace: "след-край")
        XCTAssertEqual(openDay, "today")
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.2))
            .press(forDuration: 0.05,
                   thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.6)),
                   withVelocity: .slow, thenHoldForDuration: 0.1)
        XCTAssertTrue(wait(4) { openScreen == "search" }, "лента прошлого не открылась: \(openScreen)")
        sleep(1)
        let bar = app.buttons["bottom.today"].firstMatch.frame
        let window = app.windows.firstMatch
        let edge = window.coordinate(withNormalizedOffset: .zero)
            .withOffset(CGVector(dx: window.frame.width * 0.25, dy: bar.minY - 26))
        edge.press(forDuration: 0.05, thenDragTo: edge.withOffset(CGVector(dx: 0, dy: -60)),
                   withVelocity: .slow, thenHoldForDuration: 0.1)
        sleep(1)
        XCTAssertEqual(openScreen, "search", "край «Сегодня» на 60 точек закрыл картотеку без порога")
        save("15-край-не-дотянули")
        edge.press(forDuration: 0.05, thenDragTo: edge.withOffset(CGVector(dx: 0, dy: -420)),
                   withVelocity: .slow, thenHoldForDuration: 0.1)
        XCTAssertTrue(wait(4) { openScreen == "today" }, "край «Сегодня» за порог не вернул в день: \(openScreen)")
        sleep(1)
        XCTAssertEqual(openDay, "today")
        save("16-край-снова-день")
    }

    /// Разделы — лента вбок (P799, без круга; P805 — карта слева): с
    /// «Дневника» влево — календарь, с календаря вправо — снова «Дневник»;
    /// вправо — карта; на карте с середины — ничего (палец двигает карту);
    /// от правого края влево — «Дневник». День при этом не перелистывается.
    func testSwipeSections() {
        launch(trace: "след-свайп")
        XCTAssertEqual(openScreen, "today")
        func swipe(_ from: CGFloat, _ to: CGFloat) {
            app.coordinate(withNormalizedOffset: CGVector(dx: from, dy: 0.55))
                .press(forDuration: 0.05,
                       thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: to, dy: 0.55)),
                       withVelocity: 1500,
                       thenHoldForDuration: 0)
        }
        swipe(0.8, 0.1)
        XCTAssertTrue(wait(6) { openScreen == "calendar" }, "свайп влево не открыл календарь: \(openScreen)")
        XCTAssertEqual(openDay, "today", "свайп перелистнул день")
        sleep(1)
        save("02-свайп-календарь")
        swipe(0.2, 0.9)
        XCTAssertTrue(wait(6) { openScreen == "today" }, "с календаря свайп не вернул «Дневник»: \(openScreen)")
        sleep(1)
        swipe(0.2, 0.9)
        XCTAssertTrue(wait(6) { openScreen == "map" }, "свайп вправо не открыл карту: \(openScreen)")
        sleep(2)
        save("02-свайп-карта")
        swipe(0.5, 0.95)
        sleep(1)
        XCTAssertEqual(openScreen, "map", "с середины карты свайп увёл с карты")
        swipe(0.985, 0.1)
        XCTAssertTrue(wait(6) { openScreen == "today" }, "от правого края карты не вернулся «Дневник»: \(openScreen)")
        XCTAssertEqual(openDay, "today", "свайп перелистнул день")
    }

    /// Прошлый день, открытый из картотеки, долистан до конца (P823): у
    /// автора низ листа иногда вставал посреди экрана, под ним — полоса
    /// чужой бумаги. Снимок — глазами.
    func testPastCardBottom() {
        launch()
        XCTAssertEqual(openDay, "today")
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.2))
            .press(forDuration: 0.05,
                   thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.6)),
                   withVelocity: .slow, thenHoldForDuration: 0.1)
        XCTAssertTrue(wait(4) { openScreen == "search" }, "лента прошлого не открылась: \(openScreen)")
        sleep(2)
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.4, dy: 0.42)).tap()
        XCTAssertTrue(wait(5) { openScreen == "today" && openDay != "today" },
                      "карточка не открыла прошлый день: \(openScreen) \(openDay)")
        sleep(2)
        save("12-прошлый-день-верх")
        for _ in 0..<5 { app.swipeUp() }
        sleep(2)
        save("13-прошлый-день-низ")
        let past = openDay
        note("прошлый день", "открыт \(past)")
        // Снизу прошедшего дня — картотека на его месте, не сегодня (P826).
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.7))
            .press(forDuration: 0.05,
                   thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.3)),
                   withVelocity: .slow, thenHoldForDuration: 0.1)
        XCTAssertTrue(wait(4) { openScreen == "search" }, "снизу прошедшего дня не открылась картотека: \(openScreen)")
        // Картотека открыта и стоит спокойно (P923). Какая — зависит от
        // того, какой день к этому мигу на листе: пять движений вверх выше
        // успевают закрыть прошедший день и вернуть «Сегодня» (в замерах —
        // «открыт today»), и тогда снизу открывается будущее.
        XCTAssertTrue(wait(5) { (probe()["deck"] ?? "").hasPrefix("картотека") },
                      "после тяги снизу картотека не встала: \(probe()["deck"] ?? "?")")
        sleep(1)
        save("14-прошлый-день-картотека-снизу")
    }

    // MARK: - Картотека стоит, где её оставили (P894)

    /// Карточки картотеки на экране: подпись корешка (дата и день недели) и
    /// где верх корешка.
    private func cards() -> [(label: String, top: CGFloat)] {
        // Одним снимком: перебор по одной идёт полминуты, а ленивая лента
        // тем временем убирает дальние карточки — робот сбивался.
        guard let root = (try? app.snapshot()) ?? (try? app.snapshot()) else {
            XCTFail("экран не прочитался")
            return []
        }
        let height = root.frame.height
        var found: [(label: String, top: CGFloat)] = []
        var queue: [XCUIElementSnapshot] = [root]
        while let next = queue.popLast() {
            queue.append(contentsOf: next.children.reversed())
            guard next.elementType == .staticText,
                  next.label.range(of: "^[0-9]{4} ", options: .regularExpression) != nil,
                  next.frame.minY > 0, next.frame.minY < height - 60 else { continue }
            found.append((label: next.label, top: next.frame.minY))
        }
        return found
    }

    /// Где сейчас карточка с этой подписью (или −1, если её не видно).
    private func top(of label: String) -> CGFloat {
        cards().first { $0.label == label }?.top ?? -1
    }

    /// Ближайшая к доле высоты экрана карточка.
    private func card(near share: CGFloat) -> (label: String, top: CGFloat)? {
        let y = app.windows.firstMatch.frame.height * share
        return cards().min { abs($0.top - y) < abs($1.top - y) }
    }

    /// Закрытая карточка встаёт туда, где была, и лента потом сама не едет:
    /// замер четыре раза за три секунды.
    private func checkStays(_ label: String, at was: CGFloat, _ name: String) {
        // Посадка карточки в симуляторе идёт до трёх секунд.
        sleep(3)
        var seen: [CGFloat] = []
        for _ in 0..<4 {
            sleep(1)
            seen.append(top(of: label))
        }
        note(name, "\(label): было \(Int(was)), стало " + seen.map { "\(Int($0))" }.joined(separator: " → "))
        guard let last = seen.last else { return }
        XCTAssertLessThan(abs(last - was), 6, "\(name): карточка встала не на своё место")
        XCTAssertLessThan((seen.max() ?? 0) - (seen.min() ?? 0), 3, "\(name): лента сама сдвинулась")
    }

    /// Автор по 278: открыл старую запись, вписал пометку — свайпом не
    /// закрыть; закрыл — карточка встаёт приблизительно, потом вся картотека
    /// дёргается и уезжает к последним записям.
    func testPastCardStaysPut() {
        launch(trace: "след-карточка")
        XCTAssertEqual(openDay, "today")
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.2))
            .press(forDuration: 0.05,
                   thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.6)),
                   withVelocity: .slow, thenHoldForDuration: 0.1)
        XCTAssertTrue(wait(4) { openScreen == "search" }, "лента прошлого не открылась: \(openScreen)")
        sleep(2)
        // Чуть в прошлое — не у самого сегодня.
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.35))
            .press(forDuration: 0.05,
                   thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.6)),
                   withVelocity: .slow, thenHoldForDuration: 0.3)
        sleep(2)
        guard let picked = card(near: 0.4) else {
            XCTFail("в ленте нет карточек: \(app.staticTexts.count) надписей")
            return
        }
        note("карточка прошлого", "\(picked.label) на \(Int(picked.top))")
        app.coordinate(withNormalizedOffset: .zero)
            .withOffset(CGVector(dx: 120, dy: picked.top + 60)).tap()
        XCTAssertTrue(wait(5) { openScreen == "today" && openDay != "today" },
                      "карточка не открыла прошлый день: \(openScreen) \(openDay)")
        sleep(2)
        // Пометка в записи и клавиатура убрана — как у автора.
        if raiseKeyboard() {
            app.typeText(" пометка")
            sleep(1)
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.3))
                .press(forDuration: 0.05,
                       thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.98)),
                       withVelocity: .slow, thenHoldForDuration: 0.1)
            sleep(2)
            note("пометка", app.keyboards.firstMatch.exists ? "клавиатура осталась" : "клавиатура ушла")
        } else {
            save("15-карточка-без-клавиатуры")
            XCTFail("клавиатура в записи прошлого дня не поднялась")
        }
        save("15-карточка-с-пометкой")
        // Движение, убравшее клавиатуру, карточку не закрыло (P897).
        XCTAssertEqual(openScreen, "today", "движение, убравшее клавиатуру, закрыло карточку")
        // Тягой вниз — закрыть в карточку: сперва лист докручивается до
        // верха, потом тянется за край.
        for _ in 0..<5 where openScreen != "search" {
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.2))
                .press(forDuration: 0.05,
                       thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.7)),
                       withVelocity: 900, thenHoldForDuration: 0)
            _ = wait(2) { openScreen == "search" }
        }
        XCTAssertTrue(wait(4) { openScreen == "search" }, "после пометки свайп не закрыл карточку: \(openScreen)")
        // Посадка карточки посреди хода (P895): полёт и опускание в гнездо.
        usleep(450_000)
        save("16а-посадка-полёт")
        usleep(450_000)
        save("16б-посадка-над-гнездом")
        checkStays(picked.label, at: picked.top, "закрыта вниз")
        save("16-карточка-закрыта-вниз")
        // Та же карточка ещё раз — и вверх за низ листа.
        let again = top(of: picked.label)
        guard again >= 0 else { return }
        app.coordinate(withNormalizedOffset: .zero)
            .withOffset(CGVector(dx: 120, dy: again + 60)).tap()
        XCTAssertTrue(wait(5) { openScreen == "today" && openDay != "today" }, "карточка не открылась второй раз")
        sleep(2)
        for _ in 0..<6 where openScreen != "search" {
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.75))
                .press(forDuration: 0.05,
                       thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.25)),
                       withVelocity: 900, thenHoldForDuration: 0)
            _ = wait(2) { openScreen == "search" }
        }
        XCTAssertTrue(wait(4) { openScreen == "search" }, "свайп вверх не закрыл карточку: \(openScreen)")
        checkStays(picked.label, at: again, "закрыта вверх")
        save("17-карточка-закрыта-вверх")
    }

    /// Полёт карточки, замедленный в двенадцать раз (P1468): снимки
    /// раскрытия и закрытия по дороге — летит одна карточка, без «Сегодня»,
    /// лупы и шестерёнки, тексты не просвечивают друг сквозь друга, вокруг
    /// карточки вспыхивает синий контур.
    func testCardFlight() {
        launch(trace: "след-полёт", flight: true)
        XCTAssertEqual(openDay, "today")
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.2))
            .press(forDuration: 0.05,
                   thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.6)),
                   withVelocity: .slow, thenHoldForDuration: 0.1)
        XCTAssertTrue(wait(4) { openScreen == "search" }, "лента прошлого не открылась: \(openScreen)")
        sleep(2)
        guard let picked = card(near: 0.5) else {
            XCTFail("в ленте нет карточек")
            return
        }
        app.coordinate(withNormalizedOffset: .zero)
            .withOffset(CGVector(dx: 120, dy: picked.top + 60)).tap()
        for i in 1...4 { save("34-раскрытие-\(i)") }
        XCTAssertTrue(wait(8) { openScreen == "today" && openDay != "today" }, "карточка не открылась: \(openDay)")
        sleep(6)
        for _ in 0..<4 where openScreen != "search" {
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.2))
                .press(forDuration: 0.05,
                       thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.6)),
                       withVelocity: 900, thenHoldForDuration: 0)
            for i in 1...9 { save("35-закрытие-\(i)") }
            _ = wait(3) { openScreen == "search" }
        }
        XCTAssertTrue(wait(6) { openScreen == "search" }, "лист не закрылся: \(openScreen)")
        sleep(8)
        checkStays(picked.label, at: picked.top, "после полёта")
        save("36-полёт-закончен")
    }

    /// Автор по 278: открыл будущий лист, вбок на карту, обратно, убрал
    /// лист — появилось начало прошлой картотеки, а не будущее.
    func testFutureCardAfterMap() {
        launch(trace: "след-будущее")
        XCTAssertEqual(openDay, "today")
        for _ in 0..<4 { app.swipeUp() }
        sleep(1)
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.7))
            .press(forDuration: 0.05,
                   thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.3)),
                   withVelocity: .slow, thenHoldForDuration: 0.1)
        XCTAssertTrue(wait(4) { openScreen == "search" }, "лента будущего не открылась: \(openScreen)")
        sleep(2)
        guard let picked = card(near: 0.45) else {
            XCTFail("в ленте будущего нет карточек")
            return
        }
        note("карточка будущего", "\(picked.label) на \(Int(picked.top))")
        app.coordinate(withNormalizedOffset: .zero)
            .withOffset(CGVector(dx: 120, dy: picked.top + 50)).tap()
        XCTAssertTrue(wait(5) { openScreen == "today" && openDay != "today" },
                      "карточка не открыла будущий день: \(openScreen) \(openDay)")
        sleep(2)
        func swipe(_ from: CGFloat, _ to: CGFloat) {
            app.coordinate(withNormalizedOffset: CGVector(dx: from, dy: 0.55))
                .press(forDuration: 0.05,
                       thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: to, dy: 0.55)),
                       withVelocity: 1500, thenHoldForDuration: 0)
        }
        swipe(0.2, 0.9)
        XCTAssertTrue(wait(6) { openScreen == "map" }, "свайп вправо не открыл карту: \(openScreen)")
        sleep(2)
        swipe(0.985, 0.1)
        XCTAssertTrue(wait(6) { openScreen == "today" }, "с карты не вернулся «Дневник»: \(openScreen)")
        sleep(2)
        save("18-будущий-после-карты")
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.2))
            .press(forDuration: 0.05,
                   thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.7)),
                   withVelocity: 900, thenHoldForDuration: 0)
        XCTAssertTrue(wait(4) { openScreen == "search" }, "будущий лист не закрылся: \(openScreen)")
        sleep(6)
        save("19-будущий-закрыт")
        let shown = cards()
        note("после закрытия будущего", shown.map { "\($0.label) \(Int($0.top))" }.joined(separator: "; "))
        XCTAssertGreaterThanOrEqual(top(of: picked.label), 0,
                                    "закрытой будущей карточки не видно — лента ушла: \(shown.first?.label ?? "пусто")")
    }

    // MARK: - Медленная лента (P921, `docs/71` §5)
    //
    // Четыре случая из видео автора к сборкам 278–288. В симуляторе лента
    // всегда успевает, и поломки не повторялись; здесь замеры ячеек
    // доходят с опозданием. На прежнем коде (сборка А) эти проверки
    // краснели (прогон 14.11, коммит 41ae7a1) — значит, стерегут;
    // зеленеют со сборки Б (P923).

    /// Строка состояния картотеки (`DeckProbe`).
    private func probe() -> [String: String] {
        var out: [String: String] = [:]
        for part in app.staticTexts["deckProbe"].firstMatch.label.split(separator: ";") {
            let pair = part.split(separator: "=", maxSplits: 1)
            if pair.count == 2 { out[String(pair[0])] = String(pair[1]) }
        }
        return out
    }

    /// Картотека стоит спокойно: открыта, не скрыта, посадка кончена, лист
    /// «Сегодня» — полоской у своего края (`side`: 1 — внизу, −1 — вверху).
    private func checkCalm(_ side: Int, _ name: String) {
        let p = probe()
        let deck = p["deck"] ?? "?"
        let today = CGFloat(Double(p["today"] ?? "") ?? 0)
        let height = CGFloat(Double(p["height"] ?? "") ?? 0)
        note(name, "состояние \(deck), «Сегодня» на \(Int(today)) из \(Int(height)), скрыта \(p["veiled"] ?? "?")")
        XCTAssertEqual(openScreen, "search", "\(name): картотека не открыта")
        XCTAssertEqual(openDay, "today", "\(name): на листе не сегодня")
        XCTAssertTrue(deck.hasPrefix("картотека"), "\(name): состояние не «картотека»: \(deck)")
        XCTAssertEqual(p["veiled"], "0", "\(name): картотека осталась скрытой")
        XCTAssertEqual(p["card"], "0", "\(name): посадка не кончилась")
        if side > 0 {
            XCTAssertGreaterThan(today, height * 0.8, "\(name): лист «Сегодня» не у нижнего края — прилип")
        } else {
            XCTAssertLessThan(today, -height * 0.8, "\(name): лист «Сегодня» не у верхнего края — прилип")
        }
    }

    /// Открыть картотеку из сегодняшнего листа: прошлое или будущее. С
    /// медленной лентой место дня собирается позже, и первая тяга может
    /// не взяться — тянем до трёх раз, сколько понадобилось — в замеры.
    private func openFile(future: Bool, _ name: String) {
        if future {
            for _ in 0..<4 { app.swipeUp() }
            sleep(1)
        }
        var used = 0
        for _ in 0..<3 where openScreen != "search" {
            used += 1
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: future ? 0.7 : 0.2))
                .press(forDuration: 0.05,
                       thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: future ? 0.3 : 0.6)),
                       withVelocity: .slow, thenHoldForDuration: 0.1)
            _ = wait(6) { openScreen == "search" }
        }
        note(name, "картотека открыта за \(used) движ.")
        XCTAssertEqual(openScreen, "search", "картотека не открылась")
        sleep(3)
    }

    /// Открыть день с карточки.
    private func openCard(_ picked: (label: String, top: CGFloat)) {
        app.coordinate(withNormalizedOffset: .zero)
            .withOffset(CGVector(dx: 120, dy: picked.top + 55)).tap()
        XCTAssertTrue(wait(8) { openScreen == "today" && openDay != "today" },
                      "карточка не открыла день: \(openScreen) \(openDay)")
        sleep(3)
    }

    /// Закрыть открытый лист свайпом вниз. Сколько движений понадобилось.
    private func closeSheet(tries: Int = 2) -> Int {
        var used = 0
        for _ in 0..<tries where openScreen != "search" {
            used += 1
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.2))
                .press(forDuration: 0.05,
                       thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.7)),
                       withVelocity: 900, thenHoldForDuration: 0)
            _ = wait(2) { openScreen == "search" }
        }
        return used
    }

    /// 1. Прошлое → закрыть карточку → «Сегодня» у своего края, не прилип
    /// (P899, P906); карточка — там, где была (P893).
    func testSlow1PastCardTodayAtEdge() {
        launch(trace: "след-медленно-1", slow: true)
        XCTAssertEqual(openDay, "today")
        openFile(future: false, "медленно 1")
        // Чуть в прошлое — не у самого сегодня.
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.35))
            .press(forDuration: 0.05,
                   thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.6)),
                   withVelocity: .slow, thenHoldForDuration: 0.3)
        sleep(3)
        guard let picked = card(near: 0.4) else {
            XCTFail("в ленте нет карточек")
            return
        }
        note("медленно 1", "карточка \(picked.label) на \(Int(picked.top))")
        openCard(picked)
        note("медленно 1", "закрыта за \(closeSheet()) движ.")
        XCTAssertTrue(wait(4) { openScreen == "search" }, "свайп не закрыл карточку: \(openScreen)")
        usleep(400_000)
        save("20-медленно-прошлое-посадка")
        checkStays(picked.label, at: picked.top, "медленно 1")
        checkCalm(1, "медленно 1")
        save("21-медленно-прошлое-закрыто")
    }

    /// 2. Будущее → карта → назад → закрыть лист → видно будущее, не
    /// прошлое (P898, P906).
    func testSlow2FutureCardAfterMap() {
        launch(trace: "след-медленно-2", slow: true)
        XCTAssertEqual(openDay, "today")
        openFile(future: true, "медленно 2")
        guard let picked = card(near: 0.45) else {
            XCTFail("в ленте будущего нет карточек")
            return
        }
        note("медленно 2", "карточка \(picked.label) на \(Int(picked.top))")
        openCard(picked)
        func swipe(_ from: CGFloat, _ to: CGFloat) {
            app.coordinate(withNormalizedOffset: CGVector(dx: from, dy: 0.55))
                .press(forDuration: 0.05,
                       thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: to, dy: 0.55)),
                       withVelocity: 1500, thenHoldForDuration: 0)
        }
        swipe(0.2, 0.9)
        XCTAssertTrue(wait(6) { openScreen == "map" }, "свайп вправо не открыл карту: \(openScreen)")
        sleep(2)
        swipe(0.985, 0.1)
        XCTAssertTrue(wait(6) { openScreen == "today" }, "с карты не вернулся «Дневник»: \(openScreen)")
        sleep(2)
        note("медленно 2", "закрыт за \(closeSheet()) движ.")
        XCTAssertTrue(wait(4) { openScreen == "search" }, "будущий лист не закрылся: \(openScreen)")
        checkStays(picked.label, at: picked.top, "медленно 2")
        checkCalm(-1, "медленно 2")
        save("22-медленно-будущее-после-карты")
    }

    /// 3. «Сегодня» вверх → завтра из картотеки → закрыть свайпом (P913):
    /// с первого движения.
    func testSlow3TomorrowClosesBySwipe() {
        launch(trace: "след-медленно-3", slow: true)
        XCTAssertEqual(openDay, "today")
        openFile(future: true, "медленно 3")
        // Первая карточка под полоской «Сегодня» — завтрашняя; та, что выше,
        // закрыта полоской.
        guard let picked = cards().filter({ $0.top > 70 }).min(by: { $0.top < $1.top }) else {
            XCTFail("в ленте будущего нет карточек")
            return
        }
        note("медленно 3", "карточка \(picked.label) на \(Int(picked.top))")
        openCard(picked)
        let used = closeSheet(tries: 3)
        note("медленно 3", "закрыт за \(used) движ.")
        XCTAssertTrue(wait(4) { openScreen == "search" }, "завтрашний лист не закрылся свайпом: \(openScreen)")
        XCTAssertEqual(used, 1, "завтрашний лист закрылся не с первого движения")
        checkStays(picked.label, at: picked.top, "медленно 3")
        checkCalm(-1, "медленно 3")
        save("23-медленно-завтра-закрыто")
    }

    /// 4. Закрыть карточку и тут же потянуть снова: посадка не ломается,
    /// картотека встаёт спокойно, карточка на виду. Второе движение —
    /// короткое и с остановкой (P923): пока карточка садится, оно не делает
    /// ничего; если она уже села — честно листает открытую картотеку, но
    /// карточку с экрана не уводит (прежнее длинное движение с разгоном
    /// уводило её и на исправной картотеке).
    func testSlow4CloseAndPullAtOnce() {
        launch(trace: "след-медленно-4", slow: true)
        XCTAssertEqual(openDay, "today")
        openFile(future: false, "медленно 4")
        guard let picked = card(near: 0.4) else {
            XCTFail("в ленте нет карточек")
            return
        }
        note("медленно 4", "карточка \(picked.label) на \(Int(picked.top))")
        openCard(picked)
        // Закрыли — и сразу второе движение, не дожидаясь посадки.
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.2))
            .press(forDuration: 0.05,
                   thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.7)),
                   withVelocity: 900, thenHoldForDuration: 0)
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.2))
            .press(forDuration: 0.05,
                   thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.32)),
                   withVelocity: .slow, thenHoldForDuration: 0.3)
        usleep(300_000)
        save("24-медленно-сразу-снова")
        sleep(6)
        var seen: [CGFloat] = []
        for _ in 0..<3 {
            sleep(1)
            seen.append(top(of: picked.label))
        }
        note("медленно 4", "\(picked.label): " + seen.map { "\(Int($0))" }.joined(separator: " → "))
        XCTAssertGreaterThanOrEqual(seen.last ?? -1, 0, "закрытой карточки не видно — лента ушла")
        XCTAssertLessThan((seen.max() ?? 0) - (seen.min() ?? 0), 3, "лента сама сдвинулась")
        checkCalm(1, "медленно 4")
        save("25-медленно-после-второго-движения")
    }

    /// Календарь стоит, где его оставили (P821): по замечанию к 248 год и
    /// месяц сами уходили на 2020-й. В замеры пишется, что в шапке после
    /// каждого шага.
    func testCalendarStaysPut() {
        launch(trace: "след-календарь")
        app.buttons["bottom.calendar"].firstMatch.tap()
        XCTAssertTrue(wait(6) { openScreen == "calendar" }, "календарь не открылся")
        sleep(2)
        let title = app.staticTexts["calendarTitle"].firstMatch
        XCTAssertTrue(title.waitForExistence(timeout: 5), "нет шапки календаря")
        var steps: [String] = []
        func mark(_ what: String) { steps.append(what + " — " + title.label) }
        func flick(up: Bool) {
            // По сетке месяца (P1067, P1068): ниже неё — список дел дня,
            // он прокручивается сам и месяцы не листает.
            let a = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: up ? 0.58 : 0.28))
            let b = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: up ? 0.28 : 0.58))
            a.press(forDuration: 0.05, thenDragTo: b, withVelocity: 1200, thenHoldForDuration: 0)
            sleep(2)
        }
        mark("открыт")
        let month = title.label
        flick(up: true); mark("месяц вверх")
        flick(up: false); mark("месяц вниз")
        XCTAssertEqual(title.label, month, "месяц не вернулся: \(steps)")
        app.buttons["kind.Год"].firstMatch.tap()
        sleep(2); mark("год")
        let year = title.label
        flick(up: true); mark("год вверх")
        flick(up: false); mark("год вниз")
        XCTAssertEqual(title.label, year, "год не вернулся: \(steps)")
        app.buttons["bottom.today"].firstMatch.tap()
        XCTAssertTrue(wait(6) { openScreen == "today" }, "«Дневник» не открылся")
        sleep(1)
        app.buttons["bottom.calendar"].firstMatch.tap()
        XCTAssertTrue(wait(6) { openScreen == "calendar" }, "календарь не открылся снова")
        sleep(2); mark("после «Дневника»")
        XCTAssertEqual(title.label, year, "год сбился после «Дневника»: \(steps)")
        app.buttons["kind.Месяц"].firstMatch.tap()
        sleep(2); mark("снова месяц")
        XCTAssertEqual(title.label, month, "месяц сбился: \(steps)")
        save("11-календарь")
        note("календарь", steps.joined(separator: " · "))
    }

    /// «Искать в этом районе» (P1426): слова в строке, карту сдвинули —
    /// кнопка всплыла; нажали — ушла. Найденное — метками на карте (P1427):
    /// сколько их, зависит от ответа Карт Apple, — в замеры.
    func testMapSearchThisArea() {
        launch(trace: "след-район")
        app.buttons["bottom.map"].firstMatch.tap()
        XCTAssertTrue(wait(6) { openScreen == "map" }, "карта не открылась")
        sleep(3)
        app.buttons.matching(NSPredicate(format: "label IN {'Search the map', 'Поиск на карте'}")).firstMatch.tap()
        let field = app.textFields.matching(NSPredicate(format: "placeholderValue IN {'Place, address or coordinates', 'Место, адрес или координаты'}")).firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 5), "нет строки поиска")
        sleep(1)
        field.typeText("Tesco\n")
        sleep(3)
        // Карты Apple в прогоне отвечают и по пятнадцать секунд; пока ищут,
        // кнопки и не должно быть.
        let looking = app.staticTexts.matching(NSPredicate(format: "label IN {'Searching…', 'Ищу…'}")).firstMatch
        XCTAssertTrue(wait(40) { !looking.exists }, "Карты Apple не ответили за 40 секунд")
        sleep(3)
        let area = app.buttons["map.searchArea"].firstMatch
        XCTAssertFalse(area.exists, "кнопка есть, хотя карту не двигали")
        let found = app.descendants(matching: .any).matching(identifier: "map.found")
        let first = found.count
        save("18-район-метки")
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.35, dy: 0.3))
            .press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.6, dy: 0.38)))
        XCTAssertTrue(area.waitForExistence(timeout: 5), "карту сдвинули, а кнопки нет")
        sleep(1)
        save("18-район-кнопка")
        area.tap()
        sleep(1)
        XCTAssertFalse(area.exists, "нажали, а кнопка осталась")
        sleep(6)
        save("18-район-найдено")
        note("метки поиска", "сразу \(first) · в районе \(found.count)")
        // Ушли и вернулись в тот же день — запрос на месте; коснулись его —
        // новый пишется поверх (P1454).
        XCUIDevice.shared.press(.home)
        sleep(2)
        app.activate()
        sleep(2)
        XCTAssertEqual(field.value as? String, "Tesco", "запрос пропал, хотя день тот же")
        field.tap()
        sleep(1)
        field.typeText("Asda\n")
        XCTAssertEqual(field.value as? String, "Asda", "прежний запрос не заменился")
        sleep(8)
        save("18-район-поверх")
        if let pin = found.allElementsBoundByIndex.first(where: { $0.isHittable }) {
            pin.tap()
            sleep(2)
            save("18-район-плашка")
        }
    }

    /// Лупа видна и при открытой плашке точки, и над клавиатурой; нажали —
    /// плашка ушла, открылся поиск (P1435).
    func testMapLoupeClosesPanel() {
        launch(trace: "след-лупа")
        app.buttons["bottom.map"].firstMatch.tap()
        XCTAssertTrue(wait(6) { openScreen == "map" }, "карта не открылась")
        sleep(3)
        let loupe = app.buttons.matching(NSPredicate(format: "label IN {'Search the map', 'Поиск на карте'}")).firstMatch
        let name = app.textFields.matching(NSPredicate(format: "placeholderValue IN {'Name', 'Название'}")).firstMatch
        let field = app.textFields.matching(NSPredicate(format: "placeholderValue IN {'Place, address or coordinates', 'Место, адрес или координаты'}")).firstMatch
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.4, dy: 0.5)).press(forDuration: 1.2)
        let first = name.waitForExistence(timeout: 6)
        XCTAssertTrue(first, "плашка не открылась")
        if !first {
            // Дальше — всё равно проверить лупу: ошибка уже записана.
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.68)).press(forDuration: 2.5)
            note("долгое нажатие", "с первого раза нет, со второго \(name.waitForExistence(timeout: 6) ? "да" : "нет")")
        }
        sleep(2)
        save("20-лупа-при-плашке")
        XCTAssertTrue(loupe.exists && loupe.isHittable, "при открытой плашке лупы не видно")
        XCTAssertFalse(field.exists, "строка поиска стоит вместе с плашкой")
        loupe.tap()
        XCTAssertTrue(wait(6) { !name.exists }, "лупу нажали, а плашка осталась")
        XCTAssertTrue(field.waitForExistence(timeout: 5), "поиск не открылся")
        sleep(2)
        save("20-лупа-поиск")
    }

    /// Листок дел связан с днём (P1424): корешок — под столбцом выбранного
    /// дня; с чужим месяцем листка на экране нет, со своим — возвращается.
    func testCalendarSheetFollowsDay() {
        launch(trace: "след-листок")
        app.buttons["bottom.calendar"].firstMatch.tap()
        XCTAssertTrue(wait(6) { openScreen == "calendar" }, "календарь не открылся")
        sleep(2)
        let sheet = app.descendants(matching: .any)["calendar.sheet"].firstMatch
        let empty = app.descendants(matching: .any)["calendar.sheet.empty"].firstMatch
        XCTAssertTrue(sheet.waitForExistence(timeout: 5), "у сегодня нет листка дел")
        save("17-листок-сегодня")
        let f = DateFormatter()
        f.calendar = Calendar(identifier: .gregorian)
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd"
        // Дни вперёд, что есть на экране: у каких есть дела — видно на снимках.
        var seen: [String] = []
        for ahead in 1...4 {
            let day = Calendar.current.date(byAdding: .day, value: ahead, to: Date())!
            let cell = app.buttons["cell." + f.string(from: day)].firstMatch
            guard cell.exists, cell.isHittable else { continue }
            cell.tap()
            sleep(1)
            seen.append("+\(ahead): листок \(sheet.exists ? "есть" : empty.exists ? "ровный" : "нет")")
            XCTAssertTrue(sheet.exists || empty.exists, "+\(ahead): листка нет вовсе (P1438)")
            save("17-листок-плюс-\(ahead)")
        }
        // Прошедший день — листок ровный и пустой (P1438).
        let before = Calendar.current.date(byAdding: .day, value: -1, to: Date())!
        let past = app.buttons["cell." + f.string(from: before)].firstMatch
        if past.exists, past.isHittable {
            past.tap()
            sleep(1)
            XCTAssertTrue(empty.exists, "у прошедшего дня нет пустого листка")
            save("17-листок-вчера")
        }
        note("листок дел", seen.joined(separator: " · "))
        let today = app.buttons["cell." + f.string(from: Date())].firstMatch
        today.tap()
        sleep(1)
        XCTAssertTrue(sheet.exists, "листок сегодня не вернулся")
        func flick(up: Bool) {
            let a = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: up ? 0.53 : 0.28))
            let b = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: up ? 0.28 : 0.53))
            a.press(forDuration: 0.05, thenDragTo: b, withVelocity: 1200, thenHoldForDuration: 0)
            sleep(2)
        }
        flick(up: true)
        XCTAssertFalse(sheet.exists && sheet.isHittable, "листок остался поверх чужого месяца")
        save("17-листок-другой-месяц")
        flick(up: false)
        XCTAssertTrue(sheet.exists && sheet.isHittable, "со своим месяцем листок не вернулся")
        save("17-листок-снова-свой")
    }

    /// Месяцы листаются много раз подряд и в обе стороны (P1079, P1085:
    /// на 360 после первого свайпа месяцы застывали — эта проверка
    /// покраснела бы).
    func testCalendarManySwipes() {
        launch(trace: "след-календарь-много")
        app.buttons["bottom.calendar"].firstMatch.tap()
        XCTAssertTrue(wait(6) { openScreen == "calendar" }, "календарь не открылся")
        sleep(2)
        let title = app.staticTexts["calendarTitle"].firstMatch
        let start = title.label
        var seen: [String] = [start]
        func flick(up: Bool, _ y: CGFloat) {
            let a = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: up ? y + 0.25 : y))
            let b = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: up ? y : y + 0.25))
            a.press(forDuration: 0.05, thenDragTo: b, withVelocity: 1200, thenHoldForDuration: 0)
            sleep(2)
            seen.append(title.label)
        }
        // На клетках (0.28–0.53) и ниже них (0.33–0.58): три вверх, три вниз.
        flick(up: true, 0.28); flick(up: true, 0.33); flick(up: true, 0.28)
        flick(up: false, 0.28); flick(up: false, 0.33); flick(up: false, 0.28)
        note("календарь много", seen.joined(separator: " → "))
        XCTAssertEqual(Set(seen.dropFirst().prefix(3)).count, 3, "три свайпа вверх — не три разных месяца: \(seen)")
        XCTAssertEqual(title.label, start, "после трёх вверх и трёх вниз месяц не вернулся: \(seen)")
    }

    /// Свайп по настройкам поверх календаря месяц не листает (P1084).
    func testSettingsOverCalendar() {
        launch()
        app.buttons["bottom.calendar"].firstMatch.tap()
        XCTAssertTrue(wait(6) { openScreen == "calendar" }, "календарь не открылся")
        sleep(2)
        let title = app.staticTexts["calendarTitle"].firstMatch
        let month = title.label
        app.buttons["corner.settings"].firstMatch.tap()
        sleep(3)
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.55))
            .press(forDuration: 0.05,
                   thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.30)),
                   withVelocity: 1200, thenHoldForDuration: 0)
        sleep(2)
        save("29-настройки-над-календарём")
        app.buttons["corner.settings"].firstMatch.tap()
        sleep(3)
        note("настройки над календарём", "было \(month), стало \(title.label)")
        XCTAssertEqual(title.label, month, "свайп по настройкам перелистнул месяц календаря")
    }

    /// Гамма в настройках: листать до кнопки и нажать.
    private func chooseScheme(_ names: [String]) {
        let button = app.buttons.matching(NSPredicate(format: "label IN %@", names)).firstMatch
        for _ in 0..<8 where !(button.exists && button.isHittable) {
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.7))
                .press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.45)))
            sleep(1)
        }
        XCTAssertTrue(button.exists && button.isHittable, "нет кнопки гаммы \(names)")
        if button.exists { button.tap() }
    }

    /// Старая бумага включается быстро (P1429, автор: «загружалась чуть ли не
    /// минуту, частично поменялись страницы, частично нет»): из «без цвета»,
    /// без единой готовой заготовки, как в первый раз.
    func testOldPaperSwitchesFast() {
        launch()
        app.buttons["corner.settings"].firstMatch.tap()
        sleep(3)
        chooseScheme(["none", "без цвета"])
        sleep(3)
        app.terminate()

        launch(trace: "след-бумага", noPaper: true)
        app.buttons["corner.settings"].firstMatch.tap()
        sleep(3)
        chooseScheme(["Old paper", "Старая бумага"])
        sleep(1)
        save("19-бумага-через-секунду")
        sleep(5)
        app.buttons["corner.settings"].firstMatch.tap()
        sleep(3)
        save("19-бумага-день")
        app.buttons["bottom.calendar"].firstMatch.tap()
        XCTAssertTrue(wait(6) { openScreen == "calendar" }, "календарь не открылся")
        sleep(2)
        save("19-бумага-календарь")
        guard let dir = ProcessInfo.processInfo.environment["MOTION_DIR"], !dir.isEmpty,
              let trail = try? String(contentsOfFile: dir + "/след-бумага.txt", encoding: .utf8) else { return }
        // «шаг бумага, листов 14: 1.20 с» — сколько рисовалась каждая пачка.
        let lines = trail.split(separator: "\n").filter { $0.contains("бумага, листов") }
        note("старая бумага", lines.map { $0.replacingOccurrences(of: "шаг бумага, ", with: "") }.joined(separator: " · "))
        XCTAssertFalse(lines.isEmpty, "бумага не рисовалась")
        for line in lines {
            let took = line.split(separator: " ").dropLast().last.flatMap { Double($0) } ?? 0
            XCTAssertLessThan(took, 8, "старая бумага готовилась долго: \(line)")
        }
    }

    /// Свайп как живым пальцем (P787): палец лёг и чуть постоял, ведут с
    /// обычной скоростью — с дела в плане и с записи дневника. На телефоне
    /// свайп почти не брался, а быстрый свайп проверки проходил.
    func testSwipeLikeFinger() {
        launch(trace: "след-свайп-палец")
        XCTAssertEqual(openScreen, "today")
        for (row, name) in [(0.3, "дело"), (0.62, "запись")] {
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.75, dy: row))
                .press(forDuration: 0.12,
                       thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.2, dy: row + 0.01)),
                       withVelocity: 500,
                       thenHoldForDuration: 0)
            XCTAssertTrue(wait(6) { openScreen == "calendar" }, "свайп с места «\(name)» не открыл календарь: \(openScreen)")
            sleep(1)
            app.buttons["bottom.today"].firstMatch.tap()
            XCTAssertTrue(wait(6) { openScreen == "today" }, "«День» не вернул")
            sleep(2)
        }
    }

    /// Пока пишут, быстрый свайп вбок тоже меняет раздел, клавиатура
    /// уходит (P778).
    func testSwipeWithKeyboard() {
        launch("diary")
        XCTAssertTrue(raiseKeyboard(), "клавиатура не поднялась")
        let start = openDay
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.8, dy: 0.3))
            .press(forDuration: 0.05,
                   thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.1, dy: 0.3)),
                   withVelocity: 1500,
                   thenHoldForDuration: 0)
        XCTAssertTrue(wait(6) { openScreen == "calendar" }, "с клавиатурой свайп не открыл календарь: \(openScreen)")
        XCTAssertEqual(openDay, start, "свайп перелистнул день")
        sleep(2)
        XCTAssertFalse(app.keyboards.firstMatch.exists, "клавиатура осталась в календаре")
        save("03-свайп-с-клавиатурой")
    }

    /// Найденные карточки стоят над клавиатурой (P931, автор по 298: «если
    /// найденных карточек одна или две, они полностью закрыты клавиатурой»):
    /// в картотеке прошлого набирают слово — нижняя находка видна над
    /// клавиатурой; «Отменить» — картотека встаёт, как стояла.
    func testFoundCardsAboveKeyboard() {
        launch()
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.2))
            .press(forDuration: 0.05,
                   thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.6)),
                   withVelocity: .slow, thenHoldForDuration: 0.1)
        XCTAssertTrue(wait(4) { openScreen == "search" }, "лента прошлого не открылась: \(openScreen)")
        sleep(2)
        let before = cards().map(\.top).max() ?? -1
        let loupe = app.buttons.matching(NSPredicate(format: "label IN %@", ["Поиск", "Search"])).firstMatch
        XCTAssertTrue(loupe.waitForExistence(timeout: 5), "лупы нет")
        loupe.tap()
        let keys = app.keyboards.firstMatch
        XCTAssertTrue(keys.waitForExistence(timeout: 5), "клавиатура поиска не поднялась")
        sleep(1)
        // «22:05» — во вчерашней записи образцов.
        app.typeText("22")
        sleep(2)
        save("27-поиск-находки-над-клавиатурой")
        let keysTop = keys.frame.minY
        let found = app.staticTexts.matching(NSPredicate(format: "label MATCHES %@", "^[0-9]{4} .*"))
            .allElementsBoundByIndex.map { $0.frame.minY }.filter { $0 < keysTop + 200 }
        note("поиск с клавиатурой", "верх клавиатуры \(Int(keysTop)), корешки находок: "
             + found.map { "\(Int($0))" }.joined(separator: " "))
        XCTAssertFalse(found.isEmpty, "по слову «22» ничего не нашлось")
        if let low = found.max() {
            XCTAssertLessThan(low + 60, keysTop, "нижняя находка под клавиатурой")
        }
        XCTAssertTrue((probe()["deck"] ?? "").hasPrefix("картотека"), "картотека закрылась: \(probe()["deck"] ?? "?")")
        let cancel = app.buttons.matching(NSPredicate(format: "label IN %@", ["Отменить", "Cancel"])).firstMatch
        XCTAssertTrue(cancel.waitForExistence(timeout: 3), "кнопки «Отменить» нет")
        cancel.tap()
        XCTAssertTrue(wait(5) { !keys.exists }, "клавиатура осталась после «Отменить»")
        sleep(2)
        let after = cards().map(\.top).max() ?? -1
        note("поиск с клавиатурой", "нижняя карточка до поиска \(Int(before)), после «Отменить» \(Int(after))")
        XCTAssertLessThan(abs(after - before), 6, "после поиска картотека встала не там, где была")
        save("28-поиск-после-отмены")
    }

    /// Поиск в будущем находит событие Календаря (P1475): «Dentist» робота
    /// есть в каждом дне, а в записях образцов его нет.
    func testSearchFindsCalendarEvent() {
        launch(events: true)
        for _ in 0..<4 { app.swipeUp() }
        sleep(1)
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.7))
            .press(forDuration: 0.05,
                   thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.3)),
                   withVelocity: .slow, thenHoldForDuration: 0.1)
        XCTAssertTrue(wait(4) { openScreen == "search" }, "картотека не открылась: \(openScreen)")
        sleep(2)
        let loupe = app.buttons.matching(NSPredicate(format: "label IN %@", ["Поиск", "Search"])).firstMatch
        XCTAssertTrue(loupe.waitForExistence(timeout: 5), "лупы нет")
        loupe.tap()
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 5), "клавиатура поиска не поднялась")
        sleep(1)
        app.typeText("dentist")
        sleep(3)
        save("44-поиск-событие-календаря")
        // Без поиска по событиям здесь было «ничего не нашлось».
        let none = app.staticTexts.matching(
            NSPredicate(format: "label CONTAINS %@ OR label CONTAINS %@", "Ничего не нашлось", "Nothing found")).firstMatch
        let cards = app.descendants(matching: .any)
            .matching(NSPredicate(format: "label CONTAINS %@", "Dentist")).count
        note("поиск по событиям", "строк с событием \(cards), «ничего не нашлось»: \(none.exists ? "да" : "нет")")
        XCTAssertFalse(none.exists, "событие Календаря не нашлось")
        XCTAssertGreaterThan(cards, 0, "карточек с событием не видно")
    }

    /// Вложения в конце записи — рядом внизу страницы (P665): снимок
    /// образца стоит в ряду, справа внизу — «＋», и её меню открывается.
    /// Вложение с нижней строки несут вверх, в текст (P958): лист за ним
    /// не тянется в картотеку — день остаётся открытым (P962).
    func testStripCarryKeepsSheet() {
        launch("diary")
        let before = openScreen
        let item = app.descendants(matching: .any).matching(identifier: "strip.item").firstMatch
        guard item.waitForExistence(timeout: 5) else { return XCTFail("вложения внизу нет") }
        // Листать мелкими шагами, пока полоска вложений не встанет над
        // нижней строкой: быстрые пролистывания доходили до конца листа и
        // вытягивали картотеку будущего — это жест листа, а не перенос.
        let bar = app.frame.height * 0.85
        for _ in 0..<10 where !(item.isHittable && item.frame.maxY < bar) {
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.6))
                .press(forDuration: 0.05,
                       thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.45)),
                       withVelocity: .slow, thenHoldForDuration: 0.3)
            sleep(1)
            if openScreen != before { break }
        }
        XCTAssertEqual(openScreen, before, "лист ушёл, пока его листали")
        guard openScreen == before else { return }
        let from = item.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        from.press(forDuration: 0.8,
                   thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.3)),
                   withVelocity: .slow, thenHoldForDuration: 0.4)
        sleep(2)
        save("26-вложение-снизу-в-текст")
        XCTAssertEqual(openScreen, before, "лист уехал в картотеку: \(openScreen)")
        XCTAssertEqual(openDay, "today", "открыт другой день: \(openDay)")
    }

    /// Вложения выглядывают из-под клавиатуры (P1473), а запись голоса
    /// встаёт ровно на место клавиатуры (P1472).
    func testStripPeeksAndVoiceFitsKeyboard() {
        launch("diary")
        app.swipeUp()
        sleep(1)
        let field = app.textViews.matching(identifier: "diaryText").allElementsBoundByIndex
            .first { $0.frame.minX >= 0 && $0.frame.maxX <= app.frame.width + 1 && !(($0.value as? String) ?? "").isEmpty }
        guard let field else { return XCTFail("записи на странице нет") }
        app.coordinate(withNormalizedOffset: .zero)
            .withOffset(CGVector(dx: app.frame.width * 0.6, dy: min(field.frame.maxY - 16, app.frame.height * 0.82))).tap()
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 5), "клавиатура не поднялась")
        app.typeText("Zebra")
        sleep(2)
        save("40-вложения-из-под-клавиатуры")
        let plus = app.buttons.matching(identifier: "keyboard.plus").firstMatch
        let item = app.descendants(matching: .any).matching(identifier: "strip.item").allElementsBoundByIndex
            .first { $0.frame.minX >= 0 && $0.frame.maxX <= app.frame.width + 1 }
        guard plus.exists, let item else { return XCTFail("нет «＋» или вложений") }
        // Клавиши начинаются сразу под «＋».
        let keys = plus.frame.maxY + 5
        let seen = keys - item.frame.minY
        note("вложения над клавиатурой", "видно \(Int(seen)) из \(Int(item.frame.height))")
        XCTAssertGreaterThan(seen, item.frame.height * 0.15, "вложения спрятаны под клавиатурой")
        plus.tap()
        let voice = app.buttons.matching(NSPredicate(format: "label == %@", "Voice")).firstMatch
        XCTAssertTrue(voice.waitForExistence(timeout: 3), "в меню «＋» нет голоса")
        voice.tap()
        let title = app.staticTexts["voice.title"].firstMatch
        XCTAssertTrue(title.waitForExistence(timeout: 5), "запись голоса не открылась")
        sleep(2)
        save("41-запись-голоса")
        note("запись голоса", "клавиши с \(Int(keys)), название листа с \(Int(title.frame.minY))")
        XCTAssertGreaterThan(title.frame.minY, keys - 4, "лист голоса выше клавиатуры")
        XCTAssertLessThan(title.frame.minY, keys + 60, "лист голоса ниже клавиатуры")
    }

    /// Коснулись рядом со снимком в тексте — курсор на своей строке под
    /// ним, клавиши заглавные (P1474).
    func testCaretBesidePicture() {
        launch("diary", trace: "след-курсор-у-вложения")
        app.swipeUp()
        sleep(1)
        let field = app.textViews.matching(identifier: "diaryText").allElementsBoundByIndex
            .first { $0.frame.minX >= 0 && $0.frame.maxX <= app.frame.width + 1 && !(($0.value as? String) ?? "").isEmpty }
        guard let field else { return XCTFail("записи на странице нет") }
        app.coordinate(withNormalizedOffset: .zero)
            .withOffset(CGVector(dx: app.frame.width * 0.6, dy: min(field.frame.maxY - 16, app.frame.height * 0.82))).tap()
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 5), "клавиатура не поднялась")
        app.typeText("Zebra")
        sleep(2)
        // Снимок «Тумана» — там же, где на снимке 40.
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.6, dy: 0.376)).tap()
        sleep(2)
        save("42-курсор-под-снимком")
        XCTAssertTrue(app.keyboards.keys["Q"].exists, "клавиши строчные")
        app.typeText("Quagga")
        sleep(1)
        save("43-строка-под-снимком")
        let now = app.textViews.matching(identifier: "diaryText").allElementsBoundByIndex
            .map { ($0.value as? String) ?? "" }.first { $0.contains("Quagga") } ?? ""
        note("курсор у вложения", String(now.suffix(160)).replacingOccurrences(of: "\n", with: "⏎"))
        XCTAssertNotNil(now.range(of: "\u{FFFC}\nQuagga\n", options: .literal), "написанное не своей строкой под снимком")
    }

    func testPlusOpensMenu() {
        launch("diary")
        let row = app.descendants(matching: .any).matching(NSPredicate(format: "label == %@", "Photo 1")).firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 5), "снимка записи нет в ряду внизу")
        let plus = app.buttons["strip.plus"].firstMatch
        XCTAssertTrue(plus.waitForExistence(timeout: 5), "нет «＋» на странице")
        plus.tap()
        let camera = app.buttons.matching(NSPredicate(format: "label == %@", "Camera")).firstMatch
        XCTAssertTrue(camera.waitForExistence(timeout: 3), "меню «＋» не открылось")
        save("04-плюс-меню")
    }
}
