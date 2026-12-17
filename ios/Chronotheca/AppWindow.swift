import SwiftUI
import UIKit

/// Окно приложения (P1197). На iPhone окно — весь экран; на iPad окно
/// тянут за уголок, ставят рядом с другим приложением, и размеры экрана
/// уже не годятся: всё, что прежде брало `UIScreen.main.bounds`, берёт
/// рамку окна отсюда.
///
/// Рамка запоминается, а не спрашивается у окна во время рисования (P450,
/// P495: вопрос окну посреди рисования останавливал обновление экрана):
/// ставит её `WindowWatch` на части со страницей — при появлении и при
/// смене размера.
enum AppWindow {

    /// Рамка окна в его же точках: (0, 0, ширина, высота). До первого
    /// замера — экран (на iPhone это одно и то же).
    private(set) static var bounds: CGRect = UIScreen.main.bounds

    /// Окно, в котором живёт приложение.
    static var current: UIWindow? {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        let scene = scenes.first { $0.activationState == .foregroundActive } ?? scenes.first
        return scene?.keyWindow ?? scene?.windows.first
    }

    /// Мерка страницы «Дня» (P1254): во всё окно — ширина окна; в трёх
    /// частях iPad — та часть, где «День». По ней меряется всё, что на его
    /// странице берёт ширину (листы, карточки, снимки в плане).
    private(set) static var page: CGSize = UIScreen.main.bounds.size

    /// Запомнить мерку «Дня». Вернёт, изменилась ли ширина — по ней
    /// страница собирается заново; высоту меряет сама страница.
    @discardableResult
    static func notePage(_ size: CGSize) -> Bool {
        guard size.width > 0, size.height > 0, size != page else { return false }
        let wider = size.width != page.width
        page = size
        return wider
    }

    /// Запомнить размер заново. Вернёт, изменился ли он.
    @discardableResult
    static func note(_ size: CGSize) -> Bool {
        guard size.width > 0, size.height > 0, size != bounds.size else { return false }
        bounds = CGRect(origin: .zero, size: size)
        return true
    }

    /// Рамка клавиатуры (в точках экрана) — в точках окна. На iPhone и во
    /// весь экран iPad — та же рамка.
    static func fromScreen(_ frame: CGRect) -> CGRect {
        guard let window = current else { return frame }
        // Как в полях записи (`DiaryEditor`, `AskLine`): рамка клавиатуры
        // переводится в окно его же способом.
        return window.convert(frame, from: nil)
    }

    /// Сколько клавиатура закрывает от низа окна.
    static func keyboardCover(_ frame: CGRect) -> CGFloat {
        max(0, bounds.maxY - fromScreen(frame).minY)
    }
}

/// Следит за размером окна у корня (P1197): запоминает рамку. Страницы
/// собирает заново корень — по мерке «Дня» (P1254).
struct WindowWatch: ViewModifier {
    func body(content: Content) -> some View {
        content.background {
            GeometryReader { g in
                Color.clear
                    .onAppear { AppWindow.note(g.size) }
                    .onChange(of: g.size) { _, now in
                        AppWindow.note(now)
                        // Лист пера — прячется на поворот (P1373).
                        if Pen.here { HandDesk.shared.turned() }
                    }
            }
            .ignoresSafeArea()
        }
    }
}
