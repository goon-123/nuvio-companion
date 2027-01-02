import CompanionKit
import SwiftUI

struct HomeView: View {
    enum Filter: CaseIterable { case all, movies, series, anime, documentaries }

    @Environment(AppModel.self) private var model
    @State private var filter = Filter.all
    @State private var showsSimkl = false

    var body: some View {
        NavigationStack {
            GeometryReader { space in
                ScrollView {
                    VStack(alignment: .leading, spacing: 34) {
                        VStack(alignment: .leading, spacing: 22) {
                            top(inset: space.safeAreaInsets.top, width: space.size.width)
                            Chips(options: [(Filter.all, "All"), (.movies, "Movies"), (.series, "Series"), (.anime, "Anime"), (.documentaries, "Documentaries")], selection: $filter)
                        }
                        notices
                        sections
                    }
                    .padding(.bottom, 90)
                }
                .ignoresSafeArea(edges: .top)
                .refreshable { await model.refresh(force: true) }
            }
            .clockShade()
            .background(Color.page)
            .toolbar(.hidden, for: .navigationBar)
            .pages()
            .sheet(isPresented: $showsSimkl) { SimklSheet() }
        }
    }

    @ViewBuilder private func top(inset: CGFloat, width: CGFloat) -> some View {
        let kind: Title.Kind? = filter == .movies ? .movie : filter == .series ? .series : nil
        let featured = filter == .anime || filter == .documentaries ? [] : model.featured(kind)
        if featured.isEmpty {
            TabHeader(name: "Companion").padding(.top, inset + 8)
        } else {
            // Turning an iPad would leave it between two pictures, so it starts over for another width.
            Heroes(items: featured, inset: inset).id("\(String(describing: kind)) \(width)")
        }
    }

    @ViewBuilder private var notices: some View {
        if !model.isConnected {
            ConnectCard { showsSimkl = true }.padding(.horizontal)
        } else if let problem = model.simklProblem {
            Problem(text: problem)
        }
        if let problem = model.catalogProblem {
            ContentUnavailableView("Nothing loaded", systemImage: "wifi.slash", description: Text(problem))
        } else if model.trending.isEmpty {
            ProgressView().frame(maxWidth: .infinity).padding(.top, 60)
        }
    }

    @ViewBuilder private var sections: some View {
        switch filter {
        case .all:
            KeepWatching(kind: nil)
            TopTenRow(kind: .movie)
            TopTenRow(kind: .series)
            theaters
            ThisWeek()
            openingSoon
            PosterRow(heading: "For you", titles: model.suggestions.forYou, more: .like(model.suggestions.forYou), isNew: true)
            because(nil)
            LibraryPeek()
            PosterRow(heading: "Popular anime", titles: model.trending.anime, more: .popular([.anime]))
            endless("Keep exploring", "Popular movies and shows that aren't in your library", [.shows, .movies], [], isNew: true)
        case .movies:
            KeepWatching(kind: .movie)
            TopTenRow(kind: .movie)
            theaters
            openingSoon
            PosterRow(heading: "New to watch at home", titles: model.releases.atHome.map(\.title))
            because(.movie)
            endless("Popular movies", nil, [.movies], model.trending.movies)
        case .series:
            KeepWatching(kind: .series)
            TopTenRow(kind: .series)
            ThisWeek()
            because(.series)
            endless("Popular series", nil, [.shows], model.trending.shows)
        case .anime:
            EndlessGrid(source: .popular([.anime]), start: model.trending.anime).id("anime \(model.trending.anime.count)")
        case .documentaries:
            EndlessGrid(source: .documentaries).id("documentaries")
        }
    }

    @ViewBuilder private var theaters: some View {
        let playing = model.inTheaters
        if !playing.isEmpty {
            VStack(alignment: .leading, spacing: 12) {
                Heading("In theaters now", all: .theaters)
                SideScroll {
                    ForEach(playing.prefix(15)) { release in
                        PosterCard(title: release.title, width: 150, note: release.dates.theaters.map { "Opened \($0.short)" }, noteColor: .amber)
                    }
                }
            }
        }
    }

