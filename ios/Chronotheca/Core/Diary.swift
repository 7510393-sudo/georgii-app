import Foundation

/// Тело записи дневника: ответы «Как прошло?» и свободный текст.
///
/// Ответы лежат в том же файле, над текстом, под заголовком — так их видно
/// и в обычном текстовом редакторе, без приложения. Привязаны они к названию
/// дела, а не к его номеру: переставили дела местами — ответы остались при
/// своих делах.
///
/// Всё, что не разобрано, остаётся текстом и возвращается в файл как есть.
struct Diary: Equatable {

    /// Заголовок ответов в файле — английский (P353).
    static let heading = "## How did it go?"

    /// Название дела → ответ.
    var answers: [String: String] = [:]
    var text: String = ""

    /// Фотографии дня — ссылки из записи на файлы в папке «Фотографии».
    ///
    /// В файле каждая стоит своей строкой в конце записи, обычной ссылкой
    /// разметки: `![](../../Фотографии/2026/2026-09-24_08.15.30.jpg)`. Её
    /// понимает любой редактор разметки — Obsidian покажет саму фотографию.
    /// Вложения в конце записи — рядом внизу страницы, над погодой, по
    /// четыре в ряд (P665, как в Diarium, но все видны сразу): при чтении
    /// они уходят из текста сюда, при записи ложатся обратно в конец записи
    /// после пустой строки рядами по четыре. Отменяет «часть текста» P615.
    var photos: [String] = []

    init(answers: [String: String] = [:], text: String = "", photos: [String] = []) {
        self.answers = answers
        self.text = text
        self.photos = photos
    }

    /// Разобрать тело записи.
    ///
    /// `known` — настоящие названия дел этого дня. Без них строку приходится
    /// делить по двоеточию наугад, а двоеточие бывает и в названии дела
    /// («Позвонить в 10:00»), и в ответе («сделал в 10:30»). Со списком дел
    /// гадать не нужно: название узнаётся целиком (решение P155).
    init(body: String, known: [String] = []) {
        var lines = body.components(separatedBy: .newlines)

        // Заголовок ищем только в самом начале: ниже по тексту такая же
        // строка — часть записи человека, и трогать её нельзя.
        var i = 0
        while i < lines.count, lines[i].trimmingCharacters(in: .whitespaces).isEmpty { i += 1 }
        guard i < lines.count,
              lines[i].trimmingCharacters(in: .whitespaces) == Diary.heading else {
            (text, photos) = Diary.splitTail(body.trimmingCharacters(in: .newlines))
            return
        }

        lines.removeFirst(i + 1)
        while let line = lines.first {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.isEmpty { lines.removeFirst(); continue }
            guard trimmed.hasPrefix("- ") else { break }
            let rest = String(trimmed.dropFirst(2))

            // Сначала ищем настоящее название дела. Нашлось — делим по нему,
            // и никакие двоеточия внутри не мешают.
            if let task = known.first(where: { !$0.isEmpty && rest.hasPrefix($0 + ":") }) {
                answers[task] = String(rest.dropFirst(task.count + 1))
                    .trimmingCharacters(in: .whitespaces)
                lines.removeFirst()
                continue
            }

            // Не нашлось — делим по первому двоеточию: название стоит первым,
            // и всё, что за ним, принадлежит ответу.
            guard let colon = rest.firstIndex(of: ":") else { break }
            let task = String(rest[..<colon]).trimmingCharacters(in: .whitespaces)
            let answer = String(rest[rest.index(after: colon)...])
                .trimmingCharacters(in: .whitespaces)
            if !task.isEmpty { answers[task] = answer }
            lines.removeFirst()
        }
        (text, photos) = Diary.splitTail(lines.joined(separator: "\n").trimmingCharacters(in: .newlines))
    }

    /// Вложения, которыми кончается запись (строки только из вложений,
    /// пустые между ними не в счёт), — отдельно от текста (P665). Стоящие
    /// сразу под текстом, без пустой строки, — его часть (P1463): их
    /// перенёс туда человек. Нижний ряд — после пустой строки.
    static func splitTail(_ text: String) -> (String, [String]) {
        var lines = text.components(separatedBy: "\n")
        var tail: [[String]] = []
        var cut = lines.count
        var k = lines.count - 1
        while k >= 0 {
            let line = lines[k]
            if line.trimmingCharacters(in: .whitespaces).isEmpty { k -= 1; continue }
            let row = objects(in: line).map(\.link)
            let one = row.isEmpty ? (picture(in: line).map { [$0] } ?? []) : row
            guard !one.isEmpty else { break }
            tail.insert(one, at: 0)
            cut = k
            k -= 1
        }
        if k >= 0, cut == k + 1 {
            while !tail.isEmpty, cut < lines.count,
                  !lines[cut].trimmingCharacters(in: .whitespaces).isEmpty {
                tail.removeFirst()
                cut += 1
            }
        }
        guard !tail.isEmpty else { return (text, []) }
        lines.removeSubrange(cut...)
        let rest = lines.joined(separator: "\n").trimmingCharacters(in: .newlines)
        return (rest, tail.flatMap { $0 })
    }

