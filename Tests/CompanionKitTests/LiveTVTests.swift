#if os(Linux)
import Foundation
import Glibc
import XCTest
@testable import CompanionKit

/// Plays a title on a real TV, or an emulator. Runs only when the TV workflow says where one is.
final class LiveTVTests: XCTestCase {
    func testPlaysInNuvio() async throws {
        let place = ProcessInfo.processInfo.environment
        guard let port = place["TV_PORT"].flatMap(UInt16.init), let key = place["TV_KEY"] else { throw XCTSkip("No TV to play on") }
        let connection = try await AdbConnection.open(try SocketStream(port: port), key: FileKey(path: key), onAsk: { print("LIVE the TV asks to allow this key") })
        defer { connection.close() }
        let component = Nuvio.component(in: try await connection.shell(Nuvio.findCommand))
        print("LIVE component \(component ?? "none")")
        XCTAssertNotNil(component)
        if place["TV_TITLE"] == "movie" {
            try await connection.play(Title(kind: .movie, ids: .init(imdb: "tt0133093"), name: "The Matrix"), episode: nil)
        } else {
            try await connection.play(Title(kind: .series, ids: .init(imdb: "tt0903747"), name: "It's Breaking Bad"), episode: Episode(season: 2, number: 4, name: "Down"))
        }
    }
}

private final class SocketStream: AdbStream, @unchecked Sendable {
    private let socket: Int32

    init(port: UInt16) throws {
        socket = Glibc.socket(AF_INET, Int32(SOCK_STREAM.rawValue), 0)
        var address = sockaddr_in()
        address.sin_family = sa_family_t(AF_INET)
        address.sin_port = port.bigEndian
        address.sin_addr.s_addr = inet_addr("127.0.0.1")
        let result = withUnsafePointer(to: &address) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { connect(socket, $0, socklen_t(MemoryLayout<sockaddr_in>.size)) }
        }
        guard result == 0 else { throw ServiceError("Couldn't reach the emulator") }
        var limit = timeval(tv_sec: 30, tv_usec: 0)
        setsockopt(socket, SOL_SOCKET, SO_RCVTIMEO, &limit, socklen_t(MemoryLayout<timeval>.size))
    }

    func write(_ data: Data) async throws {
        let sent = data.withUnsafeBytes { send(socket, $0.baseAddress, data.count, 0) }
        guard sent == data.count else { throw AdbError.closed }
    }

    func read(exactly count: Int) async throws -> Data {
        var bytes = [UInt8](repeating: 0, count: count)
        guard recv(socket, &bytes, count, Int32(MSG_WAITALL.rawValue)) == count else { throw AdbError.closed }
        return Data(bytes)
    }

    func close() { _ = Glibc.close(socket) }
}

/// Signs with the key the emulator was started with.
private struct FileKey: AdbKey {
    let path: String
    var publicKey: Data { get throws { try Data(contentsOf: URL(fileURLWithPath: path + ".pub")) + [0] } }

    func sign(token: Data) throws -> Data {
        let input = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try token.write(to: input)
        let openssl = Process()
        openssl.executableURL = URL(fileURLWithPath: "/usr/bin/openssl")
        openssl.arguments = ["pkeyutl", "-sign", "-inkey", path, "-pkeyopt", "digest:sha1", "-in", input.path]
        let output = Pipe()
        openssl.standardOutput = output
        try openssl.run()
        let signature = output.fileHandleForReading.readDataToEndOfFile()
        openssl.waitUntilExit()
        return signature
    }
}
#endif
