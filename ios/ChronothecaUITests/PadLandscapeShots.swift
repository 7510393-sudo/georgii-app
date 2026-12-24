import XCTest
import UIKit

/// Снимки iPad лёжа (P1199, P1204). Поворачивает сам симулятор, как
/// человек поворачивает iPad: просьба приложения повернуть экран на iPad
/// молча не исполнялась, и снимки «лёжа» выходили стоя. Ничего не
/// проверяет — только снимает. Идёт лишь в прогоне «Снимки экрана», когда
/// задана папка `PAD_SHOTS_DIR` (в CI — `TEST_RUNNER_PAD_SHOTS_DIR`); в
/// других прогонах пропускается.
final class PadLandscapeShots: XCTestCase {

    private let screens: [(file: String, screen: String)] = [
        ("30-лёжа-план", ""),
        ("31-лёжа-дневник", "diary"),
        ("32-лёжа-прошедший", "past"),
        ("33-лёжа-будущий", "future"),
        ("34-лёжа-календарь", "calendar"),
        ("35-лёжа-карта", "mappoint"),
        ("36-лёжа-картотека", "search"),
        ("37-лёжа-настройки", "settings"),
    ]

    func testLandscapeScreens() throws {
        let env = ProcessInfo.processInfo.environment
        guard let dir = env["PAD_SHOTS_DIR"], !dir.isEmpty else {
            throw XCTSkip("снимки лёжа — только в прогоне «Снимки экрана»")
        }
        guard UIDevice.current.userInterfaceIdiom == .pad else {
            throw XCTSkip("не iPad")
        }
        try? FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
        XCUIDevice.shared.orientation = .landscapeLeft
        for (file, screen) in screens {
            let app = XCUIApplication()
            app.launchEnvironment["CHRONOTHECA_PREVIEW"] = "1"
            if let photos = env["PAD_PHOTOS"], !photos.isEmpty {
                app.launchEnvironment["CHRONOTHECA_PHOTOS"] = photos
            }
            if !screen.isEmpty { app.launchEnvironment["CHRONOTHECA_SCREEN"] = screen }
            app.launch()
            // Повернуть ещё раз: запуск мог вернуть симулятор стоя.
            XCUIDevice.shared.orientation = .landscapeLeft
            RunLoop.current.run(until: Date().addingTimeInterval(12))
            save(file, in: dir)
            app.terminate()
        }
        // Разделы кнопками внизу, как нажимает человек (P1205): при запуске
        // сразу на календаре лента оставалась на «Дне» — так ли и от кнопки.
        let app = XCUIApplication()
        app.launchEnvironment["CHRONOTHECA_PREVIEW"] = "1"
        app.launchEnvironment["CHRONOTHECA_UITEST"] = "1"
        if let photos = env["PAD_PHOTOS"], !photos.isEmpty {
            app.launchEnvironment["CHRONOTHECA_PHOTOS"] = photos
        }
        app.launch()
        XCUIDevice.shared.orientation = .landscapeLeft
        RunLoop.current.run(until: Date().addingTimeInterval(12))
        for (file, button) in [("38-лёжа-календарь-кнопкой", "bottom.calendar"),
                               ("39-лёжа-карта-кнопкой", "bottom.map")] {
            let tap = app.buttons[button].firstMatch
            if tap.waitForExistence(timeout: 5) { tap.tap() } else { print("ЛЁЖА нет кнопки \(button)") }
            RunLoop.current.run(until: Date().addingTimeInterval(4))
            report(app, file)
            save(file, in: dir)
        }
        // Касание маленького экрана делает его большим (P1439).
        for (file, pane) in [("49-касание-календаря", "pane.calendar"),
                             ("49-касание-дневника", "pane.today"),
                             ("49-касание-карты", "pane.map")] {
            let tap = app.buttons[pane].firstMatch
            if tap.waitForExistence(timeout: 5) { tap.tap() } else { print("ЛЁЖА нет экрана \(pane)") }
            RunLoop.current.run(until: Date().addingTimeInterval(4))
            report(app, file)
            save(file, in: dir)
        }
        // Календарь открыт, iPad повернули стоя и обратно (P1205): после
        // смены ширины на экране оставался «День».
        app.buttons["bottom.calendar"].firstMatch.tap()
        RunLoop.current.run(until: Date().addingTimeInterval(3))
        XCUIDevice.shared.orientation = .portrait
        RunLoop.current.run(until: Date().addingTimeInterval(4))
        report(app, "40-стоя-календарь-после-поворота")
        save("40-стоя-календарь-после-поворота", in: dir)
        XCUIDevice.shared.orientation = .landscapeLeft
        RunLoop.current.run(until: Date().addingTimeInterval(4))
        report(app, "41-лёжа-календарь-после-поворота")
        save("41-лёжа-календарь-после-поворота", in: dir)
        app.terminate()
    }