    /// Вложения в конце текста — вплотную под последней его строкой (P1463).
    /// Перенесли на пустую строку ниже — в файле это не отличить от нижнего
    /// ряда, и при следующем открытии вложение уходило бы вниз. Нет таких
    /// вложений или стоят вплотную — текст как есть.
    static func tucked(_ text: String) -> String {
        let lines = text.components(separatedBy: "\n")
        var tail: [String] = []
        var gap = false
        var k = lines.count - 1
        while k >= 0 {
            let line = lines[k]
            if line.trimmingCharacters(in: .whitespaces).isEmpty {
                if !tail.isEmpty { gap = true }
            } else if !objects(in: line).isEmpty || picture(in: line) != nil {
                tail.insert(line, at: 0)
            } else {
                break
            }
            k -= 1
        }
        guard k >= 0, gap else { return text }
        return (lines[...k] + tail).joined(separator: "\n")
    }

    private static let pictureLine = try! NSRegularExpression(
        pattern: #"^\s*(!?)\[[^\]]*\]\((.+)\)\s*$"#)

    /// Один снимок где угодно в строке: `![](путь)` или `![](<путь с пробелом>)`.
    private static let onePicture = try! NSRegularExpression(
        pattern: #"!\[[^\]]*\]\((<[^>]*>|[^)\s]+)\)"#)

    /// Снимки, стоящие в строке рядом — `![](a) ![](b)`, — если в строке
    /// нет ничего, кроме них и пробелов (P348). Пусто — строка не такая.
    /// Строку с одним снимком разбирает и `picture(in:)`; эта — для ряда.
    static func pictures(in line: String) -> [(range: NSRange, link: String)] {
        let ns = line as NSString
        guard line.contains("![") else { return [] }
        var found: [(range: NSRange, link: String)] = []
        for m in onePicture.matches(in: line, range: NSRange(location: 0, length: ns.length)) {
            var link = ns.substring(with: m.range(at: 1))
            if link.hasPrefix("<"), link.hasSuffix(">") {
                link = String(link.dropFirst().dropLast())
            }
            guard !link.contains("://"), !link.hasPrefix("geo:") else { return [] }
            found.append((range: m.range, link: link))
        }
        guard !found.isEmpty else { return [] }
        let rest = NSMutableString(string: line)
        for piece in found.reversed() { rest.replaceCharacters(in: piece.range, with: "") }
        guard (rest as String).trimmingCharacters(in: .whitespaces).isEmpty else { return [] }
        return found
    }

    /// Ответ словами — для PDF и «Поделиться»: без снимков, голос и файлы —
    /// названием, точки — без координат.
    static func worded(_ text: String) -> String {
        var out = text
        for piece in anywhere(in: text).reversed() {
            out = (out as NSString).replacingCharacters(in: piece.range, with: "")
        }
        return Geo.stripped(out)
            .replacingOccurrences(of: #"\[([^\]\n]*)\]\((<[^>\n]+>|[^)\s]+)\)"#, with: "[$1]",
                                  options: .regularExpression)
            .replacingOccurrences(of: #"\s{2,}"#, with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespaces)
    }

    /// Снимки где угодно в тексте — и посреди фразы (P357). Сюда снимок
    /// мог попасть при переносе; показывать его буквами нельзя, и вернуть
    /// его в полоску нужно уметь, где бы он ни стоял.
    static func anywhere(in text: String) -> [(range: NSRange, link: String)] {
        guard text.contains("![") else { return [] }
        let ns = text as NSString
        return onePicture.matches(in: text, range: NSRange(location: 0, length: ns.length))
            .compactMap { m -> (range: NSRange, link: String)? in
                var link = ns.substring(with: m.range(at: 1))
                if link.hasPrefix("<"), link.hasSuffix(">") {
                    link = String(link.dropFirst().dropLast())
                }
                guard !link.contains("://"), !link.hasPrefix("geo:") else { return nil }
                return (range: m.range, link: link)
            }
    }

    /// Все вложения строки: одно — как прежде, или ряд снимков (P348).
    static func links(in line: String) -> [String] {
        if let one = picture(in: line) { return [one] }
        let row = pictures(in: line).map(\.link)
        if !row.isEmpty { return row }
        // Ряд вперемешку с голосом, файлами и точками (P560): файлы ряда.
        return objects(in: line).filter { $0.point == nil }.map(\.link)
    }

    /// Ссылка на вложение, если строка — только она и ничего больше:
    /// `![](снимок.jpg)` или `[голос](голос.m4a)`.
    ///
    /// Ссылка посреди фразы — часть того, что человек написал, и вложением
    /// не считается. Ссылка на сайт — тоже: вложение лежит в папке
    /// (P200, P209).
    static func picture(in line: String) -> String? {
        let ns = line as NSString
        guard let m = pictureLine.firstMatch(in: line, range: NSRange(location: 0, length: ns.length))
        else { return nil }
        var link = ns.substring(with: m.range(at: 2))
        if link.hasPrefix("<"), link.hasSuffix(">") {
            link = String(link.dropFirst().dropLast())
        }
        // Точка на карте `[Дом](geo:…)` — тоже не вложение: у неё нет
        // файла, она остаётся в тексте кнопкой (P213). Несколько снимков
        // в одной строке — не один снимок со странным именем, а ряд
        // (`pictures(in:)`, P348).
        guard !link.contains("://"), !link.hasPrefix("geo:"), !link.contains("](")
        else { return nil }
        return link
    }

    /// Ответ «Как прошло?» с вложением в конце — через пробел, в ту же
    /// строку: в файле ответ — одна строка (P172, P407).
    static func adding(_ piece: String, to answer: String) -> String {
        let body = answer.trimmingCharacters(in: .whitespaces)
        return body.isEmpty ? piece : body + " " + piece
    }

    /// Какого рода вложение — по расширению файла.
    enum Kind { case photo, video, audio, file }

    static func kind(of link: String) -> Kind {
        switch (link as NSString).pathExtension.lowercased() {
        case "jpg", "jpeg", "png", "heic", "heif", "gif", "webp": return .photo
        case "mov", "mp4", "m4v", "3gp": return .video
        case "m4a", "mp3", "wav", "aac", "caf", "aiff": return .audio
        default: return .file
        }
    }

    /// Строка-вложение для файла. Снимок — картинкой `![](…)`, остальное —
    /// ссылкой с именем файла `[имя](…)`: так их показывают редакторы
    /// разметки. Путь с пробелом берётся в угловые скобки.
    /// Точка на карте своей строкой — `[Дом](geo:…)` или `geo:…` и больше
    /// ничего. В ленте она хранится этой строкой (P588).
    static func point(in line: String) -> String? {
        let t = line.trimmingCharacters(in: .whitespaces)
        let found = objects(in: t)
        guard found.count == 1, found[0].point != nil else { return nil }
        return t
    }

    /// Ссылка ленты — точка, а не файл.
    static func isPoint(_ link: String) -> Bool { link.contains("geo:") }

    /// Вложение ленты: файл — его путь, точка — её строка (P588).
    static func stripItem(in line: String) -> String? { picture(in: line) ?? point(in: line) }

    static func line(_ link: String) -> String {
        // Точка в ленте хранится своей строкой целиком (P588).
        if isPoint(link) { return link }
        let path = link.contains(" ") ? "<\(link)>" : link
        if kind(of: link) == .photo { return "![](\(path))" }
        let name = ((link as NSString).lastPathComponent as NSString).deletingPathExtension
        return "[\(name)](\(path))"
    }

    /// Собрать обратно. Порядок ответов задаётся списком дел, чтобы файл не
    /// перетасовывался при каждой записи.
    ///
    /// Ответы, у которых дела в списке не нашлось, **не выбрасываются**, а
    /// дописываются следом. Раньше выбрасывались — и человек терял
    /// написанное, стоило переименовать дело или удалить его. Написанное
    /// человеком не исчезает оттого, что приложению неудобно (решение P155).
    func body(order: [String]) -> String {
        let written = answers.filter { !$0.value.isEmpty }.keys
        let kept = order.filter { (answers[$0] ?? "").isEmpty == false }
            + written.filter { !order.contains($0) }.sorted()
        var out = ""
        if !kept.isEmpty {
            out += Diary.heading + "\n\n"
            for task in kept { out += "- \(task): \(answers[task] ?? "")\n" }
            out += "\n"
        }
        out += Diary.tucked(text)
        if !photos.isEmpty {
            if !out.trimmingCharacters(in: .newlines).isEmpty { out += "\n\n" }
            // Рядами по четыре, как они стоят на экране (P665).
            out += stride(from: 0, to: photos.count, by: 4).map { start in
                photos[start..<min(start + 4, photos.count)].map(Diary.line).joined(separator: " ")
            }.joined(separator: "\n")
        }
        return out.trimmingCharacters(in: .newlines)
    }
}
