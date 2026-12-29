import SwiftUI
import XCTest
@testable import Chronotheca

/// Полёт закрытой карточки — один ход без остановок (P1468).
final class CardFlightTests: XCTestCase {

    /// С какой бы скоростью ни отпустили палец, лист едет только вперёд, нигде
    /// не замирает посреди пути и приходит ровно на место.
    func testCourseNeverStops() {
        for slope in stride(from: CGFloat(0), through: 2.6, by: 0.2) {
            XCTAssertEqual(FoldUp.course(0, slope: slope), 0, accuracy: 0.0001)
            XCTAssertEqual(FoldUp.course(1, slope: slope), 1, accuracy: 0.0001)
            var last: CGFloat = 0
            for i in 1...50 {
                let now = FoldUp.course(CGFloat(i) / 50, slope: slope)
                // В середине пути — не медленнее пятой доли средней скорости.
                let least: CGFloat = i > 10 && i < 41 ? 0.2 / 50 : 0
                XCTAssertGreaterThan(now - last, least, "ход \(slope): остановка на шаге \(i)")
                last = now
            }
        }
    }

    /// Начинает с той скорости, с какой вёл палец; слишком быстрый взмах и
    /// взмах в другую сторону ход не ломают.
    func testCourseStartsWithFinger() {
        XCTAssertEqual(FoldUp.slope(push: 500, way: 210, time: 0.42), 1, accuracy: 0.001)
        XCTAssertEqual(FoldUp.slope(push: -500, way: -210, time: 0.42), 1, accuracy: 0.001)
        XCTAssertEqual(FoldUp.slope(push: 9000, way: 100, time: 0.42), 2.6)
        XCTAssertEqual(FoldUp.slope(push: -3000, way: 300, time: 0.42), -0.25)
        XCTAssertEqual(FoldUp.slope(push: 900, way: 0, time: 0.42), 0)
        // Повернул — и дальше без отхода за край: не глубже двадцатой доли пути.
        let back = (0...100).map { FoldUp.course(CGFloat($0) / 100, slope: -0.25) }.min() ?? 0
        XCTAssertGreaterThan(back, -0.05)
    }

    /// Видимая часть карточки: следующая закрывает её корешком слева, а
    /// справа от корешка карточка видна ещё на его высоту.
    func testVisiblePart() {
        let row = CGRect(x: 10, y: 100, width: 300, height: 150)
        let alone = Unfold.visible(row, below: nil)
        XCTAssertEqual(alone.seen.height, 150)
        XCTAssertNil(alone.next)
        let under = Unfold.visible(row, below: 200)
        XCTAssertEqual(under.next, 100)
        XCTAssertEqual(under.seen.height, 100 + Search.tabHeight)
        XCTAssertEqual(under.seen.width, 300 - 2 * Search.cardInset)
    }

    /// Вспышка — верх и бока карточки: нижняя кромка принадлежит следующей
    /// (P1469), и ни её корешок, ни плечо не подсвечены.
    func testGlowLeavesLowerEdge() {
        let rect = CGRect(x: 0, y: 100, width: 360, height: 150)
        let notch = Search.tabHeight
        let line = CardGlow.rim(rect, notch: notch).strokedPath(StrokeStyle(lineWidth: 6))
        XCTAssertTrue(line.contains(CGPoint(x: 60, y: 100)), "верх корешка")
        XCTAssertTrue(line.contains(CGPoint(x: 330, y: 100 + Search.tabHeight)), "плечо")
        XCTAssertTrue(line.contains(CGPoint(x: 0, y: 180)), "левый бок")
        XCTAssertTrue(line.contains(CGPoint(x: 360, y: 240)), "правый бок")
        XCTAssertFalse(line.contains(CGPoint(x: 60, y: 250 - notch)), "корешок следующей")
        XCTAssertFalse(line.contains(CGPoint(x: 0, y: 255 - notch)), "бок следующей")
        XCTAssertFalse(line.contains(CGPoint(x: 330, y: 250)), "плечо следующей")
        XCTAssertFalse(line.contains(CGPoint(x: 180, y: 250)), "низ")
    }
}
