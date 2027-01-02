import CompanionKit
import SwiftUI

struct DetailView: View {
    @Environment(AppModel.self) private var model
    @Environment(TVModel.self) private var tv
    @Environment(Reminders.self) private var reminders
    @State private var title: Title
    @State private var episodes: [Episode] = []
    @State private var season = 1
    @State private var related: [Title] = []
    @State private var trailers: [Trailer] = []
    @State private var movie: MovieFacts?
    @State private var makers: [Maker] = []
    @State private var network: String?
    @State private var isLoading = true
    @State private var showsMark = false
    @State private var problem: String?

    init(title: Title) { _title = State(initialValue: title) }

    private var saved: SavedTitle? { model.library.item(for: title) }
    private var seasons: [Int] { Array(Set(episodes.map(\.season))).sorted { ($0 == 0 ? .max : $0) < ($1 == 0 ? .max : $1) } }
    private var out: [Episode] { episodes.filter { $0.season > 0 && $0.isOut } }
    private var dates: MovieDates? { movie?.dates ?? model.release(of: title)?.dates }
    private var isInTheaters: Bool { dates?.isInTheaters(on: .today) ?? false }
    /// Nothing to play yet: not out, or only in theaters.
    private var isWaiting: Bool { isInTheaters || (dates?.isComing(after: .today) ?? false) }

