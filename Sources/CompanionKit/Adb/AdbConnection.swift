import Foundation

public protocol AdbStream: AnyObject, Sendable {
    func write(_ data: Data) async throws
    func read(exactly count: Int) async throws -> Data
    func close()
}

/// The key the TV remembers when "Always allow" is ticked.
public protocol AdbKey: Sendable {
    /// Android's own encoding of the public key, then a name for it.
    var publicKey: Data { get throws }
    /// An RSA signature (PKCS #1 v1.5, SHA-1) of a token that already stands for the hash.
    func sign(token: Data) throws -> Data
}

public enum AdbError: LocalizedError, Equatable {
    case notAllowed, needsTLS, closed, badAnswer, refused(String)

    public var errorDescription: String? {
        switch self {
        case .notAllowed: "The TV didn't allow this iPhone. Choose Allow in the message on the TV, then try again."
        case .needsTLS: "The TV only offers Wireless debugging. Turn on USB debugging in its Developer options."
        case .closed: "The TV closed the connection."
        case .badAnswer: "The TV sent something unexpected."
        case .refused(let reason): reason
        }
    }
}

struct AdbMessage: Equatable {
    enum Command: UInt32 {
        case connect = 0x4e58_4e43, auth = 0x4854_5541, open = 0x4e45_504f, okay = 0x5941_4b4f
        case close = 0x4553_4c43, write = 0x4554_5257, tls = 0x534c_5453
    }

    var command: Command
    var first: UInt32
    var second: UInt32
    var payload = Data()

    var encoded: Data {
        var out = Data()
        let sum = payload.reduce(UInt32(0)) { $0 &+ UInt32($1) }
        for value in [command.rawValue, first, second, UInt32(payload.count), sum, command.rawValue ^ 0xffff_ffff] {
            withUnsafeBytes(of: value.littleEndian) { out.append(contentsOf: $0) }
        }
        return out + payload
    }

    static func read(from stream: AdbStream) async throws -> AdbMessage {
        let header = [UInt8](try await stream.read(exactly: 24))
        func word(_ index: Int) -> UInt32 {
            var value: UInt32 = 0
            for byte in 0..<4 { value |= UInt32(header[index * 4 + byte]) << UInt32(8 * byte) }
            return value
        }
        guard let command = Command(rawValue: word(0)), word(5) == word(0) ^ 0xffff_ffff, word(3) <= 1 << 20 else { throw AdbError.badAnswer }
        let payload = word(3) == 0 ? Data() : try await stream.read(exactly: Int(word(3)))
        return AdbMessage(command: command, first: word(1), second: word(2), payload: payload)
    }
}

/// Runs commands on a TV that has USB debugging on, over the network.
public actor AdbConnection {
    private let stream: AdbStream
    private var lastID: UInt32 = 0

    private init(stream: AdbStream) { self.stream = stream }

    /// `onAsk` is called when the TV shows its "Allow USB debugging?" message.
    public static func open(_ stream: AdbStream, key: AdbKey, onAsk: @Sendable () -> Void = {}) async throws -> AdbConnection {
        try await stream.write(AdbMessage(command: .connect, first: 0x0100_0000, second: 256 * 1024, payload: Data("host::\0".utf8)).encoded)
        var signed = false
        while true {
            let answer = try await AdbMessage.read(from: stream)
            switch answer.command {
            case .connect:
                return AdbConnection(stream: stream)
            case .tls:
                throw AdbError.needsTLS
            case .auth where answer.first == 1 && !signed:
                signed = true
                try await stream.write(AdbMessage(command: .auth, first: 2, second: 0, payload: key.sign(token: answer.payload)).encoded)
            case .auth where answer.first == 1:
                // It doesn't know this key yet: hand it over, and wait for the person at the TV.
                onAsk()
                try await stream.write(AdbMessage(command: .auth, first: 3, second: 0, payload: key.publicKey).encoded)
            default:
                throw AdbError.badAnswer
            }
        }
    }

    @discardableResult
    public func shell(_ command: String) async throws -> String {
        lastID += 1
        let local = lastID
        try await stream.write(AdbMessage(command: .open, first: local, second: 0, payload: Data("shell:\(command)\0".utf8)).encoded)
        var output = Data()
        while true {
            let answer = try await AdbMessage.read(from: stream)
            guard answer.second == local else { continue }
            switch answer.command {
            case .okay: continue
            case .write:
                output.append(answer.payload)
                try await stream.write(AdbMessage(command: .okay, first: local, second: answer.first).encoded)
            case .close:
                if answer.first != 0 { try await stream.write(AdbMessage(command: .close, first: local, second: answer.first).encoded) }
                return String(decoding: output, as: UTF8.self)
            default: throw AdbError.badAnswer
            }
        }
    }

    public nonisolated func close() { stream.close() }
}

