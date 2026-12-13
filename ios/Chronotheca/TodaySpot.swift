import CoreGraphics

/// Где «Сегодня» на экране — одна мерка для всех, кто его рисует (P1319):
/// сам лист в ленте (`FollowRibbon`), полоска сверху и корешок снизу
/// (`TodayPeek`), лист, что встаёт в день (`TodayRise`), место дня в ленте
/// (`Ribbon.restY`). Прежде каждый считал своё из пяти-шести чисел, и когда
/// один сменял другого, «Сегодня» прыгало (P1318: лист в покое висел на 8
/// точек ниже своей полоски). Проверки `TodaySpotTests` сверяют, что в
/// каждом покое все стоят в одной точке.
enum TodaySpot {
    /// Верх листа, когда он у верха экрана: видна только полоска его низа
    /// (P860, P896).
    static func sheetHigh(_ height: CGFloat) -> CGFloat {
        FollowRibbon.peekTop - height - DayPage.under
    }

    /// Верх листа, когда он у низа экрана: виден только корешок (P860).
    static func sheetLow(_ height: CGFloat) -> CGFloat {
        height - FollowRibbon.peekBottom
    }

    /// Верх полоски «Сегодня» на листе, верх которого — `sheet`: полоска —
    /// низ листа, под ним поле `DayPage.under` (P907).
    static func strip(onSheetAt sheet: CGFloat, height: CGFloat) -> CGFloat {
        sheet + height + DayPage.under - FollowRibbon.peekTop
    }

    /// Полоска сама по себе — у самого верха (над ней полоса часов, P1172).
    static let stripAlone: CGFloat = 0

    /// Место дня в ленте в покое (P797, P860, P896): 1 — прошлое, вчерашняя
    /// карточка над корешком; −1 — будущее, завтрашняя под полоской.
    static func slotRest(_ dir: Int, height: CGFloat) -> CGFloat {
        dir > 0 ? height - FollowRibbon.peekBottom + Search.overlap
            : FollowRibbon.peekTop - height
    }

    /// Верх завтрашней карточки, когда лента в покое будущего: под местом
    /// дня, через зазор стола (P1317).
    static func firstFuture(_ height: CGFloat) -> CGFloat {
        slotRest(-1, height: height) + height + FollowRibbon.futureGap
    }
}
