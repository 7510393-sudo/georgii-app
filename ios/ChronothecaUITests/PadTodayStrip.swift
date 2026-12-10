import XCTest
import UIKit

/// Полоска «Сегодня» внизу на iPad (P1291, автор по 422: «нажимаю левее и
/// правее фиксированной строки — никакой реакции»; на iPad, и с прошлым
/// днём, и в картотеке). Робот открывает вчерашний день, лёжа и стоя,
/// касается страницы левее и правее нижней строки и за корешок и пишет в
/// след (`след-сегодня.txt` рядом со снимками iPad), поднялось ли
/// «Сегодня». Идёт лишь в прогоне «Снимки экрана» (`PAD_SHOTS_DIR`).
final class PadTodayStrip: XCTestCase {

    private var trace = ""

    func testTodayStripOnPad() throws {
        let env = ProcessInfo.processInfo.environment
        guard let dir = env["PAD_SHOTS_DIR"], !dir.isEmpty else {
            throw XCTSkip("полоска «Сегодня» на iPad — только в прогоне «Снимки экрана»")
        }
        guard UIDevice.current.userInterfaceIdiom == .pad else {
            throw XCTSkip("не iPad")
        }
        trace = dir + "/след-сегодня.txt"
        try? FileManager.default.removeItem(atPath: trace)
        let turns: [(name: String, way: UIDeviceOrientation)] = [("лёжа", .landscapeLeft), ("стоя", .portrait)]
        for (name, way) in turns {
            for spot in ["левее", "правее", "корешок"] {
                XCUIDevice.shared.orientation = way
                let app = XCUIApplication()
                app.launchEnvironment["CHRONOTHECA_PREVIEW"] = "1"
                app.launchEnvironment["CHRONOTHECA_UITEST"] = "1"
                app.launchEnvironment["CHRONOTHECA_SCREEN"] = "past"
                app.launch()
                XCUIDevice.shared.orientation = way
                RunLoop.current.run(until: Date().addingTimeInterval(8))
                let day = app.staticTexts["openDay"].firstMatch.label
                let left = app.buttons["bottom.map"].firstMatch.frame
                let right = app.buttons["bottom.calendar"].firstMatch.frame
                let window = app.frame
                let point: CGPoint
                switch spot {
                case "левее":  point = CGPoint(x: max(8, left.minX - 40), y: left.midY)
                case "правее": point = CGPoint(x: min(window.width - 8, right.maxX + 40), y: right.midY)
                default:       point = CGPoint(x: left.minX + 20, y: left.minY - 30)
                }
                mark("== \(name), \(spot): окно \(Int(window.width))×\(Int(window.height)), строка \(Int(left.minX))…\(Int(right.maxX)) на \(Int(left.minY))…\(Int(left.maxY)), день «\(day)», касание \(Int(point.x)),\(Int(point.y))")
                app.coordinate(withNormalizedOffset: .zero)
                    .withOffset(CGVector(dx: point.x, dy: point.y)).tap()
                RunLoop.current.run(until: Date().addingTimeInterval(3))
                let after = app.staticTexts["openDay"].firstMatch.label
                mark("   после касания: день «\(after)» — \(after == "today" ? "ПОДНЯЛОСЬ" : "НЕ ПОДНЯЛОСЬ")")
                save("44-\(name)-сегодня-\(spot)", in: dir)
                app.terminate()
            }
        }
        XCUIDevice.shared.orientation = .portrait
    }

    private func mark(_ line: String) {
        print("СЕГОДНЯ " + line)
        let data = Data((line + "\n").utf8)
        if let handle = FileHandle(forWritingAtPath: trace) {
            handle.seekToEndOfFile()
            handle.write(data)
            try? handle.close()
        } else {
            try? data.write(to: URL(fileURLWithPath: trace))
        }
    }

    private func save(_ file: String, in dir: String) {
        let image = XCUIScreen.main.screenshot().image
        try? image.pngData()?.write(to: URL(fileURLWithPath: dir).appendingPathComponent(file + ".png"))
    }
}
