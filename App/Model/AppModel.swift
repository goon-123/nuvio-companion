import CompanionKit
import Foundation
import Observation

/// What there is to watch: catalogs, the Simkl library and the suggestions made from it.
@MainActor @Observable
final class AppModel {
    struct Trending: Codable {
        var movies: [Title] = [], shows: [Title] = [], anime: [Title] = []
        var moviesToday: [Title] = [], showsToday: [Title] = []
        var loadedAt: Date?
        var isEmpty: Bool { movies.isEmpty && shows.isEmpty && anime.isEmpty }
    }

    /// Movies with their dates: in theaters, on their way, and new to watch at home.
    struct Releases: Codable {
        var movies: [MovieRelease] = [], atHome: [MovieRelease] = []
        var loadedAt: Date?
    }

    /// One month's episodes of the shows being followed.
    struct AiringMonth: Codable {
        var month: Month
        var ids: [Int]
        var at: Date
        var airings: [Airing]
    }

    enum Tab: Hashable { case home, explore, calendar, library, remote }

    private struct KeptFacts: Codable { var facts: MovieFacts; var at: Date }

    /// Something sent to the TV from this app.
    struct Played: Codable, Identifiable, Hashable {
        var title: Title
        var episode: Episode?
        var at: Date
        var id: String { title.id }
    }

    let catalog: Cinemeta
    let simkl: Simkl
    let isDemo: Bool
    private let disk: DiskStore

    var tab = Tab.home
    var trending: Trending
    var releases: Releases
    private(set) var months: [AiringMonth]
    /// Episodes ticked or unticked here that Simkl hasn't sent back yet.
    private(set) var ticks: [String: [String: Bool]] = [:]
    @ObservationIgnored private var facts: [String: KeptFacts]
    @ObservationIgnored private var laterSync: Task<Void, Never>?
    var library: SimklLibrary
    var suggestions: Recommendations
    var played: [Played]
    var isConnected: Bool
    var isLoading = false
    var catalogProblem: String?
    var simklProblem: String?
    var clientID: String {
        didSet {
            UserDefaults.standard.set(clientID, forKey: "simklClientID")
            Task { await simkl.use(clientID: clientID) }
        }
    }

    init(demo: Bool = false) {
        isDemo = demo
        let http: HTTPLoading = demo ? DemoWeb() : WebLoader()
        let id = demo ? "demo" : UserDefaults.standard.string(forKey: "simklClientID") ?? ""
        disk = DiskStore(name: demo ? "Demo" : "Companion")
        catalog = Cinemeta(http: http)
        simkl = Simkl(clientID: id, http: http, store: demo ? DemoTokens() : KeychainTokens())
        clientID = id
        isConnected = simkl.isConnected
        trending = demo ? Trending() : disk.read("trending", as: Trending.self) ?? Trending()
        library = demo ? SimklLibrary() : disk.read("library", as: SimklLibrary.self) ?? SimklLibrary()
        suggestions = demo ? Recommendations() : disk.read("suggestions", as: Recommendations.self) ?? Recommendations()
        releases = demo ? Releases() : disk.read("releases", as: Releases.self) ?? Releases()
        months = demo ? [] : disk.read("months", as: [AiringMonth].self) ?? []
        facts = demo ? [:] : disk.read("facts", as: [String: KeptFacts].self) ?? [:]
        played = demo ? [] : disk.read("played", as: [Played].self) ?? []
    }

    // MARK: Loading

    func refresh(force: Bool = false) async {
        guard !isLoading else { return }
        isLoading = true
        defer { isLoading = false }
        async let catalogs: Void = loadTrending(force: force)
        async let movies: Void = loadReleases(force: force)
        await syncLibrary(force: force)
        await loadWeek()
        await movies
        await catalogs
        await makeSuggestions(force: force)
    }

