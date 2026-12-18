import UIKit
import UIKit.UIGestureRecognizerSubclass

/// Простой на экране (P1408, автор по 465: «после получасового простоя
/// должен открываться экран сегодня, даже если закрыт был на другом
/// экране»). Уход в фон это уже решает (P1375), но iPad на подставке может
/// стоять с открытым приложением и не гаснуть: фона нет, и после паузы
/// оставался календарь и позавчерашний день. Теперь касаний (и клавиш)
/// не было полчаса — приложение тихо встаёт на сегодня, один раз за простой.
/// Ловец касаний сам ничего не узнаёт и никому не мешает: на первом же
/// касании он отказывается, а касание идёт дальше как шло.
final class IdleWatch: UIGestureRecognizer, UIGestureRecognizerDelegate {
    /// Последнее касание или нажатие клавиши.
    private(set) static var last = Date()
    /// Простой уже отработан — до следующего касания не повторять.
    static var settled = false
    /// Клавиатура на экране — человек пишет: не трогать.
    private static var typing = false
    private static var observers: [NSObjectProtocol] = []

    static func touched() {
        last = Date()
        settled = false
    }

    /// Простой дольше `minutes` и ещё не отработан.
    static func due(minutes: Double) -> Bool {
        !settled && !typing && Date().timeIntervalSince(last) >= minutes * 60
    }

    /// Повесить ловца на окна приложения — по одному на окно.
    static func install() {
        if observers.isEmpty {
            let center = NotificationCenter.default
            observers.append(center.addObserver(forName: UIResponder.keyboardWillShowNotification,
                                                object: nil, queue: .main) { _ in
                typing = true
                touched()
            })
            observers.append(center.addObserver(forName: UIResponder.keyboardWillHideNotification,
                                                object: nil, queue: .main) { _ in
                typing = false
                touched()
            })
        }
        for scene in UIApplication.shared.connectedScenes {
            guard let windows = (scene as? UIWindowScene)?.windows else { continue }
            for window in windows where !(window.gestureRecognizers ?? []).contains(where: { $0 is IdleWatch }) {
                let watch = IdleWatch(target: nil, action: nil)
                watch.cancelsTouchesInView = false
                watch.delaysTouchesBegan = false
                watch.delaysTouchesEnded = false
                watch.delegate = watch
                window.addGestureRecognizer(watch)
            }
        }
    }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
        Self.touched()
        state = .failed
    }

    override func pressesBegan(_ presses: Set<UIPress>, with event: UIPressesEvent) {
        Self.touched()
        state = .failed
    }

    func gestureRecognizer(_ g: UIGestureRecognizer,
                           shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool { true }
}