    /// Картотека открыта, iPad повернули лёжа и обратно (P1437): карточки —
    /// у «Сегодня», а не в конце ленты и не за ним.
    func testCardFileAfterTurn() throws {
        let env = ProcessInfo.processInfo.environment
        guard let dir = env["PAD_SHOTS_DIR"], !dir.isEmpty else {
            throw XCTSkip("снимки лёжа — только в прогоне «Снимки экрана»")
        }
        guard UIDevice.current.userInterfaceIdiom == .pad else { throw XCTSkip("не iPad") }
        for (name, screen) in [("прошлое", "search"), ("будущее", "filefuture")] {
            XCUIDevice.shared.orientation = .portrait
            let app = XCUIApplication()
            app.launchEnvironment["CHRONOTHECA_PREVIEW"] = "1"
            app.launchEnvironment["CHRONOTHECA_SCREEN"] = screen
            app.launch()
            RunLoop.current.run(until: Date().addingTimeInterval(9))
            save("48-\(name)-1-стоя", in: dir)
            XCUIDevice.shared.orientation = .landscapeLeft
            RunLoop.current.run(until: Date().addingTimeInterval(5))
            save("48-\(name)-2-лёжа", in: dir)
            XCUIDevice.shared.orientation = .portrait
            RunLoop.current.run(until: Date().addingTimeInterval(5))
            save("48-\(name)-3-снова-стоя", in: dir)
            app.terminate()
        }
    }

