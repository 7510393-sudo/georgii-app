import SwiftUI

/// Перенос из любого приложения, которое умеет выгружать записи текстом
/// или Markdown (P428): Obsidian, Diarly, Bear, Journey, Notion, iA Writer
/// и другие. Каждый файл — запись; день берётся из имени файла
/// («2024-05-17.md», «Запись 2024-05-17.txt»), иначе из первой строки, иначе
/// по дате изменения файла.
///
/// Правила те же, что у Day One (P378): поверх написанного не пишем — у
/// дня, где уже что-то есть, перенесённое встаёт в конец под строкой
/// «— Импорт —»; день, который ещё в iCloud, пропускается; повторный
/// перенос той же папки ничего не удваивает.
enum TextImport {

    struct Report: Equatable {
        var entries = 0
        var days = 0
        var media = 0
        var again = 0
        var skipped = 0
        /// Снимки и файлы, на которые ссылается запись, а в папке их нет.
        var missing = 0
        /// Записи, где даты не нашлось: день взят по дате файла (P1477).
        var guessed = 0
        /// Файлы, которые не открылись: ещё в iCloud или не текст.
        var unread = 0
    }

    struct Entry {
        let key: String
        let day: String
        let text: String
        /// День взят по дате файла.
        var guessed = false
        /// Своя папка файла — от неё считаются ссылки на снимки.
        var folder: URL? = nil
        /// Прочие строки шапки (P1476): уходят в шапку дня.
        var meta: [MetaLine] = []
    }

    // MARK: - Разбор

    /// Все текстовые файлы папки и её подпапок; `unread` — сколько не
    /// открылось.
    static func entries(in folder: URL) -> (list: [Entry], unread: Int) {
        let fm = FileManager.default
        guard let walk = fm.enumerator(at: folder,
                                       includingPropertiesForKeys: [.contentModificationDateKey, .isDirectoryKey])
        else { return ([], 0) }
        let kinds = ["md", "markdown", "txt", "text"]
        var out: [Entry] = []
        var unread = 0
        for case let url as URL in walk {
            let name = url.lastPathComponent
            if name.hasPrefix(".") {
                // Файл ещё в iCloud — вместо него заглушка «.имя.md.icloud».
                if name.hasSuffix(".icloud") {
                    let real = String(name.dropFirst().dropLast(".icloud".count))
                    if kinds.contains((real as NSString).pathExtension.lowercased()) {
                        try? fm.startDownloadingUbiquitousItem(
                            at: url.deletingLastPathComponent().appendingPathComponent(real))
                        unread += 1
                    }
                } else {
                    walk.skipDescendants()
                }
                continue
            }
            guard kinds.contains(url.pathExtension.lowercased()) else { continue }
            guard let data = try? Data(contentsOf: url), let raw = words(data) else { unread += 1; continue }
            let file = DayFile(text: raw)
            let text = body(file)
            guard !text.isEmpty else { continue }
            let rel = url.path.replacingOccurrences(of: folder.path, with: "")
            let found = day(name: url.deletingPathExtension().lastPathComponent, file: file, path: rel)
            let modified = (try? url.resourceValues(forKeys: [.contentModificationDateKey]))?
                .contentModificationDate ?? Date()
            out.append(Entry(key: rel + "|\(data.count)", day: found ?? Vault.stamp(modified), text: text,
                             guessed: found == nil, folder: url.deletingLastPathComponent(),
                             meta: file.foreign(besides: dayKeys + ["title", "tags", "tag", "place", "weather", "edited"])
                                .filter { !$0.key.isEmpty }))
        }
        return (out.sorted { $0.day < $1.day }, unread)
    }

    /// Текст файла: UTF-8, а если не он — прежние кодировки Windows и Mac.
    static func words(_ data: Data) -> String? {
        if let s = String(data: data, encoding: .utf8) { return s }
        var got: NSString?
        let code = NSString.stringEncoding(for: data, encodingOptions: [.allowLossyKey: false],
                                           convertedString: &got, usedLossyConversion: nil)
        return code == 0 ? nil : got as String?
    }

