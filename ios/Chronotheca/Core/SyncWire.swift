import Foundation
import CryptoKit
import Security

/// «Сверить», шаг 2 (P1207): шифрованный разговор двух устройств, код из
/// шести цифр и знакомые устройства (P1198, P1201). Без сети — сеть в
/// `SyncLink`; здесь то, что проверяется без неё (`SyncWireTests`).
///
/// Как устроено. У каждого устройства свой постоянный ключ (лежит в
/// «Связке ключей», с устройства не уходит). На каждую сверку оба делают
/// новую разовую пару ключей и обмениваются открытыми половинками,
/// подписанными постоянным ключом. Из них оба получают общий секрет —
/// им шифруется всё дальнейшее — и код: отпечаток обеих пар. Посредник в
/// чужой сети подставил бы свои ключи, и коды на двух экранах разошлись бы.
/// Человек сравнивает код и жмёт «Совпадает»; после этого устройства
/// помнят постоянные ключи друг друга, и в следующий раз код не нужен:
/// подделать подпись знакомого устройства нельзя.
final class SyncSession {

    /// Приветствие: разовый ключ, постоянный ключ и подпись.
    struct Hello: Codable {
        var v = 1
        var eph: Data
        var id: Data
        var sig: Data
    }

    enum Failure: Error { case badHello, badSignature, notReady, badMessage }

    private let identity: Curve25519.Signing.PrivateKey
    private let ephemeral = Curve25519.KeyAgreement.PrivateKey()
    private var sendKey: SymmetricKey?
    private var receiveKey: SymmetricKey?
    private var sent: UInt64 = 0
    private var received: UInt64 = 0

    /// Постоянный ключ другого устройства — после приветствия.
    private(set) var peer: Data?
    /// Код для сравнения: «123 456».
    private(set) var code: String?

    init(identity: Curve25519.Signing.PrivateKey) {
        self.identity = identity
    }

    private static let helloTag = Data("rollingdays sync hello".utf8)

    func hello() throws -> Data {
        let eph = ephemeral.publicKey.rawRepresentation
        let sig = try identity.signature(for: eph + Self.helloTag)
        return try JSONEncoder().encode(Hello(eph: eph, id: identity.publicKey.rawRepresentation, sig: sig))
    }

    /// Принять приветствие другого устройства: проверить подпись, вывести
    /// ключи и код.
    func accept(_ data: Data) throws {
        guard let hello = try? JSONDecoder().decode(Hello.self, from: data), hello.v == 1 else {
            throw Failure.badHello
        }
        let peerEph = try Curve25519.KeyAgreement.PublicKey(rawRepresentation: hello.eph)
        let peerID = try Curve25519.Signing.PublicKey(rawRepresentation: hello.id)
        guard peerID.isValidSignature(hello.sig, for: hello.eph + Self.helloTag) else {
            throw Failure.badSignature
        }
        let secret = try ephemeral.sharedSecretFromKeyAgreement(with: peerEph)
        let myEph = ephemeral.publicKey.rawRepresentation
        let myID = identity.publicKey.rawRepresentation
        let mineFirst = myEph.lexicographicallyPrecedes(hello.eph)
        let ephs = mineFirst ? myEph + hello.eph : hello.eph + myEph
        let ids = myID.lexicographicallyPrecedes(hello.id) ? myID + hello.id : hello.id + myID
        let transcript = ephs + ids
        let both = secret.hkdfDerivedSymmetricKey(using: SHA256.self, salt: transcript,
                                                  sharedInfo: Data("rollingdays sync v1".utf8),
                                                  outputByteCount: 64)
        let raw = both.withUnsafeBytes { Data($0) }
        let first = SymmetricKey(data: raw.prefix(32))
        let second = SymmetricKey(data: raw.suffix(32))
        sendKey = mineFirst ? first : second
        receiveKey = mineFirst ? second : first
        code = Self.code(for: transcript)
        peer = hello.id
    }

    /// Шесть цифр из отпечатка обеих пар ключей.
    static func code(for transcript: Data) -> String {
        let digest = Data(SHA256.hash(data: Data("rollingdays code".utf8) + transcript))
        let n = digest.prefix(4).reduce(UInt32(0)) { $0 << 8 | UInt32($1) } % 1_000_000
        return String(format: "%03d %03d", n / 1000, n % 1000)
    }

    /// Номер сообщения — его «одноразовое число»: повторить или
    /// переставить сообщения нельзя, они не откроются.
    private static func nonce(_ n: UInt64) throws -> ChaChaPoly.Nonce {
        var big = n.bigEndian
        return try ChaChaPoly.Nonce(data: Data(count: 4) + Data(bytes: &big, count: 8))
    }

    func seal(_ message: SyncMessage) throws -> Data {
        guard let sendKey else { throw Failure.notReady }
        let box = try ChaChaPoly.seal(try JSONEncoder().encode(message), using: sendKey,
                                      nonce: try Self.nonce(sent))
        sent += 1
        // Новый кусок с нуля: шифр — часть общего куска, и номера его байтов
        // начинались бы не с нуля.
        var out = Data()
        out.append(box.ciphertext)
        out.append(box.tag)
        return out
    }

    func open(_ data: Data) throws -> SyncMessage {
        guard let receiveKey else { throw Failure.notReady }
        guard data.count >= 16 else { throw Failure.badMessage }
        let box = try ChaChaPoly.SealedBox(nonce: try Self.nonce(received),
                                           ciphertext: data.dropLast(16), tag: data.suffix(16))
        let plain = try ChaChaPoly.open(box, using: receiveKey)
        received += 1
        guard let message = try? JSONDecoder().decode(SyncMessage.self, from: plain) else {
            throw Failure.badMessage
        }
        return message
    }
}

