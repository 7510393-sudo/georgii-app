import Foundation

/// Что уже перенесено из других дневников (P1477). Список лежит внутри
/// приложения; перенесённый день дописывается в него сразу, а не в конце
/// переноса: закрыли приложение посередине — повтор продолжит, а не удвоит.
struct ImportLog {

    /// Для проверок — своя папка.
    static var home: URL?

    let name: String
    private(set) var done: Set<String>

    init(_ name: String) {
        self.name = name
        done = []
        if let url = Self.url(name + ".json"), let data = try? Data(contentsOf: url),
           let list = try? JSONDecoder().decode([String].self, from: data) { done = Set(list) }
        if let url = Self.url(name + ".part"), let text = try? String(contentsOf: url, encoding: .utf8) {
            done.formUnion(text.split(separator: "\n").map(String.init))
        }
    }

    private static func url(_ file: String) -> URL? {
        guard let base = home ?? FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
        else { return nil }
        try? FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
        return base.appendingPathComponent(file)
    }

    /// День лёг в файл — запомнить сразу, дописав строки в конец.
    mutating func add(_ keys: [String]) {
        done.formUnion(keys)
        guard let url = Self.url(name + ".part") else { return }
        let data = Data((keys.joined(separator: "\n") + "\n").utf8)
        if let handle = try? FileHandle(forWritingTo: url) {
            defer { try? handle.close() }
            _ = try? handle.seekToEnd()
            try? handle.write(contentsOf: data)
        } else {
            try? data.write(to: url)
        }
    }

    /// Перенос окончен — одним списком.
    func save() {
        guard let url = Self.url(name + ".json"), let data = try? JSONEncoder().encode(done.sorted()),
              (try? data.write(to: url, options: .atomic)) != nil else { return }
        if let part = Self.url(name + ".part") { try? FileManager.default.removeItem(at: part) }
    }

    /// Разделить выгрузку на новое и уже перенесённое.
    ///
    /// Список не знает, в какую папку переносили. Из перенесённого по списку
    /// в нынешней папке нет ничего — значит, папка другая (или перенос стёрли),
    /// и список начинается заново. А запись, чей текст уже стоит в файле дня,
    /// не переносится второй раз, даже если в списке её нет.
    mutating func split<E>(_ list: [E], vault: Vault, key: (E) -> String, day: (E) -> String,
                           stands: (E, String) -> Bool) -> (fresh: [E], again: [E]) {
        var days: [String: Vault.Reading] = [:]
        func reading(_ e: E) -> Vault.Reading {
            let stamp = day(e)
            if let known = days[stamp] { return known }
            var got = Vault.Reading.none
            if let date = Vault.date(from: stamp), let url = vault.file(.diary, for: date) {
                got = Vault.reading(at: url, coordinated: false)
            }
            days[stamp] = got
            return got
        }
        let listed = list.filter { done.contains(key($0)) }
        // День ещё в облаке — судить рано: считаем, что папка та же.
        if !listed.isEmpty, !listed.contains(where: { e in
            let r = reading(e)
            return r == .away || stands(e, DayFile(text: r.text).body)
        }) {
            done = []
            save()
        }
        var fresh: [E] = [], again: [E] = []
        for e in list {
            if done.contains(key(e)) || stands(e, DayFile(text: reading(e).text).body) { again.append(e) }
            else { fresh.append(e) }
        }
        return (fresh, again)
    }
}
