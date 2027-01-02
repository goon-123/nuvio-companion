import CompanionKit
import SwiftUI

extension Browse.Sort {
    var name: String {
        switch self {
        case .popular: "Most watched"
        case .rating: "Best rated"
        case .newest: "Newest first"
        case .oldest: "Oldest first"
        case .known: "Best known"
        }
    }
}

extension Browse.Years {
    var name: String {
        switch self {
        case .any: "Any year"
        case .year(let year): "\(year)"
        case .decade(let start): "\(start)s"
        }
    }
}

extension SimklType {
    static let shown: [SimklType] = [.movies, .shows, .anime]
    var name: String {
        switch self {
        case .movies: "Movies"
        case .shows: "Shows"
        case .anime: "Anime"
        }
    }
}

enum Country {
    static let all = ["us", "gb", "kr", "jp", "fr", "es", "in", "de", "it", "ca", "au", "mx", "br", "cn", "tr", "se", "dk"]
    static func name(_ code: String) -> String { Locale.current.localizedString(forRegionCode: code.uppercased()) ?? code.uppercased() }
    static func flag(_ code: String) -> String { String(String.UnicodeScalarView(code.uppercased().unicodeScalars.compactMap { UnicodeScalar(127_397 + $0.value) })) }
}

/// Titles to sort and filter in every way the catalog knows.
struct BrowseView: View {
    @Environment(AppModel.self) private var model
    @State var browse: Browse
    @State private var found: [Found] = []
    @State private var gems: [Found] = []
    @State private var page = 1
    @State private var loaded: Browse?
    @State private var isDone = false
    @State private var note: String?
    @State private var problem: String?

