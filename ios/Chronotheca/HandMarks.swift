// periphery:ignore:all
import Foundation

/// Знаки препинания рукописи — по самим штрихам (P1433; автор, снимок iPad:
/// «расшифровка игнорирует точки и большие буквы, не разделяет
/// предложения»). Google читает слова хорошо, а точку, запятую и «!» скорее
/// угадывает по смыслу строки: точку писал запятой, «!» — знаком вопроса, и
/// следующее слово оставалось с маленькой буквы. Здесь видно, что нарисовано:
/// точка — крошечный штрих у низа строки, запятая — короткий хвостик вниз,
/// «!» — прямая палочка над точкой. Знак, который Google уже поставил рядом,
/// меняется на нарисованный; после конца предложения слово — с большой.
///
/// Знак, которого Google не увидел вовсе, посреди строки вставляется по
/// промежуткам между словами (`insert`, P1461); в конце строки — место одно
/// (`apply`).
///
/// Зовётся только на iPad (в симуляторе ML Kit нет) и из проверок.
enum HandMarks {
    enum Kind: Equatable {
        case dot, comma, bang
        /// Многоточие и прочее, что трогать не надо.
        case other
    }

    struct Mark: Equatable {
        var kind: Kind
        /// Место по ширине строки, 0…1.
        var at: Float
        /// Правее знака ничего не написано.
        var last = false
    }

    private struct Box {
        var minX = Float.infinity, maxX = -Float.infinity
        var minY = Float.infinity, maxY = -Float.infinity
        /// Длина пути и расстояние между его концами.
        var length: Float = 0, chord: Float = 0
        /// Где у штриха самый низ.
        var footX: Float = 0

        init(_ dots: [HandInk.Dot]) {
            for (i, d) in dots.enumerated() {
                minX = min(minX, d.x)
                maxX = max(maxX, d.x)
                minY = min(minY, d.y)
                if d.y > maxY {
                    maxY = d.y
                    footX = d.x
                }
                if i > 0 { length += hypot(d.x - dots[i - 1].x, d.y - dots[i - 1].y) }
            }
            if let a = dots.first, let b = dots.last { chord = hypot(b.x - a.x, b.y - a.y) }
        }

        var w: Float { maxX - minX }
        var h: Float { maxY - minY }
        var midX: Float { (minX + maxX) / 2 }
        var midY: Float { (minY + maxY) / 2 }
    }

    /// Высота букв (без хвостов и верхов) у почерка, по которому мерились
    /// размеры знаков, — доля высоты строки: рукопись автора, шесть строк.
    private static let usual: Float = 0.21

    /// Высота строки, какой она была бы при таких буквах (P1461): размеры
    /// знаков считаются от самих букв, а не от линейки листа, — мелкая
    /// запятая у пишущего мелко прежде сходила за точку. Высота букв —
    /// средняя по окошкам вдоль строки: наклон строки и редкие высокие
    /// буквы её не меняют.
    private static func scaled(_ drawn: [[HandInk.Dot]], _ boxes: [Box], line: Float) -> Float {
        var dots: [HandInk.Dot] = []
        for (i, b) in boxes.enumerated() where max(b.w, b.h) >= line * 0.12 { dots += drawn[i] }
        guard let from = dots.map(\.x).min(), let to = dots.map(\.x).max() else { return line }
        let wide = line * 0.6
        var tall: [Float] = []
        var x = from
        while x < to {
            let ys = dots.filter { $0.x >= x && $0.x < x + wide }.map(\.y).sorted()
            if ys.count >= 5 {
                let last = Float(ys.count - 1)
                tall.append(ys[Int((last * 0.85).rounded())] - ys[Int((last * 0.15).rounded())])
            }
            x += wide / 2
        }
        guard !tall.isEmpty else { return line }
        let letter = tall.sorted()[tall.count / 2]
        return line * min(max(letter / (usual * line), 0.4), 2.2)
    }

    /// Знаки строки слева направо. `line` — высота строки листа.
    static func find(_ strokes: [[HandInk.Dot]], line: Float) -> [Mark] {
        scan(strokes, line: line)?.marks.map(\.mark) ?? []
    }

    private struct Scan {
        var marks: [(mark: Mark, x: Float)]
        /// Штрихи слов — без знаков и палочек «!».
        var letters: [Box]
        /// Высота строки по размеру букв.
        var line: Float
    }

