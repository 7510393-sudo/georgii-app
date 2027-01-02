import Foundation

/// Что ищут (P1478): слова по отдельности, в любом порядке, без разницы
/// между «café» и «cafe», «ё» и «е», прямым и кривым апострофом.
struct Needle {
    let words: [String]

    init(_ query: String) {
        words = Needle.plain(query).split(whereSeparator: \.isWhitespace).map(String.init)
    }

    var isEmpty: Bool { words.isEmpty }

    /// Все слова нашлись — хоть каждое в своей строке.
    func all(in texts: [String]) -> Bool {
        guard !isEmpty else { return false }
        let texts = texts.map(Needle.kept)
        return words.allSatisfy { word in texts.contains { $0.contains(word) } }
    }

    /// Нашлось хотя бы одно слово.
    func any(in text: String) -> Bool {
        let text = Needle.plain(text)
        return words.contains { text.contains($0) }
    }

    static func plain(_ s: String) -> String {
        var t = s.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: nil)
        for (a, b) in [("’", "'"), ("‘", "'"), ("ʼ", "'"), ("`", "'"), ("–", "-"), ("—", "-")] where t.contains(a) {
            t = t.replacingOccurrences(of: a, with: b)
        }
        return t
    }

    /// Упрощённый текст помнится: на каждую букву запроса ищут во всём
    /// архиве, а записи те же.
    private static let memory: NSCache<NSString, NSString> = {
        let c = NSCache<NSString, NSString>()
        c.totalCostLimit = 30_000_000
        return c
    }()

    private static func kept(_ s: String) -> String {
        let key = s as NSString
        if let hit = memory.object(forKey: key) { return hit as String }
        let made = plain(s)
        memory.setObject(made as NSString, forKey: key, cost: key.length * 4)
        return made
    }
}
