import Foundation

/// A day without a time, so a release date reads the same in every time zone.
public struct Day: Codable, Hashable, Comparable, Sendable {
    public var year: Int
    public var month: Int
    public var day: Int

    public init(_ year: Int, _ month: Int, _ day: Int) {
        self.year = year
        self.month = month
        self.day = day
    }

    /// The day it is at a moment, in a time zone.
    public init(_ date: Date, in zone: TimeZone = .current) {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = zone
        let parts = calendar.dateComponents([.year, .month, .day], from: date)
        self.init(parts.year ?? 1, parts.month ?? 1, parts.day ?? 1)
    }

    /// Reads "2026-12-18", with or without a time after it, and "12/18/2026".
    public init?(_ text: String?) {
        guard let text else { return nil }
        if let match = text.prefixMatch(of: /(\d{4})-(\d{2})-(\d{2})/), let y = Int(match.1), let m = Int(match.2), let d = Int(match.3) {
            self.init(y, m, d)
        } else if let match = text.wholeMatch(of: /(\d{1,2})\/(\d{1,2})\/(\d{4})/), let m = Int(match.1), let d = Int(match.2), let y = Int(match.3) {
            self.init(y, m, d)
        } else {
            return nil
        }
    }

    private static let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return calendar
    }()

    private var noon: Date { Self.calendar.date(from: DateComponents(year: year, month: month, day: day, hour: 12))! }

    public func adding(_ days: Int) -> Day { Day(Self.calendar.date(byAdding: .day, value: days, to: noon)!, in: Self.calendar.timeZone) }
    public func days(until other: Day) -> Int { Int((other.noon.timeIntervalSince(noon) / 86_400).rounded()) }
    /// 1 for Sunday to 7 for Saturday.
    public var weekday: Int { Self.calendar.component(.weekday, from: noon) }
    public var monthOfYear: Month { Month(year, month) }

    /// A moment on this day where the phone is.
    public func date(hour: Int = 12, in calendar: Calendar = .current) -> Date {
        calendar.date(from: DateComponents(year: year, month: month, day: day, hour: hour)) ?? noon
    }

    public static func < (a: Day, b: Day) -> Bool { (a.year, a.month, a.day) < (b.year, b.month, b.day) }
}

public struct Month: Codable, Hashable, Comparable, Sendable {
    public var year: Int
    public var month: Int

    public init(_ year: Int, _ month: Int) {
        self.year = year
        self.month = month
    }

    public func adding(_ months: Int) -> Month {
        let index = year * 12 + month - 1 + months
        return Month(index / 12, index % 12 + 1)
    }

    public var first: Day { Day(year, month, 1) }
    public var days: [Day] { (1...first.days(until: adding(1).first)).map { Day(year, month, $0) } }
    public static func < (a: Month, b: Month) -> Bool { (a.year, a.month) < (b.year, b.month) }
}

/// When a movie comes out in one country.
public struct MovieDates: Codable, Hashable, Sendable {
    public var theaters: Day?
    /// To rent, buy or stream.
    public var home: Day?
    public var disc: Day?

    public init(theaters: Day? = nil, home: Day? = nil, disc: Day? = nil) {
        self.theaters = theaters
        self.home = home
        self.disc = disc
    }

    /// The first day it can be watched at home in any way.
    public var atHome: Day? { [home, disc].compactMap { $0 }.min() }

    /// Long after opening a movie has left theaters, even when no one has written down that it came out at home.
    public func isInTheaters(on day: Day) -> Bool {
        guard let theaters, theaters <= day, theaters.days(until: day) <= 90 else { return false }
        return atHome.map { $0 > day } ?? true
    }

    /// Out at home from the first day, like most movies made for a streaming service.
    public var skipsTheaters: Bool {
        guard let atHome else { return false }
        return theaters.map { atHome <= $0 } ?? true
    }

    /// The first day it can be seen anywhere.
    public var first: Day? { [theaters, atHome].compactMap { $0 }.min() }

    public func isComing(after day: Day) -> Bool { first.map { $0 > day } ?? false }
}

/// A movie with its dates.
public struct MovieRelease: Codable, Hashable, Identifiable, Sendable {
    public var title: Title
    public var dates: MovieDates
    /// How many people on Simkl watched it or plan to.
    public var interest: Int

    public init(title: Title, dates: MovieDates, interest: Int = 0) {
        self.title = title
        self.dates = dates
        self.interest = interest
    }

    public var id: String { title.id }
}

/// An episode on the calendar.
public struct Airing: Codable, Hashable, Identifiable, Sendable {
    public var title: Title
    /// Anime are counted without seasons.
    public var season: Int?
    public var number: Int
    public var name: String?
    public var day: Day
    /// Only when the real time is known.
    public var time: Date?
    public var isSeasonFinale: Bool

    public init(title: Title, season: Int?, number: Int, name: String? = nil, day: Day, time: Date? = nil, isSeasonFinale: Bool = false) {
        self.title = title
        self.season = season
        self.number = number
        self.name = name
        self.day = day
        self.time = time
        self.isSeasonFinale = isSeasonFinale
    }

    public var id: String { "\(title.id)|\(season ?? 1)|\(number)" }
    public var code: String { season.map { "S\($0) E\(number)" } ?? "Episode \(number)" }
}

public struct Trailer: Codable, Hashable, Identifiable, Sendable {
    public var youtube: String
    public var name: String
    public var id: String { youtube }
    public var link: String { "https://www.youtube.com/watch?v=\(youtube)" }

