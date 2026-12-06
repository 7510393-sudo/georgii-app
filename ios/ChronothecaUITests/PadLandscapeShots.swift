import XCTest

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
            let shot = XCUIScreen.main.screenshot()
            print("ЛЁЖА \(file): \(Int(shot.image.size.width))×\(Int(shot.image.size.height))")
            try? shot.pngRepresentation.write(to: URL(fileURLWithPath: dir).appendingPathComponent(file + ".png"))
            app.terminate()
        }
    }
}
