import Foundation

public enum SimklType: String, Codable, CaseIterable, Sendable {
    case shows, movies, anime
    /// The type's name in catalog addresses.
    var catalog: String { self == .shows ? "tv" : rawValue }
}

public enum SimklStatus: String, Codable, Sendable {
    case watching, plantowatch, hold, completed, dropped
}

/// One title in the person's Simkl library, with only what the app shows.
public struct SavedTitle: Codable, Hashable, Identifiable, Sendable {
    public var title: Title
    public var type: SimklType
    public var status: SimklStatus
    public var lastWatchedAt: Date?
    public var addedAt: Date?
    public var userRating: Int?
    public var watchedEpisodes: Int
    public var totalEpisodes: Int
    public var lastWatched: Episode?
    /// The next episode, in the season numbers IMDb and Nuvio use.
    public var next: Episode?
    /// The ids of the episodes watched, in the same numbers.
    public var watched: Set<String>?

    public init(title: Title, type: SimklType, status: SimklStatus, lastWatchedAt: Date? = nil, addedAt: Date? = nil,
                userRating: Int? = nil, watchedEpisodes: Int = 0, totalEpisodes: Int = 0, lastWatched: Episode? = nil, next: Episode? = nil, watched: Set<String>? = nil) {
        self.title = title
        self.type = type
        self.status = status
        self.lastWatchedAt = lastWatchedAt
        self.addedAt = addedAt
        self.userRating = userRating
        self.watchedEpisodes = watchedEpisodes
        self.totalEpisodes = totalEpisodes
        self.lastWatched = lastWatched
        self.next = next
        self.watched = watched
    }

    public var id: String { title.ids.simkl.map { "simkl:\($0)" } ?? title.id }
}

/// Something stopped partway, with how far it got.
public struct PausedItem: Codable, Hashable, Identifiable, Sendable {
    public var title: Title
    public var episode: Episode?
    public var percent: Double
    public var pausedAt: Date?

    public init(title: Title, episode: Episode?, percent: Double, pausedAt: Date?) {
        self.title = title
        self.episode = episode
        self.percent = percent
        self.pausedAt = pausedAt
    }

    public var id: String { title.id + (episode?.id ?? "") }
}

public struct SimklLibrary: Codable, Sendable {
    public var items: [SavedTitle] = []
    public var paused: [PausedItem] = []
    /// Simkl's time of the last change this copy has.
    public var watermark: String?
    var removals: [String: String] = [:]
    public var checkedAt: Date?
    /// Goes up when more is kept about each title, so a copy saved by an older version is read again in full.
    var format: Int? = Self.currentFormat
    static let currentFormat = 2

    public init(items: [SavedTitle] = [], paused: [PausedItem] = [], watermark: String? = nil) {
        self.items = items
        self.paused = paused
        self.watermark = watermark
    }

    public func item(for title: Title) -> SavedTitle? { items.first { $0.title.isSame(as: title) } }

    /// Every episode of a series that was watched. An anime has an entry for each season.
    public func watchedEpisodes(of title: Title) -> Set<String> {
        items.filter { $0.title.isSame(as: title) || ($0.title.ids.imdb != nil && $0.title.ids.imdb == title.ids.imdb) }
            .reduce(into: []) { $0.formUnion($1.watched ?? []) }
    }

    /// Shows a change right away. Simkl's answer replaces it at the next sync.
    public mutating func apply(_ title: Title, status: SimklStatus? = nil, rating: Int? = nil, now: Date = Date()) {
        let index = items.firstIndex { $0.title.isSame(as: title) } ?? {
            items.append(SavedTitle(title: title, type: title.kind == .movie ? .movies : title.isAnime ? .anime : .shows,
                                    status: status ?? (title.kind == .movie ? .completed : .watching), addedAt: now))
            return items.count - 1
        }()
        if let status {
            items[index].status = status
            if status == .completed {
                items[index].lastWatchedAt = now
                items[index].next = nil
                items[index].watchedEpisodes = items[index].totalEpisodes
            }
        }
        if let rating { items[index].userRating = rating }
    }

    /// Takes out what `apply` added and Simkl hasn't named yet.
    public mutating func forgetUnconfirmed() { items.removeAll { $0.title.ids.simkl == nil } }

