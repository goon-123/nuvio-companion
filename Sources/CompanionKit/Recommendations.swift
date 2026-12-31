import Foundation

/// Suggestions made on the phone, from what was watched and what Simkl says goes with it.
public struct Recommendations: Codable, Sendable {
    public struct Row: Codable, Identifiable, Sendable {
        public var because: Title
        public var titles: [Title]
        public var id: String { because.id }
    }

    /// The best suggestions across everything.
    public var forYou: [Title] = []
    public var rows: [Row] = []
    public var madeFrom: [String] = []
    public var madeAt: Date?

    public init() {}

    /// What to base suggestions on: the latest things watched, leaving out what was dropped or rated low.
    public static func seeds(from library: SimklLibrary, alsoPlayed: [Title] = [], limit: Int = 8) -> [Title] {
        var out: [Title] = []
        let liked = library.history.filter { $0.status != .dropped && ($0.userRating ?? 7) >= 6 }
        // Favorites count even when they were a while ago.
        let favorites = liked.filter { ($0.userRating ?? 0) >= 9 }.prefix(limit / 4)
        for title in liked.prefix(limit - favorites.count).map(\.title) + favorites.map(\.title) + alsoPlayed
        where out.count < limit && !out.contains(where: { $0.isSame(as: title) }) {
            out.append(title)
        }
        return out
    }

    /// `related` has the titles that go with each seed, best first.
    public static func make(seeds: [Title], related: [[Title]], library: SimklLibrary, alsoPlayed: [Title] = [], now: Date = Date()) -> Recommendations {
        var scores: [(title: Title, score: Double)] = []
        func seen(_ title: Title) -> Bool {
            library.item(for: title) != nil || library.paused.contains { $0.title.isSame(as: title) } || seeds.contains { $0.isSame(as: title) } || alsoPlayed.contains { $0.isSame(as: title) }
        }
        var out = Recommendations()
        for (index, seed) in seeds.enumerated() where index < related.count {
            let fresh = related[index].filter { !seen($0) }
            if fresh.count >= 4, out.rows.count < 3 { out.rows.append(Row(because: seed, titles: Array(fresh.prefix(20)))) }
            for (place, title) in fresh.enumerated() {
                // Newer seeds count more, and so do titles near the top. One suggested by several seeds adds up.
                let score = (1 / Double(place + 2)) * (1 / (1 + Double(index) * 0.15))
                if let known = scores.firstIndex(where: { $0.title.isSame(as: title) }) { scores[known].score += score } else { scores.append((title, score)) }
            }
        }
        out.forYou = scores.sorted { $0.score > $1.score }.prefix(30).map(\.title)
        out.madeFrom = seeds.map(\.id)
        out.madeAt = now
        return out
    }
}
