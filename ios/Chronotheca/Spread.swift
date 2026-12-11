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
                        // И сдвиг ленты разделов — сразу (P1295).
                        TurnStill.hold()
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

/// Поворот iPad без перелёта частей (P1295, автор по 423, видео: «продолжают
/// летать по экрану элементы при повороте»). Стоя разделы — лента вбок, и
/// «Дневник» в ней второй; лёжа ленты нет, её сдвиг уходит в ноль. Ход
/// поворота iPad подхватывал этот сброс и плавно вёл всю ленту: календарь
/// возникал посреди листа и летел в угол, карта выезжала сбоку. P1278 убрал
/// ход самих частей, но не сдвиг ленты. Теперь, пока идёт поворот, у ленты
/// и у всего, что в ней, снимаются ходы места и размера — части сразу на
/// своих местах, плавность даёт сам поворот окна.
final class TurnStill: NSObject {
    /// Лента разделов — её отмечает `TurnProbe` внутри неё.
    static weak var strip: UIScrollView?
    private static var running: TurnStill?

    private var link: CADisplayLink?
    private var until: CFTimeInterval = 0

    static func hold() {
        guard UIDevice.current.userInterfaceIdiom == .pad else { return }
        let one = running ?? TurnStill()
        one.until = CACurrentMediaTime() + 0.7
        guard one.link == nil else { return }
        running = one
        let made = CADisplayLink(target: one, selector: #selector(tick))
        made.add(to: .main, forMode: .common)
        one.link = made
        one.tick()
    }

    @objc private func tick() {
        if let strip = Self.strip { Self.still(strip.layer) }
        guard CACurrentMediaTime() >= until else { return }
        link?.invalidate()
        link = nil
        Self.running = nil
    }

    /// Снять ходы места и размера у слоя и всех под ним.
    private static func still(_ layer: CALayer) {
        for key in layer.animationKeys() ?? [] where key.hasPrefix("position") || key.hasPrefix("bounds") {
            layer.removeAnimation(forKey: key)
        }
        for sub in layer.sublayers ?? [] { still(sub) }
    }
}

/// Отмечает ленту разделов для `TurnStill` (P1295).
struct TurnProbe: UIViewRepresentable {
    func makeUIView(context: Context) -> Probe { Probe() }
    func updateUIView(_ view: Probe, context: Context) {}

    final class Probe: UIView {
        override func didMoveToWindow() {
            super.didMoveToWindow()
            isUserInteractionEnabled = false
            var here = superview
            while let view = here, !(view is UIScrollView) { here = view.superview }
            if let scroll = here as? UIScrollView { TurnStill.strip = scroll }
        }
    }
}
