import Foundation
import CoreLocation

/// Координаты из того, что человек вставил в поиск карты (P258).
///
/// Карты Google и Apple отдают место по-разному, и понимать надо все
/// виды, а не один наш:
/// - «51.500729, -0.124625» — как копирует булавку Google;
/// - «51.50073° N, 0.12462° W» — как копируют Карты Apple;
/// - «51°30'02.6"N 0°07'28.7"W» — градусы, минуты, секунды;
/// - ссылки: `maps.apple.com/?ll=…&q=…`, `google.com/maps/place/…/@…`,
///   `…!3d…!4d…`, `?q=…`;
/// - короткие ссылки `maps.app.goo.gl/…` и `maps.apple/p/…` — их
///   приходится открыть, чтобы узнать, куда они ведут.
enum Pasted {

    struct Found {
        var title: String?
        var at: CLLocationCoordinate2D
    }

    static func find(_ raw: String) -> Found? {
        // Невидимые знаки направления и неразрывные пробелы, которые
        // приносит буфер из чужих приложений, — прочь (P292).
        let cleaned = raw.unicodeScalars.filter {
            !["\u{200E}", "\u{200F}", "\u{202A}", "\u{202C}", "\u{2066}", "\u{2069}", "\u{FEFF}"]
                .contains(String($0))
        }.map(String.init).joined().replacingOccurrences(of: "\u{00A0}", with: " ")
        let text = cleaned.removingPercentEncoding ?? cleaned
        if let found = fromLink(text) { return found }
        if let at = hemispheres(text) { return Found(title: nil, at: at) }
        if let at = plain(text) { return Found(title: nil, at: at) }
        return nil
    }

    // MARK: - Ссылки

    private static let linkCoordinates = [
        // Google: точное место в данных ссылки.
        #"!3d(-?\d{1,3}(?:\.\d+)?)!4d(-?\d{1,3}(?:\.\d+)?)"#,
        // Google: середина карты.
        #"@(-?\d{1,3}(?:\.\d+)?),\s*(-?\d{1,3}(?:\.\d+)?)"#,
        // Google: «/maps/search/51.5,+-0.12», «/maps/place/…», «/maps/dir/…»
        // — так ведёт кнопка «Поделиться» в Google Картах (P292).
        #"/maps/(?:search|place|dir)/(?:[^/]*/)?\+?(-?\d{1,3}\.\d+)\s*,\s*\+?(-?\d{1,3}\.\d+)"#,
        // Apple и Google: параметры ссылки.
        #"[?&](?:ll|q|query|sll|daddr|saddr|destination|coordinate|center)=\s*(-?\d{1,3}(?:\.\d+)?)\s*[,+\s]\s*\+?(-?\d{1,3}(?:\.\d+)?)"#,
        // Страница, куда привела короткая ссылка.
        #"\x22?latitude\x22?\s*[:=]\s*\x22?(-?\d{1,3}\.\d+)[^0-9-]{1,40}\x22?longitude\x22?\s*[:=]\s*\x22?(-?\d{1,3}\.\d+)"#,
    ]

