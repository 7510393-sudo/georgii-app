import XCTest
@testable import Chronotheca

/// «Сегодня» рисуют несколько слоёв — сам лист, полоска сверху, корешок
/// снизу, лист, что встаёт в день, — и они сменяют друг друга (P1319).
/// В каждом покое все должны стоять в одной точке: иначе смена видна
/// скачком. Так P1318 нашли только по видео автора (лист висел на 8 точек
/// ниже полоски) — теперь это ловит проверка.
final class TodaySpotTests: XCTestCase {

    /// Высоты экрана: iPhone SE, 15, 15 Pro Max; iPad mini, 11″, 13″ лёжа и стоя.
    private let heights: [CGFloat] = [667, 844, 932, 744, 1024, 1133, 834, 1194, 1032, 1376]

    func testЛистВПокоеБудущегоТамЖеГдеПолоска() {
        for h in heights {
            let rest = TodaySpot.slotRest(-1, height: h)
            let sheet = FollowRibbon.shown(rest, height: h)
            XCTAssertEqual(sheet, TodaySpot.sheetHigh(h), accuracy: 0.01, "высота \(h): лист не у верха")
            XCTAssertEqual(TodaySpot.strip(onSheetAt: sheet, height: h), TodaySpot.stripAlone,
                           accuracy: 0.01, "высота \(h): полоска листа не там, где полоска сама по себе")
        }
    }

    func testЛистВПокоеПрошлогоТамЖеГдеКорешок() {
        for h in heights {
            let rest = TodaySpot.slotRest(1, height: h)
            XCTAssertEqual(FollowRibbon.shown(rest, height: h), TodaySpot.sheetLow(h), accuracy: 0.01,
                           "высота \(h): лист не там, где корешок сам по себе")
        }
    }

    /// Лист, что встаёт в день (`TodayStand`), начинает ровно с полоски.
    func testЛистВстаётСТогоЖеМеста() {
        for h in heights {
            XCTAssertEqual(TodaySpot.strip(onSheetAt: TodaySpot.sheetHigh(h), height: h),
                           TodaySpot.stripAlone, accuracy: 0.01)
        }
    }

    /// Завтрашняя карточка — ниже полоски, через стол (P1317), и наползание
    /// её не подтягивает обратно под полоску.
    func testЗавтрашняяКарточкаНеПодПолоской() {
        for h in heights {
            let top = TodaySpot.firstFuture(h)
            let shown = top + Afar.shift(top, side: -1, height: h)
            XCTAssertGreaterThanOrEqual(shown, TodaySpot.stripAlone + FollowRibbon.peekTop + FollowRibbon.futureGap - 0.01,
                                        "высота \(h): дата завтрашней карточки под полоской")
        }
    }

    /// Лист за местом дня идёт без скачков: на шаг места в точку — не больше
    /// трёх точек хода листа (P893).
    func testЛистИдётБезСкачков() {
        for h in heights {
            var y = TodaySpot.slotRest(-1, height: h) - 40
            var last = FollowRibbon.shown(y, height: h)
            while y < TodaySpot.slotRest(1, height: h) + 40 {
                y += 1
                let now = FollowRibbon.shown(y, height: h)
                XCTAssertLessThanOrEqual(abs(now - last), 3, "высота \(h), место \(y): скачок \(now - last)")
                last = now
            }
        }
    }

    /// Встающий сверху лист (`TodayStand`) срезан там же, где поднятый лист
    /// (`FollowRibbon.paper`), — низ у «Сегодня» один (P1319).
    func testВстающийЛистСрезанКакПоднятый() {
        for h in heights {
            let rise = TodaySpot.strip(onSheetAt: 0, height: h) + FollowRibbon.peekTop
            XCTAssertEqual(rise, FollowRibbon.paper(-1, height: h), accuracy: 0.01, "высота \(h)")
        }
    }

    /// Новый лист «Сегодня» продолжает бока с того места, где они были у
    /// прежнего (P1321), и дальше они едут с прокруткой.
    func testНовыйЛистСегодняПродолжаетБока() {
        let old = PageScroll()
        old.today = true
        old.scrolled(to: 0)
        old.scrolled(to: -300)
        let seen = PageScroll.todayY

        // Новый лист: сперва прокрутка, потом «сегодня».
        let first = PageScroll()
        first.scrolled(to: 0)
        first.today = true
        XCTAssertEqual(first.y, seen, accuracy: 0.01)
        first.scrolled(to: -40)
        XCTAssertEqual(first.y, seen - 40, accuracy: 0.01)
        XCTAssertEqual(PageScroll.todayY, seen - 40, accuracy: 0.01)

        // Новый лист: сперва «сегодня», прокрутки ещё нет.
        let next = PageScroll()
        next.today = true
        XCTAssertEqual(next.y, seen - 40, accuracy: 0.01)
        next.scrolled(to: 12)
        XCTAssertEqual(next.y, seen - 40, accuracy: 0.01)
        next.scrolled(to: 2)
        XCTAssertEqual(next.y, seen - 50, accuracy: 0.01)

        // Не сегодняшний лист — просто прокрутка, общий сдвиг не трогает.
        let other = PageScroll()
        other.scrolled(to: -500)
        XCTAssertEqual(other.y, -500, accuracy: 0.01)
        XCTAssertEqual(PageScroll.todayY, seen - 50, accuracy: 0.01)
    }
}
