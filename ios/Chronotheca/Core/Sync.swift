import Foundation
import CryptoKit

/// «Сверить» (P1195, P1196, P1198, P1201; шаг 1 — P1206): два устройства
/// рядом сверяют архив целиком, в обе стороны, без облака.
///
/// Здесь — только правило: что куда идёт, когда описи двух архивов
/// сравнили. Связи, кнопки и записи файлов здесь нет — они следующими
/// шагами; правило проверяется без них (`SyncPlanTests`).
///
/// Опись — путь внутри архива и отпечаток содержимого каждого файла.
/// «Прошлая сверка» — отпечатки, какими файлы были, когда эти два
/// устройства сверялись в последний раз: по ней видно, кто что менял, а
/// кто что удалил. Ничего не стирается насовсем: удалённое на одном
/// устройстве на другом уходит в корзину (P1195).
enum Sync {

    /// Папки, которые сверяются. Корзина и служебная папка — нет: у каждого
    /// устройства своя.
    static let folders: [Vault.Folder] = [.diary, .planner, .photos, .videos, .audio, .documents, .places, .handwriting]

    /// Файл в описи.
    struct Entry: Codable, Equatable {
        /// SHA-256 содержимого, шестнадцатеричной строкой.
        var hash: String
        var size: Int
        /// Когда файл сохранён (P1448) — для повторов, которые меняли до
        /// того, как приложение стало помнить правки.
        var at: Double? = nil
    }

    /// Опись архива: путь внутри архива («Diary/2026/2026-12-06.md») — файл.
    typealias Manifest = [String: Entry]

    /// Что сделать с одним путём.
    enum Action: Equatable {
        /// Здесь новее или новое — отправить туда.
        case send(String)
        /// Там новее или новое — взять сюда.
        case receive(String)
        /// День правили на обоих — сложить: обе версии остаются, чужие
        /// строки подписаны устройством (P1158). Складывает тот, кто
        /// начал сверку, и отправляет итог: так оба получают одно и то же.
        case merge(String)
        /// Вложение изменилось на обоих — их версия ложится рядом под своим
        /// именем, своя остаётся.
        case keepBoth(String)
        /// Там удалили, здесь не трогали — здесь в корзину.
        case trashHere(String)
        /// Здесь удалили, там не трогали — там в корзину.
        case trashThere(String)
    }

    /// Файл дня или места — текст, его можно сложить (P570, P1158).
    static func isText(_ path: String) -> Bool {
        let top = path.split(separator: "/").first.map(String.init) ?? ""
        return path.hasSuffix(".md")
            && [Vault.Folder.diary, .planner, .places].map(\.rawValue).contains(top)
    }

    /// Правило сверки.
    ///
    /// - `mine`, `theirs` — описи двух архивов.
    /// - `base` — отпечатки с прошлой сверки этих двух устройств (путь —
    ///   отпечаток); первая сверка — пусто.
    /// - `unreadMine`, `unreadTheirs` — файлы, которые есть, но ещё не
    ///   прочитаны (лежат в облаке). Поверх непрочитанного не пишем и его
    ///   не убираем (P182): такой путь в этот раз пропускается.
    static func plan(mine: Manifest, theirs: Manifest, base: [String: String],
                     unreadMine: Set<String> = [], unreadTheirs: Set<String> = []) -> [Action] {
        var actions: [Action] = []
        let paths = Set(mine.keys).union(theirs.keys).union(base.keys).sorted()
        for path in paths {
            if unreadMine.contains(path) || unreadTheirs.contains(path) { continue }
            let here = mine[path]?.hash
            let there = theirs[path]?.hash
            let before = base[path]
            switch (here, there) {
            case (nil, nil):
                continue
            case let (here?, there?):
                if here == there { continue }
                if before == here { actions.append(.receive(path)) }
                else if before == there { actions.append(.send(path)) }
                else { actions.append(isText(path) ? .merge(path) : .keepBoth(path)) }
            case let (here?, nil):
                // Там нет. Было при прошлой сверке и здесь не менялось — там
                // удалили. Иначе — новое или изменённое здесь: отправить.
                actions.append(before == here ? .trashHere(path) : .send(path))
            case let (nil, there?):
                actions.append(before == there ? .trashThere(path) : .receive(path))
            }
        }
        return actions
    }

    /// Сложить две версии дня после сверки (P1158): строки, которых нет в
    /// своей версии, дописываются; в дневнике — под строкой с устройством в
    /// скобках, в плане — новое дело с той же пометкой, а у общего дела
    /// остаётся более позднее изменение (P1448).
    static func merge(_ mine: String, with theirs: String, from device: String, diary: Bool,
                      log: EditLog = EditLog(), day: String? = nil, newer: Bool? = nil) -> String {
        Vault.merge(mine, with: theirs, diary: diary, from: device, log: log, day: day, newer: newer)
    }

    // MARK: - Опись

    /// Отпечаток содержимого.
    static func hash(_ data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    /// Опись архива `root`. Скрытые файлы пропускаются; заглушка iCloud
    /// (`.имя.icloud` — файл ещё в облаке) попадает в `unread` под своим
    /// настоящим именем. Вторые версии дня (P183) — обычные файлы и
    /// сверяются как все.
    static func manifest(of root: URL) -> (files: Manifest, unread: Set<String>) {
        var files: Manifest = [:]
        var unread: Set<String> = []
        let fm = FileManager.default
        for folder in folders {
            let top = Vault.folder(folder, in: root)
            // Путь внутри архива — от самой папки (во временных папках
            // «/var» и «/private/var» — одно место под разными именами).
            let topPath = top.resolvingSymlinksInPath().path
            guard let walk = fm.enumerator(at: top, includingPropertiesForKeys: [.isRegularFileKey]) else { continue }
            for case let url as URL in walk {
                let name = url.lastPathComponent
                let parent = url.deletingLastPathComponent().resolvingSymlinksInPath().path
                guard parent.hasPrefix(topPath) else { continue }
                let inside = (folder.rawValue + String(parent.dropFirst(topPath.count)))
                    .trimmingCharacters(in: CharacterSet(charactersIn: "/"))
                if name.hasPrefix(".") {
                    if name.hasSuffix(".icloud") {
                        let real = String(name.dropFirst().dropLast(".icloud".count))
                        unread.insert(inside + "/" + real)
                    }
                    continue
                }
                guard (try? url.resourceValues(forKeys: [.isRegularFileKey]))?.isRegularFile == true else { continue }
                guard let data = try? Data(contentsOf: url) else {
                    unread.insert(inside + "/" + name)
                    continue
                }
                let saved = (try? url.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate
                files[inside + "/" + name] = Entry(hash: hash(data), size: data.count,
                                                   at: saved?.timeIntervalSince1970)
            }
        }
        return (files, unread)
    }

    /// Путь из описи — безопасный ли (P1203): только внутри сверяемых
    /// папок, без «..», без абсолютного пути, без скрытых частей. Чужое
    /// устройство может прислать что угодно — такое не принимается.
    static func isSafe(_ path: String) -> Bool {
        guard !path.hasPrefix("/"), !path.contains("\\") else { return false }
        let parts = path.split(separator: "/", omittingEmptySubsequences: false).map(String.init)
        guard parts.count >= 2,
              folders.map(\.rawValue).contains(parts[0]),
              parts.allSatisfy({ !$0.isEmpty && $0 != "." && $0 != ".." && !$0.hasPrefix(".") })
        else { return false }
        return true
    }
}
