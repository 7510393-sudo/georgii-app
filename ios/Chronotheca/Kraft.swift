import SwiftUI
import UIKit

/// Нижняя строка разделов — калька (P1123, автор: «делаем кальку»; вместо
/// кожаного переплёта P745 и крафта P751): матовая полупрозрачная бумага, не
/// во всю ширину — вокруг и под ней бумага открытого раздела. Края —
/// полукругом (P1124, автор: «чтобы по краям была вписанная окружность»);
/// заклёпок нет нигде (P1124, отменяет заклёпки P1123).
struct BarCover: View {
    var body: some View {
        VStack(spacing: 0) {
            Vellum()
                .frame(height: Vellum.height)
                .padding(.horizontal, Vellum.side)
                .padding(.top, Vellum.rise)
            Spacer(minLength: 0)
        }
        .accessibilityHidden(true)
    }
}

/// Лист кальки (P1123): размытое то, что под ним, белёсая дымка, тонкая
/// кромка. Касание по кальке мимо кнопок никуда не проходит: под ней
/// страница, и курсор не должен вставать от промаха по разделу.
struct Vellum: View {
    /// Гамма меняется — калька перерисовывается вместе со страницей (P498).
    // periphery:ignore - не читается, но перерисовывает вид при смене гаммы
    @AppStorage(Prefs.calendarTint) private var palette = "distance"

    /// Высота кальки: полоса над значками и сами значки с подписями.
    static let height: CGFloat = 58
    /// Насколько калька ниже верха строки.
    static let rise: CGFloat = 4
    /// Отступ кальки от краёв экрана: по сторонам видна страница. Уже, чем
    /// у Телеграма: разделов три, а не четыре (P1125).
    static let side: CGFloat = 50
    /// Высота полосы над значками (P746): место под край кальки, чтобы
    /// он не шёл по значкам и рамке открытого раздела.
    static let lip: CGFloat = 10

    /// Дымка кальки: днём — белёсая, ночью — дымчатая.
    /// Легче (P1149, автор: «чтобы просвечивала сама строка — ощущение
    /// лёгкости»; прежде 0.6).
    static let paper = Color(light: 0xFBF8EE, dark: 0x2A2620).opacity(0.38)
    static let edge = Color(light: 0x968264, dark: 0x6A5E4A).opacity(0.5)

    var body: some View {
        ZStack {
            Capsule(style: .continuous).fill(.ultraThinMaterial)
            Capsule(style: .continuous).fill(Vellum.paper)
            Capsule(style: .continuous).strokeBorder(Vellum.edge, lineWidth: 1)
        }
        .shadow(color: .black.opacity(0.12), radius: 6, x: 0, y: 2)
        .contentShape(Capsule(style: .continuous))
        .onTapGesture {}
    }
}

private struct BarBelowKey: EnvironmentKey {
    static let defaultValue: CGFloat = 0
}

extension EnvironmentValues {
    /// Высота нижней строки от низа страницы до низа экрана (P1124): лист
    /// дня продолжается под неё и просвечивает сквозь кальку.
    var barBelow: CGFloat {
        get { self[BarBelowKey.self] }
        set { self[BarBelowKey.self] = newValue }
    }
}

/// Цвета значков и открытого раздела на кальке (P1123): прочие разделы —
/// карандашом, открытый — тёмными чернилами на светлой подушке в рамке.
enum BarInk {
    static let ink = Color(light: 0x6E6A62, dark: 0xB9B3A7)
    static let lit = Color(light: 0x2B2A4A, dark: 0xDCDAF2)
    static let pad = Color(uiColor: UIColor { trait in
        UIColor.white.withAlphaComponent(trait.userInterfaceStyle == .dark ? 0.10 : 0.40)
    })
    static let frame = Color(light: 0x2B2A4A, dark: 0xDCDAF2).opacity(0.7)
}
