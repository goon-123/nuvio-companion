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

    /// The most liked ones first.
    private static let order = ["Action", "Comedy", "Sci-Fi", "Crime", "Fantasy", "Horror", "Drama", "Thriller", "Adventure", "Animation",
                                "Documentary", "Family", "History", "Mystery", "Romance", "War", "Western"]

    private var browse: some View {
        VStack(alignment: .leading, spacing: 30) {
            VStack(alignment: .leading, spacing: 12) {
                Heading(text: "Categories") { Button(showsAll ? "Show fewer" : "See all") { withAnimation { showsAll.toggle() } } }
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
                    let covers = covers
                    ForEach(Array(Self.order.prefix(showsAll ? 17 : 6).enumerated()), id: \.element) { index, name in
                        NavigationLink(value: Route.genre(name)) { GenreTile(name: name, color: Color(rgb: Self.colors[index % Self.colors.count]), cover: covers[name]) }.buttonStyle(.plain)
                    }
                }
                .padding(.horizontal)
            }
            if !model.opening.isEmpty {
                VStack(alignment: .leading, spacing: 12) {
                    Heading("Coming soon", note: "Tap the bell for a reminder", all: .theaters)
                    ComingList(releases: Array(model.opening.prefix(3)))
                }
            }
            PosterRow(heading: "New to watch at home", titles: model.releases.atHome.map(\.title))
            PosterRow(heading: "Popular movies this week", titles: model.trending.movies)
            PosterRow(heading: "Popular shows this week", titles: model.trending.shows)
        }
        .padding(.top, 10).padding(.bottom, 90)
    }

    /// A poster for each category, no movie twice.
    private var covers: [String: URL] {
        var out: [String: URL] = [:], used = Set<String>()
        for name in Self.order {
            let words = name == "Sci-Fi" ? ["Science Fiction", "Sci-Fi"] : [name]
            guard let title = (model.trending.movies + model.trending.shows).first(where: { title in
                !used.contains(title.id) && title.poster != nil && title.genres.contains { words.contains($0) }
            }) else { continue }
            used.insert(title.id)
            out[name] = title.poster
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

struct GenreView: View {
    @Environment(AppModel.self) private var model
    let genre: String
    @State private var kind = Title.Kind.movie
    @State private var titles: [Title] = []
    @State private var skip = 0
    @State private var isDone = false
    @State private var problem: String?

    var body: some View {
        ScrollView {
            Segments(options: [(Title.Kind.movie, "Movies"), (.series, "Shows")], selection: $kind).padding()
            PosterGrid(titles: titles).padding(.horizontal)
            if let problem {
                Text(problem).font(.footnote).foregroundStyle(Color.quiet).padding()
                Button("Try again") { Task { await more() } }
            } else if !isDone {
                // Coming on screen is what loads the next page.
                LazyVStack { ProgressView().padding().id(titles.count).task(id: titles.count) { await more() } }
            }
        }
        .pushedPage(genre)
        .onChange(of: kind) {
            titles = []
            skip = 0
            isDone = false
            problem = nil
        }
    }

    private func more() async {
        let asked = kind
        do {
            let page = try await model.catalog.popular(asked, genre: genre, skip: skip)
            guard asked == kind, !Task.isCancelled else { return }
            problem = nil
            let known = Set(titles.map(\.id))
            let new = page.filter { !known.contains($0.id) }
            skip += page.count
            isDone = new.isEmpty
            titles += new
        } catch {
            guard asked == kind, !Task.isCancelled else { return }
            problem = error.localizedDescription
        }
    }
}