    @ViewBuilder private var openingSoon: some View {
        let coming = model.opening
        if !coming.isEmpty {
            VStack(alignment: .leading, spacing: 12) {
                Heading("Opening soon", note: "Tap the bell for a reminder", all: .theaters)
                ComingList(releases: Array(coming.prefix(4)))
            }
        }
    }

    private func because(_ kind: Title.Kind?) -> some View {
        ForEach(model.suggestions.rows) { row in
            PosterRow(heading: "Because you watched \(row.because.name)", titles: kind == nil ? row.titles : row.titles.filter { $0.kind == kind },
                      more: .like(row.titles, only: kind), isNew: true)
        }
    }

    /// The end of the page, which keeps going.
    @ViewBuilder private func endless(_ name: String, _ note: String?, _ types: [SimklType], _ start: [Title], isNew: Bool = false) -> some View {
        if !model.trending.isEmpty {
            VStack(alignment: .leading, spacing: 12) {
                Heading(name, note: note)
                EndlessGrid(source: .popular(types), start: start, isNew: isNew).id("\(name) \(start.count)")
            }
        }
    }
}

/// The big pictures at the top. They change by themselves, or with a swipe.
private struct Heroes: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let items: [AppModel.Featured]
    let inset: CGFloat
    @State private var shown: String?

    private var index: Int { items.firstIndex { $0.id == shown } ?? 0 }

    var body: some View {
        ScrollView(.horizontal) {
            HStack(spacing: 0) {
                ForEach(items) { item in Hero(title: item.title, label: item.label).containerRelativeFrame(.horizontal).id(item.id) }
            }
            .scrollTargetLayout()
        }
        .scrollTargetBehavior(.paging)
        .scrollPosition(id: $shown)
        .scrollIndicators(.hidden)
        .overlay(alignment: .top) { TabHeader(name: "Companion").padding(.top, inset + 8) }
        .overlay(alignment: .bottom) {
            HStack(spacing: 6) {
                ForEach(items.indices, id: \.self) { Capsule().fill($0 == index ? Color.amber : Color.ink.opacity(0.35)).frame(width: $0 == index ? 20 : 6, height: 6) }
            }
            .animation(.snappy, value: index)
            .accessibilityHidden(true)
        }
        .task(id: shown) {
            // Starts over after every swipe, and stays put for anyone who asked for less motion.
            guard !reduceMotion, items.count > 1 else { return }
            try? await Task.sleep(for: .seconds(8))
            guard !Task.isCancelled else { return }
            withAnimation(.easeInOut(duration: 0.6)) { shown = items[(index + 1) % items.count].id }
        }
    }
}

private struct Hero: View {
    @Environment(AppModel.self) private var model
    @Environment(TVModel.self) private var tv
    let title: Title
    let label: String
    @State private var problem: String?

    private var saved: SimklStatus? { model.library.item(for: title)?.status }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Spacer(minLength: 0)
            NavigationLink(value: title) {
                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 10) {
                        Text(label).font(.footnote.weight(.semibold)).foregroundStyle(Color.amber)
                        MarkText(title: title)
                    }
                    Text(title.name).font(.wide(.title, .heavy)).foregroundStyle(Color.ink).lineLimit(3).minimumScaleFactor(0.7).multilineTextAlignment(.leading)
                    Text(title.facts).font(.footnote).foregroundStyle(Color.ink.opacity(0.85)).lineLimit(1)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            HStack(spacing: 10) {
                Button { tv.play(title, episode: nil, recordIn: model) } label: { Label("Play on TV", systemImage: "play.fill").frame(maxWidth: .infinity) }
                    .buttonStyle(BigButton())
                TrailerButton(title: title) { Label("Trailer", systemImage: "film") }.buttonStyle(BigButton(isMain: false))
                if model.isConnected {
                    Button { Task { await plan() } } label: { Image(systemName: saved == nil ? "plus" : saved == .completed ? "checkmark" : "bookmark.fill") }
                        .buttonStyle(BigButton(isMain: false)).disabled(saved != nil).accessibilityLabel(saved?.mark.name ?? "Plan to watch")
                }
            }
            if let problem { Text(problem).font(.caption).foregroundStyle(Color.amber) }
        }
        .padding(.horizontal)
        .padding(.bottom, 24)
        .frame(height: 560, alignment: .bottom)
        .background {
            WebImage(url: title.anyBackground)
                .overlay {
                    LinearGradient(stops: [.init(color: .page.opacity(0.55), location: 0), .init(color: .page.opacity(0.1), location: 0.25),
                                           .init(color: .page.opacity(0.65), location: 0.62), .init(color: .page, location: 1)], startPoint: .top, endPoint: .bottom)
                }
        }
    }

    private func plan() async {
        do { try await model.move(title, to: .plantowatch) } catch { problem = error.localizedDescription }
    }
}

