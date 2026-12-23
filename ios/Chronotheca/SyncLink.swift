import Foundation
import Network
import SwiftUI

/// «Сверить», шаги 2–3 (P1207): два устройства в одной сети находят друг
/// друга, сверяют код и обмениваются архивом по правилу `Sync.plan`.
///
/// В сети устройство видно, только пока открыта плашка «Сверить», и под
/// случайным номером — без имени человека и устройства (P1198). Связь
/// начинает устройство с меньшим номером; оно же «ведёт» сверку: просит
/// опись, решает, что куда, складывает дни, правленные на обоих. Второе
/// только отвечает. Всё — на главной очереди, по одному шагу: ответ на
/// шаг приходит, следующий шаг начинается.
final class SyncLink: ObservableObject {

    enum Phase: Equatable {
        case idle
        case searching
        case connecting
        /// Сравнить код; `confirmed` — здесь уже нажато «Совпадает».
        case code(String, confirmed: Bool)
        case syncing(done: Int, total: Int)
        case finished(Report)
        case mismatch
        case failed(String)
    }

    /// Что сделала сверка.
    struct Report: Equatable {
        var received = 0
        var sent = 0
        var merged = 0
        var trashed = 0
        var skipped = 0
        var total: Int { received + sent + merged + trashed }
    }

    @Published private(set) var phase: Phase = .idle
    @Published private(set) var known: [SyncKeys.Peer] = SyncKeys.peers()

    static let service = "_rollingdays._tcp"
    /// Больше этого файл не принимается (P1203).
    static let largest = 400 * 1024 * 1024
    /// Больше стольких файлов в описи не принимается: архив за 10 лет — около 15 000.
    static let most = 500_000

    private let token = String(format: "%08x", UInt32.random(in: .min ... .max))
    private var listener: NWListener?
    private var browser: NWBrowser?
    private var pipe: SyncPipe?
    private var session: SyncSession?
    private var leads = false
    private var confirmedHere = false
    private var confirmedThere = false
    private var peerDevice = "?"
    private var root: URL?
    private weak var vault: Vault?
    private var changed: () -> Void = {}

    // Ведущий: что сделать и что уже сделано.
    private var actions: [Sync.Action] = []
    private var step = 0
    private var mine: Sync.Manifest = [:]
    private var theirs: Sync.Manifest = [:]
    private var report = Report()
    private var waiting: ((SyncMessage) -> Void)?
    // Ведомый: какую опись отдал — писать только поверх того, что в ней.
    private var given: Sync.Manifest = [:]
    /// Память о правках дел обоих устройств и повторы второго (P1448).
    private var edits = EditLog()
    private var theirSeries: [Series]?

    // MARK: - Начать и закончить

    /// Открыли плашку: объявиться в сети и искать другое устройство.
    /// `changed` — архив поменялся: перечитать день и опись.
    func start(vault: Vault, changed: @escaping () -> Void) {
        guard phase == .idle || isOver else { return }
        stop()
        self.vault = vault
        root = vault.root
        self.changed = changed
        guard root != nil else { return fail(T("папка недоступна", "the folder is unavailable")) }
        reset()
        phase = .searching
        let params = NWParameters.tcp
        params.includePeerToPeer = true
        do {
            let listener = try NWListener(using: params)
            listener.service = NWListener.Service(name: token, type: Self.service)
            listener.newConnectionHandler = { [weak self] connection in
                guard let self, self.pipe == nil, self.phase == .searching else {
                    return connection.cancel()
                }
                self.attach(connection, dialed: false)
            }
            listener.stateUpdateHandler = { [weak self] state in
                if case .failed(let error) = state { self?.fail(error.localizedDescription) }
            }
            listener.start(queue: .main)
            self.listener = listener
        } catch {
            return fail(error.localizedDescription)
        }
        let browser = NWBrowser(for: .bonjour(type: Self.service, domain: nil), using: params)
        browser.browseResultsChangedHandler = { [weak self] results, _ in
            guard let self, self.pipe == nil, self.phase == .searching else { return }
            for result in results {
                // Начинает тот, у кого номер меньше: иначе оба позвонили бы
                // друг другу разом.
                if case let .service(name, _, _, _) = result.endpoint, name != self.token, self.token < name {
                    self.attach(NWConnection(to: result.endpoint, using: params), dialed: true)
                    return
                }
            }
        }
        browser.start(queue: .main)
        self.browser = browser
    }