    private func loadTrending(force: Bool) async {
        if !force, !trending.isEmpty, let at = trending.loadedAt, Date().timeIntervalSince(at) < 6 * 3600 { return }
        async let movies = try? simkl.trending(.movies)
        async let shows = try? simkl.trending(.shows)
        async let anime = try? simkl.trending(.anime)
        async let moviesToday = try? simkl.trending(.movies, .today)
        async let showsToday = try? simkl.trending(.shows, .today)
        var new = await Trending(movies: movies ?? [], shows: shows ?? [], anime: Self.unique(anime ?? []),
                                 moviesToday: moviesToday ?? [], showsToday: showsToday ?? [], loadedAt: Date())
        // The other catalog stands in when Simkl can't be reached.
        if new.movies.isEmpty { new.movies = (try? await catalog.popular(.movie)) ?? trending.movies }
        if new.shows.isEmpty { new.shows = (try? await catalog.popular(.series)) ?? trending.shows }
        if new.anime.isEmpty { new.anime = trending.anime }
        if new.moviesToday.isEmpty { new.moviesToday = new.movies }
        if new.showsToday.isEmpty { new.showsToday = new.shows }
        catalogProblem = new.isEmpty ? "Couldn't load what's trending. Check the internet connection and pull down to try again." : nil
        guard !new.isEmpty else { return }
        trending = new
        disk.write("trending", new)
    }

    /// Every season of an anime is its own page on Simkl, but one series everywhere else.
    private static func unique(_ titles: [Title]) -> [Title] {
        var seen = Set<String>()
        return titles.filter { seen.insert($0.id).inserted }
    }

    func syncLibrary(force: Bool = false) async {
        guard isConnected else { return }
        // Free accounts have a daily limit, so opening the app again and again doesn't ask each time.
        if !force, let at = library.checkedAt, Date().timeIntervalSince(at) < 300 { return }
        do {
            var known = library
            known.forgetUnconfirmed()
            let sent = ticks
            library = try await simkl.sync(known)
            // Anything ticked while this was running stays until the next one.
            ticks = ticks.filter { sent[$0.key] != $0.value }
            simklProblem = nil
            disk.write("library", library)
        } catch {
            simklProblem = error.localizedDescription
            if error as? SimklError == .signedOut { isConnected = false }
        }
    }

    private func makeSuggestions(force: Bool = false) async {
        let recent = played.map(\.title)
        let seeds = Recommendations.seeds(from: library, alsoPlayed: recent)
        guard !seeds.isEmpty else { return }
        let isFresh = suggestions.madeAt.map { Date().timeIntervalSince($0) < 86_400 } ?? false
        if !force, isFresh, suggestions.madeFrom == seeds.map(\.id) { return }
        let simkl = simkl
        let related = await withTaskGroup(of: (Int, [Title]).self) { group in
            for (index, seed) in seeds.enumerated() { group.addTask { (index, (try? await simkl.related(to: seed)) ?? []) } }
            var out = [[Title]](repeating: [], count: seeds.count)
            for await (index, titles) in group { out[index] = titles }
            return out
        }
        guard related.contains(where: { !$0.isEmpty }) else { return }
        suggestions = Recommendations.make(seeds: seeds, related: related, library: library, alsoPlayed: recent)
        disk.write("suggestions", suggestions)
    }

    // MARK: Simkl

    func didSignIn() async {
        isConnected = true
        library = SimklLibrary()
        await syncLibrary(force: true)
        await makeSuggestions(force: true)
    }

    func signOut() async {
        await simkl.signOut()
        isConnected = false
        library = SimklLibrary()
        suggestions = Recommendations()
        ticks = [:]
        months = []
        disk.remove("months")
        disk.remove("library")
        disk.remove("suggestions")
    }

    // MARK: Marking

    /// What's been watched of a series, with the ticks just made.
    func watched(of title: Title) -> Set<String> {
        var out = library.watchedEpisodes(of: title)
        for (id, isOn) in ticks[title.id] ?? [:] { if isOn { out.insert(id) } else { out.remove(id) } }
        return out
    }

    func mark(_ episodes: [Episode], of title: Title, watched: Bool) async throws {
        let before = ticks[title.id]
        for episode in episodes { ticks[title.id, default: [:]][episode.id] = watched }
        do { try await simkl.mark(episodes, of: title, watched: watched) } catch {
            ticks[title.id] = before
            throw error
        }
        if watched, library.item(for: title)?.status != .completed { library.apply(title, status: .watching) }
        syncSoon()
    }