    /// Where to go on: after the last one ticked, Simkl's next episode, the last one sent from here, or the first.
    private var next: Episode? {
        guard title.kind == .series else { return nil }
        let watched = model.watched(of: title)
        if let last = out.last(where: { watched.contains($0.id) }) {
            return out.first { ($0.season, $0.number) > (last.season, last.number) } ?? saved?.next
        }
        return saved?.next ?? model.played.first { $0.title.isSame(as: title) }?.episode ?? episodes.first { $0.season > 0 }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 26) {
                header
                VStack(alignment: .leading, spacing: 14) {
                    if isWaiting { waitButton } else { playButton }
                    onTV
                    actions
                    if let problem { Text(problem).font(.footnote).foregroundStyle(Color.amber) }
                    tags
                    if let overview = title.overview { Text(overview).font(.subheadline).foregroundStyle(Color.ink.opacity(0.9)).lineSpacing(3) }
                }
                .padding(.horizontal)
                if title.kind == .movie, let dates, isWaiting || isRecent(dates) { timeline(dates) }
                if title.kind == .series { episodeList }
                MakerRow(heading: "Cast and crew", makers: makers.filter { $0.kind == .person })
                MakerRow(heading: "Studios", makers: makers.filter { $0.kind == .studio })
                PosterRow(heading: "More like this", titles: related, more: .like([title] + related))
            }
            .padding(.bottom, 90)
        }
        .background(Color.page)
        .ignoresSafeArea(edges: .top)
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(.hidden, for: .navigationBar)
        .toolbar { ToolbarItem(placement: .topBarTrailing) { TVChip() } }
        .task { await load() }
        .sheet(isPresented: $showsMark) {
            MarkSheet(title: title, episodes: out, season: season, upTo: out.last { model.watched(of: title).contains($0.id) } ?? out.first)
        }
    }

    // MARK: Top

    private var header: some View {
        ZStack(alignment: .bottomLeading) {
            WebImage(url: title.anyBackground)
                .overlay { LinearGradient(stops: [.init(color: .page.opacity(0.5), location: 0), .init(color: .page.opacity(isWaiting ? 0.45 : 0.05), location: 0.35), .init(color: .page, location: 1)], startPoint: .top, endPoint: .bottom) }
            VStack(alignment: .leading, spacing: 8) {
                if isWaiting {
                    WebImage(url: title.anyPoster).frame(width: 150, height: 225).clipShape(.rect(cornerRadius: 12)).shadow(radius: 20).frame(maxWidth: .infinity)
                    if isInTheaters {
                        Label("In theaters now", systemImage: "ticket").font(.caption.weight(.bold)).foregroundStyle(Color.onAmber).padding(.horizontal, 10).frame(height: 28).background(Color.amber, in: .rect(cornerRadius: 8)).padding(.top, 10)
                    }
                }
                Text(title.name).font(.wide(.title, .heavy)).foregroundStyle(Color.ink).minimumScaleFactor(0.7).lineLimit(3).accessibilityAddTraits(.isHeader)
                Text(facts).font(.footnote).foregroundStyle(Color.ink.opacity(0.85))
            }
            .padding(.horizontal)
        }
        .frame(height: isWaiting ? 480 : 400)
    }

    private var facts: String {
        let count = seasons.filter { $0 > 0 }.count
        return [title.facts, count > 0 ? (count == 1 ? "1 season" : "\(count) seasons") : nil].compactMap { $0 }.joined(separator: " · ")
    }

    private var playButton: some View {
        Button { play(next) } label: {
            Label(tv.useDebugging && next != nil ? "Play \(next!.code) on TV" : "Play on TV", systemImage: "play.fill").frame(maxWidth: .infinity)
        }
        .buttonStyle(BigButton())
        .disabled(title.nuvioID == nil)
    }

    @ViewBuilder private var waitButton: some View {
        let isOpening = !isInTheaters && !(dates?.skipsTheaters ?? false)
        let kind: Reminders.Kind = isOpening ? .theaters : .home
        let isOn = reminders.has(title, kind)
        Button { Task { await reminders.toggle(title, kind, day: isOpening ? dates?.theaters : dates?.atHome) } } label: {
            Label(isOn ? "You'll get a reminder" : isOpening ? "Tell me when it opens" : "Tell me when it's home", systemImage: isOn ? "bell.fill" : "bell").frame(maxWidth: .infinity)
        }
        .buttonStyle(BigButton(isMain: !isOn))
        Button("Play it on TV anyway") { play(nil) }.font(.footnote.weight(.semibold)).foregroundStyle(Color.quiet).frame(maxWidth: .infinity, minHeight: 32)
            .disabled(title.nuvioID == nil)
    }

    /// What else the TV can show of it.
    private var onTV: some View {
        HStack(spacing: 10) {
            if !trailers.isEmpty {
                Button { tv.playTrailer(of: title) } label: { Label("Trailer on TV", systemImage: "film").frame(maxWidth: .infinity) }
                    .disabled(title.nuvioID == nil)
            }
            Button { tv.showPage(of: title) } label: { Label("Page on TV", systemImage: "tv").frame(maxWidth: .infinity) }
                .disabled(title.nuvioID == nil)
        }
        .lineLimit(1).minimumScaleFactor(0.8)
        .buttonStyle(BigButton(isMain: false))
    }

    private var actions: some View {
        HStack(spacing: 10) {
            TrailerButton(title: title, trailers: trailers) { action("Trailer", "film") }.buttonStyle(.plain)
            if model.isConnected {
                let isDone = saved?.status == .completed
                Button { showsMark = true } label: { action(isDone ? saved?.userRating.map { "Seen · \($0)/10" } ?? "Seen" : title.kind == .movie ? "Seen it" : "Mark watched", "checkmark", isOn: isDone, color: .seen) }.buttonStyle(.plain)
                Menu {
                    ForEach(lists, id: \.self) { status in
                        Button(status == .plantowatch ? "Plan to watch" : status.name, systemImage: saved?.status == status ? "checkmark" : "") { change(to: status) }
                    }
                } label: { action(saved?.status.name ?? "Add to list", saved == nil ? "plus" : "books.vertical", isOn: saved != nil, color: .amber) }
            }
        }
    }

    /// Simkl keeps movies only as planned, completed or dropped.
    private var lists: [SimklStatus] { title.kind == .movie ? [.plantowatch, .dropped] : [.plantowatch, .watching, .hold, .dropped] }

    private func action(_ name: String, _ symbol: String, isOn: Bool = false, color: Color = .ink) -> some View {
        VStack(spacing: 6) {
            Image(systemName: symbol).font(.body.weight(.semibold)).frame(height: 20)
            Text(name).font(.caption.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.8)
        }
        .foregroundStyle(isOn ? color : Color.ink)
        .frame(maxWidth: .infinity, minHeight: 64)
        .background(Color.control, in: .rect(cornerRadius: 13))
        .contentShape(.rect)
    }

    /// The network and the categories, each leading to more of the same.
    @ViewBuilder private var tags: some View {
        let type: SimklType = title.isAnime ? .anime : title.kind == .movie ? .movies : .shows
        let known = (model.genres[type] ?? []).filter { genre in title.genres.contains { $0 == genre.name || ($0 == "Sci-Fi" && genre.name == "Science Fiction") } }
        if network != nil || !known.isEmpty {
            ScrollView(.horizontal) {
                HStack(spacing: 8) {
                    if let network { NavigationLink(value: Route.browse(Browse(type: .shows, network: network))) { tag(network, .amber) }.accessibilityIdentifier("network") }
                    ForEach(known) { genre in NavigationLink(value: Route.browse(Browse(type: type, genre: genre))) { tag(genre.name, .ink) } }
                }
                .buttonStyle(.plain).padding(.horizontal)
            }
            .scrollIndicators(.hidden).padding(.horizontal, -16)
        }
    }

    private func tag(_ name: String, _ color: Color) -> some View {
        Text(name).font(.footnote.weight(.semibold)).foregroundStyle(color).padding(.horizontal, 14).frame(minHeight: 38).background(Color.card, in: .capsule)
    }

    // MARK: Release dates

    private func isRecent(_ dates: MovieDates) -> Bool { dates.first.map { $0.days(until: .today) < 180 } ?? false }

    private func timeline(_ dates: MovieDates) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            Heading("Release dates", note: movie?.isLocal == false ? "No dates for your country yet, so this is the first anywhere" : nil)
            VStack(alignment: .leading, spacing: 0) {
                if !dates.skipsTheaters || dates.theaters != nil { step("In theaters", dates.theaters, unknown: "No date yet", isLast: false) }
                step("At home", dates.home ?? dates.disc, unknown: "Tap the bell to hear when it's set", isLast: dates.disc == nil || dates.home == nil)
                if dates.home != nil, let disc = dates.disc { step("On disc", disc, unknown: "", isLast: true) }
            }
            .padding(.horizontal)
        }
    }

    private func step(_ name: String, _ day: Day?, unknown: String, isLast: Bool) -> some View {
        let isPast = day.map { $0 <= .today } ?? false
        return HStack(alignment: .top, spacing: 12) {
            VStack(spacing: 0) {
                Image(systemName: isPast ? "checkmark.circle.fill" : "circle").foregroundStyle(isPast ? Color.amber : Color.quiet).frame(height: 20)
                if !isLast { Rectangle().fill(Color.control).frame(width: 2, height: 34) }
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(name).font(.subheadline.weight(.semibold)).foregroundStyle(Color.ink)
                Text(day.map { $0.date().formatted(.relative(presentation: .named)).capitalizedFirst } ?? unknown).font(.caption).foregroundStyle(Color.quiet)
            }
            Spacer()
            Text(day?.long ?? "No date yet").font(.footnote.weight(.semibold)).foregroundStyle(day == nil ? Color.quiet : Color.amber)
        }
    }

    // MARK: Episodes

    @ViewBuilder private var episodeList: some View {
        if episodes.isEmpty {
            if isLoading { ProgressView().frame(maxWidth: .infinity) }
        } else {
            let watched = model.watched(of: title)
            let shown = episodes.filter { $0.season == season }
            let released = shown.filter(\.isOut)
            let count = released.filter { watched.contains($0.id) }.count
            let isDone = !released.isEmpty && count == released.count
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Menu {
                        ForEach(seasons, id: \.self) { number in Button(name(of: number)) { season = number } }
                    } label: {
                        VStack(alignment: .leading, spacing: 2) {
                            HStack(spacing: 6) {
                                Text(name(of: season)).font(.wide(.title3)).foregroundStyle(Color.ink)
                                Image(systemName: "chevron.down").font(.caption.weight(.bold)).foregroundStyle(Color.amber)
                            }
                            if model.isConnected { Text("\(count) of \(shown.count) watched").font(.caption).foregroundStyle(Color.quiet) }
                        }
                    }
                    Spacer()
                    if model.isConnected, !released.isEmpty {
                        Button(isDone ? "Unmark season" : "Mark season") { mark(released, !isDone) }
                            .font(.footnote.weight(.semibold)).foregroundStyle(Color.ink).padding(.horizontal, 15).frame(height: 42).background(Color.control, in: .capsule).buttonStyle(.plain)
                    }
                }
                if !tv.useDebugging {
                    Text("Over pairing, Nuvio opens the series and plays the episode it has next. To play the exact episode you choose, turn on USB debugging in Settings.")
                        .font(.caption).foregroundStyle(Color.quiet)
                }
                LazyVStack(alignment: .leading, spacing: 0) {
                    ForEach(shown) { episode in
                        Hairline()
                        EpisodeRow(episode: episode, isNext: episode.id == next?.id, isWatched: watched.contains(episode.id),
                                   play: tv.useDebugging ? { play(episode) } : nil,
                                   tick: model.isConnected && episode.isOut ? { mark([episode], !watched.contains(episode.id)) } : nil)
                            .contextMenu {
                                if model.isConnected, episode.isOut {
                                    Button("Watched up to here", systemImage: "checkmark") {
                                        mark(out.filter { ($0.season, $0.number) <= (episode.season, episode.number) }, true)
                                    }
                                }
                            }
                    }
                }
            }
            .padding(.horizontal)
        }
    }

    private func name(of season: Int) -> String { season == 0 ? "Specials" : "Season \(season)" }

    // MARK: Doing things

    private func play(_ episode: Episode?) { tv.play(title, episode: episode, recordIn: model) }

    private func mark(_ episodes: [Episode], _ watched: Bool) { attempt { try await model.mark(episodes, of: title, watched: watched) } }
    private func change(to status: SimklStatus) { attempt { try await model.move(title, to: status) } }

    private func attempt(_ work: @escaping () async throws -> Void) {
        Task {
            do {
                try await work()
                problem = nil
            } catch { problem = error.localizedDescription }
        }
    }

    private func load() async {
        guard isLoading else { return }
        // The catalog's own lists don't have the IMDb id, which the details and the episodes are found by.
        if title.ids.imdb == nil, let id = title.ids.simkl, let full = try? await model.simkl.resolve(simkl: id, title.isAnime ? .anime : title.kind == .movie ? .movies : .shows) { title = full }
        async let companies = try? model.simkl.companies(of: title)
        async let people = model.makers(of: title)
        async let similar = try? model.simkl.related(to: title)
        async let found = title.kind == .movie ? model.facts(of: title) : nil
        if let imdb = title.ids.imdb, let details = try? await model.catalog.details(title.kind, imdb: imdb) {
            var full = details.title
            full.ids.simkl = title.ids.simkl
            full.ids.tmdb = full.ids.tmdb ?? title.ids.tmdb
            full.poster = title.poster ?? full.poster
            full.background = title.background ?? full.background
            full.isAnime = title.isAnime
            full.overview = full.overview ?? title.overview
            title = full
            episodes = details.episodes
            trailers = details.trailers
            makers = details.makers
            season = next?.season ?? seasons.first ?? 1
        }
        let more = await people
        makers = Maker.merge(makers, more)
        movie = await found
        if let better = movie?.trailers, !better.isEmpty { trailers = better }
        related = await similar ?? []
        let made = await companies
        network = made?.network
        await model.loadGenres(title.isAnime ? .anime : title.kind == .movie ? .movies : .shows)
        isLoading = false
    }
}

