import SwiftUI
import UIKit

/// iPad лёжа (P1212, вместо оглавления слева P1199): тот же один экран,
/// что стоя и на телефоне, во всё окно (P1219, вместо колонки посередине).
/// На календаре сетка по центру, дела дня под ней (P1409).
enum Spread {
    /// Широкое окно: iPad лёжа во весь экран. Телефон, iPad стоя и узкое
    /// окно рядом с другим приложением — нет.
    static func wide(_ size: CGSize) -> Bool {
        UIDevice.current.userInterfaceIdiom == .pad
            && size.width > size.height && size.width >= 900
    }

    /// Когда экран появился впервые.
    private static var shownAt: CFTimeInterval?

    static func shown() {
        if shownAt == nil { shownAt = CACurrentMediaTime() }
    }

    /// Приложение только открывается (P1452): размеры окна доходят в
    /// несколько шагов, и это не поворот — всё встаёт сразу, без хода.
    static var opening: Bool {
        guard let shownAt else { return true }
        return CACurrentMediaTime() - shownAt < 1.5
    }

    /// Размер сменился не на глазах (P1452): приложение открывается или
    /// свёрнуто — iPad сам примеряет свёрнутое стоя и лёжа, для списка
    /// приложений. Поворот в руках — только когда приложение на экране.
    static var unseen: Bool {
        opening || UIApplication.shared.applicationState == .background
    }
}

/// Следит за размером всего окна у корня (P1212).
struct WideWatch: ViewModifier {
    @Binding var size: CGSize

    /// Как на самом iPad (P1462): страница узнаёт новый размер раньше, чем
    /// убраны три части. У робота порядок обратный — только для проверки.
    private static let late = Vault.isUITest
        && ProcessInfo.processInfo.environment["CHRONOTHECA_LATE_TURN"] == "1"

    func body(content: Content) -> some View {
        content.background {
            GeometryReader { g in
                Color.clear
                    .onAppear {
                        Spread.shown()
                        size = g.size
                    }
                    .onChange(of: g.size) { _, now in
                        // Поворот (P1278, автор по 418: «через весь экран
                        // возникает календарь и летит в другой угол»): части
                        // встают на новые места сразу, без своего хода —
                        // поворот iPad сам плавно сменяет одно окно другим.
                        // Прежде части перетекали 0,3 с поверх поворота.
                        var quiet = Transaction()
                        quiet.disablesAnimations = true
                        if Self.late {
                            DispatchQueue.main.async { withTransaction(quiet) { size = now } }
                        } else {
                            withTransaction(quiet) { size = now }
                        }
                        // И сдвиг ленты разделов — сразу (P1295).
                        TurnStill.hold()
                    }
            }
            .ignoresSafeArea()
        }
        .background { TurnCover().ignoresSafeArea().allowsHitTesting(false) }
    }
}

/// Поворот iPad одним плавным переходом (P1456, автор по 489, видео: «в
/// начале поворота как-то перестраивается прыжком экран»). На самом iPad
/// новая раскладка встаёт в первом же кадре, ещё до хода поворота, — экран
/// прыгает и только потом поворачивается. Поэтому прежний вид снимается до
/// поворота (`viewWillTransition` приходит раньше раскладки), лежит поверх
/// нового и тает, пока iPad поворачивается.
struct TurnCover: UIViewControllerRepresentable {
    func makeUIViewController(context: Context) -> Watcher { Watcher() }
    func updateUIViewController(_ controller: Watcher, context: Context) {}

    final class Watcher: UIViewController {
        private weak var shot: UIView?

        override func viewWillTransition(to size: CGSize,
                                         with coordinator: UIViewControllerTransitionCoordinator) {
            super.viewWillTransition(to: size, with: coordinator)
            cover(coordinator)
        }

        private func cover(_ coordinator: UIViewControllerTransitionCoordinator) {
            // Только поворот в руках: у окна, которое тянут за уголок, и у
            // свёрнутого приложения хода поворота нет.
            guard UIDevice.current.userInterfaceIdiom == .pad, !Spread.unseen,
                  !coordinator.targetTransform.isIdentity,
                  let window = view.window else { return }
            shot?.removeFromSuperview()
            guard let old = window.snapshotView(afterScreenUpdates: false) else {
                DeckTrail.mark("поворот: снимка нет")
                return
            }
            old.isUserInteractionEnabled = false
            window.addSubview(old)
            shot = old
            // Ход — свой, у слоя: `TurnStill` на время поворота выключает
            // ходы видов.
            let time = max(coordinator.transitionDuration, 0.3)
            let fade = CABasicAnimation(keyPath: "opacity")
            fade.fromValue = 1
            fade.toValue = 0
            fade.duration = time
            fade.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            old.layer.opacity = 0
            CATransaction.begin()
            CATransaction.setCompletionBlock { [weak old] in old?.removeFromSuperview() }
            old.layer.add(fade, forKey: "turn")
            CATransaction.commit()
            DeckTrail.mark("поворот: прежний вид тает \(String(format: "%.2f", time)) с")
        }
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
        quiet()
        let one = running ?? TurnStill()
        one.until = CACurrentMediaTime() + 0.7
        guard one.link == nil else { return }
        running = one
        let made = CADisplayLink(target: one, selector: #selector(tick))
        made.add(to: .main, forMode: .common)
        one.link = made
        one.tick()
    }

    /// Новую раскладку система ведёт ходом поворота: около тысячи ходов
    /// места и размера разом (P1453, видео робота: лист и куски календаря
    /// летели через экран). Снимать их на следующем кадре поздно — пока
    /// приложение собирает лист, они уже играют. Здесь они не заводятся
    /// вовсе. Ход внешних рамок остаётся: окно едет вместе с поворотом, и
    /// без него у края чёрная полоса; под рамками — стол, не белое.
    private static func quiet() {
        UIView.setAnimationsEnabled(false)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { UIView.setAnimationsEnabled(true) }
        guard let window = AppWindow.current else { return }
        // Тот же стол, что `Desk`: лист, затемнённый на 5%.
        let sheet = UIColor(Scheme.current.today)
        let desk = UIColor { traits in
            var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
            sheet.resolvedColor(with: traits).getRed(&r, green: &g, blue: &b, alpha: &a)
            return UIColor(red: r * 0.95, green: g * 0.95, blue: b * 0.95, alpha: 1)
        }
        window.backgroundColor = desk
        window.rootViewController?.view.backgroundColor = desk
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
