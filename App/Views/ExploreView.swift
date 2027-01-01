import CompanionKit
import SwiftUI

struct ExploreView: View {
    @Environment(AppModel.self) private var model
    @State private var path = NavigationPath()
    @State private var text = ""
    @State private var results: [Title] = []
    @State private var message: String?
    @State private var isSearching = false
    @State private var showsAll = false
    @State private var type = SimklType.movies
    @FocusState private var isTyping: Bool

    var body: some View {
        NavigationStack(path: $path) {
            VStack(spacing: 14) {
                TabHeader(name: "Explore")
                field
                ScrollView {
                    if text.isEmpty { browse } else { found }
                }
                .scrollDismissesKeyboard(.immediately)
            }
            .padding(.top, 8)
            .background(Color.page)
            .toolbar(.hidden, for: .navigationBar)
            .pages()
            .task(id: text) { await search() }
        }
    }

    private var field: some View {
        HStack(spacing: 10) {
            Image(systemName: "magnifyingglass").foregroundStyle(Color.quiet)
            TextField("Search, or paste a link", text: $text).focused($isTyping).autocorrectionDisabled().submitLabel(.search).foregroundStyle(Color.ink)
            if text.isEmpty {
                PasteButton(payloadType: String.self) { strings in
                    let pasted = strings.first ?? ""
                    Task { @MainActor in text = pasted.trimmingCharacters(in: .whitespacesAndNewlines) }
                }
                .labelStyle(.iconOnly).buttonBorderShape(.capsule).tint(Color.control).controlSize(.small)
            } else {
                Button("Clear text", systemImage: "xmark.circle.fill") { text = "" }.labelStyle(.iconOnly).foregroundStyle(Color.quiet)
            }
        }
        .padding(.horizontal, 14).frame(height: 50)
        .background(Color.card, in: .rect(cornerRadius: 14))
        .padding(.horizontal)
    }

    private static let colors: [UInt32] = [0x7a1f2c, 0x1d4a70, 0x8a460f, 0x6a5a0e, 0x3d3880, 0x4a5a35, 0x6b2a63, 0x1f5d55]

    /// The most liked ones first, then the rest by name.
    private static let order = ["Action", "Comedy", "Science Fiction", "Sci-Fi", "Crime", "Fantasy", "Horror", "Drama", "Isekai", "Shounen", "Thriller", "Adventure",
                                "Animation", "Romance", "Korean Drama", "Supernatural", "Mystery", "Documentary"]

    private var genres: [Genre] {
        (model.genres[type] ?? []).sorted { (Self.order.firstIndex(of: $0.name) ?? 99, $0.name) < (Self.order.firstIndex(of: $1.name) ?? 99, $1.name) }
    }