extension Episode {
    /// Catalogs leave the date out for old episodes more than for coming ones.
    var isOut: Bool { released.map { $0 <= .now } ?? true }
}

extension String {
    var capitalizedFirst: String { prefix(1).uppercased() + dropFirst() }
}

private struct EpisodeRow: View {
    let episode: Episode
    let isNext: Bool
    let isWatched: Bool
    let play: (() -> Void)?
    let tick: (() -> Void)?

    var body: some View {
        HStack(spacing: 13) {
            if let play, episode.isOut {
                Button(action: play) { RoundIcon(symbol: "play.fill", look: isNext ? .amber : .dark) }.buttonStyle(.plain).accessibilityLabel("Play \(episode.code)")
            }
            VStack(alignment: .leading, spacing: 3) {
                Text("\(episode.number). \(episode.name ?? "Episode \(episode.number)")").font(.subheadline.weight(.semibold)).foregroundStyle(Color.ink).lineLimit(2)
                Text(note).font(.caption).foregroundStyle(isNext && episode.isOut ? Color.amber : Color.quiet)
            }
            Spacer(minLength: 0)
            if let tick {
                Button(action: tick) { RoundIcon(symbol: "checkmark", look: isWatched ? .green : .outline) }
                    .buttonStyle(.plain)
                    .accessibilityLabel(isWatched ? "Unmark \(episode.code)" : "Mark \(episode.code) watched")
                    .sensoryFeedback(.success, trigger: isWatched) { _, new in new }
            }
        }
        .padding(.vertical, 11)
        .contentShape(.rect)
    }

    private var note: String {
        if !episode.isOut, let day = episode.released { return "Airs \(day.formatted(date: .abbreviated, time: .omitted))" }
        return isNext ? "Up next" : isWatched ? "Watched" : episode.released?.formatted(date: .abbreviated, time: .omitted) ?? "Not watched"
    }
}
