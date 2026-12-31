#if canImport(Network) && canImport(Security)
import Foundation
import Network
import Security

public final class NetworkAdbStream: AdbStream, @unchecked Sendable {
    private let connection: NWConnection
    private let queue = DispatchQueue(label: "adb.stream")

    private init(_ connection: NWConnection) { self.connection = connection }

    public static func connect(host: String, port: UInt16 = 5555, timeout: Int = 4) async throws -> NetworkAdbStream {
        let tcp = NWProtocolTCP.Options()
        tcp.connectionTimeout = timeout
        tcp.noDelay = true
        let stream = NetworkAdbStream(NWConnection(host: .init(host), port: .init(rawValue: port)!, using: NWParameters(tls: nil, tcp: tcp)))
        try await withCheckedThrowingContinuation { (done: CheckedContinuation<Void, Error>) in
            var answered = false
            func finish(_ result: Result<Void, Error>) {
                guard !answered else { return }
                answered = true
                done.resume(with: result)
            }
            stream.connection.stateUpdateHandler = { state in
                switch state {
                case .ready: finish(.success(()))
                case .waiting(let error), .failed(let error):
                    stream.connection.cancel()
                    finish(.failure(error))
                case .cancelled: finish(.failure(AdbError.closed))
                default: break
                }
            }
            stream.connection.start(queue: stream.queue)
        }
        return stream
    }

    public func write(_ data: Data) async throws {
        try await withCheckedThrowingContinuation { (done: CheckedContinuation<Void, Error>) in
            connection.send(content: data, completion: .contentProcessed { error in
                if let error { done.resume(throwing: error) } else { done.resume() }
            })
        }
    }

    public func read(exactly count: Int) async throws -> Data {
        try await withCheckedThrowingContinuation { done in
            connection.receive(minimumIncompleteLength: count, maximumLength: count) { data, _, _, error in
                if let data, data.count == count { done.resume(returning: data) } else { done.resume(throwing: error ?? AdbError.closed) }
            }
        }
    }

    public func close() { connection.cancel() }
}

public struct SecurityAdbKey: AdbKey, @unchecked Sendable {
    private let key: SecKey
    private let name: String

    /// `stored` is an RSA private key in PKCS #1 form.
    public init(stored: Data, name: String = "nuvio-companion") throws {
        var error: Unmanaged<CFError>?
        guard let key = SecKeyCreateWithData(stored as CFData, [
            kSecAttrKeyType: kSecAttrKeyTypeRSA, kSecAttrKeyClass: kSecAttrKeyClassPrivate, kSecAttrKeySizeInBits: 2048,
        ] as CFDictionary, &error) else { throw error!.takeRetainedValue() as Error }
        self.key = key
        self.name = name
    }

    public static func generate() throws -> Data {
        var error: Unmanaged<CFError>?
        guard let key = SecKeyCreateRandomKey([kSecAttrKeyType: kSecAttrKeyTypeRSA, kSecAttrKeySizeInBits: 2048] as CFDictionary, &error),
              let data = SecKeyCopyExternalRepresentation(key, &error) as Data? else { throw error!.takeRetainedValue() as Error }
        return data
    }

    public var publicKey: Data {
        get throws {
            guard let pub = SecKeyCopyPublicKey(key), let der = SecKeyCopyExternalRepresentation(pub, nil) as Data?,
                  let numbers = DER.rsaPublicKey(der),
                  let encoded = AdbPublicKey.encode(modulus: numbers.modulus, exponent: numbers.exponent.reduce(0) { $0 << 8 | UInt32($1) })
            else { throw AdbError.badAnswer }
            return Data("\(encoded.base64EncodedString()) \(name)\0".utf8)
        }
    }

    public func sign(token: Data) throws -> Data {
        var error: Unmanaged<CFError>?
        guard let signature = SecKeyCreateSignature(key, .rsaSignatureDigestPKCS1v15SHA1, token as CFData, &error) as Data? else {
            throw error!.takeRetainedValue() as Error
        }
        return signature
    }
}
#endif