    /// Текст записи без шапки: название — первой строкой, метки — словами
    /// с решёткой в конце, как у Day One (P378).
    static func body(_ file: DayFile) -> String {
        var text = file.body.trimmingCharacters(in: .whitespacesAndNewlines)
        func clean(_ s: String) -> String {
            s.trimmingCharacters(in: CharacterSet(charactersIn: " \t\"'#"))
        }
        let title = clean(file.value("title") ?? "")
        if !title.isEmpty, stamp(anyIn: title) == nil,
           !(text.components(separatedBy: "\n").first ?? "").contains(title) {
            text = text.isEmpty ? title : title + "\n" + text
        }
        let tags = file.meta.filter { ["tags", "tag"].contains($0.key) }.flatMap { line -> [String] in
            line.value.trimmingCharacters(in: CharacterSet(charactersIn: "[] ")).components(separatedBy: ",")
                + line.more.filter { $0.contains("-") }.map {
                    String($0.drop(while: { $0 == " " || $0 == "\t" || $0 == "-" })) }
        }.map(clean).filter { !$0.isEmpty }
        if !text.isEmpty, !tags.isEmpty {
            text += "\n" + tags.map { "#" + $0.replacingOccurrences(of: " ", with: "_") }.joined(separator: " ")
        }
        return text
    }

    private static let dayKeys = ["date", "created", "creation_date", "creationDate", "created_at"]

    /// День записи: имя файла, шапка, папки «2024/05/17», первая строка.
    static func day(name: String, file: DayFile, path: String) -> String? {
        if let d = stamp(anyIn: name) { return d }
        for key in dayKeys {
            if let value = file.value(key), let d = stamp(anyIn: value) { return d }
        }
        let parts = path.split(separator: "/").map { String($0).replacingOccurrences(of: ".md", with: "") }
        if parts.count >= 3, let d = stamp(anyIn: parts.suffix(3).joined(separator: "-")) { return d }
        if parts.count >= 4, let d = stamp(anyIn: parts.dropLast().suffix(3).joined(separator: "-")) { return d }
        let first = file.body.trimmingCharacters(in: .whitespacesAndNewlines).components(separatedBy: "\n").first ?? ""
        // Длинная первая строка — уже рассказ: число в ней может быть о другом.
        return first.count <= 40 ? stamp(anyIn: first) : stamp(in: String(first.prefix(80)))
    }