    private var browse: some View {
        let all = model.popular[type] ?? []
        return VStack(alignment: .leading, spacing: 30) {
            Segments(options: SimklType.shown.map { ($0, $0.name) }, selection: $type).padding(.horizontal)
            HStack(spacing: 10) {
                NavigationLink(value: Route.browse(Browse(type: type))) { Label("Sort and filter", systemImage: "slider.horizontal.3").frame(maxWidth: .infinity) }.buttonStyle(BigButton(isMain: false))
                Button { if let title = model.surprise(type) { path.append(title) } } label: { Label("Surprise me", systemImage: "dice").frame(maxWidth: .infinity) }
                    .buttonStyle(BigButton()).disabled(all.isEmpty)
            }
            .padding(.horizontal)
            if !genres.isEmpty {
                VStack(alignment: .leading, spacing: 12) {
                    Heading(text: "Categories") { Button(showsAll ? "Show fewer" : "See all \(genres.count)") { withAnimation { showsAll.toggle() } } }
                    LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
                        let covers = covers(all)
                        ForEach(Array(genres.prefix(showsAll ? 99 : 6).enumerated()), id: \.element) { index, genre in
                            NavigationLink(value: Route.browse(Browse(type: type, genre: genre))) {
                                GenreTile(name: genre.name, color: Color(rgb: Self.colors[index % Self.colors.count]), cover: covers[genre.name])
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.horizontal)
                }
            }
            row("Best rated", "Among this month's 500 most watched", Browse(type: type, sort: .rating), Array(Browse(type: type, sort: .rating).apply(to: all).prefix(20)))
            row("Hidden gems", "Well liked, but not many are watching them", nil, Browse.hiddenGems(in: all))
            if type == .shows, !model.networks.isEmpty {
                pills("Networks", model.networks.prefix(20).map { ($0, Browse(type: .shows, network: $0)) })
            }
            pills("By decade", BrowseView.decades.map { ("\($0)s", Browse(type: type, sort: .known, years: .decade($0))) })
            if type != .anime { pills("By country", Country.all.map { ("\(Country.flag($0)) \(Country.name($0))", Browse(type: type, country: $0)) }) }
            if type == .movies, !model.opening.isEmpty {
                VStack(alignment: .leading, spacing: 12) {
                    Heading("Coming soon", note: "Tap the bell for a reminder", all: .theaters)
                    ComingList(releases: Array(model.opening.prefix(3)))
                }
            }
            if type == .movies { PosterRow(heading: "New to watch at home", titles: model.releases.atHome.map(\.title)) }
        }
        .padding(.top, 4).padding(.bottom, 90)
        .task(id: type) {
            await model.loadGenres(type)
            await model.loadPopular(type)
        }
    }

    @ViewBuilder private func row(_ name: String, _ note: String, _ browse: Browse?, _ found: [Found]) -> some View {
        if found.count >= 4 {
            VStack(alignment: .leading, spacing: 12) {
                Heading(name, note: note, all: browse.map(Route.browse) ?? .titles(name, found.map(\.title)))
                SideScroll { ForEach(found.prefix(20)) { FoundCard(found: $0, width: 118) } }
            }
        }
    }

    private func pills(_ name: String, _ choices: [(String, Browse)]) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Heading(name)
            SideScroll(spacing: 8) {
                ForEach(choices, id: \.0) { text, browse in
                    NavigationLink(value: Route.browse(browse)) {
                        Text(text).font(.subheadline.weight(.semibold)).foregroundStyle(Color.ink).padding(.horizontal, 18).frame(minHeight: 50).background(Color.card, in: .rect(cornerRadius: 13))
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    /// A poster for each category, no title twice.
    private func covers(_ all: [Found]) -> [String: URL] {
        var out: [String: URL] = [:], used = Set<String>()
        for genre in genres {
            guard let found = all.first(where: { !used.contains($0.id) && $0.title.poster != nil && $0.title.genres.contains(genre.name) }) else { continue }
            used.insert(found.id)
            out[genre.name] = found.title.poster
        }
        return out
    }

    @ViewBuilder private var found: some View {
        if let message {
            ContentUnavailableView("Nothing found", systemImage: "magnifyingglass", description: Text(message)).padding(.top, 60)
        } else if results.isEmpty {
            ProgressView().padding(.top, 80).opacity(isSearching ? 1 : 0)
        } else {
            PosterGrid(titles: results).padding()
        }
    }

    private func search() async {
        message = nil
        guard !text.isEmpty else { return results = [] }
        isSearching = true
        try? await Task.sleep(for: .milliseconds(350))
        guard !Task.isCancelled else { return }
        do {
            var words = text
            if let link = SharedLink.find(in: text) {
                if let title = try await model.title(for: link) {
                    guard !Task.isCancelled else { return }
                    results = [title]
                    path.append(title)
                    return
                }
                guard case .name(let name) = link else {
                    message = "That link's title isn't in the catalog."
                    return
                }
                words = name
            }
            let titles = try await model.catalog.search(words)
            guard !Task.isCancelled else { return }
            results = titles
            if titles.isEmpty { message = "No movie or series matches “\(words)”." }
        } catch {
            guard !Task.isCancelled else { return }
            message = error.localizedDescription
        }
    }
}

private struct GenreTile: View {
    let name: String
    let color: Color
    let cover: URL?

    var body: some View {
        color.frame(height: 92)
            .overlay(alignment: .bottomTrailing) {
                if let cover { WebImage(url: cover).frame(width: 62, height: 93).clipShape(.rect(cornerRadius: 7)).rotationEffect(.degrees(9)).offset(x: 8, y: 18) }
            }
            .overlay(alignment: .topLeading) { Text(name).font(.subheadline.weight(.bold)).foregroundStyle(Color.ink).padding(13) }
            .clipShape(.rect(cornerRadius: 14))
            .contentShape(.rect)
    }
}
