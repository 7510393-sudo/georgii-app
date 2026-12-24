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

    func body(content: Content) -> some View {
        content.modifier(TurnQuiet()).background { TurnCatch().allowsHitTesting(false) }.background {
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
                        withTransaction(quiet) { size = now }
                        // И сдвиг ленты разделов — сразу (P1295).
                        TurnStill.hold()
                    }
            }
            .ignoresSafeArea()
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
        let one = running ?? TurnStill()
        one.until = CACurrentMediaTime() + 0.7
        TurnTry.count("hold, лента \(strip == nil ? "нет" : "есть")")
        if TurnTry.kind == "hold" {
            UIView.setAnimationsEnabled(false)
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { UIView.setAnimationsEnabled(true) }
        }
        guard one.link == nil else { return }
        running = one
        let made = CADisplayLink(target: one, selector: #selector(tick))
        made.add(to: .main, forMode: .common)
        one.link = made
        one.tick()
    }

    @objc private func tick() {
        TurnTry.count("tick")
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

/// Поворот iPad без хода раскладки (P1453, видео робота: после поворота
/// лист на миг уезжал за край, календарь крупными кусками летел через
/// экран). Новый размер окна приходит вместе с ходом самого поворота, и
/// раскладка вела по нему каждую часть от прежнего места к новому. Здесь
/// этот ход снимается у всего приложения разом, пока размер окна новый;
/// плавность даёт сам поворот.
struct TurnQuiet: ViewModifier {
    private static var last: CGSize?
    private static var until: CFTimeInterval = 0

    private static var turning: Bool {
        guard UIDevice.current.userInterfaceIdiom == .pad,
              let size = AppWindow.current?.bounds.size else { return false }
        let now = CACurrentMediaTime()
        if let last, last != size { until = now + 0.25 }
        last = size
        return now < until
    }

    func body(content: Content) -> some View {
        content.transaction { t in
            guard Self.turning else { return }
            t.animation = nil
            t.disablesAnimations = true
        }
    }
}

/// Проба (P1453): кто двигает части после поворота и как это снять.
enum TurnTry {
    static let kind = ProcessInfo.processInfo.environment["CHRONOTHECA_TURN"] ?? ""

    /// Сколько слоёв сейчас едет: во всём окне и какие ходы.
    static func count(_ at: String) {
        guard !kind.isEmpty, let root = AppWindow.current?.layer else { return }
        var n = 0
        var names: [String: Int] = [:]
        func walk(_ l: CALayer) {
            for k in l.animationKeys() ?? [] { n += 1; names[k, default: 0] += 1 }
            for s in l.sublayers ?? [] { walk(s) }
        }
        walk(root)
        let top = names.sorted { $0.value > $1.value }.prefix(6).map { "\($0.key)×\($0.value)" }.joined(separator: " ")
        DeckTrail.mark("проба \(kind) \(at): ходов \(n), вкл \(UIView.areAnimationsEnabled), \(top)")
    }

    static func strip(_ layer: CALayer) {
        for key in layer.animationKeys() ?? [] where key.hasPrefix("position") || key.hasPrefix("bounds") {
            layer.removeAnimation(forKey: key)
        }
        for sub in layer.sublayers ?? [] { strip(sub) }
    }
}

struct TurnCatch: UIViewControllerRepresentable {
    func makeUIViewController(context: Context) -> Catcher { Catcher() }
    func updateUIViewController(_ c: Catcher, context: Context) {}

    final class Catcher: UIViewController {
        override func viewWillTransition(to size: CGSize, with coordinator: UIViewControllerTransitionCoordinator) {
            super.viewWillTransition(to: size, with: coordinator)
            TurnTry.count("will")
            if TurnTry.kind == "before" { UIView.setAnimationsEnabled(false) }
            coordinator.animate(alongsideTransition: { _ in
                TurnTry.count("along-1")
                if TurnTry.kind == "inside" { UIView.setAnimationsEnabled(false) }
                if TurnTry.kind == "strip", let window = AppWindow.current {
                    window.layoutIfNeeded()
                    TurnTry.count("along-2")
                    for sub in window.rootViewController?.view.layer.sublayers ?? [] { TurnTry.strip(sub) }
                    TurnTry.count("along-3")
                }
            }, completion: { _ in
                UIView.setAnimationsEnabled(true)
                TurnTry.count("done")
            })
        }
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
