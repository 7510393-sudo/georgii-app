import Foundation

/// Прочитанные строки рукописи и их место в записи (P1460; автор, снимок
/// iPad: дописанная позже «1» в «491» встала отдельной строкой, а
/// продолжение той же строки — с новой). Прежде читались только новые
/// штрихи, и прочитанное всегда вставало в конец записи с новой строки.
///
/// Теперь о каждой прочитанной строке помнится, из каких штрихов она и как
/// прочитана. Дописали в неё — читается вся заново и встаёт на место
/// прежнего текста, но только если тот стоит в записи нетронутым и один раз:
/// поправленное человеком не переписывается никогда.
enum HandLines {
    /// Прочитанная строка: метки её штрихов и текст, как он лёг в запись.
    struct Known: Codable, Equatable {
        var seeds: [UInt32]
        var text: String
    }

    enum Step: Equatable {
        /// Прочитать всю строку заново и поставить на место этого текста.
        case again(String)
        /// Продолжение строки, которую поправили: через пробел в конец.
        case more
        /// Новая строка.
        case new
    }

    struct Job {
        var step: Step
        var ask: HandInk.Ask
    }

    /// Что делать с каждой строкой, где есть непрочитанные штрихи. `drawn` —
    /// метки всех штрихов листа: стёртые в счёт не идут.
    static func plan(_ rows: [HandInk.Row], read: Set<UInt32>, known: [Known],
                     drawn: Set<UInt32>, diary: String) -> [Job] {
        rows.compactMap { row -> Job? in
            let old = Set(row.seeds.filter { read.contains($0) })
            let part = row.only { !read.contains($0) }
            guard !part.strokes.isEmpty else { return nil }
            guard !old.isEmpty else { return Job(step: .new, ask: .init(row: row)) }
            let hits = known.filter { !old.isDisjoint(with: $0.seeds) }
            let seeds = Set(hits.flatMap(\.seeds))
            let was = hits.map(\.text).joined(separator: " ")
            // Прочитанное — ровно эта строка, ни штрихом больше или меньше:
            // иначе замена потеряла бы или повторила слова.
            if !hits.isEmpty, old.isSubset(of: seeds),
               seeds.intersection(drawn).isSubset(of: Set(row.seeds)),
               let at = once(was, in: diary) {
                let head = String(diary[..<at.lowerBound])
                let tail = diary[at.upperBound...].allSatisfy(\.isWhitespace)
                return Job(step: .again(was),
                           ask: .init(row: row, before: head, ends: tail,
                                      capital: was.first?.isUppercase ?? false))
            }
            let right = row.right { old.contains($0) }
            let left = part.left
            if left > right - Pen.line * 0.3, hits.contains(where: { closes($0.text, diary) }) {
                return Job(step: .more, ask: .init(row: part))
            }
            return Job(step: .new, ask: .init(row: part))
        }
    }

    struct Outcome {
        var diary: String
        var known: [Known]
        /// Штрихи, чья строка за это время изменилась в записи: их прочтут
        /// в следующий раз.
        var left: Set<UInt32> = []
        /// Конец записи изменился — страница доезжает до него.
        var grew = false
    }

    /// Положить прочитанное в запись. `said` — по порядку `jobs`, пустое —
    /// не прочлось. `stamp` — отметка времени для новой строки, если пора.
    static func write(_ jobs: [Job], said: [String], diary: String, known: [Known],
                      stamp: () -> String?) -> Outcome {
        var out = Outcome(diary: diary, known: known)
        // Конец записи — рукопись, которую сейчас и продолжают.
        var going = false
        for (job, text) in zip(jobs, said) {
            let row = job.ask.row
            if case .again(let was) = job.step {
                guard !text.isEmpty else { continue }
                guard let at = once(was, in: out.diary) else {
                    out.left.formUnion(row.seeds)
                    continue
                }
                let ends = out.diary[at.upperBound...].allSatisfy(\.isWhitespace)
                out.diary.replaceSubrange(at, with: text)
                let mine = Set(row.seeds)
                out.known.removeAll { !mine.isDisjoint(with: $0.seeds) }
                out.known.append(Known(seeds: row.seeds, text: text))
                if ends {
                    going = true
                    out.grew = true
                }
                continue
            }
            guard !text.isEmpty else { continue }
            if out.diary.allSatisfy(\.isWhitespace) {
                out.diary = (stamp() ?? "") + text
            } else if going || job.step == .more {
                let time = going && job.step == .more ? nil : stamp()
                while out.diary.last?.isWhitespace == true { out.diary.removeLast() }
                let turn = time != nil || (job.step == .new && row.paragraph)
                out.diary += (turn ? "\n" : " ") + (time ?? "") + text
            } else {
                out.diary += (out.diary.hasSuffix("\n") ? "" : "\n") + (stamp() ?? "") + text
            }
            out.known.append(Known(seeds: row.seeds, text: text))
            going = true
            out.grew = true
        }
        return out
    }

    /// Где стоит текст, если стоит ровно один раз и целыми словами.
    static func once(_ text: String, in diary: String) -> Range<String.Index>? {
        guard !text.isEmpty, let at = diary.range(of: text, options: .literal) else { return nil }
        let next = diary.index(after: at.lowerBound)
        guard diary.range(of: text, options: .literal, range: next..<diary.endIndex) == nil else { return nil }
        func word(_ c: Character) -> Bool { c.isLetter || c.isNumber }
        if at.lowerBound > diary.startIndex, let a = text.first, word(a),
           word(diary[diary.index(before: at.lowerBound)]) { return nil }
        if at.upperBound < diary.endIndex, let b = text.last, word(b), word(diary[at.upperBound]) { return nil }
        return at
    }

    /// Запись кончается двумя последними словами строки: в начале её
    /// поправили, а конец прежний.
    private static func closes(_ text: String, _ diary: String) -> Bool {
        let words = text.split(whereSeparator: \.isWhitespace).suffix(2)
        guard !words.isEmpty else { return false }
        return Array(diary.split(whereSeparator: \.isWhitespace).suffix(words.count)) == Array(words)
    }

    // MARK: - Память

    private static let key = "pen.lines"

    static func load(_ date: Date) -> [Known] {
        let all = UserDefaults.standard.dictionary(forKey: key) as? [String: Data] ?? [:]
        guard let data = all[name(date)] else { return [] }
        return (try? JSONDecoder().decode([Known].self, from: data)) ?? []
    }

    /// Помнятся только последние семь дней с рукописью, как и у
    /// исправлений (`HandWords.heard`).
    static func keep(_ lines: [Known], for date: Date) {
        var all = UserDefaults.standard.dictionary(forKey: key) as? [String: Data] ?? [:]
        all[name(date)] = lines.isEmpty ? nil : try? JSONEncoder().encode(lines)
        for old in all.keys.sorted().dropLast(7) { all[old] = nil }
        UserDefaults.standard.set(all, forKey: key)
    }

    private static func name(_ date: Date) -> String { String(Vault.stamp(date).prefix(10)) }
}
