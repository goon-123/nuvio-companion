import CompanionKit
import SwiftUI

struct DetailView: View {
    @Environment(AppModel.self) private var model
    @Environment(TVModel.self) private var tv
    @State private var title: Title
    @State private var episodes: [Episode] = []
    @State private var season = 1
    @State private var related: [Title] = []
    @State private var isLoading = true
    @State private var isAdding = false
    @State private var problem: String?

    init(title: Title) { _title = State(initialValue: title) }

    private var saved: LibraryItem? { model.library.item(for: title) }
    private var seasons: [Int] { Array(Set(episodes.map(\.season))).sorted { ($0 == 0 ? .max : $0) < ($1 == 0 ? .max : $1) } }

    /// Where to go on: Simkl's next episode, then the last one sent from here, then the first.
    private var next: Episode? {
        guard title.kind == .series else { return nil }
        return saved?.next ?? model.played.first { $0.title.isSame(as: title) }?.episode ?? episodes.first { $0.season > 0 }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                header
                VStack(alignment: .leading, spacing: 14) {
                    buttons
                    if let problem { Text(problem).font(.footnote).foregroundStyle(.orange) }
                    if let overview = title.overview { Text(overview).font(.subheadline) }
                    if !title.genres.isEmpty { Text(title.genres.joined(separator: " · ")).font(.caption).foregroundStyle(.secondary) }
                }
                .padding(.horizontal)
                if title.kind == .series { episodeList.padding(.horizontal) }
                PosterRow(heading: "More like this", titles: related)
            }
            .padding(.bottom, 80)
        }
        .navigationBarTitleDisplayMode(.inline)
        .task { await load() }
    }

    private var header: some View {
        WebImage(url: title.anyBackground).frame(height: 230)
            .overlay { LinearGradient(colors: [.clear, .black], startPoint: .center, endPoint: .bottom) }
            .overlay(alignment: .bottomLeading) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(title.name).font(.title.bold())
                    Text(title.facts).font(.subheadline).foregroundStyle(.secondary)
                }
                .padding(.horizontal)
            }
    }

    private var buttons: some View {
        VStack(spacing: 10) {
            Button { play(next) } label: {
                Label(tv.useDebugging && next != nil ? "Play \(next!.code) on TV" : "Play on TV", systemImage: "play.fill")
                    .frame(maxWidth: .infinity).padding(.vertical, 6)
            }
            .buttonStyle(.borderedProminent)
            .disabled(title.nuvioID == nil)
            if model.isConnected {
                Button { Task { await plan() } } label: {
                    Label(status, systemImage: saved == nil ? "plus" : "checkmark").frame(maxWidth: .infinity).padding(.vertical, 6)
                }
                .buttonStyle(.bordered)
                .disabled(saved != nil || isAdding)
            }
        }
    }

    private var status: String {
        guard let saved else { return "Plan to watch" }
        switch saved.status {
        case .watching: return "Watching · \(saved.watchedEpisodes) of \(saved.totalEpisodes)"
        case .plantowatch: return "On your list"
        case .completed: return saved.userRating.map { "Watched · you gave it \($0)" } ?? "Watched"
        case .hold: return "On hold"
        case .dropped: return "Dropped"
        }
    }

    @ViewBuilder private var episodeList: some View {
        if episodes.isEmpty {
            if isLoading { ProgressView().frame(maxWidth: .infinity) }
        } else {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Text("Episodes").font(.title3.bold())
                    Spacer()
                    Picker("Season", selection: $season) {
                        ForEach(seasons, id: \.self) { Text($0 == 0 ? "Specials" : "Season \($0)").tag($0) }
                    }
                }
                if !tv.useDebugging {
                    Text("Over pairing, Nuvio opens the series and plays the episode it has next. To play the exact episode you tap, turn on USB debugging in Settings.")
                        .font(.caption).foregroundStyle(.secondary)
                }
                LazyVStack(alignment: .leading, spacing: 12) {
                    ForEach(episodes.filter { $0.season == season }) { episode in
                        Button { play(episode) } label: { EpisodeRow(episode: episode, isNext: episode.id == saved?.next?.id) }
                            .buttonStyle(.plain)
                            .disabled(!tv.useDebugging)
                    }
                }
            }
        }
    }

    private func play(_ episode: Episode?) { tv.play(title, episode: episode, recordIn: model) }

    private func plan() async {
        isAdding = true
        defer { isAdding = false }
        do {
            try await model.planToWatch(title)
            problem = nil
        } catch {
            problem = error.localizedDescription
        }
    }

    private func load() async {
        guard isLoading else { return }
        async let more = try? model.simkl.related(to: title)
        if let imdb = title.ids.imdb, let details = try? await model.catalog.details(title.kind, imdb: imdb) {
            var full = details.title
            full.ids.simkl = title.ids.simkl
            full.ids.tmdb = full.ids.tmdb ?? title.ids.tmdb
            full.poster = title.poster ?? full.poster
            full.isAnime = title.isAnime
            full.overview = full.overview ?? title.overview
            title = full
            episodes = details.episodes
            season = next?.season ?? seasons.first ?? 1
        }
        related = await more ?? []
        isLoading = false
    }
}

private struct EpisodeRow: View {
    let episode: Episode
    let isNext: Bool

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            WebImage(url: episode.thumbnail).frame(width: 124, height: 70).clipShape(.rect(cornerRadius: 8))
            VStack(alignment: .leading, spacing: 3) {
                Text("\(episode.number). \(episode.name ?? "Episode \(episode.number)")").font(.subheadline.weight(.medium)).lineLimit(2)
                if isNext { Text("Up next").font(.caption.bold()).foregroundStyle(.tint) }
                if let released = episode.released, released > .now {
                    Text("Airs \(released.formatted(date: .abbreviated, time: .omitted))").font(.caption).foregroundStyle(.secondary)
                } else if let overview = episode.overview {
                    Text(overview).font(.caption).foregroundStyle(.secondary).lineLimit(2)
                }
            }
            Spacer(minLength: 0)
        }
        .contentShape(.rect)
    }
}