    /// Закрыли плашку: из сети уйти, связь закрыть.
    func stop() {
        listener?.cancel()
        listener = nil
        browser?.cancel()
        browser = nil
        pipe?.close()
        pipe = nil
        session = nil
        waiting = nil
    }

    /// Приложение ушло в фон: iOS всё равно рвёт связь. Пока искали —
    /// тихо ждать возвращения; если уже сверялись — сказать (P1198).
    func pause() {
        switch phase {
        case .idle, .searching, .connecting:
            stop()
            phase = .idle
        case .code, .syncing:
            fail(T("приложение ушло в фон", "the app went to the background"))
        default:
            break
        }
    }

    private var isOver: Bool {
        switch phase {
        case .finished, .mismatch, .failed: return true
        default: return false
        }
    }

    private func reset() {
        leads = false
        confirmedHere = false
        confirmedThere = false
        peerDevice = "?"
        actions = []
        step = 0
        mine = [:]
        theirs = [:]
        given = [:]
        edits = EditLog()
        theirSeries = nil
        report = Report()
        waiting = nil
    }

    private func fail(_ why: String) {
        guard !isOver else { return }
        stop()
        phase = .failed(why)
    }

    // MARK: - Связь и код

    private func attach(_ connection: NWConnection, dialed: Bool) {
        // Нашли друг друга — дальше из сети уйти: больше никого не ждём.
        listener?.cancel()
        listener = nil
        browser?.cancel()
        browser = nil
        phase = .connecting
        let session = SyncSession(identity: SyncKeys.identity())
        self.session = session
        let pipe = SyncPipe(connection, dialed: dialed)
        self.pipe = pipe
        var helloDone = false
        pipe.onReady = { [weak self] in
            guard let self, let hello = try? session.hello() else { return }
            self.pipe?.send(hello)
        }
        pipe.onFrame = { [weak self] frame in
            guard let self else { return }
            if !helloDone {
                helloDone = true
                return self.greeted(frame)
            }
            guard let message = try? session.open(frame) else {
                return self.fail(T("пришло непонятное", "something unexpected arrived"))
            }
            self.handle(message)
        }
        pipe.onClose = { [weak self] why in
            guard let self, !self.isOver else { return }
            self.fail(why ?? T("другое устройство не отвечает", "the other device isn’t answering"))
        }
        pipe.start()
    }

    private func greeted(_ frame: Data) {
        guard let session else { return }
        do { try session.accept(frame) } catch {
            return fail(T("пришло непонятное", "something unexpected arrived"))
        }
        guard let code = session.code, let peer = session.peer else { return }
        leads = pipe?.dialed == true
        // Знакомое устройство — без кода (P1198).
        if SyncKeys.knows(peer) {
            confirm()
        } else {
            phase = .code(code, confirmed: false)
        }
    }

    /// «Совпадает» (или устройство знакомое).
    func confirm() {
        guard !confirmedHere else { return }
        confirmedHere = true
        if case .code(let code, _) = phase { phase = .code(code, confirmed: true) }
        send(SyncMessage(kind: .confirm, device: Device.word))
        begin()
    }

    /// «Не совпадает»: связь закрывается, ничего не сверяется.
    func reject() {
        send(SyncMessage(kind: .reject))
        stop()
        phase = .mismatch
    }

    func forget(_ peer: SyncKeys.Peer) {
        SyncKeys.forget(peer)
        known = SyncKeys.peers()
    }

    private func begin() {
        guard confirmedHere, confirmedThere, let peer = session?.peer else { return }
        SyncKeys.remember(peer, device: peerDevice)
        known = SyncKeys.peers()
        phase = .syncing(done: 0, total: 0)
        if leads { askManifest() }
    }

    private func send(_ message: SyncMessage) {
        guard let session, let sealed = try? session.seal(message) else { return }
        pipe?.send(sealed)
    }

    // MARK: - Сообщения

    private func handle(_ message: SyncMessage) {
        switch message.kind {
        case .confirm:
            confirmedThere = true
            peerDevice = message.device.map { String($0.prefix(20)) } ?? "?"
            begin()
            return
        case .reject:
            stop()
            phase = .mismatch
            return
        default:
            break
        }
        // Дальше — только после «Совпадает» на обоих.
        guard confirmedHere, confirmedThere else {
            return fail(T("пришло непонятное", "something unexpected arrived"))
        }
        if leads {
            guard let waiting else { return }
            self.waiting = nil
            if message.kind == .fail { return fail(message.text ?? T("другое устройство не смогло", "the other device couldn’t")) }
            waiting(message)
        } else {
            answer(message)
        }
    }