    /// Дата ГГГГ-ММ-ДД (или ГГГГ.ММ.ДД, ГГГГ_ММ_ДД) в строке.
    static func stamp(in s: String) -> String? {
        guard let g = groups(#"((?:19|20)\d\d)[-._](0[1-9]|1[0-2])[-._](0[1-9]|[12]\d|3[01])"#, s) else { return nil }
        return made(g[0], g[1], g[2])
    }

    /// Дата в любом обычном виде (P1477): «2024-05-17», «20240517»,
    /// «17-05-2024», «17.05.2024», «May 17, 2024», «17 мая 2024».
    /// `monthFirst` — как читать «05/06/2024»: по краю телефона.
    static func stamp(anyIn s: String, monthFirst: Bool = TextImport.monthFirst) -> String? {
        if let d = stamp(in: s) { return d }
        if let g = groups(#"(?<!\d)((?:19|20)\d\d)[-._/ ](\d{1,2})[-._/ ](\d{1,2})(?!\d)"#, s),
           let d = made(g[0], g[1], g[2]) { return d }
        if let g = groups(#"(?<!\d)((?:19|20)\d\d)(\d\d)(\d\d)(?!\d)"#, s), let d = made(g[0], g[1], g[2]) { return d }
        if let g = groups(#"(?<!\d)(\d{1,2})([-._/ ])(\d{1,2})[-._/ ]((?:19|20)\d\d)(?!\d)"#, s) {
            // Через точку месяц первым не пишут.
            let swap = monthFirst && g[1] != "."
            if let d = swap ? made(g[3], g[0], g[2]) : made(g[3], g[2], g[0]) { return d }
            return swap ? made(g[3], g[2], g[0]) : made(g[3], g[0], g[2])
        }
        if let g = groups(#"(?<!\d)(\d{1,2})(?:st|nd|rd|th|\.)?[ \-_]+(?:de )?(\p{L}{3,})\.?,?[ \-_]+(?:de )?((?:19|20)\d\d)"#, s),
           let m = month(g[1]) { return made(g[2], m, g[0]) }
        if let g = groups(#"(\p{L}{3,})\.?[ \-_]+(\d{1,2})(?:st|nd|rd|th)?,?[ \-_]+((?:19|20)\d\d)"#, s),
           let m = month(g[0]) { return made(g[2], m, g[1]) }
        return nil
    }

    static var monthFirst: Bool {
        let order = DateFormatter.dateFormat(fromTemplate: "dM", options: 0, locale: .current) ?? "dM"
        guard let m = order.firstIndex(of: "M"), let d = order.firstIndex(of: "d") else { return false }
        return m < d
    }

    private static func month(_ word: String) -> String? {
        let word = word.lowercased()
        for locale in [Locale(identifier: "en_US"), Locale.current, Lang.locale] {
            let f = DateFormatter()
            f.locale = locale
            for names in [f.monthSymbols, f.standaloneMonthSymbols, f.shortMonthSymbols, f.shortStandaloneMonthSymbols] {
                let list = (names ?? []).map { $0.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: ".")) }
                if let i = list.firstIndex(of: word) { return String(i + 1) }
            }
        }
        return word == "sept" ? "9" : nil
    }

    private static func made(_ year: String, _ month: String, _ day: String) -> String? {
        guard let y = Int(year), let m = Int(month), let d = Int(day), (1...12).contains(m), (1...31).contains(d)
        else { return nil }
        let out = String(format: "%04d-%02d-%02d", y, m, d)
        return Vault.date(from: out).map(Vault.stamp) == out ? out : nil
    }

    private static func groups(_ pattern: String, _ s: String) -> [String]? {
        guard let re = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else { return nil }
        let ns = s as NSString
        guard let m = re.firstMatch(in: s, range: NSRange(location: 0, length: ns.length)) else { return nil }
        return (1..<m.numberOfRanges).map { m.range(at: $0).location == NSNotFound ? "" : ns.substring(with: m.range(at: $0)) }
    }

    // MARK: - Снимки

    /// Снимок в тексте: `![подпись](путь)` или, как в Obsidian, `![[имя|ширина]]`.
    private static let picture = try! NSRegularExpression(
        pattern: #"!\[\[([^\]|#]+)[^\]]*\]\]|!\[[^\]]*\]\(<?([^)>]+?)>?(?:\s+\x22[^\x22]*\x22)?\)"#)

    /// Текст, где ссылки на снимки и файлы заменены своими. Не нашёлся файл
    /// или ссылка на сайт — строка остаётся как была.
    static func relinked(_ text: String, link: (String) -> String?) -> String {
        let ns = text as NSString
        var out = ""
        var from = 0
        for m in picture.matches(in: text, range: NSRange(location: 0, length: ns.length)) {
            let r = m.range(at: 1).location == NSNotFound ? m.range(at: 2) : m.range(at: 1)
            let path = ns.substring(with: r).trimmingCharacters(in: .whitespaces)
            guard !path.contains("://"), let l = link(path.removingPercentEncoding ?? path) else { continue }
            out += ns.substring(with: NSRange(location: from, length: m.range.location - from)) + Diary.line(l)
            from = NSMaxRange(m.range)
        }
        return out + ns.substring(from: from)
    }

    /// Запись уже стоит в файле дня: все её строки там (ссылки на снимки —
    /// уже свои, по ним не судим). Совсем короткую узнаёт только список.
    static func stands(_ e: Entry, in body: String) -> Bool {
        let want = e.text.components(separatedBy: "\n").filter { !$0.contains("![") }
            .map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        guard want.reduce(0, { $0 + $1.count }) >= 20 else { return false }
        let have = Set(body.components(separatedBy: "\n").map { $0.trimmingCharacters(in: .whitespaces) })
        return want.allSatisfy(have.contains)
    }

    // MARK: - Перенос

    static func run(folder: URL, vault: Vault, step: @escaping (Int, Int) -> Void) -> Report? {
        let (list, unread) = entries(in: folder)
        guard !list.isEmpty || unread > 0, let root = vault.root else { return nil }
        var log = ImportLog("import-text")
        var report = Report()
        report.unread = unread
        let (fresh, again) = log.split(list, vault: vault, key: { $0.key }, day: { $0.day }, stands: stands)
        report.again = again.count
        // Файлы папки по имени: Obsidian пишет в ссылке одно имя.
        var files: [String: URL] = [:]
        if fresh.contains(where: { $0.text.contains("![") }),
           let walk = FileManager.default.enumerator(at: folder, includingPropertiesForKeys: nil,
                                                     options: [.skipsHiddenFiles]) {
            for case let url as URL in walk { files[url.lastPathComponent.lowercased()] = url }
        }
        let byDay = Dictionary(grouping: fresh, by: \.day)
        let days = byDay.keys.sorted()
        for (k, stamp) in days.enumerated() {
            defer { step(k + 1, days.count) }
            guard let date = Vault.date(from: stamp), let url = vault.file(.diary, for: date) else { continue }
            let entries = byDay[stamp] ?? []
            let was = Vault.reading(at: url)
            if was == .away { report.skipped += entries.count; continue }
            var file = DayFile(text: was.text)
            let text = file.body
            var body = entries.map { e in
                relinked(e.text) { path in
                    let near = e.folder?.appendingPathComponent(path).standardizedFileURL
                    let source = near.flatMap { FileManager.default.fileExists(atPath: $0.path) ? $0 : nil }
                        ?? files[(path as NSString).lastPathComponent.lowercased()]
                    guard let source,
                          let l = DayOneImport.copy(source, folder: JsonImport.folder(for: source.lastPathComponent),
                                                    date: date, root: root, tag: "import")
                    else {
                        report.missing += 1
                        return nil
                    }
                    report.media += 1
                    return l
                }
            }.joined(separator: "\n\n")
            if !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                body = text + "\n\n" + T("— Импорт —", "— Imported —") + "\n\n" + body
            }
            file.body = body
            if file.value("date") == nil { file.set("date", stamp) }
            for line in entries.flatMap(\.meta) where !file.meta.contains(where: { $0.key == line.key }) {
                file.meta.append(line)
            }
            guard Vault.reading(at: url, coordinated: false) == was else {
                report.skipped += entries.count
                continue
            }
            if Vault.write(file.text, to: url) == nil {
                report.days += 1
                report.entries += entries.count
                report.guessed += entries.filter(\.guessed).count
                log.add(entries.map(\.key))
            } else {
                report.skipped += entries.count
            }
        }
        log.save()
        return report
    }
}

/// Окно переноса из текста и Markdown.
struct TextImportView: View {

    @EnvironmentObject private var vault: Vault
    @EnvironmentObject private var store: DayStore

    @State private var choosing = false
    @State private var progress: (Int, Int)?
    @State private var result: String?
    @State private var problem: String?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                Text(T("Почти любой дневник умеет выгружать записи текстом или Markdown: Obsidian, Diarly, Bear, Journey, Notion, iA Writer. Выгрузите их в папку в «Файлах» и выберите её здесь.",
                       "Almost every journal can export entries as text or Markdown: Obsidian, Diarly, Bear, Journey, Notion, iA Writer. Export them to a folder in Files and choose it here."))
                Text(T("Каждый файл станет записью своего дня. День берётся из имени файла (например, «2024-05-17.md»), иначе — из первой строки, иначе — по дате файла.",
                       "Each file becomes an entry of its day. The day comes from the file name (for example “2024-05-17.md”), otherwise from the first line, otherwise from the file’s date."))
                    .font(Look.sans(14))
                    .foregroundStyle(Look.inkSoft)
                Text(T("Поверх ваших записей ничего не пишется: если в дне уже что-то есть, перенесённое встанет в конец под строкой «— Импорт —». Повторный перенос ничего не удвоит.",
                       "Nothing is written over your entries: if a day already has something, the import goes at the end under “— Imported —”. Importing again does not duplicate anything."))
                    .font(Look.sans(13))
                    .foregroundStyle(Look.inkSoft)
                Button {
                    choosing = true
                } label: {
                    Text(T("Выбрать папку с записями…", "Choose the folder with entries…")).frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .disabled(progress != nil)
                if let p = progress {
                    ProgressView(value: Double(p.0), total: Double(max(p.1, 1)))
                    Text(T("Дней: \(p.0) из \(p.1)", "Days: \(p.0) of \(p.1)"))
                        .font(Look.sans(13)).foregroundStyle(Look.inkSoft)
                }
                if let result {
                    Text(result).font(Look.sans(14, weight: .medium))
                        .fixedSize(horizontal: false, vertical: true)
                }
                if let problem {
                    Text(problem).font(Look.sans(14)).foregroundStyle(.red)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .font(Look.sans(15))
            .padding(20)
        }
        .navigationTitle(T("Markdown и текст", "Markdown and text"))
        .navigationBarTitleDisplayMode(.inline)
        .navigationBarBackButtonHidden(progress != nil)
        .fileImporter(isPresented: $choosing, allowedContentTypes: [.folder]) { picked in
            guard case .success(let url) = picked else { return }
            start(url)
        }
    }

    private func start(_ url: URL) {
        problem = nil
        result = nil
        store.save()
        progress = (0, 0)
        // Экран не гаснет, пока идёт перенос (P1477).
        UIApplication.shared.isIdleTimerDisabled = true
        DispatchQueue.global(qos: .userInitiated).async {
            let opened = url.startAccessingSecurityScopedResource()
            defer { if opened { url.stopAccessingSecurityScopedResource() } }
            let outcome = TextImport.run(folder: url, vault: vault) { done, all in
                DispatchQueue.main.async { progress = (done, all) }
            }
            DispatchQueue.main.async {
                progress = nil
                UIApplication.shared.isIdleTimerDisabled = false
                guard let r = outcome else {
                    problem = T("В этой папке нет записей для переноса (файлов .md или .txt). Может быть, они в соседней?", "There are no entries to bring over in this folder (.md or .txt files). Perhaps they’re in the next one?")
                    return
                }
                Feel.done()
                var text = T("Перенесено записей: \(r.entries), дней: \(r.days).",
                             "Imported entries: \(r.entries), days: \(r.days).")
                if r.media > 0 { text += T(" Снимков и файлов: \(r.media).", " Photos and files: \(r.media).") }
                if r.guessed > 0 {
                    text += T(" Даты не нашлось, день взят по дате файла: \(r.guessed).",
                              " No date found, the day is taken from the file’s date: \(r.guessed).")
                }
                if r.missing > 0 {
                    text += T(" Не нашлось в выгрузке файлов: \(r.missing).", " Files missing from the export: \(r.missing).")
                }
                if r.unread > 0 {
                    text += T(" Не открылись файлы: \(r.unread) — может быть, они ещё в iCloud.",
                              " Files that didn’t open: \(r.unread) — perhaps they are still in iCloud.")
                }
                if r.again > 0 {
                    text += T(" Уже были перенесены раньше: \(r.again).", " Already imported before: \(r.again).")
                }
                if r.skipped > 0 {
                    text += T(" Не перенесены, потому что день ещё в iCloud: \(r.skipped) — повторите позже.",
                              " Not imported because the day is still in iCloud: \(r.skipped) — try again later.")
                }
                result = text
                store.load()
            }
        }
    }
}