    /// iPad повернули — место на экранах прежнее (P1446): долистанная
    /// картотека, запись дня, карта, месяц и год календаря. Снимки «50-…»:
    /// стоя, лёжа, снова стоя.
    func testPlaceAfterTurn() throws {
        let env = ProcessInfo.processInfo.environment
        guard let dir = env["PAD_SHOTS_DIR"], !dir.isEmpty else {
            throw XCTSkip("снимки лёжа — только в прогоне «Снимки экрана»")
        }
        guard UIDevice.current.userInterfaceIdiom == .pad else { throw XCTSkip("не iPad") }
        func drag(_ app: XCUIApplication, from: CGVector, to: CGVector) {
            app.coordinate(withNormalizedOffset: from)
                .press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: to),
                       withVelocity: .fast, thenHoldForDuration: 0.2)
            RunLoop.current.run(until: Date().addingTimeInterval(1.5))
        }
        let up = CGVector(dx: 0.6, dy: 0.3), down = CGVector(dx: 0.6, dy: 0.75)
        let cases: [(name: String, screen: String, act: (XCUIApplication) -> Void)] = [
            ("прошлое", "search", { app in for _ in 0..<3 { drag(app, from: up, to: down) } }),
            ("будущее", "filefuture", { app in for _ in 0..<3 { drag(app, from: down, to: up) } }),
            // Картотеку открыли пальцем из дня (P1449): именно так после
            // поворота вместо будущего вставало прошлое.
            ("из-дня-будущее", "", { app in drag(app, from: down, to: up) }),
            ("из-дня-прошлое", "", { app in drag(app, from: up, to: down) }),
            ("карта", "map", { app in drag(app, from: up, to: CGVector(dx: 0.3, dy: 0.5)) }),
            ("месяц", "calendar", { app in drag(app, from: CGVector(dx: 0.5, dy: 0.5), to: CGVector(dx: 0.5, dy: 0.2)) }),
        ]
        for one in cases {
            XCUIDevice.shared.orientation = .portrait
            let app = XCUIApplication()
            app.launchEnvironment["CHRONOTHECA_PREVIEW"] = "1"
            if !one.screen.isEmpty { app.launchEnvironment["CHRONOTHECA_SCREEN"] = one.screen }
            app.launchEnvironment["CHRONOTHECA_UITEST"] = "1"
            app.launchEnvironment["CHRONOTHECA_TRACE"] = dir + "/след-поворот-\(one.name).txt"
            app.launch()
            RunLoop.current.run(until: Date().addingTimeInterval(8))
            one.act(app)
            let first = cards(app)
            save("50-\(one.name)-1-стоя", in: dir)
            XCUIDevice.shared.orientation = .landscapeLeft
            RunLoop.current.run(until: Date().addingTimeInterval(5))
            let lying = cards(app)
            save("50-\(one.name)-2-лёжа", in: dir)
            XCUIDevice.shared.orientation = .portrait
            RunLoop.current.run(until: Date().addingTimeInterval(5))
            let again = cards(app)
            save("50-\(one.name)-3-снова-стоя", in: dir)
            print("ЛЁЖА поворот \(one.name): стоя \(first) | лёжа \(lying) | снова \(again)")
            if one.name.hasSuffix("прошлое") || one.name.hasSuffix("будущее") {
                let past = one.name.hasSuffix("прошлое")
                let edge = past ? first.last : first.first
                XCTAssertNotNil(edge, "\(one.name): карточек не видно")
                XCTAssertEqual(past ? lying.last : lying.first, edge, "\(one.name): после поворота другое место")
                XCTAssertEqual(again, first, "\(one.name): после двух поворотов другое место")
            }
            app.terminate()
        }
    }

    /// Открыли приложение, когда iPad уже лежит (P1452, видео автора:
    /// «моргает экран»): лист и маленькие экраны — сразу, без хода; ушли из
    /// приложения и вернулись — ничего не проступает заново.
    func testOpensLyingAtOnce() throws {
        guard let dir = ProcessInfo.processInfo.environment["PAD_SHOTS_DIR"], !dir.isEmpty else {
            throw XCTSkip("только в прогоне «Снимки экрана»")
        }
        guard UIDevice.current.userInterfaceIdiom == .pad else { throw XCTSkip("не iPad") }
        try? FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
        let trace = dir + "/след-открытие.txt"
        try? FileManager.default.removeItem(atPath: trace)
        XCUIDevice.shared.orientation = .landscapeLeft
        RunLoop.current.run(until: Date().addingTimeInterval(3))
        let app = XCUIApplication()
        app.launchEnvironment["CHRONOTHECA_PREVIEW"] = "1"
        app.launchEnvironment["CHRONOTHECA_UITEST"] = "1"
        app.launchEnvironment["CHRONOTHECA_TRACE"] = trace
        app.launch()
        RunLoop.current.run(until: Date().addingTimeInterval(8))
        save("51-открытие-1-лёжа", in: dir)
        let text = { (try? String(contentsOfFile: trace, encoding: .utf8)) ?? "" }
        XCTAssertTrue(text().contains("три части: да, сразу"), "лёжа части не встали сразу")
        XCTAssertFalse(text().contains("проступа"), "при открытии что-то проступало заново")
        XCUIDevice.shared.press(.home)
        RunLoop.current.run(until: Date().addingTimeInterval(6))
        app.activate()
        RunLoop.current.run(until: Date().addingTimeInterval(4))
        save("51-открытие-2-вернулись", in: dir)
        XCTAssertFalse(text().contains("проступа"), "после возвращения что-то проступало заново")
        for line in text().split(separator: "\n") where line.contains("части") || line.contains("лист: собран") {
            print("ЛЁЖА открытие: \(line)")
        }
        app.terminate()
    }

    func testTurnVideo() throws {
        let env = ProcessInfo.processInfo.environment
        guard let dir = env["PAD_SHOTS_DIR"], let kind = env["PAD_KIND"] else { throw XCTSkip("только в прогоне") }
        func pause(_ s: Double) { RunLoop.current.run(until: Date().addingTimeInterval(s)) }
        XCUIDevice.shared.orientation = .landscapeLeft
        pause(3)
        let app = XCUIApplication()
        app.launchEnvironment["CHRONOTHECA_PREVIEW"] = "1"
        app.launchEnvironment["CHRONOTHECA_UITEST"] = "1"
        app.launchEnvironment["CHRONOTHECA_TRACE"] = dir + "/video-\(kind).txt"
        app.launchEnvironment["CHRONOTHECA_TURN"] = kind
        print("ЛЁЖА video launch \(Date())")
        app.launch()
        pause(8)
        for turn in 1..<3 {
            // Третий и четвёртый раз — с открытой картотекой прошлого.
            if turn == 2 {
                app.coordinate(withNormalizedOffset: CGVector(dx: 0.6, dy: 0.2))
                    .press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.6, dy: 0.7)),
                           withVelocity: .slow, thenHoldForDuration: 0.1)
                pause(4)
            }
            XCUIDevice.shared.orientation = .portrait
            print("ЛЁЖА video portrait \(Date())")
            pause(6)
            XCUIDevice.shared.orientation = .landscapeLeft
            print("ЛЁЖА video landscape \(Date())")
            pause(6)
        }
        XCUIDevice.shared.press(.home)
        print("ЛЁЖА video home \(Date())")
        pause(5)
        app.activate()
        print("ЛЁЖА video back \(Date())")
        pause(5)
    }

    /// Корешки карточек, что на экране, — сверху вниз.
    private func cards(_ app: XCUIApplication) -> [String] {
        let height = app.windows.firstMatch.frame.height
        return app.staticTexts.matching(NSPredicate(format: "label MATCHES %@", "^[0-9]{4} .*"))
            .allElementsBoundByIndex
            .map { (label: $0.label, top: $0.frame.minY) }
            .filter { $0.top > 60 && $0.top < height - 110 }
            .sorted { $0.top < $1.top }
            .map(\.label)
    }

    private func report(_ app: XCUIApplication, _ file: String) {
        let open = app.staticTexts["openScreen"].firstMatch
        let page = app.staticTexts["pageAt"].firstMatch
        print("ЛЁЖА \(file): раздел «\(open.exists ? open.label : "?")», лента «\(page.exists ? page.label : "?")»")
    }

    /// Кадр — ровно, как стоит экран: снимок робота пишется в точках
    /// самого экрана (боком, когда iPad лежит), картинка же знает поворот.
    private func save(_ file: String, in dir: String) {
        let image = XCUIScreen.main.screenshot().image
        print("ЛЁЖА \(file): \(Int(image.size.width))×\(Int(image.size.height))")
        let format = UIGraphicsImageRendererFormat()
        format.scale = image.scale
        let straight = UIGraphicsImageRenderer(size: image.size, format: format).image { _ in
            image.draw(in: CGRect(origin: .zero, size: image.size))
        }
        try? straight.pngData()?.write(to: URL(fileURLWithPath: dir).appendingPathComponent(file + ".png"))
    }
}