/// Сообщение сверки (внутри шифра).
struct SyncMessage: Codable, Equatable {
    enum Kind: String, Codable {
        /// «Совпадает» нажато (или устройство знакомое); `device` — «iPad».
        case confirm
        /// «Не совпадает».
        case reject
        /// Начавший просит опись.
        case wantManifest
        /// Опись: `files`, `unread`.
        case manifest
        /// Прислать файл `path`.
        case want
        /// Файл `path` с содержимым `data`; `aside` — куда отложить свой.
        case file
        /// Убрать `path` в корзину.
        case trash
        /// Сверка кончилась: `base` — отпечатки для следующей.
        case finish
        /// Сделано.
        case ok
        /// Не вышло: `text` — почему.
        case fail
    }

    var kind: Kind
    var device: String? = nil
    var files: Sync.Manifest? = nil
    var unread: [String]? = nil
    var path: String? = nil
    var data: Data? = nil
    var aside: String? = nil
    var base: [String: String]? = nil
    var text: String? = nil
    /// Память о правках дел и список повторов (P1448) — с описью и с концом
    /// сверки. Прежняя сборка их не пришлёт и не заметит.
    var edits: EditLog? = nil
    var series: [Series]? = nil
}

/// Постоянный ключ устройства и знакомые устройства — в «Связке ключей»,
/// только на этом устройстве (не уходят в iCloud) и только после первой
/// разблокировки (P1198).
enum SyncKeys {

    struct Peer: Codable, Equatable, Identifiable {
        /// Постоянный ключ, base64.
        var id: String
        /// «iPad», «iPhone».
        var device: String
        var added: Date
    }

    private static let identityItem = "sync.identity"
    private static let peersItem = "sync.peers"

    static func identity() -> Curve25519.Signing.PrivateKey {
        if let raw = read(identityItem), let key = try? Curve25519.Signing.PrivateKey(rawRepresentation: raw) {
            return key
        }
        let key = Curve25519.Signing.PrivateKey()
        write(identityItem, key.rawRepresentation)
        return key
    }

    static func peers() -> [Peer] {
        guard let raw = read(peersItem), let list = try? JSONDecoder().decode([Peer].self, from: raw) else { return [] }
        return list
    }

    static func knows(_ id: Data) -> Bool {
        peers().contains { $0.id == id.base64EncodedString() }
    }

    static func remember(_ id: Data, device: String) {
        var list = peers().filter { $0.id != id.base64EncodedString() }
        list.append(Peer(id: id.base64EncodedString(), device: device, added: Date()))
        if let raw = try? JSONEncoder().encode(list) { write(peersItem, raw) }
    }

    static func forget(_ peer: Peer) {
        let list = peers().filter { $0.id != peer.id }
        if let raw = try? JSONEncoder().encode(list) { write(peersItem, raw) }
        SyncBase.forget(peer.id)
    }

    private static func query(_ item: String) -> [String: Any] {
        [kSecClass as String: kSecClassGenericPassword,
         kSecAttrService as String: "com.kobiashvili.diary.sync",
         kSecAttrAccount as String: item]
    }

    private static func read(_ item: String) -> Data? {
        var q = query(item)
        q[kSecReturnData as String] = true
        q[kSecMatchLimit as String] = kSecMatchLimitOne
        var out: CFTypeRef?
        if SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess, let data = out as? Data { return data }
        return spare(item).flatMap { try? Data(contentsOf: $0) }
    }

    private static func write(_ item: String, _ data: Data) {
        let q = query(item)
        let update: [String: Any] = [kSecValueData as String: data]
        var status = SecItemUpdate(q as CFDictionary, update as CFDictionary)
        if status == errSecItemNotFound {
            var add = q
            add[kSecValueData as String] = data
            add[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
            status = SecItemAdd(add as CFDictionary, nil)
        }
        guard let url = spare(item) else { return }
        if status == errSecSuccess {
            try? FileManager.default.removeItem(at: url)
            return
        }
        // «Связка ключей» не приняла (так в симуляторе, P1208): иначе каждая
        // сверка была бы первой — удалённое возвращалось бы. Тогда — файлом
        // в служебной папке приложения, не в архиве, с защитой файла.
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        if (try? data.write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])) == nil {
            try? data.write(to: url, options: .atomic)
        }
    }

    private static func spare(_ item: String) -> URL? {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first?
            .appendingPathComponent("Sync").appendingPathComponent(item)
    }
}

/// Отпечатки прошлой сверки с каждым знакомым устройством (P1206) — файлом
/// в служебной папке приложения, не в архиве: у каждого устройства свои.
enum SyncBase {

    private static func file(_ peer: String) -> URL? {
        guard let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first else {
            return nil
        }
        let name = Data(SHA256.hash(data: Data(peer.utf8))).prefix(12).map { String(format: "%02x", $0) }.joined()
        return dir.appendingPathComponent("Sync").appendingPathComponent(name + ".json")
    }

    static func load(_ peer: String) -> [String: String] {
        guard let url = file(peer), let raw = try? Data(contentsOf: url),
              let base = try? JSONDecoder().decode([String: String].self, from: raw) else { return [:] }
        return base
    }

    static func save(_ base: [String: String], for peer: String) {
        guard let url = file(peer), let raw = try? JSONEncoder().encode(base) else { return }
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        // Защита файла есть не везде (симулятор): тогда — просто записать.
        if (try? raw.write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])) == nil {
            try? raw.write(to: url, options: .atomic)
        }
    }

    static func forget(_ peer: String) {
        if let url = file(peer) { try? FileManager.default.removeItem(at: url) }
    }
}
