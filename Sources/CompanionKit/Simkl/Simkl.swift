import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

public struct SimklToken: Codable, Equatable, Sendable {
    public var access: String
    /// Only the newer sign-in has these.
    public var refresh: String?
    public var expiresAt: Date?

    public init(access: String, refresh: String? = nil, expiresAt: Date? = nil) {
        self.access = access
        self.refresh = refresh
        self.expiresAt = expiresAt
    }

    func needsRefresh(now: Date) -> Bool { refresh != nil && (expiresAt ?? .distantPast).timeIntervalSince(now) < 2 * 86_400 }
}

/// A code to type on simkl.com, and what to ask with until it's approved.
public struct SimklCode: Equatable, Sendable {
    public var code: String
    /// Has the code filled in, when Simkl gives such a link.
    public var page: URL
    public var interval: Int
    public var expiresAt: Date
    var device: String?
}

public enum SimklError: LocalizedError, Equatable {
    case noClientID, unknownClientID, codeExpired, signedOut, dailyLimit, server(Int)

    public var errorDescription: String? {
        switch self {
        case .noClientID: "Add your Simkl Client ID first."
        case .unknownClientID: "Simkl doesn't know this Client ID. Check that all of it was copied."
        case .codeExpired: "The code ran out. Start again for a new one."
        case .signedOut: "Simkl signed this app out. Connect again."
        case .dailyLimit: "Today's free Simkl requests are used up. It works again tomorrow, and nothing is lost."
        case .server(let status): "Simkl answered \(status). Try again in a moment."
        }
    }
}

/// Where the sign-in is kept: the Keychain in the app, memory in tests.
public protocol SimklTokenStore: Sendable {
    func load() -> SimklToken?
    func save(_ token: SimklToken?)
}

