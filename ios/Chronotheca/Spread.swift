import SwiftUI
import UIKit

/// iPad лёжа (P1212, вместо оглавления слева P1199): тот же один экран,
/// что стоя и на телефоне, во всё окно (P1219, вместо колонки посередине).
/// На календаре сетка месяца слева, справа — дела выбранного дня (P1214).
enum Spread {
    /// Широкое окно: iPad лёжа во весь экран. Телефон, iPad стоя и узкое
    /// окно рядом с другим приложением — нет.
    static func wide(_ size: CGSize) -> Bool {
        UIDevice.current.userInterfaceIdiom == .pad
            && size.width > size.height && size.width >= 900
    }

    /// Место справа под дела дня — всё, что осталось от колонки
    /// календаря (P1228, автор: «слева слишком большое пустое пространство…
    /// лучше дать больше места для перечисления задач справа»), не уже 240
    /// точек. Колонка ещё не измерена — четверть окна.
    static func aside(_ width: CGFloat, column: CGFloat) -> CGFloat {
        guard column > 0 else { return max(240, width / 4) }
        return max(240, width - column - 24)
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
                        // Поворот (P1278, автор по 418: «через весь экран
                        // возникает календарь и летит в другой угол»): части
                        // встают на новые места сразу, без своего хода —
                        // поворот iPad сам плавно сменяет одно окно другим.
                        // Прежде части перетекали 0,3 с поверх поворота.
                        var quiet = Transaction()
                        quiet.disablesAnimations = true
                        withTransaction(quiet) { size = now }
                    }
            }
            .ignoresSafeArea()
        }
    }
}

/// Дела выбранного в календаре дня — справа от сетки месяца (P1214), тем же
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
