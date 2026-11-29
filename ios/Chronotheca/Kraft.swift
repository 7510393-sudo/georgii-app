import SwiftUI
import UIKit

/// Нижняя строка разделов — калька (P1123, автор: «делаем кальку, заклёпки на
/// ней»; вместо кожаного переплёта P745 и крафта P751): матовая
/// полупрозрачная бумага со скруглёнными углами, не во всю ширину — вокруг
/// и под ней бумага открытого раздела. При «Старой бумаге» по углам —
/// латунные заклёпки; в «Абрикосе» и «без цвета» их нет.
/// Шаг первый: страницы стоят где стояли, под кальку текст пока не уходит.
struct BarCover: View {
    var body: some View {
        VStack(spacing: 0) {
            Vellum()
                .frame(height: Vellum.height)
                .padding(.horizontal, Vellum.side)
                .padding(.top, Vellum.rise)
            Spacer(minLength: 0)
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// Лист кальки (P1123): размытое то, что под ним, белёсая дымка, тонкая
/// кромка; заклёпки — только при старой бумаге.
struct Vellum: View {
    @AppStorage(Prefs.plainPast) private var plainPast = false
    /// Гамма меняется — калька перерисовывается вместе со страницей (P498).
    // periphery:ignore - не читается, но перерисовывает вид при смене гаммы
    @AppStorage(Prefs.calendarTint) private var palette = "distance"

    /// Высота кальки: полоса над значками и сами значки с подписями.
    static let height: CGFloat = 58
    /// Насколько калька ниже верха строки.
    static let rise: CGFloat = 4
    /// Отступ кальки от краёв экрана: по сторонам видна страница.
    static let side: CGFloat = 40
    /// Высота полосы над значками (P746): место под край кальки, чтобы
    /// он не шёл по значкам и рамке открытого раздела.
    static let lip: CGFloat = 10

    /// Дымка кальки: днём — белёсая, ночью — дымчатая.
    static let paper = Color(light: 0xFBF8EE, dark: 0x2A2620).opacity(0.6)
    static let edge = Color(light: 0x968264, dark: 0x6A5E4A).opacity(0.5)

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 16, style: .continuous)
        ZStack {
            shape.fill(.ultraThinMaterial)
            shape.fill(Vellum.paper)
            shape.strokeBorder(Vellum.edge, lineWidth: 1)
        }
        .overlay(alignment: .topLeading) { rivet }
        .overlay(alignment: .topTrailing) { rivet }
        .overlay(alignment: .bottomLeading) { rivet }
        .overlay(alignment: .bottomTrailing) { rivet }
        .shadow(color: .black.opacity(0.12), radius: 6, x: 0, y: 2)
    }

    /// Латунная заклёпка в углу — только при старой бумаге.
    @ViewBuilder private var rivet: some View {
        if !plainPast {
            Circle()
                .fill(RadialGradient(colors: [Color(light: 0xF3D98A, dark: 0xC2A862),
                                              Color(light: 0xA97E2C, dark: 0x6E5220)],
                                     center: UnitPoint(x: 0.35, y: 0.35),
                                     startRadius: 0, endRadius: 4))
                .frame(width: 7, height: 7)
                .shadow(color: .black.opacity(0.3), radius: 0.5, x: 0, y: 0.5)
                .padding(7)
        }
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