    private var name: String { browse.network ?? browse.genre?.name ?? browse.country.map(Country.name) ?? (browse.years == .any ? "Browse" : browse.years.name) }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                if types.count > 1 {
                    Segments(options: types.map { ($0, $0.name) }, selection: Binding(get: { browse.type }, set: change)).padding(.horizontal)
                }
                filters
                if let note { Text(note).font(.caption).foregroundStyle(Color.quiet).padding(.horizontal) }
                if browse.isPlain, gems.count >= 6 {
                    VStack(alignment: .leading, spacing: 12) {
                        Heading("Hidden gems", note: "Well liked, but not many are watching them", all: .titles("Hidden gems", gems.map(\.title)))
                        SideScroll { ForEach(gems.prefix(20)) { FoundCard(found: $0, width: 118) } }
                    }
                    Heading("Most watched this month")
                }
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 104), spacing: 12, alignment: .top)], spacing: 18) {
                    ForEach(shown) { FoundCard(found: $0) }
                }
                .padding(.horizontal)
                foot
            }
            .padding(.top, 12).padding(.bottom, 90)
        }
        .pushedPage(name)
        .task(id: browse) { await start() }
    }

    private var shown: [Found] { found.filter(browse.passes) }

    @ViewBuilder private var foot: some View {
        if let problem {
            VStack(spacing: 10) {
                Text(problem).font(.footnote).foregroundStyle(Color.quiet).multilineTextAlignment(.center)
                Button("Try again") { Task { await more() } }.font(.footnote.weight(.semibold)).foregroundStyle(Color.amber)
            }
            .frame(maxWidth: .infinity).padding()
        } else if !isDone {
            // Coming on screen is what loads the next page.
            LazyVStack { ProgressView().padding(30).id(page).task(id: page) { if !found.isEmpty { await more() } } }
        } else if shown.isEmpty {
            ContentUnavailableView("Nothing matches", systemImage: "line.3.horizontal.decrease", description: Text("Try fewer filters.")).padding(.top, 30)
        }
    }

    // MARK: Filters

    /// Movies, shows and anime don't all have the same categories.
    private var types: [SimklType] {
        if browse.network != nil { return [] }
        guard let genre = browse.genre else { return SimklType.shown }
        return SimklType.shown.filter { $0 == browse.type || match(genre, $0) != nil }
    }

    private func match(_ genre: Genre, _ type: SimklType) -> Genre? {
        let names = ["Sci-Fi", "Science Fiction"].contains(genre.name) ? ["Sci-Fi", "Science Fiction"] : [genre.name]
        return model.genres[type]?.first { names.contains($0.name) }
    }

    private func change(to type: SimklType) {
        var new = browse
        new.genre = browse.genre.flatMap { match($0, type) }
        new.type = type
        if type == .anime { new.country = nil }
        browse = new
    }

    private var filters: some View {
        ScrollView(.horizontal) {
            HStack(spacing: 8) {
                if browse != Browse(type: browse.type, genre: browse.genre, network: browse.network) {
                    Button { browse = Browse(type: browse.type, genre: browse.genre, network: browse.network) } label: { RoundIcon(symbol: "xmark", size: 40) }
                        .buttonStyle(.plain).accessibilityLabel("Clear filters")
                }
                menu(browse.sort.name, isOn: browse.sort != .popular, symbol: "arrow.up.arrow.down") {
                    Picker("Sort", selection: $browse.sort) { ForEach(Browse.Sort.allCases, id: \.self) { Text($0.name) } }
                }
                menu(browse.years.name, isOn: browse.years != .any) {
                    let now = Day.today.year
                    Picker("Year", selection: $browse.years) {
                        Text("Any year").tag(Browse.Years.any)
                        ForEach(0..<8, id: \.self) { Text(verbatim: "\(now - $0)").tag(Browse.Years.year(now - $0)) }
                    }
                    Menu("Earlier years") {
                        Picker("Year", selection: $browse.years) { ForEach(8..<60, id: \.self) { Text(verbatim: "\(now - $0)").tag(Browse.Years.year(now - $0)) } }
                    }
                    Menu("Decades") {
                        Picker("Decade", selection: $browse.years) { ForEach(Self.decades, id: \.self) { Text(verbatim: "\($0)s").tag(Browse.Years.decade($0)) } }
                    }
                }
                menu(browse.minimum.map { "\($0) and up" } ?? "Any rating", isOn: browse.minimum != nil) {
                    Picker("Rating", selection: $browse.minimum) {
                        Text("Any rating").tag(Int?.none)
                        ForEach([9, 8, 7, 6, 5], id: \.self) { Text("\($0) and up").tag(Int?.some($0)) }
                    }
                }
                if browse.network == nil {
                    menu(browse.genre?.name ?? "Any category", isOn: browse.genre != nil) {
                        Picker("Category", selection: $browse.genre) {
                            Text("Any category").tag(Genre?.none)
                            ForEach(model.genres[browse.type] ?? []) { Text($0.name).tag(Genre?.some($0)) }
                        }
                    }
                }
                if browse.type != .anime {
                    menu(browse.country.map(Country.name) ?? "Any country", isOn: browse.country != nil) {
                        Picker("Country", selection: $browse.country) {
                            Text("Any country").tag(String?.none)
                            ForEach(Country.all, id: \.self) { Text("\(Country.flag($0)) \(Country.name($0))").tag(String?.some($0)) }
                        }
                    }
                }
            }
            .padding(.horizontal)
        }
        .scrollIndicators(.hidden)
    }

    static var decades: [Int] { Array(stride(from: Day.today.year / 10 * 10, through: 1930, by: -10)) }

    private func menu(_ name: String, isOn: Bool, symbol: String = "chevron.down", @ViewBuilder _ content: () -> some View) -> some View {
        Menu(content: content) {
            HStack(spacing: 6) {
                Text(name).font(.footnote.weight(.semibold))
                Image(systemName: symbol).font(.caption2.weight(.bold))
            }
            .padding(.horizontal, 15).frame(minHeight: 42)
            .foregroundStyle(isOn ? Color.onAmber : Color.ink)
            .background(isOn ? Color.amber : Color.card, in: .capsule)
        }
        .accessibilityLabel(name)
    }

    // MARK: Loading

    private func start() async {
        // Coming back from a title runs this again.
        guard loaded != browse else { return }
        found = []
        gems = []
        page = 1
        isDone = false
        note = nil
        problem = nil
        await model.loadGenres(browse.type)
        // The others say which of them have this category too.
        Task { for type in SimklType.shown { await model.loadGenres(type) } }
        guard !Task.isCancelled else { return }
        await more()
        if !Task.isCancelled { loaded = browse }
    }

    private func more() async {
        let asked = browse
        problem = nil
        do {
            if asked.needsCatalog || page > 1, asked.isInCatalog {
                if model.isConnected {
                    do {
                        // The catalog can't put the oldest first, so that's done here with the best known ones.
                        let pages = asked.sort == .oldest ? Array(1...3) : [page]
                        var new: [Found] = []
                        for number in pages { new += try await model.simkl.browse(asked, page: number) }
                        guard asked == browse, !Task.isCancelled else { return }
                        let known = Set(found.map(\.id))
                        let count = new.count
                        new = new.filter { !known.contains($0.id) }
                        if asked.sort == .oldest { new = asked.apply(to: new) }
                        found += new
                        // A page can come back short, or with only known ones, and still not be the last.
                        isDone = asked.sort == .oldest || count == 0 || page >= 40
                        page += 1
                        return
                    } catch {
                        guard asked == browse, !Task.isCancelled else { return }
                        // Pages already shown stay, and can go on later.
                        if page > 1 { throw error }
                        note = "Simkl's whole catalog didn't answer, so these are from this month's 500 most watched."
                    }
                } else {
                    note = "These are from this month's 500 most watched. Connect Simkl to look through everything."
                }
            }
            let all = try await model.popular(asked.type, genre: asked.genre)
            guard asked == browse, !Task.isCancelled else { return }
            found = asked.apply(to: all)
            gems = asked.network == nil ? Browse.hiddenGems(in: all) : []
            // The whole catalog goes on after these, from about where they end.
            isDone = asked.needsCatalog || !model.isConnected
            page = max(1, min(all.count, 500) / 60) + 1
        } catch {
            guard asked == browse, !Task.isCancelled else { return }
            problem = error.localizedDescription
        }
    }
}

