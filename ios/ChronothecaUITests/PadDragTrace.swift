import XCTest
import UIKit

/// Перенос на iPad роботом (P1247, автор по 411: «тащишь дело вверх-вниз —
/// оно идёт вбок, и наоборот»; «перетаскиваемое вложение скачет, появляется
/// в разных концах экрана»). Робот берёт дело и снимок в записи и ведёт их,
/// лёжа и стоя; приложение пишет в след, где палец и куда едут дело и копия
/// снимка (`след-перенос.txt` рядом со снимками iPad). Ничего не проверяет —
/// по следу и кадрам видно, что делает перенос. Идёт лишь в прогоне
/// «Снимки экрана» (`PAD_SHOTS_DIR`).
final class PadDragTrace: XCTestCase {

    private var trace = ""

    func testDragsOnPad() throws {
        let env = ProcessInfo.processInfo.environment
        guard let dir = env["PAD_SHOTS_DIR"], !dir.isEmpty else {
            throw XCTSkip("перенос на iPad — только в прогоне «Снимки экрана»")
        }
        guard UIDevice.current.userInterfaceIdiom == .pad else {
            throw XCTSkip("не iPad")
        }
        trace = dir + "/след-перенос.txt"
        try? FileManager.default.removeItem(atPath: trace)
        let turns: [(name: String, way: UIDeviceOrientation)] = [("лёжа", .landscapeLeft), ("стоя", .portrait)]
        for (name, way) in turns {
            XCUIDevice.shared.orientation = way
            let app = XCUIApplication()
            app.launchEnvironment["CHRONOTHECA_PREVIEW"] = "1"
            app.launchEnvironment["CHRONOTHECA_UITEST"] = "1"
            app.launchEnvironment["CHRONOTHECA_SCREEN"] = "diary"
            app.launchEnvironment["CHRONOTHECA_TRACE"] = trace
            // Два события Календаря наверху плана (P1248): «Dentist», «Team call».
            app.launchEnvironment["CHRONOTHECA_FAKE_EVENTS"] = "1"
            if let photos = env["PAD_PHOTOS"], !photos.isEmpty {
                app.launchEnvironment["CHRONOTHECA_PHOTOS"] = photos
            }
            app.launch()
            XCUIDevice.shared.orientation = way
            RunLoop.current.run(until: Date().addingTimeInterval(12))
            mark("== \(name): окно робота \(Int(app.frame.width))×\(Int(app.frame.height))")

            // Дело: вниз на 120 точек, потом вбок на 60 (меньше порога
            // «Удалить / На другой день» в 90 — дело вернётся на место).
            let titles = app.textViews.matching(identifier: "planTitle")
            // Первые два названия — события, дальше дела: берём второе дело.
            mark("робот: строк плана \(titles.count)")
            let title = titles.count > 3 ? titles.element(boundBy: 3) : titles.firstMatch
            if title.waitForExistence(timeout: 5) {
                let from = title.coordinate(withNormalizedOffset: CGVector(dx: 0.15, dy: 0.5))
                mark("робот: дело \(Int(title.frame.midX)),\(Int(title.frame.midY)) — вниз на 120")
                from.press(forDuration: 1.0, thenDragTo: from.withOffset(CGVector(dx: 0, dy: 120)),
                           withVelocity: .slow, thenHoldForDuration: 0.8)
                RunLoop.current.run(until: Date().addingTimeInterval(2))
                mark("робот: дело — вбок на 60")
                from.press(forDuration: 1.0, thenDragTo: from.withOffset(CGVector(dx: 60, dy: 0)),
                           withVelocity: .slow, thenHoldForDuration: 0.8)
                RunLoop.current.run(until: Date().addingTimeInterval(2))
            } else {
                mark("робот: дела нет")
            }

            // Событие Календаря (P1248): первое — вниз на 150, между делами.
            let event = titles.firstMatch
            if titles.count > 3, event.exists {
                let from = event.coordinate(withNormalizedOffset: CGVector(dx: 0.15, dy: 0.5))
                mark("робот: событие \(Int(event.frame.midX)),\(Int(event.frame.midY)) — вниз на 150")
                from.press(forDuration: 1.0, thenDragTo: from.withOffset(CGVector(dx: 0, dy: 150)),
                           withVelocity: .slow, thenHoldForDuration: 0.8)
                RunLoop.current.run(until: Date().addingTimeInterval(2))
                save("43-\(name)-событие-перенесено", in: dir)
                let after = app.textViews.matching(identifier: "planTitle")
                let names = (0..<min(after.count, 8)).map { after.element(boundBy: $0).value as? String ?? "?" }
                mark("робот: план после переноса события — " + names.joined(separator: " | "))
            }

            // Снимок в записи: вправо на 200 и вверх на 150.
            if let spot = photoSpot() {
                let origin = app.coordinate(withNormalizedOffset: .zero)
                let from = origin.withOffset(CGVector(dx: spot.x, dy: spot.y))
                mark("робот: снимок \(Int(spot.x)),\(Int(spot.y)) — вправо 200, вверх 150")
                from.press(forDuration: 1.0, thenDragTo: from.withOffset(CGVector(dx: 200, dy: -150)),
                           withVelocity: .slow, thenHoldForDuration: 1.0)
                RunLoop.current.run(until: Date().addingTimeInterval(2))
                save("42-\(name)-после-переноса", in: dir)
            } else {
                mark("робот: снимка в тексте не нашлось")
            }
            app.terminate()
        }
        XCUIDevice.shared.orientation = .portrait
    }

    /// Последний снимок в тексте, о котором написало приложение.
    private func photoSpot() -> CGPoint? {
        guard let text = try? String(contentsOfFile: trace, encoding: .utf8) else { return nil }
        for line in text.split(separator: "\n").reversed() {
            guard let r = line.range(of: "снимок в тексте: ") else { continue }
            let nums = line[r.upperBound...].split(separator: " ").first?.split(separator: ",")
            guard let nums, nums.count == 2, let x = Double(nums[0]), let y = Double(nums[1]) else { continue }
            return CGPoint(x: x, y: y)
        }
        return nil
    }

    /// Строка робота в тот же след.
    private func mark(_ line: String) {
        print("ПЕРЕНОС " + line)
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
        let format = UIGraphicsImageRendererFormat()
        format.scale = image.scale
        let straight = UIGraphicsImageRenderer(size: image.size, format: format).image { _ in
            image.draw(in: CGRect(origin: .zero, size: image.size))
        }
        try? straight.pngData()?.write(to: URL(fileURLWithPath: dir).appendingPathComponent(file + ".png"))
    }
}
