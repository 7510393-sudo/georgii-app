import SwiftUI
import UIKit

/// iPad лёжа (P1212, вместо оглавления слева P1199): тот же один экран,
/// что стоя и на телефоне, только окно шире. Приложение — колонкой шириной
/// как у iPad стоя, посередине; по бокам — стол. На календаре колонка
/// уходит влево, справа — дела выбранного дня (P1214).
enum Spread {
    /// Ширина колонки для окна `size`; `nil` — колонка во всё окно
    /// (телефон, iPad стоя, узкое окно рядом с другим приложением).
    static func column(_ size: CGSize) -> CGFloat? {
        guard UIDevice.current.userInterfaceIdiom == .pad,
              size.width > size.height, size.width >= 900 else { return nil }
        // Ширина iPad стоя — это его высота лёжа.
        return min(size.width - 240, max(700, size.height))
    }

    /// Место справа под дела дня — около четверти окна, не уже 240 точек.
    static func aside(_ size: CGSize, column: CGFloat) -> CGFloat {
        min(size.width - column, max(240, size.width / 4))
    }

    /// На сколько колонка уходит влево из середины, чтобы справа
    /// осталось место под дела дня.
    static func shift(_ size: CGSize) -> CGFloat {
        guard let column = column(size) else { return 0 }
        let centred = (size.width - column) / 2
        return max(0, aside(size, column: column) - centred)
    }
}

/// Следит за размером всего окна у корня (P1212).
struct WideWatch: ViewModifier {
    @Binding var size: CGSize

    func body(content: Content) -> some View {
        content.background {
            GeometryReader { g in
                Color.clear
                    .onAppear { size = g.size }
                    .onChange(of: g.size) { _, now in
                        guard Spread.column(now) != Spread.column(size) else { size = now; return }
                        withAnimation(.easeInOut(duration: 0.3)) { size = now }
                    }
            }
            .ignoresSafeArea()
        }
    }
}

/// Дела выбранного в календаре дня — справа от колонки (P1214), тем же
/// видом, что под сеткой на телефоне. Нажали «Открыть день» — план дня в
/// колонке, как из календаря.
struct CalendarAside: View {
    let width: CGFloat
    @EnvironmentObject private var store: DayStore
    @EnvironmentObject private var shell: Shell

    var body: some View {
        ScrollView {
            CalendarDayList(stamp: shell.calendarPick) { date in
                store.go(to: date)
                shell.tab = .plan
                shell.asks.landOnDiary = false
                shell.asks.landing += 1
                shell.screen = .today
            }
            .padding(.top, 24)
            .padding(.bottom, 40)
        }
        .scrollIndicators(.hidden)
        .frame(width: width)
        .frame(maxHeight: .infinity)
    }
}
