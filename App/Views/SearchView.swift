import CompanionKit
import SwiftUI

struct SearchView: View {
    @Environment(AppModel.self) private var model
    @State private var path = NavigationPath()
    @State private var text = ""
    @State private var results: [Title] = []
    @State private var message: String?
    @State private var isSearching = false

    var body: some View {
        NavigationStack(path: $path) {
            ScrollView {
                if text.isEmpty { browse } else { found }
            }
            .searchable(text: $text, placement: .navigationBarDrawer(displayMode: .always), prompt: "Name, or a link from IMDb, Trakt…")
            .autocorrectionDisabled()
            .task(id: text) { await search() }
            .navigationTitle("Search")
            .topButtons()
            .titlePages()
            .navigationDestination(for: Genre.self) { GenreView(genre: $0.name) }
        }
    }

    struct Genre: Hashable { let name: String }

    private var browse: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Copied a link?").font(.headline)
                    Text("IMDb, Trakt, Simkl, TMDB or Letterboxd").font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                PasteButton(payloadType: String.self) { strings in
                    let pasted = strings.first ?? ""
                    Task { @MainActor in text = pasted.trimmingCharacters(in: .whitespacesAndNewlines) }
                }
            }
            .padding()
            .background(.quaternary, in: .rect(cornerRadius: 14))
            Text("Genres").font(.title3.bold())
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), spacing: 10)], spacing: 10) {
                ForEach(Cinemeta.genres, id: \.self) { name in
                    NavigationLink(value: Genre(name: name)) {
                        Text(name).font(.subheadline.weight(.medium)).frame(maxWidth: .infinity, minHeight: 52)
                            .background(.tint.opacity(0.22), in: .rect(cornerRadius: 12))
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .padding()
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
            Picker("Kind", selection: $kind) {
                Text("Movies").tag(Title.Kind.movie)
                Text("Series").tag(Title.Kind.series)
            }
            .pickerStyle(.segmented)
            .padding()
            PosterGrid(titles: titles).padding(.horizontal)
            if let problem {
                Text(problem).font(.footnote).foregroundStyle(.secondary).padding()
                Button("Try again") { Task { await more() } }
            } else if !isDone {
                // Coming on screen is what loads the next page.
                LazyVStack { ProgressView().padding().id(titles.count).task(id: titles.count) { await more() } }
            }
        }
        .navigationTitle(genre)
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
