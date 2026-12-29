import SwiftUI
import UIKit

/// Насколько клавиатура закрывает экран снизу.
///
/// Приложение не отдаёт клавиатуре весь экран: шестерёнка, три точки и три
/// раздела внизу стоят на месте всегда (P113). Поднимается только то, в чём
/// пишут, и ровно на столько, сколько закрыто.
struct KeyboardHeight: ViewModifier {

    @Binding var height: CGFloat
    /// Отступ считать от нижнего края экрана, а не от границы безопасной
    /// полосы. Нужно там, где поднимаемое стоит вплотную к физическому
    /// низу (карта, P308) — не там, где оно и так стоит внутри отступов
    /// экрана, и вычитать полосу дважды нельзя.
    var toScreenEdge = false

    func body(content: Content) -> some View {
        content
            .onReceive(NotificationCenter.default.publisher(
                for: UIResponder.keyboardWillChangeFrameNotification)) { note in
                let frame = note.userInfo?[UIResponder.keyboardFrameEndUserInfoKey]
                    as? CGRect ?? .zero
                // Нижняя безопасная полоса телефона уже учтена отступами:
                // не вычесть её — и остаётся пустое поле шириной в палец.
                let safe = toScreenEdge ? 0 : UIApplication.shared.connectedScenes
                    .compactMap { ($0 as? UIWindowScene)?.keyWindow?.safeAreaInsets.bottom }
                    .first ?? 0
                // Полоска вложений — часть клавиатуры (P279), её высота уже
                // в размере клавиатуры.
                // Окно, а не экран (P1197).
                height = max(0, AppWindow.keyboardCover(frame) - safe)
            }
            .onReceive(NotificationCenter.default.publisher(
                for: UIResponder.keyboardWillHideNotification)) { _ in
                height = 0
            }
            // Клавиатура уже ушла — и последнее слово за этим: поздняя смена
            // рамки (приставка меняет высоту) могла снова поднять отступ,
            // и кнопки карты оставались посреди экрана (P622).
            .onReceive(NotificationCenter.default.publisher(
                for: UIResponder.keyboardDidHideNotification)) { _ in
                height = 0
            }
    }
}

/// Высота самой клавиатуры, без строки с «＋» над ней (P1472). По ней —
/// листы голоса и времени дела: встают ровно на место клавиатуры.
enum KeysSize {
    private static let key = "keysHeight"

    /// Клавиатура встала — запомнить. Только у iPhone стоя: лёжа она ниже, а
    /// на iPad листы стоят посередине экрана.
    static func note(_ frame: CGRect, accessory: CGFloat) {
        let high = AppWindow.keyboardCover(frame) - accessory
        guard UIDevice.current.userInterfaceIdiom == .phone, AppWindow.bounds.height > AppWindow.bounds.width,
              high > 200, high < AppWindow.bounds.height * 0.6 else { return }
        UserDefaults.standard.set(Double(high), forKey: key)
    }

    /// Высота листа: полосу у низа экрана iPhone прибавит сам. Клавиатуры
    /// ещё не видели — обычная её высота.
    static var sheet: CGFloat {
        let safe = AppWindow.current?.safeAreaInsets.bottom ?? 0
        let seen = CGFloat(UserDefaults.standard.double(forKey: key))
        let high = seen > 0 ? seen : (safe > 0 ? 336 : 260)
        return high - safe
    }
}

/// Докуда поднимаются вложения над клавиатурой (P1473): верх первого их
/// ряда на экране. Пусто — клавиатуры нет.
enum PeekLine {
    static let space = "под-записью"

    /// Насколько поднять ряд: до черты, но не ближе к тексту, чем всегда.
    static func lift(top: CGFloat, gap: CGFloat, line: CGFloat?, room: CGFloat) -> CGFloat {
        guard let line else { return 0 }
        return min(max(0, top - line), max(0, gap - room))
    }

    struct Key: EnvironmentKey { static let defaultValue: CGFloat? = nil }
}

extension EnvironmentValues {
    var peekLine: CGFloat? {
        get { self[PeekLine.Key.self] }
        set { self[PeekLine.Key.self] = newValue }
    }
}

/// Ряд вложений выглядывает из-под клавиатуры (P1473). Едет только он сам,
/// по пустому месту под записью: раскладка страницы и текст не меняются.
struct StripPeek: ViewModifier {
    /// Меньше этого до текста не подходит.
    let room: CGFloat
    @Environment(\.peekLine) private var line

    func body(content: Content) -> some View {
        let line = line, room = room
        return content.visualEffect { view, place in
            view.offset(y: -PeekLine.lift(top: place.frame(in: .global).minY,
                                          gap: place.frame(in: .named(PeekLine.space)).minY,
                                          line: line, room: room))
        }
    }
}

extension View {
    /// Лист высотой с клавиатуру (P1472); `least` — сколько нужно самому
    /// листу на iPhone с низкой клавиатурой.
    func keysHigh(least: CGFloat = 0) -> some View {
        presentationDetents([.height(max(KeysSize.sheet, least))])
    }

    func keyboardHeight(_ height: Binding<CGFloat>, toScreenEdge: Bool = false) -> some View {
        modifier(KeyboardHeight(height: height, toScreenEdge: toScreenEdge))
    }
}
