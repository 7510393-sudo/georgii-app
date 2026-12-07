import XCTest

/// Ролик для App Store (App Preview, P1163): мультфильм «Как устроено»
/// из настроек — каким его видит человек (крест экранов, рамка, рука), с
/// раскрытием вчерашней и завтрашней карточек и «Привет» в дневнике в конце.
/// Прогон «Ролик для App Store» пишет видео симулятора и вырезает кусок
/// между отметками «start» и «end». Ничего не проверяет: только открывает.
/// В «Проверках движения» не идёт.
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

    /// Ждать, пока прогон включит запись: файл `rolling` в `PREVIEW_DIR`.
    /// Без прогона (папки нет) — не ждать.
    private func waitForRecording() {
        guard let dir = ProcessInfo.processInfo.environment["PREVIEW_DIR"], !dir.isEmpty else { return }
        let flag = URL(fileURLWithPath: dir).appendingPathComponent("rolling").path
        for _ in 0..<120 where !FileManager.default.fileExists(atPath: flag) {
            hold(0.25)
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

        // Настройки → «Как устроено» → «Показать ›».
        app.buttons["corner.settings"].firstMatch.tap()
        hold(2)
        let show = app.buttons["settings.intro"].firstMatch
        for _ in 0..<10 where !(show.exists && show.isHittable) {
            drag(CGVector(dx: 0.5, dy: 0.75), CGVector(dx: 0.5, dy: 0.30), speed: 1500)
            hold(0.6)
        }
        // Запись включается только теперь (P1224): робот говорит «готов» и
        // ждёт, пока прогон скажет, что запись идёт. Прежде запись шла с
        // запуска, и начало мультфильма искали по паузам экрана — то брали
        // паузу внутри мультфильма, то не находили ничего.
        hold(1)
        mark("ready")
        waitForRecording()
        // Секунду экран стоит — первый кадр записи до касания.
        hold(1)
        show.tap()
        // Настройки уходят, мультфильм проступает с начала.
        hold(0.3)
        mark("start")
        // Весь мультфильм: 25,5 с (`IntroPlan.end`) — и запас, чтобы конец
        // целиком попал в запись (P1224).
        hold(29)
        mark("end")
    }
}
