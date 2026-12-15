import XCTest
import UIKit

/// Письмо пером на iPad (P1346): робот включает перо, снимает страницу —
/// «Дневник» вверху, запись, полоса для письма внизу экрана с кнопками на
/// первой строке, — выключает перо. Стоя и лёжа.
/// Идёт лишь в прогоне «Снимки экрана» (`PAD_SHOTS_DIR`).
final class PadPenShots: XCTestCase {

    func testPenModeOnPad() throws {
        let env = ProcessInfo.processInfo.environment
        guard let dir = env["PAD_SHOTS_DIR"], !dir.isEmpty else {
            throw XCTSkip("режим письма на iPad — только в прогоне «Снимки экрана»")
        }
        guard UIDevice.current.userInterfaceIdiom == .pad else {
            throw XCTSkip("не iPad")
        }
        let turns: [(name: String, way: UIDeviceOrientation)] = [("стоя", .portrait), ("лёжа", .landscapeLeft)]
        for (name, way) in turns {
            XCUIDevice.shared.orientation = way
            let app = XCUIApplication()
            app.launchEnvironment["CHRONOTHECA_PREVIEW"] = "1"
            app.launchEnvironment["CHRONOTHECA_UITEST"] = "1"
            app.launch()
            XCUIDevice.shared.orientation = way
            RunLoop.current.run(until: Date().addingTimeInterval(8))
            let pen = app.buttons["pen.toggle"].firstMatch
            guard pen.waitForExistence(timeout: 5) else {
                save("46-\(name)-перо-нет-кнопки", in: dir)
                app.terminate()
                continue
            }
            pen.tap()
            RunLoop.current.run(until: Date().addingTimeInterval(2))
            save("46-\(name)-перо-1-включено", in: dir)
            pen.tap()
            RunLoop.current.run(until: Date().addingTimeInterval(2))
            save("46-\(name)-перо-2-выключено", in: dir)
            app.terminate()
        }
        XCUIDevice.shared.orientation = .portrait
    }

    private func save(_ file: String, in dir: String) {
        let image = XCUIScreen.main.screenshot().image
        try? image.pngData()?.write(to: URL(fileURLWithPath: dir).appendingPathComponent(file + ".png"))
    }
}