    /// Карты, которые пишут места по-своему (P1479). Яндекс — наоборот,
    /// сперва долготу: прежде его точка вставала на другом конце земли.
    private static func others(_ text: String) -> CLLocationCoordinate2D? {
        let n = #"(-?\d{1,3}(?:\.\d+)?)"#
        if text.range(of: #"(?:yandex|ya)\.[a-z.]{2,6}/.*(?:maps|navi)|yandexmaps:|yandexnavi:"#, options: .regularExpression) != nil {
            for key in ["pt", "whatshere\\[point\\]", "ll"] {
                if let g = groups("[?&]" + key + "=" + n + #"\s*,\s*"# + n, in: text) { return coordinate(g[1], g[0]) }
            }
        }
        for pattern in [
            // OpenStreetMap: метка, потом середина карты.
            "[?&]mlat=" + n + "&mlon=" + n,
            #"#map=[\d.]+/"# + n + "/" + n,
            // Bing.
            "[?&]cp=" + n + "~" + n,
            // geo: с приближением, точностью и подписью.
            #"^\s*geo:0(?:\.0+)?,0(?:\.0+)?\?q="# + n + "," + n,
            #"^\s*geo:"# + n + "," + n + "[;?]",
        ] {
            if let g = groups(pattern, in: text), let at = coordinate(g[0], g[1]) { return at }
        }
        return nil
    }

    private static func fromLink(_ text: String) -> Found? {
        if let at = others(text) {
            let named = groups(#"^\s*geo:[^(]*\(([^)]+)\)"#, in: text)?.first
            return Found(title: named, at: at)
        }
        for pattern in linkCoordinates {
            guard let g = groups(pattern, in: text), g.count == 2,
                  let at = coordinate(g[0], g[1]) else { continue }
            return Found(title: title(in: text), at: at)
        }
        return nil
    }

    /// Название места из ссылки, если оно там есть.
    static func title(in text: String) -> String? {
        let candidates = [
            groups(#"/maps/place/([^/@?]+)"#, in: text)?.first,
            groups(#"[?&](?:q|name)=([^&]+)"#, in: text)?.first,
        ]
        for c in candidates.compactMap({ $0 }) {
            let t = c.replacingOccurrences(of: "+", with: " ")
                .trimmingCharacters(in: .whitespaces)
            // «q=51.5,-0.12» — это не название.
            if t.isEmpty || t.range(of: #"^[-\d.,\s°]+$"#, options: .regularExpression) != nil { continue }
            return t
        }
        return nil
    }

    // MARK: - Полушария: N/S/E/W и С/Ю/В/З

    private static let part = try! NSRegularExpression(pattern:
        #"(\d{1,3}(?:[.,]\d+)?)\s*°?\s*(?:(\d{1,2}(?:[.,]\d+)?)\s*['′’]\s*)?(?:(\d{1,2}(?:[.,]\d+)?)\s*(?:[\x22″”]|'')\s*)?([NSEWСЮВЗ])(?![A-ZА-Я])"#)

    private static func hemispheres(_ text: String) -> CLLocationCoordinate2D? {
        // По-русски Карты Apple пишут «51,50073° с. ш., 0,12462° з. д.».
        let t = text.uppercased()
            .replacingOccurrences(of: #"([СЮВЗ])\.?\s*[ШД]\.?"#, with: "$1",
                                  options: .regularExpression)
        let ns = t as NSString
        var lat: Double?
        var lon: Double?
        for m in part.matches(in: t, range: NSRange(location: 0, length: ns.length)) {
            func piece(_ i: Int) -> Double {
                let r = m.range(at: i)
                return r.location == NSNotFound ? 0 : number(ns.substring(with: r)) ?? 0
            }
            var value = piece(1) + piece(2) / 60 + piece(3) / 3600
            let side = ns.substring(with: m.range(at: 4))
            if "SWЮЗ".contains(side) { value = -value }
            if "NSСЮ".contains(side) { lat = lat ?? value } else { lon = lon ?? value }
        }
        guard let lat, let lon else { return nil }
        return valid(lat, lon)
    }

    // MARK: - Просто два числа

    private static func plain(_ text: String) -> CLLocationCoordinate2D? {
        var t = text.trimmingCharacters(in: .whitespacesAndNewlines)
            .trimmingCharacters(in: CharacterSet(charactersIn: "()[]"))
        if t.lowercased().hasPrefix("geo:") { t.removeFirst(4) }
        // «51.5, -0.12», «51.5;-0.12», «51.5 -0.12».
        // Google Карты копируют и с плюсом: «51.500729,+-0.124625» (P292).
        if let g = groups(#"^\s*\+?(-?\d{1,3}(?:\.\d+)?)\s*[,;\s+]+\s*\+?(-?\d{1,3}(?:\.\d+)?)\s*$"#, in: t) {
            return coordinate(g[0], g[1])
        }
        // С запятой вместо точки: «51,5007 -0,1246», «51,5007; -0,1246».
        if let g = groups(#"^\s*(-?\d{1,3},\d+)\s*[;\s]\s*(-?\d{1,3},\d+)\s*$"#, in: t) {
            return coordinate(g[0], g[1])
        }
        return nil
    }

    // MARK: - Короткие ссылки

    /// Короткая ссылка, которую надо открыть, чтобы узнать место.
    static func shortLink(in text: String) -> URL? {
        guard let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue)
        else { return nil }
        let ns = text as NSString
        for m in detector.matches(in: text, range: NSRange(location: 0, length: ns.length)) {
            guard let url = m.url, let host = url.host?.lowercased() else { continue }
            if host.contains("goo.gl") || host.contains("maps.app") || host.hasPrefix("maps.apple")
                || host.contains("apple.co") || host.contains("google.")
                || host.contains("yandex.") || host.contains("waze.com") || host.contains("osm.org") {
                return url
            }
        }
        return nil
    }

    /// Открыть ссылку и найти место там, куда она привела: сперва в каждом
    /// адресе по дороге, потом на странице (P1412, автор: «карта не находит
    /// координаты Гугла» — ссылки `maps.app.goo.gl/…?g_st=ic` из «Поделиться»).
    /// Прежде смотрели только последний адрес и страницу, а Google в Англии
    /// сперва уводит на свою страницу согласия с куки — ни места, ни
    /// координат; да и ссылка «Поделиться» местом часто ведёт на адрес с
    /// одним названием (`?q=Название&ftid=…`), без чисел. Теперь: согласие
    /// уже дано в запросе, просим страницу как настольный браузер, смотрим
    /// каждый шаг пути и числа на странице (середина карты, картинка
    /// карты). Вместе с запросом ссылка открывается в невидимом браузере
    /// (`PageWalk`, P1417, P1419); числа не нашлись ни там, ни там — ищем
    /// по названию с дороги обычным поиском (`named`).
    /// Последняя ссылка не открылась из-за связи.
    private(set) static var offline = false

    static func resolve(_ url: URL, done: @escaping (Found?) -> Void,
                        named: @escaping (String) -> Void = { _ in }) {
        // Браузер — сразу, вместе с запросом (P1419, автор по 473: «находит,
        // но очень долго думает» — в «Замерах» запрос шёл впустую, а браузер
        // ждал его конца): кто первым найдёт числа, тот и отвечает.
        let race = Race(done: done, named: named)
        MainActor.assumeIsolated {
            PageWalk.start(url) { walked, walkedName in race.settle(walked, name: walkedName) }
        }
        var request = URLRequest(url: url, timeoutInterval: 12)
        request.setValue(desktopAgent, forHTTPHeaderField: "User-Agent")
        request.setValue("CONSENT=YES+cb; SOCS=" + consentSOCS, forHTTPHeaderField: "Cookie")
        request.setValue("en", forHTTPHeaderField: "Accept-Language")
        let hops = Hops()
        let session = URLSession(configuration: .ephemeral, delegate: hops, delegateQueue: nil)
        session.dataTask(with: request) { data, response, error in
            var path = hops.seen
            if let last = response?.url { path.append(last) }
            var found: Found?
            for hop in path {
                if let f = find(hop.absoluteString) { found = f; break }
            }
            var page = ""
            if found == nil, let data {
                page = String(decoding: data.prefix(1_500_000), as: UTF8.self)
                found = fromPage(page)
            }
            // Название места — с дороги: им подписать точку, а нет чисел —
            // искать по нему.
            let name = path.lazy.compactMap { title(in: $0.absoluteString.removingPercentEncoding ?? $0.absoluteString) }.first
            if found != nil, found?.title == nil { found?.title = name }
            session.finishTasksAndInvalidate()
            // След пути в «Замерах» (P1417): по снимку автора видно, куда
            // Google увёл ссылку, а не гадать.
            let code = (response as? HTTPURLResponse)?.statusCode ?? 0
            let head = groups(#"<title[^>]*>([^<]{0,80})"#, in: page)?.first ?? ""
            Trace.note("карта, ссылка: " + ([url] + path).map { short($0.absoluteString) }.joined(separator: " → ")
                       + " · ответ \(code)" + (error.map { " · " + $0.localizedDescription } ?? "")
                       + " · страница \(page.utf8.count / 1024) КБ «\(head)»"
                       + (found != nil ? " — место найдено" : name != nil ? " — только название" : " — ничего"))
            let cut = (error as? URLError).map {
                [.notConnectedToInternet, .networkConnectionLost, .dataNotAllowed, .timedOut,
                 .cannotFindHost, .cannotConnectToHost, .dnsLookupFailed].contains($0.code) } ?? false
            DispatchQueue.main.async {
                offline = cut
                race.settle(found, name: name)
            }
        }.resume()
    }

    /// Запрос и браузер ищут разом (P1419): первое место — ответ; не нашли
    /// оба — поиск по названию, если оно встретилось. Только на главном
    /// потоке.
    private final class Race {
        private let done: (Found?) -> Void
        private let named: (String) -> Void
        private var over = false
        private var left = 2
        private var name: String?

        init(done: @escaping (Found?) -> Void, named: @escaping (String) -> Void) {
            self.done = done
            self.named = named
        }

        func settle(_ found: Found?, name n: String?) {
            guard !over else { return }
            name = name ?? n
            if var f = found {
                over = true
                if f.title == nil { f.title = name }
                MainActor.assumeIsolated { PageWalk.stop() }
                return done(f)
            }
            left -= 1
            guard left == 0 else { return }
            over = true
            if let name { named(name) } else { done(nil) }
        }
    }

    static let desktopAgent = "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 "
        + "(KHTML, like Gecko) Version/17.0 Safari/605.1.15"
    /// Согласие с куки Google («отказаться от лишнего»), чтобы не уводило
    /// на страницу согласия.
    static let consentSOCS = "CAESEwgDEgk0ODE3Nzk3MjQaAmVuIAEaBgiA_LyaBg"

    /// Адрес для следа: сервер и путь, у параметров — только имена.
    static func short(_ link: String) -> String {
        guard let c = URLComponents(string: link) else { return String(link.prefix(60)) }
        var out = (c.host ?? "") + String(c.path.prefix(90))
        let names = (c.queryItems ?? []).map(\.name)
        if !names.isEmpty { out += "?" + names.prefix(6).joined(separator: "&") }
        return out
    }

    /// Каждый адрес на пути короткой ссылки (P1412): нужное место бывает в
    /// середине пути, а в конце — страница согласия.
    private final class Hops: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
        private let lock = NSLock()
        private var hops: [URL] = []
        var seen: [URL] { lock.lock(); defer { lock.unlock() }; return hops }

        func urlSession(_ session: URLSession, task: URLSessionTask,
                        willPerformHTTPRedirection response: HTTPURLResponse,
                        newRequest request: URLRequest,
                        completionHandler: @escaping (URLRequest?) -> Void) {
            if let url = request.url { lock.lock(); hops.append(url); lock.unlock() }
            completionHandler(request)
        }
    }

    /// Числа на странице Google Карт (P1412): середина карты в данных
    /// страницы — `[[[масштаб,долгота,широта]` (долгота первой), картинка
    /// карты — `center=широта%2Cдолгота`; и прежние «latitude/longitude».
    static func fromPage(_ raw: String) -> Found? {
        let page = raw.replacingOccurrences(of: "%2C", with: ",")
            .replacingOccurrences(of: "%2c", with: ",")
            .replacingOccurrences(of: "\\u0026", with: "&")
            .replacingOccurrences(of: "&amp;", with: "&")
        if let g = groups(#"APP_INITIALIZATION_STATE=\[\[\[-?\d+(?:\.\d+)?,(-?\d{1,3}\.\d+),(-?\d{1,3}\.\d+)\]"#, in: page),
           g.count == 2, let at = coordinate(g[1], g[0]), !(at.latitude == 0 && at.longitude == 0) {
            return Found(title: nil, at: at)
        }
        return fromLink(page)
    }

    // MARK: - Мелочи

    private static func groups(_ pattern: String, in text: String) -> [String]? {
        guard let re = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive])
        else { return nil }
        let ns = text as NSString
        guard let m = re.firstMatch(in: text, range: NSRange(location: 0, length: ns.length))
        else { return nil }
        return (1..<m.numberOfRanges).map {
            let r = m.range(at: $0)
            return r.location == NSNotFound ? "" : ns.substring(with: r)
        }
    }

    private static func number(_ s: String) -> Double? {
        Double(s.replacingOccurrences(of: ",", with: "."))
    }

    private static func coordinate(_ a: String, _ b: String) -> CLLocationCoordinate2D? {
        guard let lat = number(a), let lon = number(b) else { return nil }
        return valid(lat, lon)
    }

    private static func valid(_ lat: Double, _ lon: Double) -> CLLocationCoordinate2D? {
        guard (-90...90).contains(lat), (-180...180).contains(lon) else { return nil }
        return CLLocationCoordinate2D(latitude: lat, longitude: lon)
    }
}