    /// The whole movie, or every episode so far.
    func markWatched(_ title: Title, episodes: [Episode] = []) async throws {
        try await simkl.markWatched(title, episodes: episodes)
        for episode in episodes { ticks[title.id, default: [:]][episode.id] = true }
        library.apply(title, status: .completed)
        syncSoon()
    }

    func move(_ title: Title, to status: SimklStatus) async throws {
        try await simkl.add(title, to: status)
        library.apply(title, status: status)
        syncSoon()
    }

    func rate(_ title: Title, _ rating: Int) async throws {
        try await simkl.rate(title, rating)
        library.apply(title, rating: rating)
        syncSoon()
    }

    func remove(_ title: Title) async throws {
        try await simkl.remove(title)
        ticks[title.id] = nil
        library.items.removeAll { $0.title.isSame(as: title) }
        syncSoon()
    }

    /// One sync after a few changes in a row, since free accounts have a daily limit.
    private func syncSoon() {
        guard !isDemo else { return }
        disk.write("library", library)
        laterSync?.cancel()
        laterSync = Task {
            try? await Task.sleep(for: .seconds(4))
            guard !Task.isCancelled else { return }
            await syncLibrary(force: true)
        }
    }

    // MARK: Movies and their dates

    private var country: String { Locale.current.region?.identifier ?? "US" }

    private func loadReleases(force: Bool) async {
        if !force, !releases.movies.isEmpty, let at = releases.loadedAt, Date().timeIntervalSince(at) < 6 * 3600, Day(at) == .today { return }
        let simkl = simkl, now = Day.today.monthOfYear
        async let home = try? simkl.newAtHome()
        let found = await withTaskGroup(of: [MovieRelease].self) { group in
            for offset in -2...3 { group.addTask { (try? await simkl.movies(in: now.adding(offset), atLeast: 150)) ?? [] } }
            var out: [MovieRelease] = []
            for await list in group { out += list }
            return out
        }
        var seen = Set<String>()
        var all = found.sorted { $0.interest > $1.interest }.filter { seen.insert($0.id).inserted }
        // The calendar has the first day anywhere. For the movies that get shown, ask for the days in this country.
        let today = Day.today
        let wanted = all.filter { $0.dates.isInTheaters(on: today) }.prefix(16) + all.filter { $0.dates.isComing(after: today) }.prefix(28)
        let local = await withTaskGroup(of: (String, MovieFacts?).self) { group in
            for release in wanted { group.addTask { (release.id, await self.facts(of: release.title)) } }
            var out: [String: MovieFacts] = [:]
            for await (id, facts) in group { out[id] = facts }
            return out
        }
        for index in all.indices {
            guard let facts = local[all[index].id], facts.isLocal else { continue }
            let elsewhere = all[index].dates.home
            all[index].dates = facts.dates
            if facts.dates.atHome == nil { all[index].dates.home = elsewhere }
        }
        let atHome = await home ?? []
        guard !all.isEmpty || !atHome.isEmpty else { return }
        releases = Releases(movies: all.isEmpty ? releases.movies : all, atHome: atHome.isEmpty ? releases.atHome : atHome, loadedAt: Date())
        disk.write("releases", releases)
        disk.write("facts", facts)
    }

    /// A movie's dates here and its trailers, looked up once a day at most.
    func facts(of movie: Title, fresh: Bool = false) async -> MovieFacts? {
        let kept = facts[movie.id]
        if let kept, Date().timeIntervalSince(kept.at) < (fresh ? 6 : 24) * 3600 { return kept.facts }
        guard let new = try? await simkl.facts(of: movie, country: country) else { return kept?.facts }
        if facts.count > 300 { facts = facts.filter { Date().timeIntervalSince($0.value.at) < 86_400 } }
        facts[movie.id] = KeptFacts(facts: new, at: Date())
        return new
    }

    func trailers(of title: Title) async -> [Trailer] {
        if title.kind == .movie, let found = await facts(of: title)?.trailers, !found.isEmpty { return found }
        guard let imdb = title.ids.imdb else { return [] }
        return (try? await catalog.details(title.kind, imdb: imdb))??.trailers ?? []
    }

