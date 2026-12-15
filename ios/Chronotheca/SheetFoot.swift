import SwiftUI

/// Низ листа «Дня» — свой у любого листа (P1352, автор по 447, два видео:
/// «закрываемая страница не имеет низа» — у прошлого и будущего; «низ
/// сегодняшнего дня из нескольких слоёв» — у «Сегодня» на iPhone).
///
/// Бумага листа уходит под нижнюю строку с запасом (`DayPage.reach`, P1124).
/// Прежде, стоило листу тронуться вверх, его обрезали ровной чертой, и у
/// «Сегодня» под чертой рисовалась отдельная полоска со своим краем (P1238,
/// P1344, P1347), а у прошлого и будущего не рисовалось ничего — голый срез.
/// Теперь лист, тронутый вверх, сам короче — до низа поля под надпись
/// «Сегодня» (`DayPage.under`): та же бумага, те же затёртые бока до
/// скруглённых углов, тот же затёртый низ. Длина меняется в миг трогания,
/// когда низ ещё за краем экрана.
final class SheetLift: ObservableObject {
    static let shared = SheetLift()
    /// Лист в ленте тронут вверх — бумага до `DayPage.under`, не до `reach`.
    @Published private(set) var short = false

    func set(_ now: Bool) {
        if short != now { short = now }
    }
}

/// Насколько закрыто нижнее поле листа «Сегодня» (P1352): у верха экрана
/// на нём надпись «Сегодня», и запись под ней скрыта бумагой. Закрывается за
/// последние `SheetVeil.span` точек пути к верху, а не с первой точки, как
/// прежде (P1347): тогда в начале подъёма поверх записи стояла светлая полоса.
/// Отдельно от `SheetLift`: меняется на каждом кадре у верха — и
/// перерисовывает только бумагу поля.
final class SheetVeil: ObservableObject {
    static let shared = SheetVeil()
    @Published private(set) var cover: CGFloat = 0

    /// За сколько точек до верха поле закрывается целиком.
    static let span: CGFloat = 120

    func set(_ now: CGFloat) {
        if cover != now { cover = now }
    }
}

/// Бумага листа нужной длины: страница и под ней `below` — запас под
/// нижней строкой (`DayPage.reach`) или, у тронутого вверх, поле до
/// своего низа (`DayPage.under`).
struct SheetPaper<Paper: View>: View {
    @ObservedObject private var lift = SheetLift.shared
    let page: CGFloat
    /// Задано самим листом (`TodayStand`); `nil` — как лист в ленте.
    let fixed: Bool?
    let paper: (CGFloat) -> Paper

    init(page: CGFloat, fixed: Bool?, @ViewBuilder paper: @escaping (CGFloat) -> Paper) {
        self.page = page
        self.fixed = fixed
        self.paper = paper
    }

    var body: some View {
        let below = (fixed ?? lift.short) ? DayPage.under : DayPage.reach
        paper(below).frame(height: page + below)
    }
}

/// Бумага нижнего поля «Сегодня» поверх записи (P1352): та же бумага, что
/// у листа, с того же места (фактура отсчитывается от листа), — видна
/// только запись, которую она закрывает. Сверху — мягко, без черты.
struct SheetCover<Paper: View>: View {
    @ObservedObject private var veil = SheetVeil.shared
    let page: CGFloat
    let fixed: CGFloat?
    let paper: () -> Paper

    init(page: CGFloat, fixed: CGFloat?, @ViewBuilder paper: @escaping () -> Paper) {
        self.page = page
        self.fixed = fixed
        self.paper = paper
    }

    var body: some View {
        let cover = fixed ?? veil.cover
        if cover > 0 {
            let field = page + DayPage.under - FollowRibbon.peekTop
            let soft: CGFloat = 10
            paper()
                .frame(height: page + DayPage.under)
                .mask(alignment: .top) {
                    VStack(spacing: 0) {
                        Color.clear.frame(height: max(0, field - soft))
                        LinearGradient(colors: [.clear, .black], startPoint: .top, endPoint: .bottom)
                            .frame(height: soft)
                        Color.black
                    }
                }
                .clipShape(DayPage.folder)
                .opacity(Double(cover))
        }
    }
}
