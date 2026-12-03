import XCTest

/// Ролик для App Store (App Preview). Спокойная прогулка по приложению на
/// архиве-образце для снимков: «Сегодня» — план и дневник, календарь,
/// картотека прошлого и прошедший день на старой бумаге. Прогон «Ролик для App Store»
/// пишет видео симулятора и вырезает из него кусок между отметками
/// «начало» и «конец» — 15–30 секунд, как требует Apple. Ничего не
/// проверяет: только ходит. В «Проверках движения» не идёт.
final class AppPreviewTests: XCTestCase {

    private var app: XCUIApplication!

    /// Отметка времени для вырезки: в журнал и в файл (`PREVIEW_DIR`).
    private func mark(_ what: String) {
        let line = String(format: "%@ %.3f\n", what, Date().timeIntervalSince1970)
        print("РОЛИК " + line, terminator: "")
        guard let dir = ProcessInfo.processInfo.environment["PREVIEW_DIR"], !dir.isEmpty else { return }
        try? FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
        let url = URL(fileURLWithPath: dir).appendingPathComponent("marks.txt")
        if let handle = try? FileHandle(forWritingTo: url) {
            handle.seekToEndOfFile()
            handle.write(Data(line.utf8))
            try? handle.close()
        } else {
            try? line.write(to: url, atomically: true, encoding: .utf8)
        }
    }

    /// Пауза, за которую зритель успевает рассмотреть экран.
    private func hold(_ seconds: Double) {
        RunLoop.current.run(until: Date().addingTimeInterval(seconds))
    }

    /// Провести пальцем от точки до точки (доли экрана) — плавно, без рывка.
    private func drag(_ from: CGVector, _ to: CGVector, speed: CGFloat = 700) {
        app.coordinate(withNormalizedOffset: from)
            .press(forDuration: 0.08,
                   thenDragTo: app.coordinate(withNormalizedOffset: to),
                   withVelocity: XCUIGestureVelocity(speed), thenHoldForDuration: 0.05)
    }

    func testAppPreview() {
        app = XCUIApplication()
        app.launchEnvironment["CHRONOTHECA_PREVIEW"] = "1"
        app.launchEnvironment["CHRONOTHECA_APPSTORE"] = "1"
        if let photos = ProcessInfo.processInfo.environment["PREVIEW_PHOTOS"], !photos.isEmpty {
            app.launchEnvironment["CHRONOTHECA_PHOTOS"] = photos
        }
        app.launch()
        // Архив-образец, снимки, системное уведомление симулятора — пусть улягутся.
        hold(8)
        // Окно iPhone «Разрешить геопозицию?» — закрыть до записи: в ролике
        // его быть не должно (первая запись, 3.12).
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        for _ in 0..<3 {
            let no = springboard.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Don'")).firstMatch
            guard no.waitForExistence(timeout: 2) else { break }
            no.tap()
            hold(1.5)
        }
        hold(1)

        mark("start")
        // 1. «Сегодня»: план дня.
        hold(2.5)
        // 2. Ниже — дневник того же дня.
        drag(CGVector(dx: 0.5, dy: 0.75), CGVector(dx: 0.5, dy: 0.35), speed: 450)
        hold(2)

        // 3. Календарь — свайпом влево; месяц назад.
        drag(CGVector(dx: 0.85, dy: 0.55), CGVector(dx: 0.15, dy: 0.55))
        hold(2)
        drag(CGVector(dx: 0.5, dy: 0.30), CGVector(dx: 0.5, dy: 0.55), speed: 600)
        hold(2.5)

        // 4. «Сегодня», вниз — картотека прошлого, карточка дня на старой бумаге.
        app.buttons["bottom.today"].firstMatch.tap()
        hold(1)
        drag(CGVector(dx: 0.5, dy: 0.30), CGVector(dx: 0.5, dy: 0.85), speed: 600)
        hold(1.5)
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.45)).tap()
        hold(3)
        mark("end")
    }
}
