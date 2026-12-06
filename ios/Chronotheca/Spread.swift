import SwiftUI
import UIKit

/// iPad лёжа (P1212, вместо оглавления слева P1199): тот же один экран,
/// что стоя и на телефоне, только окно шире. Лист, календарь и карточки —
/// колонкой шириной как у iPad стоя, посередине; по бокам — стол. Иначе
/// строки дневника тянулись бы на всю ширину и читались бы трудно.
enum Spread {
    /// Ширина колонки для окна `size`; `nil` — колонка во всё окно
    /// (телефон, iPad стоя, узкое окно рядом с другим приложением).
    static func column(_ size: CGSize) -> CGFloat? {
        guard UIDevice.current.userInterfaceIdiom == .pad,
              size.width > size.height, size.width >= 900 else { return nil }
        // Ширина iPad стоя — это его высота лёжа.
        return max(700, size.height)
    }
}

/// Следит за размером всего окна у корня (P1212): широкое ли оно — по нему
/// приложение встаёт колонкой посередине.
struct WideWatch: ViewModifier {
    @Binding var column: CGFloat?

    func body(content: Content) -> some View {
        content.background {
            GeometryReader { g in
                Color.clear
                    .onAppear { column = Spread.column(g.size) }
                    .onChange(of: g.size) { _, now in
                        let next = Spread.column(now)
                        guard next != column else { return }
                        withAnimation(.easeInOut(duration: 0.3)) { column = next }
                    }
            }
            .ignoresSafeArea()
        }
    }
}