struct ConnectCard: View {
    let action: () -> Void
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("See what you've watched").font(.wide(.headline)).foregroundStyle(Color.ink)
            Text("Connect Simkl to get your history, what's up next and suggestions made for you.").font(.subheadline).foregroundStyle(Color.quiet)
            Button("Connect Simkl", action: action).buttonStyle(BigButton())
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding()
        .background(Color.card, in: .rect(cornerRadius: 18))
    }
}

private struct KeepWatching: View {
    @Environment(AppModel.self) private var model
    let kind: Title.Kind?

    var body: some View {
        let items = model.library.upNext.filter { kind == nil || $0.title.kind == kind }
        if !items.isEmpty {
            VStack(alignment: .leading, spacing: 12) {
                Heading("Keep watching", all: .titles("Keep watching", items.map(\.title)))
                SideScroll {
                    ForEach(items.prefix(20), id: \.title.id) { KeepWatchingCard(title: $0.title, episode: $0.episode, percent: $0.percent) }
                }
            }
        }
    }
}

private struct KeepWatchingCard: View {
    @Environment(AppModel.self) private var model
    let title: Title
    let episode: Episode?
    let percent: Double?

    /// How far into the movie or episode, or else into the series.
    private var progress: Double? {
        if let percent { return percent / 100 }
        guard let saved = model.library.item(for: title), saved.totalEpisodes > 0 else { return nil }
        return Double(saved.watchedEpisodes) / Double(saved.totalEpisodes)
    }

    private var note: String {
        if let percent { return [episode?.code, "\(Int(percent))% watched"].compactMap { $0 }.joined(separator: " · ") }
        return [episode?.code, episode?.name].compactMap { $0 }.joined(separator: " · ")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            NavigationLink(value: title) {
                WebImage(url: title.smallBackground).aspectRatio(16 / 9, contentMode: .fit)
                    .overlay(alignment: .bottom) { if let progress { ProgressLine(value: progress) } }
                    .clipShape(.rect(cornerRadius: 13))
            }
            .buttonStyle(.plain)
            .accessibilityLabel(title.name)
            .overlay(alignment: .bottomTrailing) { RoundPlay(title: title, episode: episode, look: .amber).padding(.trailing, 10).padding(.bottom, 14) }
            Text(title.name).font(.subheadline.weight(.semibold)).foregroundStyle(Color.ink).lineLimit(1).padding(.top, 3)
            Text(note).font(.caption).foregroundStyle(Color.quiet).lineLimit(1)
        }
        .frame(width: 244)
    }
}

private struct TopTenRow: View {
    @Environment(AppModel.self) private var model
    let kind: Title.Kind
    @State private var span = Simkl.Span.today

