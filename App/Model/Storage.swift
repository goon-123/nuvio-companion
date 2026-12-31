import CompanionKit
import Foundation
import Security

/// Small secrets: the Simkl sign-in and the key TVs know this phone by.
enum Keychain {
    private static func item(_ name: String) -> [CFString: Any] {
        [kSecClass: kSecClassGenericPassword, kSecAttrService: "nuvio-companion", kSecAttrAccount: name]
    }

    static func read(_ name: String) -> Data? {
        var out: CFTypeRef?
        let query = item(name).merging([kSecReturnData: true]) { a, _ in a }
        return SecItemCopyMatching(query as CFDictionary, &out) == errSecSuccess ? out as? Data : nil
    }

    static func write(_ name: String, _ data: Data?) {
        SecItemDelete(item(name) as CFDictionary)
        guard let data else { return }
        let new = item(name).merging([kSecValueData: data, kSecAttrAccessible: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly]) { a, _ in a }
        SecItemAdd(new as CFDictionary, nil)
    }
}

/// Keeps the token in memory too, since it's read on every request.
final class KeychainTokens: SimklTokenStore, @unchecked Sendable {
    private let lock = NSLock()
    private var token: SimklToken?

    init() { token = Keychain.read("simkl").flatMap { try? JSONDecoder().decode(SimklToken.self, from: $0) } }

    func load() -> SimklToken? { lock.withLock { token } }

    func save(_ token: SimklToken?) {
        lock.withLock {
            self.token = token
            Keychain.write("simkl", token.flatMap { try? JSONEncoder().encode($0) })
        }
    }
}

/// Copies of what was loaded, so the app opens with something on screen.
struct DiskStore {
    let folder: URL

    init(name: String = "Companion") {
        folder = URL.applicationSupportDirectory.appending(path: name)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }

    func read<T: Decodable>(_ name: String, as type: T.Type) -> T? {
        (try? Data(contentsOf: folder.appending(path: name + ".json"))).flatMap { try? JSONDecoder().decode(type, from: $0) }
    }

    func write<T: Encodable>(_ name: String, _ value: T) {
        try? JSONEncoder().encode(value).write(to: folder.appending(path: name + ".json"), options: .atomic)
    }

    func remove(_ name: String) { try? FileManager.default.removeItem(at: folder.appending(path: name + ".json")) }
}
