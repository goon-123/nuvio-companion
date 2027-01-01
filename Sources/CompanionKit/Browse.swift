import Foundation

/// A title from a catalog, with what it can be sorted and filtered by.
public struct Found: Codable, Hashable, Identifiable, Sendable {
    public var title: Title
    /// How many people watched it in the last month.
    public var watched: Int
    /// How many people rated it on IMDb, which says how known it is.
    public var votes: Int
    public var country: String?
    public var network: String?
    public var released: Day?

    public init(title: Title, watched: Int = 0, votes: Int = 0, country: String? = nil, network: String? = nil, released: Day? = nil) {
        self.title = title
        self.watched = watched
        self.votes = votes
        self.country = country
        self.network = network
        self.released = released
    }

    public var id: String { title.id }
    public var score: Double { title.rating.flatMap(Double.init) ?? 0 }
    public var year: Int? { released?.year ?? title.year.flatMap { Int($0.prefix(4)) } }
}

public struct Genre: Codable, Hashable, Identifiable, Sendable {
    public var name: String
    public var slug: String
    public var count: Int
    public var id: String { slug }

    public init(name: String, slug: String, count: Int) {
        self.name = name
        self.slug = slug
        self.count = count
    }
}

/// What to look for in the catalog.
public struct Browse: Hashable, Sendable {
    public enum Sort: String, CaseIterable, Sendable { case popular, rating, newest, oldest, known }
    public enum Years: Hashable, Sendable {
        case any, year(Int), decade(Int)

        public func contains(_ year: Int?) -> Bool {
            switch self {
            case .any: true
            case .year(let one): year == one
            case .decade(let start): year.map { (start..<start + 10).contains($0) } ?? false
            }
        }
    }

    public var type: SimklType
    public var genre: Genre?
    public var sort = Sort.popular
    public var years = Years.any
    /// Two small letters.
    public var country: String?
    public var minimum: Int?
    /// A series' network, by the name Simkl shows.
    public var network: String?

    public init(type: SimklType, genre: Genre? = nil, sort: Sort = .popular, years: Years = .any, country: String? = nil, minimum: Int? = nil, network: String? = nil) {
        self.type = type
        self.genre = genre
        self.sort = sort
        self.years = years
        self.country = country
        self.minimum = minimum
        self.network = network
    }

    public var isPlain: Bool { sort == .popular && years == .any && country == nil && minimum == nil }

    /// Whether the whole catalog has to be asked. This month's 500 most watched answer the rest.
    public var needsCatalog: Bool { sort != .popular || years != .any || country != nil || network != nil }

    /// Simkl ignores a network it doesn't know and answers with everything, so only the names its guide gives are asked for.
    private static let networks = ["HBO": "hbo", "Netflix": "netflix", "Apple TV": "apple-tv", "Prime Video": "prime-video"]
    public var isInCatalog: Bool { network == nil || Self.networks[network!] != nil }

    /// Does on the phone what the catalog would do.
    public func apply(to list: [Found]) -> [Found] {
        let kept = list.filter { years.contains($0.year) && (country == nil || $0.country?.lowercased() == country) && (network == nil || $0.network == network) && passes($0) }
        switch sort {
        case .popular: return kept
        // A handful of votes says little about a title.
        case .rating: return kept.filter { $0.votes >= 1000 }.sorted { $0.score > $1.score }
        case .newest: return kept.sorted { ($0.released ?? Day(1, 1, 1)) > ($1.released ?? Day(1, 1, 1)) }
        case .oldest: return kept.filter { $0.released != nil }.sorted { $0.released! < $1.released! }
        case .known: return kept.sorted { $0.votes > $1.votes }
        }
    }

    public func passes(_ found: Found) -> Bool { minimum.map { found.score >= Double($0) } ?? true }

    var path: String {
        let time: String = switch years { case .any: "all"; case .year(let y): "\(y)"; case .decade(let d): "\(d)s" }
        // There's no oldest first; that one is sorted on the phone.
        let order: String = switch sort {
        case .popular: years == .any ? "popular-this-month" : "popular-all-time"
        case .rating: "rank"
        case .newest: "release-date"
        case .oldest, .known: "voted"
        }
        let genre = genre?.slug ?? "all", country = country ?? "all"
        switch type {
        case .movies: return "/movies/genres/\(genre)/movies/\(country)/\(time)/\(order)"
        case .shows: return "/tv/genres/\(genre)/all/\(country)/\(network.flatMap { Self.networks[$0] } ?? "all")/\(time)/\(order)"
        case .anime: return "/anime/genres/\(genre)/all/all/\(time)/\(order)"
        }
    }