    /// Ведущий: отправить и дождаться ответа.
    private func ask(_ message: SyncMessage, then: @escaping (SyncMessage) -> Void) {
        waiting = then
        send(message)
    }

    // MARK: - Ведущий

    private func askManifest() {
        ask(SyncMessage(kind: .wantManifest)) { [weak self] reply in
            guard let self, reply.kind == .manifest, let files = reply.files else {
                self?.fail(T("пришло непонятное", "something unexpected arrived"))
                return
            }
            let unreadThere = Set(reply.unread ?? [])
            // Чужие пути — только безопасные, и не больше разумного (P1203).
            guard files.count <= Self.most else {
                self.fail(T("пришло непонятное", "something unexpected arrived"))
                return
            }
            self.theirs = files.filter { Sync.isSafe($0.key) }
            self.edits = Edits.shared.all(self.root).union(reply.edits ?? EditLog())
            self.theirSeries = reply.series
            self.listMine { files, unreadHere in
                self.mine = files
                let base = SyncBase.load(self.peerKey)
                self.actions = Sync.plan(mine: files, theirs: self.theirs, base: base,
                                         unreadMine: unreadHere, unreadTheirs: unreadThere)
                self.step = 0
                self.next()
            }
        }
    }

    private var peerKey: String { session?.peer?.base64EncodedString() ?? "" }

    /// Опись своего архива — в стороне: на большом архиве это заметное время.
    private func listMine(_ done: @escaping (Sync.Manifest, Set<String>) -> Void) {
        guard let root else { return fail(T("папка недоступна", "the folder is unavailable")) }
        DispatchQueue.global(qos: .userInitiated).async {
            let (files, unread) = Sync.manifest(of: root)
            DispatchQueue.main.async { done(files, unread) }
        }
    }

    private func next() {
        phase = .syncing(done: step, total: actions.count)
        guard step < actions.count else { return finish() }
        let action = actions[step]
        step += 1
        let go: () -> Void = { [weak self] in self?.next() }
        switch action {
        case .send(let path):
            guard let data = readMine(path) else { report.skipped += 1; return go() }
            ask(SyncMessage(kind: .file, path: path, data: data)) { [weak self] reply in
                if reply.kind == .ok { self?.report.sent += 1 } else { self?.report.skipped += 1 }
                go()
            }
        case .receive(let path):
            ask(SyncMessage(kind: .want, path: path)) { [weak self] reply in
                guard let self else { return }
                if let data = reply.data, Sync.hash(data) == self.theirs[path]?.hash,
                   self.writeHere(path, data, expected: self.mine[path]) {
                    self.report.received += 1
                } else {
                    self.report.skipped += 1
                }
                go()
            }
        case .merge(let path):
            ask(SyncMessage(kind: .want, path: path)) { [weak self] reply in
                guard let self else { return }
                guard let data = reply.data, let other = String(data: data, encoding: .utf8),
                      let ownData = self.readMine(path), let own = String(data: ownData, encoding: .utf8) else {
                    self.report.skipped += 1
                    return go()
                }
                var newer: Bool?
                if let here = self.mine[path]?.at, let there = self.theirs[path]?.at { newer = there > here }
                let merged = Data(Sync.merge(own, with: other, from: self.peerDevice,
                                             diary: !path.hasPrefix(Vault.Folder.planner.rawValue + "/"),
                                             log: self.edits,
                                             day: ((path as NSString).lastPathComponent as NSString).deletingPathExtension,
                                             newer: newer).utf8)
                guard self.writeHere(path, merged, expected: self.mine[path]) else {
                    self.report.skipped += 1
                    return go()
                }
                self.ask(SyncMessage(kind: .file, path: path, data: merged)) { [weak self] reply in
                    if reply.kind == .ok { self?.report.merged += 1 } else { self?.report.skipped += 1 }
                    go()
                }
            }
        case .keepBoth(let path):
            // У обоих: на месте — версия ведущего, рядом — версия второго,
            // подписанная его устройством.
            let aside = Self.aside(path, device: peerDevice, taken: Set(mine.keys).union(theirs.keys))
            ask(SyncMessage(kind: .want, path: path)) { [weak self] reply in
                guard let self else { return }
                guard let data = reply.data, let own = self.readMine(path),
                      self.writeHere(aside, data, expected: nil) else {
                    self.report.skipped += 1
                    return go()
                }
                self.ask(SyncMessage(kind: .file, path: path, data: own, aside: aside)) { [weak self] reply in
                    if reply.kind == .ok { self?.report.merged += 1 } else { self?.report.skipped += 1 }
                    go()
                }
            }
        case .trashHere(let path):
            if trashHere(path) { report.trashed += 1 } else { report.skipped += 1 }
            go()
        case .trashThere(let path):
            ask(SyncMessage(kind: .trash, path: path)) { [weak self] reply in
                if reply.kind == .ok { self?.report.trashed += 1 } else { self?.report.skipped += 1 }
                go()
            }
        }
    }

