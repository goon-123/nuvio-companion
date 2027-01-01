import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// The free catalog Stremio and Nuvio use. It needs no account and knows every title by its IMDb id.
public struct Cinemeta: Sendable {
    public struct Details: Sendable {
        public var title: Title
        public var episodes: [Episode]
        public var trailers: [Trailer]
        public var makers: [Maker]
        public init(title: Title, episodes: [Episode], trailers: [Trailer] = [], makers: [Maker] = []) {
            self.title = title
            self.episodes = episodes
            self.trailers = trailers
            self.makers = makers
        }
    }

    public static let genres = ["Action", "Adventure", "Animation", "Comedy", "Crime", "Documentary", "Drama", "Family",
                                "Fantasy", "History", "Horror", "Mystery", "Romance", "Sci-Fi", "Thriller", "War", "Western"]

    private let http: HTTPLoading
    private let base = "https://v3-cinemeta.strem.io"

    public init(http: HTTPLoading) { self.http = http }

    public func popular(_ kind: Title.Kind, genre: String? = nil, skip: Int = 0) async throws -> [Title] {
        var extra: [String] = []
        if let genre { extra.append("genre=\(Self.escape(genre))") }
        if skip > 0 { extra.append("skip=\(skip)") }
        let path = extra.isEmpty ? "" : "/" + extra.joined(separator: "&")
        return try await catalog("/catalog/\(kind.rawValue)/top\(path).json", kind: kind)
    }

    /// Movies and series whose name matches, the best of each first.
    public func search(_ text: String) async throws -> [Title] {
        let words = Self.escape(text.split(whereSeparator: \.isWhitespace).joined(separator: " "))
        guard !words.isEmpty else { return [] }
        async let movies = catalog("/catalog/movie/top/search=\(words).json", kind: .movie)
        async let series = catalog("/catalog/series/top/search=\(words).json", kind: .series)
        let (m, s) = try await (movies, series)
        var mixed: [Title] = []
        for index in 0..<max(m.count, s.count) {
            if index < m.count { mixed.append(m[index]) }
            if index < s.count { mixed.append(s[index]) }
        }
        return mixed
    }

    public func details(_ kind: Title.Kind, imdb: String) async throws -> Details? {
        let response = try await http.load(URLRequest(url: URL(string: "\(base)/meta/\(kind.rawValue)/\(imdb).json")!))
        guard response.status == 200 else {
            if response.status == 404 || (300..<400).contains(response.status) { return nil }
            throw ServiceError("The catalog answered \(response.status)")
        }
        guard let meta = try? JSONDecoder().decode(MetaAnswer.self, from: response.body).meta, let title = meta.title(kind) else { return nil }
        let episodes = (meta.videos?.items ?? []).compactMap(\.value)
        return Details(title: title, episodes: episodes.sorted { ($0.season, $0.number) < ($1.season, $1.number) },
                       trailers: (meta.trailers?.items ?? []).compactMap { Trailer(youtube: $0.source, name: $0.type) }, makers: meta.makers)
    }

    /// For an id that doesn't say whether it's a movie or a series.
    public func details(imdb: String) async throws -> Details? {
        async let movie = details(.movie, imdb: imdb)
        async let series = details(.series, imdb: imdb)
        if let found = try await series, !found.episodes.isEmpty { return found }
        return try await movie
    }

    private func catalog(_ path: String, kind: Title.Kind) async throws -> [Title] {
        let response = try await http.load(URLRequest(url: URL(string: base + path)!))
        guard response.status == 200 else { throw ServiceError("The catalog answered \(response.status)") }
        return try JSONDecoder().decode(CatalogAnswer.self, from: response.body).metas.items.compactMap { $0.title(kind) }
    }

    /// Everything but letters and digits, since these go into a path.
    static func escape(_ text: String) -> String {
        text.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? ""
    }

    private struct CatalogAnswer: Decodable { let metas: Lossy<Meta> }
    private struct MetaAnswer: Decodable { let meta: Meta }

    private struct Meta: Decodable {
        let id: String
        let name: String
        let poster: String?
        let background: String?
        let releaseInfo: Loose?
        let year: Loose?
        let imdbRating: Loose?
        let description: String?
        let genres: [String]?
        let runtime: Loose?
        let moviedb_id: Loose?
        let videos: Lossy<Video>?
        let trailers: Lossy<Clip>?

        let cast: Names?
        let director: Names?
        let writer: Names?

        /// Everyone once, with the first thing they did.
        var makers: [Maker] {
            var seen = Set<String>()
            return [(director, "Director"), (cast, "Cast"), (writer, "Writer")].flatMap { names, role in (names?.all ?? []).map { Maker(.person, name: $0, role: role) } }
                .filter { seen.insert($0.name).inserted }
        }

        struct Clip: Decodable { let source: String?, type: String? }

        func title(_ kind: Title.Kind) -> Title? {
            guard id.hasPrefix("tt"), !name.isEmpty else { return nil }
            return Title(kind: kind, ids: .init(imdb: id, tmdb: moviedb_id?.text), name: name,
                         year: releaseInfo?.text ?? year?.text, poster: poster.flatMap(URL.init(string:)),
                         background: background.flatMap(URL.init(string:)), rating: imdbRating?.text,
                         overview: description, genres: genres ?? [], runtime: runtime?.text)
        }
    }

    private struct Video: Decodable {
        let season: Int
        let episode: Int?
        let number: Int?
        let name: String?
        let overview: String?
        let thumbnail: String?
        let released: String?

        var value: Episode? {
            guard let number = episode ?? number else { return nil }
            return Episode(season: season, number: number, name: name, overview: overview,
                           thumbnail: thumbnail.flatMap(URL.init(string:)), released: Dates.parse(released))
        }
    }
}