    /// Well liked, but not many are watching them.
    public static func hiddenGems(in list: [Found]) -> [Found] {
        list.filter { $0.score >= 7.2 && $0.votes >= 3000 && $0.votes <= 150_000 }.sorted { ($0.watched, $1.score) < ($1.watched, $0.score) }.prefix(60)
            .sorted { $0.score > $1.score }
    }
}

extension SimklCalendar.Extra {
    func found(_ type: SimklType) -> Found? {
        guard let title = media.value(type), title.nuvioID != nil || title.ids.simkl != nil else { return nil }
        return Found(title: title, watched: watched ?? 0, votes: media.ratings?["imdb"]?.votes?.int ?? media.ratings?["simkl"]?.votes?.int ?? 0,
                     country: media.country?.text, network: media.network?.text, released: Day(media.release_date ?? media.date?.text))
    }
}

extension Simkl {
    private static let adult: Set<String> = ["erotica", "hentai"]

    public func genres(_ type: SimklType) async throws -> [Genre] {
        try JSONDecoder().decode(Lossy<Genre>.self, from: try await file("/discover/trending/\(type.catalog)/genre/index.json")).items
            .filter { !Self.adult.contains($0.slug) && $0.count >= 20 }
    }

    /// The month's 500 most watched, of everything or of one genre.
    public func popular(_ type: SimklType, genre: Genre? = nil) async throws -> [Found] {
        let name = genre.map { "genre/\($0.slug)_month_500" } ?? "month_500"
        return Self.read(try await file("/discover/trending/\(type.catalog)/\(name).json"), type)
    }

    /// One page of the whole catalog. It needs the person's sign-in and counts toward their daily requests.
    public func browse(_ what: Browse, page: Int = 1) async throws -> [Found] {
        Self.read(try await personal(what.path, ["page": "\(page)", "limit": "60"]), what.type)
    }

    /// The best known movies that came out in a month, or series that began in it.
    public func biggest(_ type: SimklType, in month: Month) async throws -> [Found] {
        // Simkl's calendar starts here. Many of its older months miss nearly everything known, so those don't count.
        if month >= Month(2024, 7), let body = try? await calendar(type, month), let all = try? JSONDecoder().decode(SimklCalendar.self, from: body) {
            let known = all.metadata.values.compactMap { $0.value?.found(type) }.filter { $0.watched >= 200 && $0.released?.monthOfYear == month }
            if known.count >= 10 { return known.sorted { $0.votes > $1.votes } }
        }
        var out: [Found] = []
        for page in 1...5 {
            let some = try await browse(Browse(type: type, sort: .known, years: .year(month.year)), page: page)
            out += some.filter { $0.released?.monthOfYear == month }
            if out.count >= 10 || some.count < 60 { break }
        }
        return out.sorted { $0.votes > $1.votes }
    }

    /// The best known of a whole year.
    public func biggest(_ type: SimklType, year: Int) async throws -> [Found] { try await browse(Browse(type: type, sort: .known, years: .year(year))) }

    /// The network of a series, and who made an anime.
    public func companies(of title: Title) async throws -> (network: String?, studios: [String]) {
        guard title.kind == .series, let (type, id) = try await simklID(of: title) else { return (nil, []) }
        struct Answer: Decodable {
            struct Studio: Decodable { let name: String? }
            let network: Loose?, studios: Lossy<Studio>?
        }
        let answer = try JSONDecoder().decode(Answer.self, from: try await page(type, id))
        return (type == .shows ? answer.network?.text : nil, (answer.studios?.items ?? []).compactMap(\.name))
    }

    private static func read(_ data: Data, _ type: SimklType) -> [Found] {
        var seen = Set<String>()
        let all = (try? JSONDecoder().decode(Lossy<SimklCalendar.Extra>.self, from: data))?.items ?? []
        return all.compactMap { $0.found(type) }.filter { seen.insert($0.id).inserted }
    }
}
