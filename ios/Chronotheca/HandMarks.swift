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
/// Новый знак посреди строки не вставляется: между какими буквами он стоял,
/// по штрихам не узнать. В конце строки — вставляется, там место одно.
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

    /// Знаки строки слева направо. `line` — высота строки листа.
    static func find(_ strokes: [[HandInk.Dot]], line: Float) -> [Mark] {
        let drawn = strokes.filter { !$0.isEmpty }
        let boxes = drawn.map(Box.init)
        guard let left = boxes.map(\.minX).min(), let right = boxes.map(\.maxX).max(),
              right - left > line else { return [] }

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
        for b in boxes {
            guard let mid = middle(near: b.midX) else { continue }
            let low = b.midY - mid
            if max(b.w, b.h) < line * 0.18 {
                guard low > line * 0.08 else { continue }
                // Прямая палочка над точкой, не касаясь её, — «!».
                let stem = boxes.contains { s in
                    s.h > line * 0.4 && s.w < s.h * 0.6 && s.length < s.chord * 1.12
                        && s.maxY < b.minY - line * 0.04 && abs(s.footX - b.midX) < line * 0.3
                }
                found.append((b.midX, stem ? .bang : .dot))
            } else if b.h < line * 0.55, b.w < line * 0.4, b.h > b.w * 0.6,
                      b.length < b.chord * 1.4, low > line * 0.2 {
                found.append((b.midX, .comma))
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
        return marks.enumerated().map { i, m in
            Mark(kind: m.kind, at: (m.x - left) / (right - left),
                 last: i == marks.count - 1 && m.x > words - line * 0.3)
        }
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
