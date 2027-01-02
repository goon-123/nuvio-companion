import XCTest
@testable import CompanionKit

/// A TV's side of the conversation, as Android's adbd holds it.
private final class FakeTV: AdbStream, @unchecked Sendable {
    let knowsKey: Bool
    let answers: [(String, String)]
    private(set) var ran: [String] = []
    /// What the screen shows, one for each time it's read.
    var screens: [String] = []
    private(set) var offeredKey: Data?
    private var out = Data()
    private let lock = NSLock()

    init(knowsKey: Bool, answers: [(String, String)] = []) {
        self.knowsKey = knowsKey
        self.answers = answers
    }

    func write(_ data: Data) async throws {
        func word(_ index: Int) -> UInt32 {
            var value: UInt32 = 0
            for byte in 0..<4 { value |= UInt32(data[index * 4 + byte]) << UInt32(8 * byte) }
            return value
        }
        let payload = Data(data.dropFirst(24))
        XCTAssertEqual(Int(word(3)), payload.count)
        XCTAssertEqual(word(4), payload.reduce(0) { $0 + UInt32($1) }, "Older TVs check the sum")
        switch AdbMessage.Command(rawValue: word(0)) {
        case .connect: send(.init(command: .auth, first: 1, second: 0, payload: Data(0..<20)))
        case .auth where word(1) == 2:
            XCTAssertEqual(payload, Data("signed".utf8) + Data(0..<20))
            send(knowsKey ? .init(command: .connect, first: 0x0100_0000, second: 4096, payload: Data("device::".utf8))
                 : .init(command: .auth, first: 1, second: 0, payload: Data(0..<20)))
        case .auth:
            offeredKey = payload
            send(.init(command: .connect, first: 0x0100_0000, second: 4096))
        case .open:
            let command = String(decoding: payload.dropLast(), as: UTF8.self).replacingOccurrences(of: "shell:", with: "")
            ran.append(command)
            let id = word(1)
            send(.init(command: .okay, first: 77, second: id))
            // Something left over from another command is not part of this one's answer.
            send(.init(command: .write, first: 5, second: 9999, payload: Data("stray".utf8)))
            for part in (command.hasPrefix("uiautomator") && !screens.isEmpty ? screens.removeFirst() : answers.first { command.hasPrefix($0.0) }?.1 ?? "").split(separator: "|") {
                send(.init(command: .write, first: 77, second: id, payload: Data(part.utf8)))
            }
            send(.init(command: .close, first: 77, second: id))
        default: break
        }
    }

    private func send(_ message: AdbMessage) { lock.withLock { out += message.encoded } }

    func read(exactly count: Int) async throws -> Data {
        try lock.withLock {
            guard out.count >= count else { throw AdbError.closed }
            defer { out = Data(out.dropFirst(count)) }
            return Data(out.prefix(count))
        }
    }

    func close() {}
}

private struct FakeKey: AdbKey {
    var publicKey: Data { Data("key name\0".utf8) }
    func sign(token: Data) throws -> Data { Data("signed".utf8) + token }
}

private final class Flag: @unchecked Sendable { var on = false }

final class AdbTests: XCTestCase {
    private let find = "cmd package query-activities"
    private let heat = Title(kind: .movie, ids: .init(imdb: "tt0113277"), name: "Heat")

    func testPlaysOnATVThatKnowsThisPhone() async throws {
        let tv = FakeTV(knowsKey: true, answers: [(find, "com.nuvio.app/com.nuvio.|tv.MainActivity\n"), ("am start", "Starting: Intent { }\n")])
        let asked = Flag()
        let connection = try await AdbConnection.open(tv, key: FakeKey(), onAsk: { asked.on = true })
        try await connection.play(heat, episode: nil)
        XCTAssertFalse(asked.on)
        XCTAssertEqual(tv.ran[0], "input keyevent 224")
        XCTAssertTrue(tv.ran[2].hasPrefix("am start -n 'com.nuvio.app/com.nuvio.tv.MainActivity'"), tv.ran[2])
    }

    func testOpensAPageAndATrailer() async throws {
        let tv = FakeTV(knowsKey: true, answers: [(find, "com.nuvio.tv.test/com.nuvio.tv.MainActivity\n")])
        let connection = try await AdbConnection.open(tv, key: FakeKey())
        try await connection.showPage(of: heat)
        XCTAssertEqual(tv.ran.last, "am start -n 'com.nuvio.tv.test/com.nuvio.tv.MainActivity' -f 0x14008000 -a android.intent.action.VIEW -d 'nuvio://movie/tt0113277'")
        try await connection.play(Trailer(youtube: "2GfZl4kuVNI", name: nil)!)
        XCTAssertEqual(tv.ran.suffix(2), ["input keyevent 224", "am start -f 0x10000000 -a android.intent.action.VIEW -d 'https://www.youtube.com/watch?v=2GfZl4kuVNI'"])
        let without = try await AdbConnection.open(FakeTV(knowsKey: true, answers: [("am start", "Error: no\n")]), key: FakeKey())
        await assertThrows(AdbError.refused("The TV couldn't open YouTube: Error: no")) { try await without.play(Trailer(youtube: "2GfZl4kuVNI", name: nil)!) }
    }