    private static func scan(_ strokes: [[HandInk.Dot]], line rule: Float) -> Scan? {
        let drawn = strokes.filter { !$0.isEmpty }
        let boxes = drawn.map(Box.init)
        guard let left = boxes.map(\.minX).min(), let right = boxes.map(\.maxX).max(),
              right - left > rule else { return nil }
        let line = scaled(drawn, boxes, line: rule)

        /// Середина букв возле `x`: строка бывает написана с наклоном.
        func middle(near x: Float) -> Float? {
            var ys: [Float] = []
            for (i, b) in boxes.enumerated() where max(b.w, b.h) >= line * 0.25 {
                guard b.maxX > x - line * 1.5, b.minX < x + line * 0.5 else { continue }
                ys += drawn[i].filter { $0.x > x - line * 1.5 && $0.x < x + line * 0.5 }.map(\.y)
            }
            guard !ys.isEmpty else { return nil }
            return ys.sorted()[ys.count / 2]
        }

        var found: [(x: Float, kind: Kind)] = []
        var signs = Set<Int>()
        for (i, b) in boxes.enumerated() {
            guard let mid = middle(near: b.midX) else { continue }
            let low = b.midY - mid
            if max(b.w, b.h) < line * 0.18 {
                guard low > line * 0.08 else { continue }
                // Прямая палочка над точкой, не касаясь её, — «!».
                let stem = boxes.firstIndex { s in
                    s.h > line * 0.4 && s.w < s.h * 0.6 && s.length < s.chord * 1.12
                        && s.maxY < b.minY - line * 0.04 && abs(s.footX - b.midX) < line * 0.3
                }
                found.append((b.midX, stem == nil ? .dot : .bang))
                signs.insert(i)
                if let stem { signs.insert(stem) }
            } else if b.h < line * 0.55, b.w < line * 0.4, b.h > b.w * 0.6,
                      b.length < b.chord * 1.4, low > line * 0.2 {
                found.append((b.midX, .comma))
                signs.insert(i)
            }
        }
        found.sort { $0.x < $1.x }
        // Точки рядом — многоточие.
        var marks: [(x: Float, end: Float, kind: Kind)] = []
        for f in found {
            if let p = marks.last, f.kind == .dot, p.kind == .dot || p.kind == .other,
               f.x - p.end < line * 0.5 {
                marks[marks.count - 1].end = f.x
                marks[marks.count - 1].kind = .other
            } else {
                marks.append((f.x, f.x, f.kind))
            }
        }
        // Правый край букв: знак правее него — последний.
        let words = boxes.filter { max($0.w, $0.h) >= line * 0.25 }.map(\.midX).max() ?? right
        let all = marks.enumerated().map { i, m in
            (mark: Mark(kind: m.kind, at: (m.x - left) / (right - left),
                        last: i == marks.count - 1 && m.x > words - line * 0.3), x: m.x)
        }
        return Scan(marks: all, letters: boxes.indices.filter { !signs.contains($0) }.map { boxes[$0] },
                    line: line)
    }

    /// Поставить точки, запятые и «!», которых Google не увидел, — после
    /// того слова, за которым они нарисованы (P1461). Прочитано N слов —
    /// значит, на листе N−1 самых широких промежутков и есть промежутки
    /// между словами. Только когда сходится всё: эти промежутки заметно шире
    /// остальных, слова на листе и в тексте схожей длины, а знаков выходит
    /// не больше, чем нарисовано. Иначе текст — как был.
    static func insert(_ strokes: [[HandInk.Dot]], line: Float, into text: String) -> String {
        guard let seen = scan(strokes, line: line), !seen.marks.isEmpty else { return text }
        var words = text.split(whereSeparator: \.isWhitespace).map(String.init)
        let n = words.count
        // Тире и прочее отдельным знаком — счёт слов не тот.
        guard n > 1, words.allSatisfy({ $0.contains { $0.isLetter || $0.isNumber } }) else { return text }
        // Куски письма слева направо; соприкоснулись по ширине — один.
        var parts: [(from: Float, to: Float)] = []
        for b in seen.letters.sorted(by: { $0.minX < $1.minX }) {
            if let last = parts.last, b.minX <= last.to {
                parts[parts.count - 1].to = max(last.to, b.maxX)
            } else {
                parts.append((b.minX, b.maxX))
            }
        }
        guard parts.count >= n else { return text }
        let gaps = (1..<parts.count).map { (wide: parts[$0].from - parts[$0 - 1].to, at: $0) }
            .sorted { $0.wide > $1.wide }
        let letter = usual * seen.line
        let least = gaps[n - 2].wide
        guard least > letter * 0.8, gaps.count < n || least > gaps[n - 1].wide * 1.5 else { return text }
        let cuts = [0] + gaps.prefix(n - 1).map(\.at).sorted() + [parts.count]
        let spans = (0..<n).map { (from: parts[cuts[$0]].from, to: parts[cuts[$0 + 1] - 1].to) }
        // Ширина на букву у всех слов схожа (у коротких — как придётся).
        let sizes = words.map { $0.filter { $0.isLetter || $0.isNumber }.count }
        let each = (0..<n).map { (spans[$0].to - spans[$0].from) / Float(sizes[$0]) }
        let usualWidth = each.sorted()[n / 2]
        guard (0..<n).allSatisfy({ sizes[$0] < 4 || (each[$0] > usualWidth * 0.4 && each[$0] < usualWidth * 2.5) })
        else { return text }
        var added = 0
        for m in seen.marks {
            let sign: String
            switch m.mark.kind {
            case .dot: sign = "."
            case .comma: sign = ","
            case .bang: sign = "!"
            case .other: continue
            }
            // У высокой «в» петля нависает над точкой, поэтому знак бывает и
            // левее края слова; в числе («3,5») он внутри слова.
            guard let k = (0..<(n - 1)).first(where: { k in
                let slack: Float = words[k].contains { $0.isNumber } ? 1.2 : 2.6
                return m.x > spans[k].to - letter * slack && m.x < spans[k + 1].from
            }), let end = words[k].last, end.isLetter || end.isNumber else { continue }
            words[k] += sign
            added += 1
        }
        guard added > 0, count(text) + added <= seen.marks.count else { return text }
        return words.joined(separator: " ")
    }

