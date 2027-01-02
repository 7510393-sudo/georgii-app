import Foundation

/// Строка шапки записи: «ключ: значение».
struct MetaLine: Equatable {
    var key: String
    var value: String
    /// Строки под ключом, как они стоят в файле (P1476): список меток
    /// Obsidian — «  - работа» под «tags:», примечание. У строк до первого
    /// ключа он пустой.
    var more: [String] = []
}

/// Разбор и сборка файла записи.
///
/// Файл состоит из необязательной шапки между двумя чертами и текста под ней:
///
///     ---
///     date: 2026-09-16
///     title: Первый день осени
///     ---
///
///     08:15 Проснулся раньше будильника.
///
/// Файл без шапки — это просто текст, и он тоже читается. Приложение никогда
/// не отказывается открыть файл только потому, что его писали не мы.
struct DayFile: Equatable {

    static let fence = "---"

    var meta: [MetaLine]
    var body: String

    init(meta: [MetaLine] = [], body: String = "") {
        self.meta = meta
        self.body = body
    }

    init(text: String) {
        // Файл из Windows-редактора — «\r\n»: по `.newlines` он делился бы
        // на лишние пустые строки, и план удваивался бы при записи (P951).
        let plain = text.replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
        var lines = plain.components(separatedBy: "\n")
        var meta: [MetaLine] = []

        // Шапка — только если есть и закрывающая черта. Файл, который просто
        // начинается чертой (разделитель в разметке), — весь текст: прежде
        // он уходил в шапку и показывался пустым (P951).
        if lines.first?.trimmingCharacters(in: .whitespaces) == DayFile.fence,
           let close = lines.dropFirst().firstIndex(where: {
               $0.trimmingCharacters(in: .whitespaces) == DayFile.fence }) {
            for line in lines[1..<close] {
                // Строка с отступом, пункт списка, примечание или без
                // двоеточия — не ключ: хранится под прежним как есть (P1476).
                let mark = line.drop(while: { $0 == " " || $0 == "\t" }).first
                let under = !meta.isEmpty && (line.first == " " || line.first == "\t")
                guard !under, mark != "-", mark != "#", let colon = line.firstIndex(of: ":") else {
                    if meta.isEmpty { meta.append(MetaLine(key: "", value: "")) }
                    meta[meta.count - 1].more.append(line)
                    continue
                }
                let key = String(line[line.startIndex..<colon]).trimmingCharacters(in: .whitespaces)
                let value = String(line[line.index(after: colon)...]).trimmingCharacters(in: .whitespaces)
                if !key.isEmpty { meta.append(MetaLine(key: key, value: value)) }
            }
            lines.removeFirst(close + 1)
        }

        self.meta = meta
        self.body = lines.joined(separator: "\n").trimmingCharacters(in: .newlines)
    }

    var text: String {
        var out = ""
        if !meta.isEmpty {
            out += DayFile.fence + "\n"
            for line in meta {
                if !line.key.isEmpty {
                    out += line.value.isEmpty && !line.more.isEmpty ? line.key + ":\n" : "\(line.key): \(line.value)\n"
                }
                for raw in line.more { out += raw + "\n" }
            }
            out += DayFile.fence + "\n\n"
        }
        out += body
        if !out.hasSuffix("\n") { out += "\n" }
        return out
    }

    /// Шапка без своих ключей приложения (P1476): метки и прочее, что
    /// положил туда человек или другая программа.
    func foreign(besides own: [String]) -> [MetaLine] {
        meta.compactMap { line in
            guard own.contains(line.key) else { return line }
            // Примечание под своим ключом — тоже чужое.
            return line.more.isEmpty ? nil : MetaLine(key: "", value: "", more: line.more)
        }
    }

    func value(_ key: String) -> String? {
        meta.first { $0.key == key }?.value
    }

    mutating func set(_ key: String, _ value: String) {
        if let i = meta.firstIndex(where: { $0.key == key }) {
            meta[i].value = value
        } else {
            meta.append(MetaLine(key: key, value: value))
        }
    }
}