extension AdbConnection {
    /// Wakes the TV and plays the title in Nuvio.
    public func play(_ title: Title, episode: Episode?) async throws {
        try await openNuvio { Nuvio.playCommand(title, episode: episode, component: $0) }
    }

    /// Wakes the TV and opens the title's page in Nuvio, without playing anything.
    public func showPage(of title: Title) async throws {
        try await openNuvio { Nuvio.openCommand(title, component: $0) }
    }

    /// Opens the title's page and presses Nuvio's own Play trailer button. Nuvio has no link to a trailer, so this
    /// looks at the screen, and only presses OK once that button is the selected one.
    public func playTrailer(of title: Title, pause: Duration = .seconds(1.5)) async throws {
        try await showPage(of: title)
        // What was on before goes away first.
        try await Task.sleep(for: pause * 2)
        // Nuvio adds the button only after it has found a trailer, which can take a while the first time.
        var answer = ""
        for _ in 0..<25 {
            answer = try await shell(TVScreen.readCommand)
            // Something else was asked for meanwhile: its page is not the one to press on.
            try Task.checkCancellation()
            switch TVScreen(answer).step(to: TVScreen.trailerWords) {
            case .press:
                try await shell("input keyevent 23")
                return
            case .right(let count): try await shell("input keyevent" + String(repeating: " 22", count: count))
            case .left(let count): try await shell("input keyevent" + String(repeating: " 21", count: count))
            case .notThere: try await Task.sleep(for: pause)
            }
        }
        guard answer.contains("<hierarchy") else {
            let reason = answer.trimmingCharacters(in: .whitespacesAndNewlines).prefix(160)
            throw AdbError.refused("Nuvio's page is open, but this TV didn't say what's on its screen\(reason.isEmpty ? "" : " (\(reason))"). Choose Play trailer there.")
        }
        throw AdbError.refused("Nuvio's page is open, but its Play trailer button didn't show up. Tap Trailer to play it in YouTube instead.")
    }

    /// Wakes the TV and plays a trailer in its YouTube app.
    public func play(_ trailer: Trailer) async throws {
        try await shell(Nuvio.wakeCommand)
        try await start(Nuvio.trailerCommand(trailer), app: "YouTube")
    }

    private func openNuvio(_ makeCommand: (String) -> String?) async throws {
        try await shell(Nuvio.wakeCommand)
        guard let component = Nuvio.component(in: try await shell(Nuvio.findCommand)) else {
            throw AdbError.refused("Nuvio isn't installed on this TV.")
        }
        guard let command = makeCommand(component) else {
            throw AdbError.refused("Nuvio can't open this title: it has no IMDb or TMDB id.")
        }
        try await start(command, app: "Nuvio")
    }

    private func start(_ command: String, app: String) async throws {
        let answer = try await shell(command)
        if answer.contains("Error") || answer.contains("Exception") {
            throw AdbError.refused("The TV couldn't open \(app): \(answer.trimmingCharacters(in: .whitespacesAndNewlines).prefix(200))")
        }
    }
}