    private func finish() {
        // Повторы и память о правках — до описи: они могут поправить дни.
        var series: [Series]?
        if let vault {
            Repeats.absorb(theirSeries, edits: edits, vault: vault)
            series = Repeats.list(vault)
        }
        listMine { [weak self] files, _ in
            guard let self else { return }
            let base = files.mapValues(\.hash)
            self.ask(SyncMessage(kind: .finish, base: base, edits: self.edits, series: series)) { [weak self] _ in
                guard let self else { return }
                SyncBase.save(base, for: self.peerKey)
                self.done()
            }
        }
    }

    private func done() {
        stop()
        phase = .finished(report)
        changed()
    }

    // MARK: - Ведомый

    private func answer(_ message: SyncMessage) {
        switch message.kind {
        case .wantManifest:
            listMine { [weak self] files, unread in
                guard let self else { return }
                self.given = files
                self.send(SyncMessage(kind: .manifest, files: files, unread: Array(unread),
                                      edits: Edits.shared.all(self.root),
                                      series: self.vault.flatMap(Repeats.list)))
            }
        case .want:
            guard let path = message.path, Sync.isSafe(path), let data = readMine(path) else {
                return send(SyncMessage(kind: .fail, text: "want"))
            }
            send(SyncMessage(kind: .file, path: path, data: data))
            report.sent += 1
            bump()
        case .file:
            guard let path = message.path, let data = message.data, Sync.isSafe(path) else {
                return send(SyncMessage(kind: .fail, text: "file"))
            }
            var ok = true
            if let aside = message.aside {
                // Свою версию — рядом, под пометкой устройства ведущего.
                ok = Sync.isSafe(aside) && moveAside(path, to: aside)
            }
            ok = ok && writeHere(path, data, expected: message.aside == nil ? given[path] : nil)
            send(SyncMessage(kind: ok ? .ok : .fail, text: ok ? nil : "write"))
            if ok { report.received += 1 } else { report.skipped += 1 }
            bump()
        case .trash:
            guard let path = message.path, Sync.isSafe(path), given[path] != nil || readMine(path) != nil else {
                return send(SyncMessage(kind: .fail, text: "trash"))
            }
            // Удаляется только то, что не меняли с описи.
            let same = readMine(path).map(Sync.hash) == given[path]?.hash
            let ok = same && trashHere(path)
            send(SyncMessage(kind: ok ? .ok : .fail, text: ok ? nil : "trash"))
            if ok { report.trashed += 1 } else { report.skipped += 1 }
            bump()
        case .finish:
            if let vault { Repeats.absorb(message.series, edits: message.edits, vault: vault) }
            if let base = message.base { SyncBase.save(base, for: peerKey) }
            send(SyncMessage(kind: .ok))
            // Ведущий закроет связь сам; здесь — итог: что отдано, что
            // принято (сложенный день — и то и другое).
            let pipe = self.pipe
            self.pipe = nil
            DispatchQueue.main.asyncAfter(deadline: .now() + 1) { pipe?.close() }
            stop()
            phase = .finished(report)
            changed()
        default:
            send(SyncMessage(kind: .fail, text: "?"))
        }
    }

    /// Ведомый: счётчик для строки «Сверяю…» — сколько просьб выполнено.
    private func bump() {
        if case .syncing(let done, _) = phase { phase = .syncing(done: done + 1, total: 0) }
    }

    // MARK: - Файлы

    private func url(_ path: String) -> URL? {
        guard let root, Sync.isSafe(path) else { return nil }
        return root.appendingPathComponent(path)
    }

    private func readMine(_ path: String) -> Data? {
        guard let url = url(path), let data = try? Data(contentsOf: url), data.count <= Self.largest else { return nil }
        return data
    }

    /// Записать пришедшее. Не поверх непрочитанного (файл ещё в облаке) и
    /// не поверх изменённого после описи (P182): `expected` — каким файл
    /// был в описи (`nil` — его не было).
    private func writeHere(_ path: String, _ data: Data, expected: Sync.Entry?) -> Bool {
        guard let url = url(path), data.count <= Self.largest else { return false }
        let fm = FileManager.default
        let cloud = url.deletingLastPathComponent().appendingPathComponent("." + url.lastPathComponent + ".icloud")
        guard !fm.fileExists(atPath: cloud.path) else { return false }
        let now = try? Data(contentsOf: url)
        if now?.count != nil || expected != nil {
            guard now.map(Sync.hash) == expected?.hash else { return false }
        }
        return Vault.write(data: data, to: url) == nil
    }