public actor Simkl {
    public static let appName = "nuvio-companion"
    public static let appVersion = "0.2"

    private let http: HTTPLoading
    private let store: SimklTokenStore
    private let now: @Sendable () -> Date
    public private(set) var clientID: String
    private var refreshing: Task<SimklToken, Error>?
    private var pages: [Int: Data] = [:]
    private var known: [String: (SimklType, Int)] = [:]

    public init(clientID: String, http: HTTPLoading, store: SimklTokenStore, now: @escaping @Sendable () -> Date = { Date() }) {
        self.clientID = clientID
        self.http = http
        self.store = store
        self.now = now
    }

    public func use(clientID: String) { self.clientID = clientID.trimmingCharacters(in: .whitespacesAndNewlines) }
    public nonisolated var isConnected: Bool { store.load() != nil }

    // MARK: Signing in

    /// Asks for a code. Client IDs made since late 2026 only take the newer sign-in; older ones only take the first.
    public func startSignIn() async throws -> SimklCode {
        guard !clientID.isEmpty else { throw SimklError.noClientID }
        struct Answer: Decodable {
            let device_code: String?, user_code: String?, verification_uri: String?, verification_url: String?, verification_uri_complete: String?
            let expires_in: Int?, interval: Int?
        }
        func code(_ answer: Answer, device: Bool) throws -> SimklCode {
            guard let code = answer.user_code, let page = (answer.verification_uri_complete ?? answer.verification_uri ?? answer.verification_url).flatMap(URL.init(string:)) else {
                throw SimklError.unknownClientID
            }
            return SimklCode(code: code, page: page, interval: max(answer.interval ?? 5, 1),
                             expiresAt: now().addingTimeInterval(Double(answer.expires_in ?? 900)), device: device ? answer.device_code : nil)
        }
        let new = try await form("/oauth2/device", ["client_id": clientID, "scope": "media:read media:write"])
        if new.status == 200, let answer = try? JSONDecoder().decode(Answer.self, from: new.body) { return try code(answer, device: true) }
        guard (400..<500).contains(new.status) else { throw SimklError.server(new.status) }
        let old = try await http.load(request("/oauth/pin"))
        guard old.status == 200, let answer = try? JSONDecoder().decode(Answer.self, from: old.body) else { throw SimklError.unknownClientID }
        return try code(answer, device: false)
    }

    /// Whether the code has been approved on simkl.com yet.
    public func checkSignIn(_ code: SimklCode) async throws -> Bool {
        guard now() < code.expiresAt else { throw SimklError.codeExpired }
        if let device = code.device {
            let answer = try await form("/oauth2/token", ["grant_type": "urn:ietf:params:oauth:grant-type:device_code",
                                                          "client_id": clientID, "device_code": device])
            if answer.status == 200 {
                store.save(try token(answer.body))
                return true
            }
            switch errorCode(answer.body) {
            case "authorization_pending", "slow_down": return false
            case "expired_token", "access_denied": throw SimklError.codeExpired
            default: throw SimklError.server(answer.status)
            }
        }
        struct Answer: Decodable { let result: String?, access_token: String? }
        let answer = try await http.load(request("/oauth/pin/\(Cinemeta.escape(code.code))"))
        guard answer.status == 200, let body = try? JSONDecoder().decode(Answer.self, from: answer.body) else { throw SimklError.server(answer.status) }
        guard body.result == "OK", let access = body.access_token, !access.isEmpty else { return false }
        store.save(SimklToken(access: access))
        return true
    }

    public func signOut() async {
        if let token = store.load(), token.refresh != nil { _ = try? await form("/oauth2/revoke", ["client_id": clientID, "token": token.access]) }
        store.save(nil)
    }

    private func token(_ body: Data, keeping refresh: String? = nil) throws -> SimklToken {
        struct Answer: Decodable { let access_token: String, refresh_token: String?, expires_in: Int? }
        let answer = try JSONDecoder().decode(Answer.self, from: body)
        return SimklToken(access: answer.access_token, refresh: answer.refresh_token ?? refresh,
                          expiresAt: now().addingTimeInterval(Double(answer.expires_in ?? 7 * 86_400)))
    }

    /// The access token, renewed first when it's about to run out. Renewing ends the old one, so it happens once at a time.
    private func access(renew: Bool = false) async throws -> String {
        guard let token = store.load() else { throw SimklError.signedOut }
        guard let refresh = token.refresh, renew || token.needsRefresh(now: now()) else { return token.access }
        if let refreshing { return try await refreshing.value.access }
        let task = Task { () throws -> SimklToken in
            let answer = try await form("/oauth2/token", ["grant_type": "refresh_token", "client_id": clientID, "refresh_token": refresh])
            if answer.status == 200 {
                let new = try self.token(answer.body, keeping: refresh)
                store.save(new)
                return new
            }
            if ["invalid_grant", "invalid_client", "invalid_token"].contains(errorCode(answer.body)) {
                store.save(nil)
                throw SimklError.signedOut
            }
            throw SimklError.server(answer.status)
        }
        refreshing = task
        defer { refreshing = nil }
        return try await task.value.access
    }

    // MARK: The person's library

    /// Brings the saved copy up to date. When nothing changed this costs one request; otherwise only the changes are read.
    public func sync(_ saved: SimklLibrary) async throws -> SimklLibrary {
        let activities = try JSONDecoder().decode(SimklActivities.self, from: try await personal("/sync/activities"))
        var library = saved
        library.checkedAt = now()
        var saved = saved
        if saved.format != SimklLibrary.currentFormat {
            saved.watermark = nil
            library.format = SimklLibrary.currentFormat
        }
        guard saved.watermark == nil || activities.all != saved.watermark else { return library }

        let detail = ["extended": "full_anime_seasons", "episode_watched_at": "yes", "episode_tvdb_id": "yes",
                      "include_all_episodes": "yes", "language": "en"]
        if let watermark = saved.watermark {
            let changed = try SimklAllItems.read(try await personal("/sync/all-items", detail.merging(["date_from": watermark]) { a, _ in a })).items
            let ids = Set(changed.map(\.id))
            library.items = library.items.filter { !ids.contains($0.id) } + changed
            if activities.removals != saved.removals {
                struct Current: Decodable { let shows: Lossy<Entry>?, movies: Lossy<Entry>?, anime: Lossy<Entry>? }
                struct Entry: Decodable {
                    let show: Media?, movie: Media?
                    struct Media: Decodable { let ids: [String: Loose] }
                    var id: Int? { (movie ?? show).flatMap { ($0.ids["simkl"] ?? $0.ids["simkl_id"])?.int } }
                }
                let body = try await personal("/sync/all-items", ["extended": "simkl_ids_only"])
                // An answer that can't be read must not empty the library.
                if let current = try? JSONDecoder().decode(Current.self, from: body) {
                    let left = Set(([current.shows, current.movies, current.anime].compactMap { $0 }).flatMap { $0.items.compactMap(\.id) })
                    if !left.isEmpty { library.items.removeAll { $0.title.ids.simkl.map { !left.contains($0) } ?? false } }
                }
            }
        } else {
            library.items = []
            for type in SimklType.allCases {
                let path = "/sync/all-items/\(type.rawValue)"
                do {
                    library.items += try SimklAllItems.read(try await personal(path, detail)).items
                } catch SimklError.server(400) {
                    // Too many episodes for one answer: leave out the ones Simkl only assumes were watched.
                    library.items += try SimklAllItems.read(try await personal(path, detail.merging(["include_all_episodes": "original"]) { _, b in b })).items
                }
            }
        }
        if let paused = try? JSONDecoder().decode(Lossy<SimklPlayback>.self, from: try await personal("/sync/playback")) {
            library.paused = paused.items.compactMap(\.item)
        }
        library.watermark = activities.all
        library.removals = activities.removals
        return library
    }

    public func add(_ title: Title, to status: SimklStatus) async throws {
        try await send("/sync/add-to-list", title, ["to": status.rawValue])
    }

    /// Marks a movie, or every episode of a series that's out. Simkl puts it on the right list itself: a series still
    /// running stays under Watching. `episodes` are the ones out so far, for anime, where each season is its own page.
    public func markWatched(_ title: Title, episodes: [Episode] = []) async throws {
        if title.kind == .series, !episodes.isEmpty, await isAnime(title) { return try await mark(episodes, of: title, watched: true) }
        try await send("/sync/history", title, title.kind == .series ? ["status": SimklStatus.completed.rawValue] : [:])
    }

    /// Marks these episodes, or takes the marks off.
    public func mark(_ episodes: [Episode], of title: Title, watched: Bool) async throws {
        guard !episodes.isEmpty else { return }
        let seasons = Dictionary(grouping: episodes, by: \.season).sorted { $0.key < $1.key }.map { season, list -> [String: Any] in
            ["number": season, "episodes": list.map(\.number).sorted().map { ["number": $0] }]
        }
        var more: [String: Any] = ["seasons": seasons]
        var title = title
        if await isAnime(title) {
            // Simkl counts anime its own way and has a page for each season; this says the numbers are everyone else's.
            more["use_tvdb_anime_seasons"] = true
            if title.ids.imdb != nil || title.ids.tmdb != nil { title.ids.simkl = nil }
        }
        try await send(watched ? "/sync/history" : "/sync/history/remove", title, more)
    }

    private func isAnime(_ title: Title) async -> Bool {
        if title.isAnime { return true }
        return (try? await simklID(of: title))??.0 == .anime
    }

    /// Takes a title off every list, with its history.
    public func remove(_ title: Title) async throws { try await send("/sync/history/remove", title, [:]) }

    public func rate(_ title: Title, _ rating: Int) async throws {
        guard (1...10).contains(rating) else { return }
        try await send("/sync/ratings", title, ["rating": rating])
    }

    private func send(_ path: String, _ title: Title, _ more: [String: Any]) async throws {
        var ids: [String: Any] = [:]
        ids["imdb"] = title.ids.imdb
        ids["tmdb"] = title.ids.tmdb
        ids["simkl"] = title.ids.simkl
        let entry = more.merging(["title": title.name, "ids": ids]) { a, _ in a }
        let answer = try await personal(path, body: try JSONSerialization.data(withJSONObject: [title.kind == .movie ? "movies" : "shows": [entry]]))
        struct Receipt: Decodable {
            struct Missing: Decodable { let movies: Lossy<Skipped>?, shows: Lossy<Skipped>? }
            struct Skipped: Decodable {}
            let not_found: Missing?
        }
        // Simkl says yes even when it didn't know the title.
        if let missing = (try? JSONDecoder().decode(Receipt.self, from: answer))?.not_found,
           !(missing.movies?.items ?? []).isEmpty || !(missing.shows?.items ?? []).isEmpty {
            throw ServiceError("Simkl doesn't know \(title.name).")
        }
    }

    private func personal(_ path: String, _ query: [String: String] = [:], body: Data? = nil) async throws -> Data {
        var renewed = false
        while true {
            var request = request(path, query)
            request.setValue("Bearer \(try await access(renew: renewed))", forHTTPHeaderField: "Authorization")
            if let body {
                request.httpMethod = "POST"
                request.httpBody = body
                request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            }
            let answer = try await http.load(request)
            switch answer.status {
            case 200..<300: return answer.body
            case 401 where !renewed && store.load()?.refresh != nil: renewed = true
            case 401:
                store.save(nil)
                throw SimklError.signedOut
            case 429 where ["user_limit_exceeded", "app_limit_exceeded"].contains(errorCode(answer.body)): throw SimklError.dailyLimit
            default: throw SimklError.server(answer.status)
            }
        }
    }

    // MARK: The public catalog

    public enum Span: String, Codable, Sendable { case today, week }

    /// What people are watching. These are plain files that don't count toward anyone's limit.
    public func trending(_ type: SimklType, _ span: Span = .week) async throws -> [Title] {
        let body = try await file("/discover/trending/\(type.catalog)/\(span.rawValue)_100.json")
        return try JSONDecoder().decode(Lossy<SimklMedia>.self, from: body).items.compactMap { $0.value(type) }.filter { $0.nuvioID != nil }
    }

    /// Movies that came out to watch at home, the newest first.
    public func newAtHome() async throws -> [MovieRelease] {
        let body = try await file("/discover/dvd/releases_100.json")
        return try JSONDecoder().decode(Lossy<SimklCalendar.Extra>.self, from: body).items.compactMap { extra in
            guard let title = extra.media.value(.movies), title.nuvioID != nil, let home = Day(extra.dvd_date) else { return nil }
            return MovieRelease(title: title, dates: MovieDates(theaters: Day(extra.media.release_date), home: home), interest: extra.watched ?? 0)
        }
    }

    /// Movies that open in a month, the most wanted first. Simkl has the months up to three from now.
    public func movies(in month: Month, atLeast interest: Int = 100) async throws -> [MovieRelease] {
        try JSONDecoder().decode(SimklCalendar.self, from: try await calendar(.movies, month)).movies(atLeast: interest)
    }

    /// The month's episodes of the series with these Simkl ids.
    public func airings(of ids: [SimklType: Set<Int>], in month: Month, zone: TimeZone = .current) async throws -> [Airing] {
        var out: [Airing] = []
        for type in [SimklType.shows, .anime] {
            guard let wanted = ids[type], !wanted.isEmpty else { continue }
            out += try JSONDecoder().decode(SimklCalendar.self, from: try await calendar(type, month)).airings(of: wanted, type: type, zone: zone)
        }
        return out.sorted { ($0.day, $0.time ?? .distantPast) < ($1.day, $1.time ?? .distantPast) }
    }

    /// A movie's dates in a country, and its trailers.
    public func facts(of movie: Title, country: String) async throws -> MovieFacts? {
        guard let (type, id) = try await simklID(of: movie), type == .movies else { return nil }
        return try JSONDecoder().decode(SimklMovieFacts.self, from: try await page(type, id)).value(country: country)
    }

    private func calendar(_ type: SimklType, _ month: Month) async throws -> Data {
        try await file("/calendar/v2/\(month.year)/\(month.month)/\(type == .movies ? "movie_release" : type.catalog).json")
    }

    private func file(_ path: String) async throws -> Data {
        let answer = try await http.load(request(path, host: "data.simkl.in"))
        guard answer.status == 200 else { throw SimklError.server(answer.status) }
        return answer.body
    }

    /// Titles people who liked this one recommend, then similar ones.
    public func related(to title: Title) async throws -> [Title] {
        guard let (type, id) = try await simklID(of: title) else { return [] }
        struct Answer: Decodable { let users_recommendations: Lossy<SimklMedia>?, similar: Lossy<SimklMedia>? }
        let body = try JSONDecoder().decode(Answer.self, from: try await page(type, id))
        var out: [Title] = []
        for media in (body.users_recommendations?.items ?? []) + (body.similar?.items ?? []) {
            let kind: SimklType = media.type == "movie" ? .movies : media.type == "anime" ? .anime : media.type == nil ? type : .shows
            guard let found = media.value(kind), found.nuvioID != nil, !found.isSame(as: title), !out.contains(where: { $0.isSame(as: found) }) else { continue }
            out.append(found)
        }
        return out
    }

    /// Everything Simkl has on one title, kept while the app is open.
    private func page(_ type: SimklType, _ id: Int) async throws -> Data {
        if let kept = pages[id] { return kept }
        let answer = try await http.load(request("/\(type.catalog)/\(id)", ["extended": "full"]))
        guard answer.status == 200 else { throw SimklError.server(answer.status) }
        if pages.count > 80 { pages = [:] }
        pages[id] = answer.body
        return answer.body
    }

    /// The same title with its IMDb id, for links that only have another site's.
    public func resolve(simkl id: Int, _ type: SimklType) async throws -> Title? {
        let answer = try await http.load(request("/\(type.catalog)/\(id)", ["extended": "full"]))
        guard answer.status == 200 else { return nil }
        return try JSONDecoder().decode(SimklMedia.self, from: answer.body).value(type)
    }

    public func resolve(tmdb id: String, kind: Title.Kind) async throws -> Title? {
        guard let (type, simkl) = try await lookUp(["tmdb": id, "type": kind == .movie ? "movie" : "tv"]) else { return nil }
        return try await resolve(simkl: simkl, type)
    }

    private func simklID(of title: Title) async throws -> (SimklType, Int)? {
        if let id = title.ids.simkl { return (title.isAnime ? .anime : title.kind == .movie ? .movies : .shows, id) }
        guard let imdb = title.ids.imdb else { return nil }
        if let kept = known[imdb] { return kept }
        let found = try await lookUp(["imdb": imdb])
        known[imdb] = found
        return found
    }

    /// Simkl answers with a redirect to the title's page, which has its type and id: "/tv/11121/breaking-bad".
    private func lookUp(_ ids: [String: String]) async throws -> (SimklType, Int)? {
        let answer = try await http.load(request("/redirect", ids.merging(["to": "simkl"]) { a, _ in a }))
        guard let path = answer.headers["location"].flatMap(URL.init(string:))?.path.split(separator: "/"), path.count >= 2,
              let type = SimklType.allCases.first(where: { $0.catalog == path[0] }), let id = Int(path[1]) else { return nil }
        return (type, id)
    }

    // MARK: Requests

    private func request(_ path: String, _ query: [String: String] = [:], host: String = "api.simkl.com") -> URLRequest {
        var parts = URLComponents()
        parts.scheme = "https"
        parts.host = host
        parts.path = path
        let all = query.merging(["client_id": clientID, "app-name": Self.appName, "app-version": Self.appVersion]) { a, _ in a }
        parts.queryItems = all.sorted { $0.key < $1.key }.map { URLQueryItem(name: $0.key, value: $0.value) }
        // A plus would be read as a space.
        parts.percentEncodedQuery = parts.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B")
        var request = URLRequest(url: parts.url!)
        request.setValue(WebLoader.userAgent, forHTTPHeaderField: "User-Agent")
        return request
    }

    private func form(_ path: String, _ fields: [String: String]) async throws -> HTTPResponse {
        var request = URLRequest(url: URL(string: "https://api.simkl.com\(path)")!)
        request.httpMethod = "POST"
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        request.setValue(WebLoader.userAgent, forHTTPHeaderField: "User-Agent")
        request.httpBody = Data(fields.sorted { $0.key < $1.key }.map { "\($0.key)=\(Cinemeta.escape($0.value))" }.joined(separator: "&").utf8)
        return try await http.load(request)
    }

    private nonisolated func errorCode(_ body: Data) -> String {
        struct Answer: Decodable { let error: String? }
        return (try? JSONDecoder().decode(Answer.self, from: body))?.error ?? ""
    }
}