/// A poster with the year and the score under it.
struct FoundCard: View {
    let found: Found
    var width: CGFloat?
    var body: some View {
        PosterCard(title: found.title, width: width, note: [found.year.map(String.init), found.title.rating.map { "★ \($0)" }].compactMap { $0 }.joined(separator: " · "))
    }
}

/// Everything else someone made.
struct MakerView: View {
    @Environment(AppModel.self) private var model
    let maker: Maker
    @State private var titles: [Title]?
    @State private var problem: String?
    @State private var order = Browse.Sort.known

    private var sorted: [Title] {
        let titles = titles ?? []
        func year(_ title: Title) -> Int { title.year.flatMap { Int($0.prefix(4)) } ?? 0 }
        switch order {
        case .newest: return titles.sorted { year($0) > year($1) }
        case .oldest: return titles.filter { year($0) > 0 }.sorted { year($0) < year($1) }
        default: return titles
        }
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 18) {
                VStack(spacing: 10) {
                    MakerPhoto(maker: maker, size: 110)
                    Text(maker.name).font(.wide(.title2, .heavy)).foregroundStyle(Color.ink).multilineTextAlignment(.center)
                    if let role = maker.role { Text(role).font(.footnote).foregroundStyle(Color.quiet) }
                }
                .padding(.top, 10)
                if let problem {
                    ContentUnavailableView("Nothing found", systemImage: "person", description: Text(problem))
                } else if titles == nil {
                    ProgressView().padding(.top, 40)
                } else {
                    Segments(options: [(Browse.Sort.known, "Best known"), (.newest, "Newest"), (.oldest, "Oldest")], selection: $order)
                    PosterGrid(titles: sorted)
                }
            }
            .padding(.horizontal).padding(.bottom, 90)
        }
        .pushedPage(maker.kind == .person ? "Person" : "Studio")
        .task {
            guard titles == nil else { return }
            do {
                let found = try await model.work(of: maker)
                titles = found
                problem = found.isEmpty ? "The catalog has nothing else by \(maker.name)." : nil
            } catch { problem = error.localizedDescription }
        }
    }
}

struct MakerPhoto: View {
    let maker: Maker
    var size: CGFloat = 76

    private var initials: String { maker.name.split(separator: " ").prefix(2).compactMap(\.first).map(String.init).joined() }

    var body: some View {
        Group {
            if let photo = maker.photo {
                WebImage(url: photo, isLogo: maker.kind == .studio)
            } else {
                Color.control.overlay { Text(initials).font(.system(size: size * 0.3, weight: .bold).width(.expanded)).foregroundStyle(Color.amber) }
            }
        }
        .frame(width: size, height: size)
        .clipShape(.circle)
        .accessibilityHidden(true)
    }
}

/// The people and companies behind a title.
struct MakerRow: View {
    let heading: String
    let makers: [Maker]
    var body: some View {
        if !makers.isEmpty {
            VStack(alignment: .leading, spacing: 12) {
                Heading(heading)
                SideScroll(spacing: 8) {
                    ForEach(makers) { maker in
                        NavigationLink(value: Route.maker(maker)) {
                            VStack(spacing: 5) {
                                MakerPhoto(maker: maker).padding(.bottom, 2)
                                Text(maker.name).font(.caption.weight(.semibold)).foregroundStyle(Color.ink).lineLimit(2).multilineTextAlignment(.center)
                                if let role = maker.role { Text(role).font(.caption2).foregroundStyle(Color.quiet).lineLimit(1) }
                            }
                            .frame(width: 94).contentShape(.rect)
                        }
                        .buttonStyle(.plain)
                        .accessibilityElement(children: .combine)
                        .accessibilityIdentifier("maker")
                    }
                }
            }
        }
    }
}