    func topTen(_ kind: Title.Kind, today: Bool) -> [Title] {
        let titles = kind == .movie ? (today ? trending.moviesToday : trending.movies) : (today ? trending.showsToday : trending.shows)
        return Array(titles.prefix(10))
    }

    var inTheaters: [MovieRelease] { releases.movies.filter { $0.dates.isInTheaters(on: .today) } }

    /// The most wanted movies on their way, by date.
    var opening: [MovieRelease] {
        releases.movies.filter { $0.dates.isComing(after: .today) && !$0.dates.skipsTheaters }.prefix(24).sorted { $0.dates.first! < $1.dates.first! }
    }

    func release(of title: Title) -> MovieRelease? { releases.movies.first { $0.title.isSame(as: title) } }

    /// The movies that open on each day of a month, only the ones many people wait for.
    func openings(in month: Month) -> [MovieRelease] {
        releases.movies.filter { !$0.dates.skipsTheaters && $0.dates.theaters?.monthOfYear == month }.prefix(24).sorted { $0.dates.theaters! < $1.dates.theaters! }
    }

    /// What to put at the top of Home, and why.
    func featured(_ kind: Title.Kind?) -> (title: Title, label: String)? {
        let today = Day.today
        if kind != .series {
            for title in trending.moviesToday.prefix(40) where title.background != nil {
                if let home = releases.atHome.first(where: { $0.title.isSame(as: title) })?.dates.home, home <= today, home.days(until: today) <= 14 {
                    return (title, home.days(until: today) <= 7 ? "New this week" : "New to watch at home")
                }
            }
            if let title = trending.moviesToday.first(where: { !(release(of: $0)?.dates.isInTheaters(on: today) ?? false) && $0.background != nil }) { return (title, "Popular today") }
        }
        return trending.showsToday.first { $0.background != nil }.map { ($0, "Popular today") }
    }

    // MARK: Episodes on the calendar

    private var followed: [SimklType: Set<Int>] {
        var out: [SimklType: Set<Int>] = [:]
        for item in library.items where item.type != .movies && (item.status == .watching || item.status == .plantowatch) {
            if let id = item.title.ids.simkl { out[item.type, default: []].insert(id) }
        }
        return out
    }

    func airings(in month: Month) -> [Airing] { months.first { $0.month == month }?.airings ?? [] }

    private func loadWeek() async {
        let today = Day.today
        await loadAirings(today.monthOfYear)
        if today.adding(6).monthOfYear != today.monthOfYear { await loadAirings(today.adding(6).monthOfYear) }
    }

    func loadAirings(_ month: Month) async {
        let followed = followed
        let ids = followed.values.flatMap { $0 }.sorted()
        if let kept = months.first(where: { $0.month == month }), kept.ids == ids, Date().timeIntervalSince(kept.at) < 6 * 3600 { return }
        guard let found = try? await simkl.airings(of: followed, in: month) else { return }
        months.removeAll { $0.month == month }
        months.append(AiringMonth(month: month, ids: ids, at: Date(), airings: found))
        months = Array(months.suffix(8))
        if !isDemo { disk.write("months", months) }
    }

    // MARK: Titles

    func remember(_ title: Title, episode: Episode?) {
        played.removeAll { $0.title.isSame(as: title) }
        played.insert(Played(title: title, episode: episode, at: Date()), at: 0)
        played = Array(played.prefix(100))
        if !isDemo { disk.write("played", played) }
    }

    /// The title a shared link stands for. A page that only has a name in its address gives a search instead.
    func title(for link: SharedLink) async throws -> Title? {
        switch link {
        case .imdb(let id): return try await catalog.details(imdb: id)?.title
        case .tmdb(let id, let kind): return try await simkl.resolve(tmdb: id, kind: kind) ?? Title(kind: kind, ids: .init(tmdb: id), name: "TMDB \(id)")
        case .simkl(let id, let anime, let kind): return try await simkl.resolve(simkl: id, anime ? .anime : kind == .movie ? .movies : .shows)
        case .name: return nil
        }
    }
}
