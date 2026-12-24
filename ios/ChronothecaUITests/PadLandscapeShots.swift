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

    /// Поиск зависания: картотека будущего, поворот — много раз подряд.
    func testTurnHang() throws {
        let env = ProcessInfo.processInfo.environment
        guard let dir = env["PAD_SHOTS_DIR"], !dir.isEmpty else { throw XCTSkip("только в прогоне") }
        guard UIDevice.current.userInterfaceIdiom == .pad else { throw XCTSkip("не iPad") }
        continueAfterFailure = true
        func size(_ path: String) -> Int {
            ((try? FileManager.default.attributesOfItem(atPath: path))?[.size] as? Int) ?? 0
        }
        // Как в упавшей проверке: картотеку пролистали и спросили её
        // карточки до поворота. «quiet» — старый код без вопросов робота:
        // бывает ли это у человека.
        let kinds = ["old", "new", "quiet"]
        var count = ["old": 0, "new": 0, "quiet": 0], hung = ["old": 0, "new": 0, "quiet": 0]
        let stop = Date().addingTimeInterval(95 * 60)
        var n = 0
        while Date() < stop {
            let kind = kinds[n % 3]
            XCUIDevice.shared.orientation = .portrait
            let app = XCUIApplication()
            let trace = dir + "/hang-\(n)-\(kind).txt"
            app.launchEnvironment["CHRONOTHECA_PREVIEW"] = "1"
            app.launchEnvironment["CHRONOTHECA_SCREEN"] = "filefuture"
            app.launchEnvironment["CHRONOTHECA_UITEST"] = "1"
            app.launchEnvironment["CHRONOTHECA_TRACE"] = trace
            if kind != "new" { app.launchEnvironment["CHRONOTHECA_OLDTURN"] = "1" }
            app.launch()
            RunLoop.current.run(until: Date().addingTimeInterval(7))
            for turn in 0..<3 {
                for _ in 0..<(turn == 0 ? 3 : 1) {
                    app.coordinate(withNormalizedOffset: CGVector(dx: 0.6, dy: 0.75))
                        .press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.6, dy: 0.3)),
                               withVelocity: .fast, thenHoldForDuration: 0.2)
                    RunLoop.current.run(until: Date().addingTimeInterval(1.5))
                }
                if kind != "quiet" { print("ЛЁЖА \(kind) \(n).\(turn) карточек \(cards(app).count) \(Date())") }
                XCUIDevice.shared.orientation = .landscapeLeft
                RunLoop.current.run(until: Date().addingTimeInterval(9))
                let lying = size(trace)
                XCUIDevice.shared.orientation = .portrait
                RunLoop.current.run(until: Date().addingTimeInterval(9))
                count[kind]! += 1
                // Зависшее приложение в след больше не пишет.
                if size(trace) == lying {
                    RunLoop.current.run(until: Date().addingTimeInterval(25))
                    if size(trace) == lying {
                        hung[kind]! += 1
                        print("ЛЁЖА HANG \(kind) \(n).\(turn) \(Date())")
                        break
                    }
                }
            }
            print("ЛЁЖА so far \(n) turns \(count) hung \(hung) \(Date())")
            app.terminate()
            n += 1
        }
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