    func testPressesNuviosTrailerButton() async throws {
        /// Nuvio's row of buttons: Play, add, watched, trailer. A tab lower down says Trailers too.
        func screen(selected: Int, trailer: Bool = true) -> String {
            let names = ["Play S2E4", "Add to library", "Mark watched"] + (trailer ? ["Play trailer"] : [])
            let buttons = names.enumerated().map { index, name in
                let inner = index == 0 ? "<node text=\"\(name)\" content-desc=\"\" focusable=\"false\" focused=\"false\" bounds=\"[120,610][280,650]\" />" : ""
                return "<node text=\"\" content-desc=\"\(index == 0 ? "" : name)\" focusable=\"true\" focused=\"\(index == selected)\" bounds=\"[\(100 + index * 220),600][\(300 + index * 220),660]\">\(inner)</node>"
            }
            return "<hierarchy><node text=\"\" content-desc=\"\" focusable=\"true\" focused=\"false\" bounds=\"[0,0][1920,1080]\">" + buttons.joined()
                + "<node text=\"Trailers\" content-desc=\"\" focusable=\"true\" focused=\"false\" bounds=\"[500,900][700,960]\" /></node></hierarchy>"
        }
        XCTAssertEqual(TVScreen(screen(selected: 0)).step(to: TVScreen.trailerWords), .right(3))
        XCTAssertEqual(TVScreen(screen(selected: 3)).step(to: TVScreen.trailerWords), .press)
        XCTAssertEqual(TVScreen(screen(selected: 0, trailer: false)).step(to: TVScreen.trailerWords), .notThere, "The tab isn't the button")
        XCTAssertEqual(TVScreen("").step(to: TVScreen.trailerWords), .notThere)
        for name in ["Reproducir tráiler", "Regarder la bande-annonce", "Трейлер", "予告編を再生"] {
            XCTAssertEqual(TVScreen(screen(selected: 0).replacingOccurrences(of: "Play trailer", with: name)).step(to: TVScreen.trailerWords), .right(3), name)
        }

        let tv = FakeTV(knowsKey: true, answers: [(find, "com.nuvio.tv.test/com.nuvio.tv.MainActivity\n")])
        tv.screens = ["", screen(selected: 0, trailer: false), screen(selected: 0), screen(selected: 2), screen(selected: 3)]
        try await AdbConnection.open(tv, key: FakeKey()).playTrailer(of: heat, pause: .zero)
        XCTAssertEqual(tv.ran.filter { $0.hasPrefix("input") }, ["input keyevent 224", "input keyevent 22 22 22", "input keyevent 22", "input keyevent 23"])

        let without = FakeTV(knowsKey: true, answers: [(find, "a/com.nuvio.tv.MainActivity\n"), ("uiautomator", screen(selected: 0, trailer: false))])
        do {
            try await AdbConnection.open(without, key: FakeKey()).playTrailer(of: heat, pause: .zero)
            XCTFail("There was no trailer")
        } catch { XCTAssertTrue(error.localizedDescription.contains("didn't show up")) }
        XCTAssertFalse(without.ran.contains("input keyevent 23"), "Never presses another button")

        let silent = FakeTV(knowsKey: true, answers: [(find, "a/com.nuvio.tv.MainActivity\n"), ("uiautomator", "ERROR: could not get idle state.\n")])
        do {
            try await AdbConnection.open(silent, key: FakeKey()).playTrailer(of: heat, pause: .zero)
            XCTFail("It couldn't see the screen")
        } catch { XCTAssertTrue(error.localizedDescription.contains("(ERROR: could not get idle state.)"), error.localizedDescription) }
    }

    func testOffersItsKeyToANewTV() async throws {
        let tv = FakeTV(knowsKey: false)
        let asked = Flag()
        _ = try await AdbConnection.open(tv, key: FakeKey(), onAsk: { asked.on = true })
        XCTAssertTrue(asked.on)
        XCTAssertEqual(tv.offeredKey, Data("key name\0".utf8))
    }

    func testSaysWhyItCouldNotPlay() async throws {
        let without = try await AdbConnection.open(FakeTV(knowsKey: true, answers: [(find, "No activities found\n")]), key: FakeKey())
        await assertThrows(AdbError.refused("Nuvio isn't installed on this TV.")) { try await without.play(heat, episode: nil) }
        let broken = try await AdbConnection.open(FakeTV(knowsKey: true, answers: [(find, "a/com.nuvio.tv.MainActivity\n"), ("am start", "Error: no\n")]), key: FakeKey())
        await assertThrows(AdbError.refused("The TV couldn't open Nuvio: Error: no")) { try await broken.play(heat, episode: nil) }
    }

    #if canImport(Security)
    func testKeyMatchesAndroidsEncodingAndOpenSSLsSignature() throws {
        let key = try SecurityAdbKey(stored: Data(base64Encoded: AdbVector.key)!, name: "me")
        XCTAssertEqual(String(decoding: try key.publicKey, as: UTF8.self), AdbVector.publicKey + " me\0")
        XCTAssertEqual(try key.sign(token: Data(0..<20)).base64EncodedString(), AdbVector.signature)
        XCTAssertNoThrow(try SecurityAdbKey(stored: try SecurityAdbKey.generate()).publicKey)
    }

    func testTypingMatchesTheReferenceLibrary() {
        XCTAssertEqual(RemoteSession.edit("hello", ime: 3, field: 2).map { String(format: "%02x", $0) }.joined(),
                       "aa0115080310021a0f0801120b080510051a0568656c6c6f")
    }
    #endif
}
