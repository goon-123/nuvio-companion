import Foundation

/// A list that goes on for as long as there is something to add, a page at a time and no title twice.
public actor Endless {
    public enum Source: Hashable, Sendable {
        /// What most people watch, one type after the other in turns.
        case popular([SimklType])
        case documentaries
        /// What goes with these, then what goes with that.
        case like([Title], only: Title.Kind? = nil)
    }

    private let simkl: Simkl
    private let catalog: Cinemeta
    private let source: Source
    private var seen = Set<String>()
    /// The pages already given.
    private var page = 0
    /// What to find more like, and how many of them were used.
    private var queue: [Title] = []
    private var used = 0
    public private(set) var isDone = false

    public init(_ source: Source, after start: [Title], simkl: Simkl, catalog: Cinemeta) {
        self.simkl = simkl
        self.catalog = catalog
        self.source = source
        for title in start { seen.formUnion(Self.keys(title)) }
        if case .like(let titles, _) = source {
            queue = titles
            for title in titles { seen.formUnion(Self.keys(title)) }
        }
    }

    /// The next page, which can be empty without being the last. After an error the same page can be asked for again.
    public func next() async throws -> [Title] {
        guard !isDone else { return [] }
        switch source {
        case .popular(let types):
            let found = try await pages(types) { [page, simkl, catalog] in try await Self.popular($0, page, simkl, catalog) }
            return keep(found)
        case .documentaries:
            let found = try await pages([.movies, .shows]) { [page, catalog] in
                try await catalog.popular($0 == .movies ? .movie : .series, genre: "Documentary", skip: page * 50)
            }
            return keep(found)
        case .like(_, let only):
            let seeds = Array(queue[used..<min(used + 3, queue.count)])
            let simkl = simkl
            let lists = await withTaskGroup(of: (Int, Result<[Title], Error>).self) { group in
                for (index, seed) in seeds.enumerated() {
                    group.addTask { do { return (index, .success(try await simkl.related(to: seed))) } catch { return (index, .failure(error)) } }
                }
                var out: [(Int, Result<[Title], Error>)] = []
                for await one in group { out.append(one) }
                return out.sorted { $0.0 < $1.0 }.map(\.1)
            }
            let good = lists.compactMap { try? $0.get() }
            // One that Simkl doesn't know is passed over; all of them failing is no connection.
            if good.isEmpty, case .failure(let error)? = lists.first { throw error }
            used += seeds.count
            let new = keep(Self.inTurns(good))
            queue += new
            isDone = used >= queue.count
            return new.filter { only == nil || $0.kind == only }
        }
    }

    /// Simkl's 500 most watched of the month, then the rest of a catalog.
    private static func popular(_ type: SimklType, _ page: Int, _ simkl: Simkl, _ catalog: Cinemeta) async throws -> [Title] {
        if page == 0 { return try await simkl.popular(type).map(\.title) }
        if type != .anime { return try await catalog.popular(type == .movies ? .movie : .series, skip: (page - 1) * 50) }
        // Only Simkl knows anime, and its catalog needs a sign-in. The first eight pages are about the same 500.
        return simkl.isConnected ? try await simkl.browse(Browse(type: .anime), page: page + 8).map(\.title) : []
    }

    private func pages(_ types: [SimklType], _ load: @escaping @Sendable (SimklType) async throws -> [Title]) async throws -> [Title] {
        let lists = try await withThrowingTaskGroup(of: (Int, [Title]).self) { group in
            for (index, type) in types.enumerated() { group.addTask { (index, try await load(type)) } }
            var out = [[Title]](repeating: [], count: types.count)
            for try await (index, titles) in group { out[index] = titles }
            return out
        }
        page += 1
        isDone = lists.allSatisfy(\.isEmpty) || page >= 200
        return Self.inTurns(lists)
    }

    private func keep(_ titles: [Title]) -> [Title] {
        titles.filter { title in
            let keys = Self.keys(title)
            defer { seen.formUnion(keys) }
            return title.nuvioID != nil && seen.isDisjoint(with: keys)
        }
    }

    private static func inTurns(_ lists: [[Title]]) -> [Title] {
        (0..<(lists.map(\.count).max() ?? 0)).flatMap { index in lists.compactMap { index < $0.count ? $0[index] : nil } }
    }

    /// Catalogs don't all give the same ids, so any one in common makes it the same title.
    private static func keys(_ title: Title) -> Set<String> {
        Set([title.ids.imdb, title.ids.simkl.map { "simkl:\($0)" }, title.ids.tmdb.map { "\(title.kind.rawValue):\($0)" }].compactMap { $0 })
    }
}
