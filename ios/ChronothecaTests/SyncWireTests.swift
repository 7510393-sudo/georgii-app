import XCTest
import CryptoKit
@testable import Chronotheca

/// «Сверить», шаг 2 (P1207): код, шифр, подпись — без сети.
final class SyncWireTests: XCTestCase {

    private func pair() throws -> (SyncSession, SyncSession) {
        let a = SyncSession(identity: Curve25519.Signing.PrivateKey())
        let b = SyncSession(identity: Curve25519.Signing.PrivateKey())
        let helloA = try a.hello()
        let helloB = try b.hello()
        try a.accept(helloB)
        try b.accept(helloA)
        return (a, b)
    }

    func testBothSeeTheSameSixDigitCode() throws {
        let (a, b) = try pair()
        XCTAssertNotNil(a.code)
        XCTAssertEqual(a.code, b.code)
        XCTAssertEqual(a.code?.filter(\.isNumber).count, 6)
    }

    func testMiddlemanGetsAnotherCode() throws {
        // Посредник отвечает каждому своим ключом: у двух людей коды разные.
        let a = SyncSession(identity: Curve25519.Signing.PrivateKey())
        let b = SyncSession(identity: Curve25519.Signing.PrivateKey())
        let toA = SyncSession(identity: Curve25519.Signing.PrivateKey())
        let toB = SyncSession(identity: Curve25519.Signing.PrivateKey())
        try a.accept(try toA.hello())
        try toA.accept(try a.hello())
        try b.accept(try toB.hello())
        try toB.accept(try b.hello())
        XCTAssertNotEqual(a.code, b.code)
    }

    func testMessagesGoBothWays() throws {
        let (a, b) = try pair()
        let sent = SyncMessage(kind: .file, path: "Diary/2026/2026-12-06.md", data: Data("Привет".utf8))
        XCTAssertEqual(try b.open(try a.seal(sent)), sent)
        let back = SyncMessage(kind: .ok)
        XCTAssertEqual(try a.open(try b.seal(back)), back)
        XCTAssertEqual(try b.open(try a.seal(back)), back)
    }

    func testTamperedMessageDoesNotOpen() throws {
        let (a, b) = try pair()
        var sealed = try a.seal(SyncMessage(kind: .trash, path: "Diary/2026/2026-12-06.md"))
        sealed[sealed.startIndex + 3] ^= 1
        XCTAssertThrowsError(try b.open(sealed))
    }

    func testRepeatedMessageDoesNotOpen() throws {
        let (a, b) = try pair()
        let sealed = try a.seal(SyncMessage(kind: .trash, path: "Diary/2026/2026-12-06.md"))
        XCTAssertNoThrow(try b.open(sealed))
        XCTAssertThrowsError(try b.open(sealed))
    }

    func testOwnMessageDoesNotOpenAsTheirs() throws {
        // Своё же сообщение, отражённое назад, не открывается: ключи в две
        // стороны разные.
        let (a, _) = try pair()
        let sealed = try a.seal(SyncMessage(kind: .ok))
        XCTAssertThrowsError(try a.open(sealed))
    }

    func testForgedHelloIsRefused() throws {
        let a = SyncSession(identity: Curve25519.Signing.PrivateKey())
        let b = SyncSession(identity: Curve25519.Signing.PrivateKey())
        var hello = try JSONDecoder().decode(SyncSession.Hello.self, from: try b.hello())
        // Чужой разовый ключ под подписью знакомого устройства.
        hello.eph = Curve25519.KeyAgreement.PrivateKey().publicKey.rawRepresentation
        XCTAssertThrowsError(try a.accept(try JSONEncoder().encode(hello)))
        XCTAssertNil(a.code)
    }

    func testNothingOpensBeforeHello() {
        let a = SyncSession(identity: Curve25519.Signing.PrivateKey())
        XCTAssertThrowsError(try a.seal(SyncMessage(kind: .ok)))
    }

    func testAsideNameKeepsExtension() {
        XCTAssertEqual(SyncLink.aside("Photos/2026/12/a.heic", device: "iPad"), "Photos/2026/12/a (iPad).heic")
        XCTAssertEqual(SyncLink.aside("Documents/notes", device: "iPhone"), "Documents/notes (iPhone)")
        // Имя устройства не уводит путь в сторону.
        XCTAssertTrue(Sync.isSafe(SyncLink.aside("Photos/a.jpg", device: "../../x")))
        // Имя занято — номер.
        XCTAssertEqual(SyncLink.aside("Photos/a.jpg", device: "iPhone", taken: ["Photos/a (iPhone).jpg"]),
                       "Photos/a (iPhone 2).jpg")
    }
}
