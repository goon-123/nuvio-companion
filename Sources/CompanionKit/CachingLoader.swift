import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// Keeps what the public catalogs answer, so going back to something doesn't load it again and an old copy stands in
/// when there's no connection. Nothing from a person's own account is kept here.
public final class CachingLoader: HTTPLoading, @unchecked Sendable {
    private struct Entry: Codable { var at: Date, status: Int, headers: [String: String], body: Data }

    private let inner: HTTPLoading
    private let folder: URL
    private let now: @Sendable () -> Date
    private let lock = NSLock()
    private var running: [String: Task<HTTPResponse, Error>] = [:]

    public init(_ inner: HTTPLoading, folder: URL, now: @escaping @Sendable () -> Date = { Date() }) {
        self.inner = inner
        self.folder = folder
        self.now = now
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }

    /// How long an answer stays good, or nothing when it must not be kept.
    static func lifetime(of request: URLRequest) -> TimeInterval? {
        guard (request.httpMethod ?? "GET") == "GET", let url = request.url else { return nil }
        let hour = 3600.0
        switch url.host ?? "" {
        case "data.simkl.in": return hour
        case "v3-cinemeta.strem.io": return 12 * hour
        case "query.wikidata.org": return 7 * 24 * hour
        case "api.simkl.com":
            if url.path == "/redirect" { return 7 * 24 * hour }
            if url.path.contains("/genres/") { return 24 * hour }
            return ["/movies/", "/tv/", "/anime/"].contains { url.path.hasPrefix($0) } ? 6 * hour : nil
        default: return nil
        }
    }

    /// The address without who's asking. The same everywhere, unlike Swift's own hashes.
    public static func key(_ url: URL) -> String {
        var parts = URLComponents(url: url, resolvingAgainstBaseURL: false)
        let asked = parts?.queryItems?.filter { !["client_id", "app-name", "app-version"].contains($0.name) }
        parts?.queryItems = asked
        var hash: UInt64 = 0xcbf2_9ce4_8422_2325
        for byte in (parts?.string ?? url.absoluteString).utf8 { hash = (hash ^ UInt64(byte)) &* 0x100_0000_01b3 }
        return String(hash, radix: 16)
    }

    public func load(_ request: URLRequest) async throws -> HTTPResponse {
        guard let lifetime = Self.lifetime(of: request), let url = request.url else { return try await inner.load(request) }
        let key = Self.key(url)
        let file = folder.appendingPathComponent(key)
        let kept = (try? Data(contentsOf: file)).flatMap { try? PropertyListDecoder().decode(Entry.self, from: $0) }
        let old = kept.map { HTTPResponse(status: $0.status, body: $0.body, headers: $0.headers) }
        if let kept, let old, now().timeIntervalSince(kept.at) < lifetime { return old }
        // Two screens asking for the same thing share one request.
        let task = lock.withLock { () -> Task<HTTPResponse, Error> in
            if let task = running[key] { return task }
            let task = Task { [inner] in try await inner.load(request) }
            running[key] = task
            return task
        }
        defer { lock.withLock { running[key] = nil } }
        do {
            let answer = try await task.value
            if answer.status == 200 || (300..<400).contains(answer.status) {
                let encoder = PropertyListEncoder()
                encoder.outputFormat = .binary
                let headers = answer.headers.filter { $0.key == "location" }
                try? encoder.encode(Entry(at: now(), status: answer.status, headers: headers, body: answer.body)).write(to: file, options: .atomic)
                return answer
            }
            return answer.status == 429 || answer.status >= 500 ? old ?? answer : answer
        } catch {
            guard let old, !Task.isCancelled else { throw error }
            return old
        }
    }

    /// Lets go of what hasn't been renewed in two weeks.
    public func tidy() {
        let files = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: [.contentModificationDateKey])) ?? []
        for file in files {
            let at = (try? file.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate ?? .distantPast
            if now().timeIntervalSince(at) > 14 * 86_400 { try? FileManager.default.removeItem(at: file) }
        }
    }
}