    /// Места знаков в прочитанной строке: где и можно ли менять. Знак между
    /// цифрами («3,5», «10.30») не знак препинания; несколько подряд и «:»,
    /// «;», «…» занимают место, но не меняются.
    private static func signs(_ c: [Character]) -> [(at: Int, open: Bool)] {
        let all: Set<Character> = [".", ",", "!", "?", ":", ";", "…"]
        var out: [(at: Int, open: Bool)] = []
        var i = 0
        while i < c.count {
            guard all.contains(c[i]) else {
                i += 1
                continue
            }
            var j = i
            while j + 1 < c.count, all.contains(c[j + 1]) { j += 1 }
            let digits = i > 0 && j + 1 < c.count && c[i - 1].isNumber && c[j + 1].isNumber
            if !digits { out.append((i, i == j && ![":", ";", "…"].contains(c[i]))) }
            i = j + 1
        }
        return out
    }

    /// Сколько знаков в прочитанном — для выбора догадки (`HandWords.choose`).
    static func count(_ text: String) -> Int { signs(Array(text)).count }

    /// Прочитанная строка с нарисованными знаками. `fresh` — строка
    /// начинает предложение.
    static func apply(_ marks: [Mark], to text: String, fresh: Bool) -> String {
        var c = Array(text)
        let places = signs(c)
        func put(_ m: Mark, _ i: Int) {
            switch (m.kind, c[i]) {
            case (.bang, "."), (.bang, ","), (.bang, "?"): c[i] = "!"
            case (.dot, ","): c[i] = "."
            case (.comma, "."): c[i] = ","
            default: break
            }
        }
        func way(_ m: Mark, _ i: Int) -> Float {
            abs(m.at - (Float(i) + 0.5) / Float(max(c.count, 1)))
        }
        // Знаков столько же — по порядку; иначе — только ближайшие.
        if marks.count == places.count {
            for (m, p) in zip(marks, places) where p.open && way(m, p.at) < 0.25 { put(m, p.at) }
        } else {
            var taken = Set<Int>()
            for m in marks {
                guard let p = places.filter({ !taken.contains($0.at) })
                    .min(by: { way(m, $0.at) < way(m, $1.at) }), way(m, p.at) < 0.08 else { continue }
                taken.insert(p.at)
                if p.open { put(m, p.at) }
            }
        }
        // Знак в самом конце строки Google не увидел вовсе.
        if let m = marks.last, m.last, let end = c.last, end.isLetter || end.isNumber {
            switch m.kind {
            case .dot: c.append(".")
            case .comma: c.append(",")
            case .bang: c.append("!")
            case .other: break
            }
        }
        return capitals(c, fresh: fresh)
    }

    /// Сокращения: точка после них предложения не кончает.
    private static let short: Set<String> = [
        "т", "д", "п", "е", "к", "г", "гг", "в", "вв", "н", "э", "ул", "др", "пр", "см", "стр",
        "руб", "коп", "тыс", "мин", "сек", "им", "кв", "эт", "тел", "mr", "mrs", "ms", "dr", "st", "vs", "etc",
    ]

    /// Большая буква — в начале предложения.
    private static func capitals(_ text: [Character], fresh: Bool) -> String {
        var c = text
        func lift(_ i: Int) {
            let up = String(c[i]).uppercased()
            if up.count == 1, let one = up.first { c[i] = one }
        }
        if fresh, let i = c.firstIndex(where: { !$0.isWhitespace && !["«", "\"", "("].contains($0) }),
           c[i].isLowercase { lift(i) }
        for i in c.indices where [".", "!", "?"].contains(c[i]) {
            // Многоточие предложения не кончает.
            if i > 0, c[i] == ".", c[i - 1] == "." { continue }
            var j = i + 1
            while j < c.count, c[j].isWhitespace { j += 1 }
            guard j > i + 1, j < c.count, c[j].isLowercase else { continue }
            if c[i] == "." {
                var k = i
                while k > 0, c[k - 1].isLetter { k -= 1 }
                if short.contains(String(c[k..<i]).lowercased()) { continue }
            }
            lift(j)
        }
        return String(c)
    }

    /// Предложение кончено (или ещё ничего не написано).
    static func ended(_ text: String) -> Bool {
        guard let last = text.last(where: { !$0.isWhitespace && !["»", "\"", ")"].contains($0) }) else { return true }
        return [".", "!", "?"].contains(last)
    }
}