    public func items(_ status: SimklStatus, type: SimklType? = nil) -> [SavedTitle] {
        items.filter { $0.status == status && (type == nil || $0.type == type) }
            .sorted { ($0.lastWatchedAt ?? $0.addedAt ?? .distantPast) > ($1.lastWatchedAt ?? $1.addedAt ?? .distantPast) }
    }

    /// What was watched, the latest first.
    public var history: [SavedTitle] {
        items.filter { $0.lastWatchedAt != nil }.sorted { $0.lastWatchedAt! > $1.lastWatchedAt! }
    }

    /// What to go on with: things stopped partway, then the next episodes of series being watched.
    public var upNext: [(title: Title, episode: Episode?, percent: Double?)] {
        var out: [(title: Title, episode: Episode?, percent: Double?)] = []
        for item in paused.sorted(by: { ($0.pausedAt ?? .distantPast) > ($1.pausedAt ?? .distantPast) })
        where item.percent >= 1 && !out.contains(where: { $0.title.isSame(as: item.title) }) {
            out.append((item.title, item.episode, item.percent))
        }
        for item in items(.watching) where item.next != nil && !out.contains(where: { $0.title.isSame(as: item.title) }) {
            out.append((item.title, item.next, nil))
        }
        return out
    }
}

// MARK: What Simkl sends

enum SimklImage {
    static func poster(_ path: String?) -> URL? { url("posters", path, "_m") }
    static func fanart(_ path: String?) -> URL? { url("fanart", path, "_medium") }
    private static func url(_ folder: String, _ path: String?, _ size: String) -> URL? {
        guard let path = path?.trimmingCharacters(in: CharacterSet(charactersIn: "/ ")), !path.isEmpty else { return nil }
        return URL(string: "https://simkl.in/\(folder)/\(path)\(size).webp")
    }
}

struct SimklMedia: Decodable {
    let title: String?
    let en_title: String?
    let year: Loose?
    let release_date: String?
    let date: Loose?
    let network: Loose?
    let country: Loose?
    let poster: String?
    let fanart: String?
    let type: String?
    let anime_type: String?
    let overview: String?
    let genres: [String]?
    let runtime: Loose?
    let ids: [String: Loose]?
    let ratings: [String: Rating]?

    struct Rating: Decodable { let rating: Loose?, votes: Loose? }

    func value(_ type: SimklType, animeType: String? = nil) -> Title? {
        guard let name = [en_title, title].compactMap({ $0 }).first(where: { !$0.isEmpty }), let ids else { return nil }
        let isMovie = type == .movies || (type == .anime && (animeType ?? anime_type) == "movie")
        let imdb = ids["imdb"]?.text.flatMap { $0.hasPrefix("tt") ? $0 : nil }
        let rating = ratings?["imdb"]?.rating?.text ?? ratings?["simkl"]?.rating?.text
        return Title(kind: isMovie ? .movie : .series,
                     ids: .init(imdb: imdb, tmdb: ids["tmdb"]?.text, simkl: (ids["simkl"] ?? ids["simkl_id"])?.int),
                     name: name, year: year?.text ?? Day(release_date).map { String($0.year) },
                     poster: SimklImage.poster(poster), background: SimklImage.fanart(fanart), rating: rating,
                     overview: overview, genres: genres ?? [], runtime: runtime?.text.map { Int($0) == nil ? $0 : "\($0) min" },
                     isAnime: type == .anime)
    }
}

struct SimklEntry: Decodable {
    let status: SimklStatus?
    let last_watched_at: String?
    let added_to_watchlist_at: String?
    let user_rating: Loose?
    let last_watched: String?
    let next_to_watch: String?
    let watched_episodes_count: Int?
    let total_episodes_count: Int?
    let anime_type: String?
    let show: SimklMedia?
    let movie: SimklMedia?
    let seasons: Lossy<Season>?

    struct Season: Decodable {
        let number: Int?
        let episodes: Lossy<SeasonEpisode>?
    }
    struct SeasonEpisode: Decodable {
        let number: Int?
        let tvdb: Mapped?
        struct Mapped: Decodable { let season: Int?; let episode: Int? }
    }

