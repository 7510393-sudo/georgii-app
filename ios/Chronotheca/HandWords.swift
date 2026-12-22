import Foundation
import UIKit

/// Слова для расшифровки рукописи (P1415, автор: «сделай первый вариант, и
/// второй, и третий»):
///
/// 1. **Лучшая из догадок.** Google на строку отдаёт несколько вариантов;
///    берётся тот, где больше настоящих слов, — по словарю iPad
///    (`UITextChecker`). Равные — по порядку Google.
/// 2. **Свои слова.** Слова из записей человека (опись архива) — имена,
///    места, «Айпад» — весят чуть больше словарных. Считаются на iPad,
///    никуда не уходят.
/// 3. **Свои исправления.** Расшифровка запоминается; когда человек потом
///    правит в записи одно-два прочитанных слова на одно своё, замена
///    запоминается и дальше делается сама.
///
/// Всё — только в памяти приложения и в его настройках (`UserDefaults`),
/// в папку архива ничего не пишется.
@MainActor
enum HandWords {

    // MARK: - Свои слова

    /// Слова записей, строчными.
    private static var own: Set<String> = []
    /// По какой правке описи собраны.
    private static var builtFrom = -1

    /// Собрать слова записей, если опись менялась. Сбор — не на главной
    /// очереди: архив за десять лет — это тысячи дней.
    static func learn(_ archive: Archive) {
        guard archive.revision != builtFrom else { return }
        builtFrom = archive.revision
        let texts = archive.days.values.map { day in
            ([day.title, day.text] + day.tasks.map(\.text) + Array(day.answers.values))
                .joined(separator: "\n")
        }
        Task.detached(priority: .utility) {
            var found = Set<String>()
            for text in texts {
                for w in HandWords.split(text) where w.count >= 2 {
                    found.insert(w.lowercased())
                }
            }
            let done = found
            await MainActor.run { HandWords.own = done }
        }
    }

    /// Слова текста — только буквы, без знаков.
    nonisolated static func split(_ text: String) -> [String] {
        text.components(separatedBy: CharacterSet.letters.inverted).filter { !$0.isEmpty }
    }

    // MARK: - Лучшая догадка

    /// Из вариантов Google — с наибольшей долей настоящих слов; свои
    /// исправления — до подсчёта.
    /// Зовётся только на iPad: в симуляторе ML Kit нет.
    // periphery:ignore
    static func choose(_ texts: [String], marks: Int) -> String? {
        var best: String?
        var top = -1.0
        for text in texts.prefix(6) {
            let mended = mend(text)
            // Слова решают; при равных — та, где знаков столько же, сколько
            // нарисовано (P1433).
            let s = score(mended) - 0.01 * Double(min(abs(HandMarks.count(mended) - marks), 5))
            if s > top + 0.0001 {
                best = mended
                top = s
            }
        }
        return best
    }

    /// Доля настоящих слов: свои — чуть дороже словарных.
    static func score(_ text: String) -> Double {
        let words = split(text)
        guard !words.isEmpty else { return 0 }
        let mine = fixed
        var known = 0.0
        for w in words {
            if own.contains(w.lowercased()) || mine.contains(w.lowercased()) {
                known += 1.1
            } else if spelled(w) {
                known += 1
            }
        }
        return known / Double(words.count)
    }

    private static let checker = UITextChecker()
    private static var spelledCache: [String: Bool] = [:]
    private static let ru = UITextChecker.availableLanguages.first { $0.hasPrefix("ru") }
    private static let en = UITextChecker.availableLanguages.first { $0.hasPrefix("en") }

    /// Слово есть в словаре iPad. Словаря языка нет — «не знаю», то есть нет.
    private static func spelled(_ word: String) -> Bool {
        if let known = spelledCache[word] { return known }
        let cyrillic = word.unicodeScalars.contains { (0x0400...0x04FF).contains($0.value) }
        var ok = false
        if let lang = cyrillic ? ru : en {
            let r = checker.rangeOfMisspelledWord(
                in: word, range: NSRange(location: 0, length: (word as NSString).length),
                startingAt: 0, wrap: false, language: lang)
            ok = r.location == NSNotFound
        }
        if spelledCache.count > 5000 { spelledCache.removeAll() }
        spelledCache[word] = ok
        return ok
    }

    // MARK: - Свои исправления

    private static let fixesKey = "pen.fixes"
    private static let heardKey = "pen.heard"

    /// Прочитанное (одно-два слова, строчными) → как поправил человек.
    private static var fixes: [String: String] {
        get { UserDefaults.standard.dictionary(forKey: fixesKey) as? [String: String] ?? [:] }
        set { UserDefaults.standard.set(newValue, forKey: fixesKey) }
    }

    /// Слова, которыми человек поправлял расшифровку.
    private static var fixed: Set<String> { Set(fixes.values) }

