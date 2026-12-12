import XCTest
import UIKit

/// Корешок «Сегодня» на iPad (P1312, автор по 428, видео лёжа: «неправильно
/// перескакивает корешок сегодняшнего дня то вниз, то вверх»). Робот
/// открывает прошедший день, тянет его вниз в картотеку, потом касается
/// карточки — день открывается; лёжа и стоя. Снимки — сразу после жеста и
/// через полсекунды; приложение пишет в след (`след-корешок.txt` рядом со
/// снимками iPad), где оно решило держать «Сегодня»: снизу, сверху, на
/// листе. Ничего не проверяет. Идёт лишь в прогоне «Снимки экрана».
final class PadSpineTrace: XCTestCase {

    private var trace = ""

    func testSpineOnPad() throws {
        let env = ProcessInfo.processInfo.environment
        guard let dir = env["PAD_SHOTS_DIR"], !dir.isEmpty else {
            throw XCTSkip("корешок на iPad — только в прогоне «Снимки экрана»")
        }
        guard UIDevice.current.userInterfaceIdiom == .pad else {
            throw XCTSkip("не iPad")
        }
        trace = dir + "/след-корешок.txt"
        try? FileManager.default.removeItem(atPath: trace)
        let turns: [(name: String, way: UIDeviceOrientation)] = [("лёжа", .landscapeLeft), ("стоя", .portrait)]
        for (name, way) in turns {
            XCUIDevice.shared.orientation = way
            let app = XCUIApplication()
            app.launchEnvironment["CHRONOTHECA_PREVIEW"] = "1"
            app.launchEnvironment["CHRONOTHECA_UITEST"] = "1"
            app.launchEnvironment["CHRONOTHECA_SCREEN"] = "past"
            app.launchEnvironment["CHRONOTHECA_TRACE"] = trace
            app.launch()
            XCUIDevice.shared.orientation = way
            RunLoop.current.run(until: Date().addingTimeInterval(8))
            // Большая часть «Дня» лёжа — справа; стоя — весь экран.
            let x: CGFloat = name == "лёжа" ? 0.72 : 0.5
            mark("== \(name): день «\(day(app))»")
            save("45-\(name)-корешок-1-день", in: dir)

            mark("робот: тянет день вниз")
            let top = app.coordinate(withNormalizedOffset: CGVector(dx: x, dy: 0.25))
            top.press(forDuration: 0.05,
                      thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: x, dy: 0.8)),
                      withVelocity: .fast, thenHoldForDuration: 0)
            save("45-\(name)-корешок-2-сразу", in: dir)
            RunLoop.current.run(until: Date().addingTimeInterval(0.5))
            save("45-\(name)-корешок-3-полсекунды", in: dir)
            RunLoop.current.run(until: Date().addingTimeInterval(2))
            mark("робот: после жеста день «\(day(app))»")
            save("45-\(name)-корешок-4-картотека", in: dir)

            mark("робот: касается карточки")
            app.coordinate(withNormalizedOffset: CGVector(dx: x, dy: 0.45)).tap()
            save("45-\(name)-корешок-5-сразу", in: dir)
            RunLoop.current.run(until: Date().addingTimeInterval(0.5))
            save("45-\(name)-корешок-6-полсекунды", in: dir)
            RunLoop.current.run(until: Date().addingTimeInterval(2))
            mark("робот: после касания день «\(day(app))»")
            save("45-\(name)-корешок-7-день", in: dir)
            app.terminate()
        }
        XCUIDevice.shared.orientation = .portrait
    }

    private func day(_ app: XCUIApplication) -> String {
        app.staticTexts["openDay"].firstMatch.label
    }

    private func mark(_ line: String) {
        print("КОРЕШОК " + line)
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