    /// Only ids that look like YouTube's, since they go into a web page.
    public init?(youtube: String?, name: String?) {
        guard let youtube, youtube.wholeMatch(of: /[A-Za-z0-9_-]{6,20}/) != nil else { return nil }
        self.youtube = youtube
        self.name = name.flatMap { $0.isEmpty ? nil : $0 } ?? "Trailer"
    }
}

/// What a movie's own page on Simkl adds.
public struct MovieFacts: Codable, Sendable {
    public var dates: MovieDates
    public var trailers: [Trailer]
    /// Whether the dates are for the country asked about, or the first anywhere.
    public var isLocal: Bool
}

// MARK: What Simkl sends

enum ReleaseRules {
    /// Simkl fills an unknown home release with the day a year after the movie opened.
    static func home(_ text: String?, released: Day?) -> Day? {
        guard let day = Day(text) else { return nil }
        if let released, (358...372).contains(released.days(until: day)) { return nil }
        return day
    }
}

struct SimklMovieFacts: Decodable {
    struct Region: Decodable {
        let iso_3166_1: String?
        let results: Lossy<Event>?
    }
    struct Event: Decodable { let type: Int?, release_date: String? }
    struct Video: Decodable { let name: String?, youtube: String?, type: String? }

    let released: String?
    let release_dates: Lossy<Region>?
    let trailers: Lossy<Video>?

    func value(country: String) -> MovieFacts {
        let events = release_dates?.items.first { $0.iso_3166_1?.uppercased() == country.uppercased() }?.results?.items ?? []
        func first(_ type: Int) -> Day? { events.filter { $0.type == type }.compactMap { Day($0.release_date) }.min() }
        // 1 premiere, 2 a few theaters, 3 theaters, 4 digital, 5 disc, 6 television.
        let local = MovieDates(theaters: first(3) ?? first(2), home: [first(4), first(6)].compactMap { $0 }.min(), disc: first(5))
        let isLocal = local.theaters != nil || local.atHome != nil
        // Teasers are mostly short ads, so they only count when there's nothing else.
        let all = trailers?.items ?? []
        let full = all.filter { $0.type == nil || $0.type == "trailer" }
        let videos = (full.isEmpty ? all.filter { $0.type == "teaser" } : full).compactMap { Trailer(youtube: $0.youtube, name: $0.name) }
        return MovieFacts(dates: isLocal ? local : MovieDates(theaters: Day(released)), trailers: Array(videos.prefix(8)), isLocal: isLocal)
    }
}

/// One of Simkl's calendar files: what comes out when, and each title once.
struct SimklCalendar: Decodable {
    struct Entry: Decodable {
        struct Part: Decodable { let season: Int?, episode: Int?, title: String? }
        let simkl_id: Int
        let date: String
        let has_time: Bool?
        let finale_type: Int?
        let episode: Part?
    }
    struct Extra: Decodable {
        let media: SimklMedia
        let dvd_date: String?
        let plan_to_watch: Int?
        let watched: Int?

        private enum Keys: String, CodingKey { case dvd_date, plan_to_watch, watched }
        init(from decoder: Decoder) throws {
            media = try SimklMedia(from: decoder)
            let more = try decoder.container(keyedBy: Keys.self)
            dvd_date = try? more.decodeIfPresent(String.self, forKey: .dvd_date)
            plan_to_watch = try? more.decodeIfPresent(Int.self, forKey: .plan_to_watch)
            watched = try? more.decodeIfPresent(Int.self, forKey: .watched)
        }
    }
    struct Maybe: Decodable {
        let value: Extra?
        init(from decoder: Decoder) throws { value = try? Extra(from: decoder) }
    }

    let calendar: Lossy<Entry>
    let metadata: [String: Maybe]

    static let eastern = TimeZone(identifier: "America/New_York")!
    static let tokyo = TimeZone(identifier: "Asia/Tokyo")!

    /// Movies enough people care about, the most wanted first.
    func movies(atLeast interest: Int) -> [MovieRelease] {
        calendar.items.compactMap { entry -> MovieRelease? in
            guard let extra = metadata[String(entry.simkl_id)]?.value, let title = extra.media.value(.movies), title.nuvioID != nil,
                  let date = Dates.parse(entry.date) else { return nil }
            let wanted = (extra.plan_to_watch ?? 0) + (extra.watched ?? 0)
            guard wanted >= interest else { return nil }
            let day = Day(date, in: Self.eastern)
            return MovieRelease(title: title, dates: MovieDates(theaters: day, home: ReleaseRules.home(extra.dvd_date, released: day)), interest: wanted)
        }
        .sorted { $0.interest > $1.interest }
    }

    /// The episodes of the series asked about.
    func airings(of ids: Set<Int>, type: SimklType, zone: TimeZone) -> [Airing] {
        calendar.items.compactMap { entry in
            guard ids.contains(entry.simkl_id), let part = entry.episode, let number = part.episode, part.season != 0,
                  let title = metadata[String(entry.simkl_id)]?.value?.media.value(type), let date = Dates.parse(entry.date) else { return nil }
            let hasTime = entry.has_time != false
            return Airing(title: title, season: part.season, number: number, name: part.title,
                          day: Day(date, in: hasTime ? zone : type == .anime ? Self.tokyo : Self.eastern),
                          time: hasTime ? date : nil, isSeasonFinale: entry.finale_type == 2 || entry.finale_type == 3)
        }
    }
}
