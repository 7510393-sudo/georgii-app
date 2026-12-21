import UIKit
import WebKit

/// Короткая ссылка Google в невидимом браузере (P1417, автор по 472:
/// «опять не находит» — `maps.app.goo.gl/…?g_st=ic`; прежний путь P1412 не
/// нашёл ни чисел, ни названия). Простой запрос получает от Google
/// страницу, которая ведёт дальше скриптом или просит согласия с куки, —
/// мест в ней нет. Браузер исполняет скрипты, а страница карты сама
/// переписывает свой адрес на `/maps/place/…/@широта,долгота…!3d…!4d…` —
/// его и ждём, до 15 секунд. Браузер не виден и ничего на экране не
/// двигает (P113, P893): он позади всего окна.
@MainActor
final class PageWalk: NSObject, WKNavigationDelegate {
    private static var current: PageWalk?

    private let web: WKWebView
    private let done: (Pasted.Found?, String?) -> Void
    private let started = Date()
    private var seen: [String] = []
    private var finished = false

    /// `done(место, название)`: место — нашлись числа; название — чисел
    /// нет, но по пути встретилось имя места.
    static func start(_ url: URL, done: @escaping (Pasted.Found?, String?) -> Void) {
        current?.finish(nil, nil)
        let walk = PageWalk(done: done)
        current = walk
        walk.go(url)
    }

    /// Запрос нашёл место раньше (P1419) — браузер больше не нужен.
    static func stop() {
        current?.finish(nil, nil, quiet: true)
    }

    private init(done: @escaping (Pasted.Found?, String?) -> Void) {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .nonPersistent()
        web = WKWebView(frame: CGRect(x: 0, y: 0, width: 600, height: 400), configuration: config)
        self.done = done
        super.init()
        web.navigationDelegate = self
        web.isUserInteractionEnabled = false
        web.customUserAgent = Pasted.desktopAgent
    }

    private func go(_ url: URL) {
        // Позади всего окна: скрипты работают, человек ничего не видит.
        let window = UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .flatMap(\.windows)
            .first { $0.isKeyWindow }
        window?.insertSubview(web, at: 0)
        // Согласие с куки — заранее, чтобы Google не уводил на свою
        // страницу согласия (Англия).
        let store = web.configuration.websiteDataStore.httpCookieStore
        let cookies = [("SOCS", Pasted.consentSOCS), ("CONSENT", "YES+cb")].compactMap { name, value in
            HTTPCookie(properties: [.domain: ".google.com", .path: "/", .name: name, .value: value,
                                    .secure: "TRUE", .expires: Date().addingTimeInterval(365 * 86_400)])
        }
        // Картинки, шрифты, видео не нужны (P1419): ждём только адрес,
        // который пишут скрипты, — без них страница грузится быстрее.
        var left = cookies.count + 1
        let load = { [weak self] in
            left -= 1
            guard left == 0, let self, !self.finished else { return }
            self.web.load(URLRequest(url: url, timeoutInterval: 15))
            self.tick()
        }
        WKContentRuleListStore.default().compileContentRuleList(
            forIdentifier: "PageWalkLight",
            encodedContentRuleList: #"[{"trigger":{"url-filter":".*","resource-type":["image","font","media"]},"action":{"type":"block"}}]"#
        ) { [weak self] list, _ in
            if let list { self?.web.configuration.userContentController.add(list) }
            load()
        }
        for cookie in cookies {
            store.setCookie(cookie) { load() }
        }
    }

    /// Четыре раза в секунду — смотреть адрес страницы.
    private func tick() {
        Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 250_000_000)
            self?.look()
        }
    }

    private func look() {
        guard !finished else { return }
        if let u = web.url?.absoluteString {
            if seen.last != u { seen.append(u) }
            if let f = Pasted.find(u) { return finish(f, nil) }
        }
        if Date().timeIntervalSince(started) > 15 {
            let name = seen.lazy.compactMap { Pasted.title(in: $0.removingPercentEncoding ?? $0) }.first
            return finish(nil, name)
        }
        tick()
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        // Всё же попали на согласие — нажать «Принять все».
        guard let host = webView.url?.host, host.contains("consent.") else { return }
        webView.evaluateJavaScript(#"""
            (function () {
              var b = Array.prototype.slice.call(document.querySelectorAll('button, input[type=submit]'))
                .find(function (x) { return /accept all|alle akzeptieren|tout accepter|принять все/i.test(x.textContent || x.value || ''); })
                || document.querySelector('form[action*="save"] button');
              if (b) b.click();
            })();
            """#)
    }

    private func finish(_ found: Pasted.Found?, _ name: String?, quiet: Bool = false) {
        guard !finished else { return }
        finished = true
        web.stopLoading()
        web.removeFromSuperview()
        if Self.current === self { Self.current = nil }
        if quiet { return }
        let result = found != nil ? "место найдено" : name != nil ? "только название" : "ничего"
        Trace.note("карта, браузер: " + seen.map(Pasted.short).joined(separator: " → ") + " — " + result
                   + String(format: " за %.1f с", Date().timeIntervalSince(started)))
        done(found, name)
    }
}
