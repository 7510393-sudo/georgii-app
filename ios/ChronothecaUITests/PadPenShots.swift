import XCTest
import UIKit

/// Лист пера на iPad (P1348, P1353): робот снимает кнопку у «＋», поднимает ею лист,
/// снимает; касается записи — лист уходит, снимает; поднимает снова и
/// убирает кнопкой на листе. Стоя и лёжа.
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
            save("46-\(name)-перо-0-кнопка", in: dir)
            // По месту, а не по кнопке (P1359): касания ловит слой под
            // ней — стилус или палец, — сама кнопка их не берёт.
            pen.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
            RunLoop.current.run(until: Date().addingTimeInterval(2))
            save("46-\(name)-перо-1-включено", in: dir)
            // Касание вне листа — лист уходит вниз (P1348).
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.3)).tap()
            RunLoop.current.run(until: Date().addingTimeInterval(1.5))
            save("46-\(name)-перо-2-касание-вне", in: dir)
            if pen.waitForExistence(timeout: 3) { pen.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap() }
            RunLoop.current.run(until: Date().addingTimeInterval(2))
            let off = app.buttons["pen.off"].firstMatch
            if off.waitForExistence(timeout: 3) { off.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap() }
            RunLoop.current.run(until: Date().addingTimeInterval(2))
            save("46-\(name)-перо-3-выключено", in: dir)
            app.terminate()
        }
        XCUIDevice.shared.orientation = .portrait
    }

    private func save(_ file: String, in dir: String) {
        let image = XCUIScreen.main.screenshot().image
        try? image.pngData()?.write(to: URL(fileURLWithPath: dir).appendingPathComponent(file + ".png"))
    }
}