    /// Поставить свои замены. Заглавная в начале прочитанного — остаётся.
    static func mend(_ text: String) -> String {
        let all = fixes
        guard !all.isEmpty else { return text }
        var out = text
        for key in all.keys.sorted(by: { $0.count > $1.count }) {
            guard let value = all[key] else { continue }
            let body = key.split(separator: " ")
                .map { NSRegularExpression.escapedPattern(for: String($0)) }
                .joined(separator: "\\s+")
            guard let re = try? NSRegularExpression(pattern: "(?<!\\p{L})" + body + "(?!\\p{L})",
                                                    options: [.caseInsensitive]) else { continue }
            let ns = out as NSString
            let found = re.matches(in: out, range: NSRange(location: 0, length: ns.length))
            for m in found.reversed() {
                let was = ns.substring(with: m.range)
                let upper = was.first.map { $0.isUppercase } ?? false
                let put = upper ? value.prefix(1).uppercased() + value.dropFirst() : value
                out = (out as NSString).replacingCharacters(in: m.range, with: put)
            }
        }
        return out
    }

    /// Запомнить расшифровку дня — по ней потом видно, что человек поправил.
    static func heard(_ text: String, day: Date) {
        var all = UserDefaults.standard.dictionary(forKey: heardKey) as? [String: [String]] ?? [:]
        let stamp = Vault.stamp(day)
        all[stamp, default: []].append(text)
        all[stamp] = Array(all[stamp, default: []].suffix(20))
        // Только последние семь дней с рукописью.
        for old in all.keys.sorted().dropLast(7) { all[old] = nil }
        UserDefaults.standard.set(all, forKey: heardKey)
    }

    /// Сверить запомненные расшифровки дня с записью: слово (или два),
    /// которое стоит между теми же совпавшими словами, что и прежде, но
    /// заменено одним другим, — исправление.
    static func study(_ diary: String, day: Date) {
        let all = UserDefaults.standard.dictionary(forKey: heardKey) as? [String: [String]] ?? [:]
        guard let texts = all[Vault.stamp(day)], !texts.isEmpty else { return }
        let d = split(diary)
        guard !d.isEmpty else { return }
        var learned = fixes
        for text in texts {
            // Заменено настоящее слово — это правка мысли, а не ошибка
            // чтения: такое не запоминается.
            for (wrong, right) in pairs(split(text), d)
            where learned[wrong] != right && !split(wrong).allSatisfy(spelled) {
                learned[wrong] = right
            }
        }
        if learned.count > 500 {
            learned = Dictionary(uniqueKeysWithValues: Array(learned).suffix(500).map { ($0.key, $0.value) })
        }
        if learned != fixes { fixes = learned }
    }

    /// Замены между прочитанным `r` и записью `d` по общей части слов.
    nonisolated static func pairs(_ r: [String], _ d: [String]) -> [(String, String)] {
        let n = r.count, m = d.count
        guard n > 0, m > 0, n * m <= 2_000_000 else { return [] }
        let rl = r.map { $0.lowercased() }, dl = d.map { $0.lowercased() }
        // Наибольшая общая часть — с конца, чтобы идти от начала.
        var t = Array(repeating: Array(repeating: 0, count: m + 1), count: n + 1)
        for i in stride(from: n - 1, through: 0, by: -1) {
            for j in stride(from: m - 1, through: 0, by: -1) {
                t[i][j] = rl[i] == dl[j] ? t[i + 1][j + 1] + 1 : max(t[i + 1][j], t[i][j + 1])
            }
        }
        var anchors: [(Int, Int)] = []
        var i = 0, j = 0
        while i < n && j < m {
            if rl[i] == dl[j] {
                anchors.append((i, j))
                i += 1
                j += 1
            } else if t[i + 1][j] >= t[i][j + 1] {
                i += 1
            } else {
                j += 1
            }
        }
        // Мало общего — это уже не та расшифровка.
        guard anchors.count >= 3 else { return [] }
        var out: [(String, String)] = []
        func take(_ ra: Range<Int>, _ da: Range<Int>) {
            guard (1...2).contains(ra.count), da.count == 1 else { return }
            let wrong = ra.map { rl[$0] }.joined(separator: " ")
            let right = dl[da.lowerBound]
            guard wrong != right, right.count >= 2 else { return }
            out.append((wrong, right))
        }
        for k in 1..<anchors.count {
            let (a, b) = anchors[k - 1], (c, e) = anchors[k]
            take((a + 1)..<c, (b + 1)..<e)
        }
        // Хвост: конец расшифровки поправили, и после последнего общего
        // слова в записи ровно одно слово — оно и есть поправка. Дописано
        // больше — не угадать, что поправлено, а что новое.
        if let last = anchors.last, last.0 + 1 < n, m - last.1 - 1 == 1 {
            take((last.0 + 1)..<n, (last.1 + 1)..<m)
        }
        return out
    }
}
