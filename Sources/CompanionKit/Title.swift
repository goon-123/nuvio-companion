import Foundation

/// A movie or a series, from whichever catalog it was found in.
public struct Title: Codable, Hashable, Identifiable, Sendable {
    public enum Kind: String, Codable, Sendable { case movie, series }

    public struct IDs: Codable, Hashable, Sendable {
        public var imdb: String?
        public var tmdb: String?
        public var simkl: Int?

        public init(imdb: String? = nil, tmdb: String? = nil, simkl: Int? = nil) {
            self.imdb = imdb
            self.tmdb = tmdb
            self.simkl = simkl
        }
    }

    public var kind: Kind
    public var ids: IDs
    public var name: String
    public var year: String?
    public var poster: URL?
    public var background: URL?
    public var rating: String?
    public var overview: String?
    public var genres: [String]
    public var runtime: String?
    /// Simkl keeps anime apart from other series and movies.
    public var isAnime: Bool

    public init(kind: Kind, ids: IDs, name: String, year: String? = nil, poster: URL? = nil, background: URL? = nil,
                rating: String? = nil, overview: String? = nil, genres: [String] = [], runtime: String? = nil,
                isAnime: Bool = false) {
        self.kind = kind
        self.ids = ids
        self.name = name
        self.year = year
        self.poster = poster
        self.background = background
        self.rating = rating
        self.overview = overview
        self.genres = genres
        self.runtime = runtime
        self.isAnime = isAnime
    }

    public var id: String {
        let key = ids.imdb ?? ids.tmdb.map { "tmdb:\($0)" } ?? ids.simkl.map { "simkl:\($0)" } ?? name
        return "\(kind.rawValue):\(key)"
    }

    /// The id as Nuvio writes it, when it has one Nuvio can open.
    public var nuvioID: String? { ids.imdb ?? ids.tmdb.map { "tmdb:\($0)" } }

    /// Whether both stand for the same title, even when they come from different catalogs.
    public func isSame(as other: Title) -> Bool {
        if let a = ids.imdb, let b = other.ids.imdb { return a == b }
        if let a = ids.simkl, let b = other.ids.simkl { return a == b }
        if let a = ids.tmdb, let b = other.ids.tmdb { return kind == other.kind && a == b }
        return false
    }
}

public struct Episode: Codable, Hashable, Identifiable, Sendable {
    public var season: Int
    public var number: Int
    public var name: String?
    public var overview: String?
    public var thumbnail: URL?
    public var released: Date?

    public init(season: Int, number: Int, name: String? = nil, overview: String? = nil, thumbnail: URL? = nil, released: Date? = nil) {
        self.season = season
        self.number = number
        self.name = name
        self.overview = overview
        self.thumbnail = thumbnail
        self.released = released
    }

    public var id: String { "\(season):\(number)" }
    public var code: String { "S\(season) E\(number)" }

    /// Reads Simkl's "S01E05".
    public init?(simklCode: String?) {
        guard let match = simklCode?.wholeMatch(of: /[Ss](\d+)[Ee](\d+)/),
              let season = Int(match.1), let number = Int(match.2) else { return nil }
        self.init(season: season, number: number)
    }
}