    func item(_ type: SimklType) -> SavedTitle? {
        guard let media = movie ?? show, let title = media.value(type, animeType: anime_type) else { return nil }
        return SavedTitle(title: title, type: type, status: status ?? .watching, lastWatchedAt: Dates.parse(last_watched_at),
                           addedAt: Dates.parse(added_to_watchlist_at), userRating: user_rating?.int,
                           watchedEpisodes: watched_episodes_count ?? 0, totalEpisodes: total_episodes_count ?? 0,
                           lastWatched: mapped(last_watched, type), next: mapped(next_to_watch, type), watched: watched(type))
    }

    /// Simkl lists only the episodes that were watched.
    private func watched(_ type: SimklType) -> Set<String>? {
        guard let seasons else { return nil }
        var out = Set<String>()
        for season in seasons.items {
            for episode in season.episodes?.items ?? [] {
                if type == .anime, let mapped = episode.tvdb, let s = mapped.season, let e = mapped.episode {
                    out.insert("\(s):\(e)")
                } else if let s = season.number, let e = episode.number {
                    out.insert("\(s):\(e)")
                }
            }
        }
        return out
    }

    /// Simkl gives each season of an anime its own page and counts its episodes from 1. Its TVDB numbers are the ones
    /// other catalogs use. When only the episodes before it have them, the count goes on from there.
    private func mapped(_ code: String?, _ type: SimklType) -> Episode? {
        guard let episode = Episode(simklCode: code) ?? code.flatMap({ $0.wholeMatch(of: /[Ee](\d+)/) }).flatMap({ Int($0.1) }).map({ Episode(season: 1, number: $0) })
        else { return nil }
        guard type == .anime else { return episode }
        let known = (seasons?.items ?? []).filter { $0.number != 0 }.flatMap { $0.episodes?.items ?? [] }.compactMap { entry -> (Int, Episode)? in
            guard let number = entry.number, let season = entry.tvdb?.season, let mapped = entry.tvdb?.episode else { return nil }
            return (number, Episode(season: season, number: mapped))
        }
        if let exact = known.first(where: { $0.0 == episode.number }) { return exact.1 }
        if let before = known.filter({ $0.0 < episode.number }).max(by: { $0.0 < $1.0 }) {
            return Episode(season: before.1.season, number: before.1.number + episode.number - before.0)
        }
        return episode
    }
}

struct SimklAllItems: Decodable {
    let shows: Lossy<SimklEntry>?
    let movies: Lossy<SimklEntry>?
    let anime: Lossy<SimklEntry>?

    var items: [SavedTitle] {
        (shows?.items ?? []).compactMap { $0.item(.shows) } + (movies?.items ?? []).compactMap { $0.item(.movies) }
            + (anime?.items ?? []).compactMap { $0.item(.anime) }
    }

    /// Simkl answers `null` or `[]` when there's nothing.
    static func read(_ data: Data) throws -> SimklAllItems {
        let text = String(decoding: data.prefix(16), as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
        if text.isEmpty || text == "null" || text == "[]" { return SimklAllItems(shows: nil, movies: nil, anime: nil) }
        return try JSONDecoder().decode(SimklAllItems.self, from: data)
    }
}

struct SimklActivities: Decodable {
    struct Domain: Decodable { let removed_from_list: String? }
    let all: String?
    let tv_shows: Domain?
    let movies: Domain?
    let anime: Domain?

    var removals: [String: String] {
        var out: [String: String] = [:]
        out["shows"] = tv_shows?.removed_from_list
        out["movies"] = movies?.removed_from_list
        out["anime"] = anime?.removed_from_list
        return out
    }
}

struct SimklPlayback: Decodable {
    struct PausedEpisode: Decodable {
        let season: Int?, number: Int?, title: String?, tvdb_season: Int?, tvdb_number: Int?
    }
    let progress: Double?
    let paused_at: String?
    let episode: PausedEpisode?
    let show: SimklMedia?
    let anime: SimklMedia?
    let movie: SimklMedia?

    var item: PausedItem? {
        let type: SimklType = movie != nil ? .movies : anime != nil ? .anime : .shows
        guard let title = (movie ?? anime ?? show)?.value(type) else { return nil }
        let place = episode.flatMap { episode -> Episode? in
            guard let number = episode.tvdb_number ?? episode.number else { return nil }
            return Episode(season: episode.tvdb_season ?? episode.season ?? 1, number: number, name: episode.title)
        }
        if title.kind == .series && place == nil { return nil }
        return PausedItem(title: title, episode: place, percent: progress ?? 0, pausedAt: Dates.parse(paused_at))
    }
}
