import CompanionKit
import Foundation
import Observation

/// What there is to watch: catalogs, the Simkl library and the suggestions made from it.
@MainActor @Observable
final class AppModel {
    struct Trending: Codable {
        var movies: [Title] = [], shows: [Title] = [], anime: [Title] = []
        var loadedAt: Date?
        var isEmpty: Bool { movies.isEmpty && shows.isEmpty && anime.isEmpty }
    }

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

    var trending: Trending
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
        played = demo ? [] : disk.read("played", as: [Played].self) ?? []
    }

    // MARK: Loading

    func refresh(force: Bool = false) async {
        guard !isLoading else { return }
        isLoading = true
        defer { isLoading = false }
        async let catalogs: Void = loadTrending(force: force)
        await syncLibrary(force: force)
        await catalogs
        await makeSuggestions(force: force)
    }

    private func loadTrending(force: Bool) async {
        if !force, !trending.isEmpty, let at = trending.loadedAt, Date().timeIntervalSince(at) < 6 * 3600 { return }
        async let movies = try? simkl.trending(.movies)
        async let shows = try? simkl.trending(.shows)
        async let anime = try? simkl.trending(.anime)
        var new = await Trending(movies: movies ?? [], shows: shows ?? [], anime: Self.unique(anime ?? []), loadedAt: Date())
        // The other catalog stands in when Simkl can't be reached.
        if new.movies.isEmpty { new.movies = (try? await catalog.popular(.movie)) ?? trending.movies }
        if new.shows.isEmpty { new.shows = (try? await catalog.popular(.series)) ?? trending.shows }
        if new.anime.isEmpty { new.anime = trending.anime }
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
            library = try await simkl.sync(library)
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
        disk.remove("library")
        disk.remove("suggestions")
    }

    func planToWatch(_ title: Title) async throws {
        try await simkl.add(title, to: .plantowatch)
        await syncLibrary(force: true)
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
