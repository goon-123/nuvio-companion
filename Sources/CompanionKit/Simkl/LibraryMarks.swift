/// Where a title stands in the library, for the corner of its cover. Made once for each change to the library, since
/// a page can show hundreds of covers.
public struct LibraryMarks: Sendable {
    private var marks: [String: SimklStatus] = [:]

    public init(_ library: SimklLibrary = SimklLibrary()) {
        for item in library.items { add(item.title, item.status) }
        // Simkl has no list for movies stopped partway.
        for item in library.paused where item.title.kind == .movie && item.percent >= 1 { add(item.title, .watching) }
    }

    public subscript(title: Title) -> SimklStatus? {
        Self.keys(title).lazy.compactMap { marks[$0] }.first
    }

    private mutating func add(_ title: Title, _ status: SimklStatus) {
        for key in Self.keys(title) {
            // The seasons of an anime share an IMDb id: being in the middle of one says the most.
            if let known = marks[key], Self.weight(known) >= Self.weight(status) { continue }
            marks[key] = status
        }
    }

    /// Simkl's own id first: it tells the seasons of an anime apart.
    private static func keys(_ title: Title) -> [String] {
        [title.ids.simkl.map { "s\($0)" }, title.ids.imdb, title.ids.tmdb.map { "\(title.kind)\($0)" }].compactMap { $0 }
    }

    private static func weight(_ status: SimklStatus) -> Int {
        switch status {
        case .watching: 4
        case .completed: 3
        case .plantowatch: 2
        case .hold: 1
        case .dropped: 0
        }
    }
}