    var body: some View {
        let titles = model.topTen(kind, span)
        if !titles.isEmpty {
            VStack(alignment: .leading, spacing: 14) {
                HStack {
                    NavigationLink(value: Route.topTen(kind)) {
                        HStack(spacing: 5) {
                            Text(kind == .movie ? "Top 10 movies" : "Top 10 shows").font(.wide(.title3)).foregroundStyle(Color.ink).lineLimit(1).minimumScaleFactor(0.75)
                            Image(systemName: "chevron.right").font(.caption.weight(.bold)).foregroundStyle(Color.amber)
                        }
                    }
                    .buttonStyle(.plain)
                    Spacer(minLength: 8)
                    Segments(options: [(Simkl.Span.today, "Today"), (.week, "Week"), (.month, "Month")], selection: $span, isAmber: true).frame(width: 188)
                }
                .padding(.horizontal)
                SideScroll(spacing: 14) {
                    ForEach(Array(titles.enumerated()), id: \.element.id) { index, title in
                        NavigationLink(value: title) {
                            HStack(alignment: .bottom, spacing: -16) {
                                Numeral(text: "\(index + 1)").stroke(Color.amber, lineWidth: 2.5).frame(width: index == 0 ? 52 : index == 9 ? 128 : 84, height: 84).padding(.bottom, 4)
                                WebImage(url: title.anyPoster, name: title.name).frame(width: 112, height: 168).clipShape(.rect(cornerRadius: 11)).libraryMark(title)
                            }
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Number \(index + 1), \(title.name)")
                        .accessibilityValue(model.marks[title]?.mark.name ?? "")
                    }
                }
            }
        }
    }
}

/// Seven days, with the episodes that come out.
private struct ThisWeek: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let today = Day.today
        let days = (0..<7).map { today.adding($0) }
        let airings = Set(days.map(\.monthOfYear)).flatMap { model.airings(in: $0) }.filter { days.contains($0.day) }.sorted { $0.day < $1.day }
        if model.isConnected {
            VStack(alignment: .leading, spacing: 12) {
                Heading(text: "This week", note: airings.isEmpty ? "No new episodes of your shows" : "New episodes of your shows") {
                    Button("See all") { model.tab = .calendar }
                }
                HStack(spacing: 6) {
                    ForEach(days, id: \.self) { day in
                        let isToday = day == today
                        VStack(spacing: 3) {
                            Text(day.date().formatted(.dateTime.weekday(.narrow))).font(.caption2)
                            Text("\(day.day)").font(.subheadline.weight(.bold))
                            Circle().fill(isToday ? Color.onAmber : Color.amber).frame(width: 5, height: 5).opacity(airings.contains { $0.day == day } ? 1 : 0)
                        }
                        .foregroundStyle(isToday ? Color.onAmber : Color.ink)
                        .frame(maxWidth: .infinity, minHeight: 62)
                        .background(isToday ? Color.amber : Color.card, in: .rect(cornerRadius: 11))
                    }
                }
                .padding(.horizontal)
                .accessibilityHidden(true)
                VStack(spacing: 0) {
                    ForEach(airings.prefix(8)) { airing in
                        Hairline()
                        NavigationLink(value: airing.title) {
                            HStack(spacing: 12) {
                                Text(airing.day.date().formatted(.dateTime.weekday(.abbreviated).day())).font(.footnote.weight(.semibold)).foregroundStyle(Color.amber).frame(width: 52, alignment: .leading)
                                Text(airing.title.name).font(.footnote.weight(.semibold)).foregroundStyle(Color.ink).lineLimit(1)
                                Spacer(minLength: 0)
                                Text(airing.code).font(.caption).foregroundStyle(Color.quiet)
                            }
                            .padding(.vertical, 12).contentShape(.rect)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal)
            }
        }
    }
}

private struct LibraryPeek: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let items = (model.library.history.prefix(12) + model.library.items(.plantowatch).prefix(12))
        if !items.isEmpty {
            VStack(alignment: .leading, spacing: 12) {
                Heading(text: "Your library", note: "Shared with Nuvio through Simkl") { Button("See all") { model.tab = .library } }
                SideScroll { ForEach(items) { PosterCard(title: $0.title, note: $0.status.name) } }
            }
        }
    }
}

extension SimklStatus {
    var name: String {
        switch self {
        case .watching: "Watching"
        case .plantowatch: "Planned"
        case .completed: "Completed"
        case .hold: "On hold"
        case .dropped: "Dropped"
        }
    }
}