    private func moveAside(_ path: String, to aside: String) -> Bool {
        guard let from = url(path), let to = url(aside) else { return false }
        let fm = FileManager.default
        guard fm.fileExists(atPath: from.path), !fm.fileExists(atPath: to.path) else { return false }
        return (try? fm.moveItem(at: from, to: to)) != nil
    }

    /// В корзину (P954): день — как день, остальное — как файл.
    private func trashHere(_ path: String) -> Bool {
        guard let vault, let url = url(path) else { return false }
        let parts = path.split(separator: "/").map(String.init)
        let name = (url.lastPathComponent as NSString).deletingPathExtension
        if parts.count == 3, path.hasSuffix(".md"), name.count == 10,
           parts[0] == Vault.Folder.diary.rawValue || parts[0] == Vault.Folder.planner.rawValue {
            return FileTrash.putDay(url, day: name, tab: parts[0] == Vault.Folder.diary.rawValue ? "diary" : "plan",
                                    vault: vault)
        }
        return FileTrash.putLoose(url, vault: vault)
    }

    /// Имя для второй версии вложения: «2026-12-06_08.15.30 (iPad).heic».
    /// Имя занято (два «iPhone», вторая правка того же снимка) — «… (iPhone 2)».
    static func aside(_ path: String, device: String, taken: Set<String> = []) -> String {
        let ns = path as NSString
        let ext = ns.pathExtension
        let word = device.filter { $0.isLetter || $0.isNumber || $0 == " " }
        var n = 1
        while true {
            let stem = ns.deletingPathExtension + " (" + word + (n == 1 ? "" : " \(n)") + ")"
            let name = ext.isEmpty ? stem : stem + "." + ext
            if !taken.contains(name) || n > 99 { return name }
            n += 1
        }
    }
}

/// Труба: сообщения длиной в начале, по одному (P1207).
final class SyncPipe {
    private let connection: NWConnection
    /// Связь начали мы (а не нас позвали).
    let dialed: Bool
    var onReady: () -> Void = {}
    var onFrame: (Data) -> Void = { _ in }
    var onClose: (String?) -> Void = { _ in }
    private var closed = false

    init(_ connection: NWConnection, dialed: Bool) {
        self.connection = connection
        self.dialed = dialed
    }

    func start() {
        connection.stateUpdateHandler = { [weak self] state in
            guard let self else { return }
            switch state {
            case .ready:
                self.onReady()
                self.readHead()
            case .failed(let error):
                self.end(error.localizedDescription)
            case .cancelled:
                self.end(nil)
            default:
                break
            }
        }
        connection.start(queue: .main)
    }

    func send(_ data: Data) {
        var length = UInt32(data.count).bigEndian
        connection.send(content: Data(bytes: &length, count: 4) + data, completion: .contentProcessed { [weak self] error in
            if let error { self?.end(error.localizedDescription) }
        })
    }

    func close() {
        closed = true
        connection.cancel()
    }

    private func end(_ why: String?) {
        guard !closed else { return }
        closed = true
        connection.cancel()
        onClose(why)
    }

    private func readHead() {
        connection.receive(minimumIncompleteLength: 4, maximumLength: 4) { [weak self] data, _, complete, error in
            guard let self else { return }
            guard let data, data.count == 4 else {
                return self.end(error?.localizedDescription)
            }
            let length = data.reduce(0) { $0 << 8 | Int($1) }
            // Больше самого большого файла (в письме он на треть длиннее)
            // с запасом на опись — не принимаем.
            guard length <= SyncLink.largest / 3 * 4 + 64 * 1024 * 1024 else {
                return self.end(T("пришло непонятное", "something unexpected arrived"))
            }
            if length == 0 { self.onFrame(Data()); return self.readHead() }
            self.readBody(length)
            _ = complete
        }
    }

    private func readBody(_ length: Int) {
        connection.receive(minimumIncompleteLength: length, maximumLength: length) { [weak self] data, _, _, error in
            guard let self else { return }
            guard let data, data.count == length else {
                return self.end(error?.localizedDescription)
            }
            self.onFrame(data)
            if !self.closed { self.readHead() }
        }
    }
}
