import CompanionKit
import SwiftUI

extension Title {
    /// Simkl's library has no picture for some titles; this one is found by IMDb id.
    var anyPoster: URL? { poster ?? ids.imdb.flatMap { URL(string: "https://images.metahub.space/poster/medium/\($0)/img") } }
    var anyBackground: URL? { background ?? ids.imdb.flatMap { URL(string: "https://images.metahub.space/background/medium/\($0)/img") } }
    /// The same picture, small enough for a row of them.
    var smallBackground: URL? { anyBackground.flatMap { URL(string: $0.absoluteString.replacingOccurrences(of: "_medium.webp", with: "_mobile.webp")) } }
    var facts: String {
        let some = genres.prefix(2).joined(separator: ", ")
        return [year, runtime, some.isEmpty ? nil : some, rating.map { "IMDb \($0)" }].compactMap { $0 }.joined(separator: " · ")
    }
}

/// Where a tap can lead besides a title.
enum Route: Hashable {
    case topTen(Title.Kind), theaters, browse(Browse), maker(Maker), titles(String, [Title])
    /// Starts with these and goes on. The flag leaves out what's in the library.
    case endless(String, [Title], Endless.Source, isNew: Bool)
}

extension View {
    /// The pages every tab can open.
    func pages() -> some View {
        navigationDestination(for: Title.self) { DetailView(title: $0) }
            .navigationDestination(for: Route.self) { route in
                switch route {
                case .topTen(let kind): TopTenView(kind: kind)
                case .theaters: TheatersView()
                case .browse(let browse): BrowseView(browse: browse)
                case .maker(let maker): MakerView(maker: maker)
                case .titles(let name, let titles):
                    ScrollView { PosterGrid(titles: titles).padding() }.pushedPage(name)
                case .endless(let name, let titles, let source, let isNew):
                    ScrollView { EndlessGrid(source: source, start: titles, isNew: isNew).padding(.vertical) }.pushedPage(name)
                }
            }
    }

    func pushedPage(_ name: String) -> some View {
        frame(maxWidth: .infinity).background(Color.page).navigationTitle(name).navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .principal) { Text(name).font(.wide(.headline)).foregroundStyle(Color.ink) } }
    }
}

extension SimklStatus {
    /// What a cover says about the title.
    var mark: (name: String, symbol: String, ink: Color, fill: Color) {
        switch self {
        case .completed: ("Watched", "checkmark", .onAmber, .seen)
        case .watching: ("Watching", "play.fill", .onAmber, .amber)
        case .plantowatch: ("In your list", "bookmark.fill", .amber, .page)
        case .hold: ("On hold", "pause.fill", .ink, .page)
        case .dropped: ("Dropped", "xmark", .quiet, .page)
        }
    }
}

/// The corner of a cover: watched, watching or in the list. Nothing for a title that isn't in the library.
private struct LibraryMark: ViewModifier {
    @Environment(AppModel.self) private var model
    let title: Title
    let size: CGFloat

    func body(content: Content) -> some View {
        let mark = model.marks[title]?.mark
        content
            .overlay(alignment: .topTrailing) {
                if let mark {
                    Image(systemName: mark.symbol).font(.system(size: size * 0.46, weight: .heavy)).foregroundStyle(mark.ink)
                        .frame(width: size, height: size)
                        .background(mark.fill, in: .circle)
                        .overlay { Circle().strokeBorder(Color.page.opacity(0.35), lineWidth: 1) }
                        .shadow(color: .black.opacity(0.5), radius: 3, y: 1)
                        .padding(size * 0.25)
                        .accessibilityLabel(mark.name)
                }
            }
    }
}

/// The same in words, where there's room for them.
struct MarkText: View {
    @Environment(AppModel.self) private var model
    let title: Title

    var body: some View {
        if let mark = model.marks[title]?.mark {
            HStack(spacing: 4) {
                Image(systemName: mark.symbol).font(.caption2.weight(.bold))
                Text(mark.name).font(.caption.weight(.semibold))
            }
            .foregroundStyle(mark.fill == .page ? mark.ink : mark.fill)
            .accessibilityElement(children: .combine)
        }
    }
}

extension View {
    func libraryMark(_ title: Title, size: CGFloat = 26) -> some View { modifier(LibraryMark(title: title, size: size)) }
}

struct PosterCard: View {
    let title: Title
    var width: CGFloat? = 118
    var note: String?
    var noteColor = Color.quiet
    var progress: Double?
    /// Off where every cover would have the same one.
    var showsMark = true

    var body: some View {
        NavigationLink(value: title) {
            VStack(alignment: .leading, spacing: 5) {
                WebImage(url: title.anyPoster, name: title.name).aspectRatio(2 / 3, contentMode: .fit)
                    .overlay(alignment: .bottom) { if let progress { ProgressLine(value: progress) } }
                    .clipShape(.rect(cornerRadius: 11))
                    .modifier(MarkIf(title: showsMark ? title : nil))
                    .padding(.bottom, 3)
                Text(title.name).font(.caption.weight(.semibold)).foregroundStyle(Color.ink).lineLimit(1)
                Text(note ?? title.year ?? " ").font(.caption2).foregroundStyle(noteColor).lineLimit(1)
            }
            .frame(width: width)
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("poster")
    }
}

private struct MarkIf: ViewModifier {
    let title: Title?
    func body(content: Content) -> some View { if let title { content.libraryMark(title) } else { content } }
}

struct ProgressLine: View {
    /// From 0 to 1.
    let value: Double
    var body: some View {
        GeometryReader { space in
            ZStack(alignment: .leading) {
                Color.white.opacity(0.3)
                Color.amber.frame(width: space.size.width * min(max(value, 0), 1))
            }
        }
        .frame(height: 4)
    }
}

/// A row that scrolls sideways.
struct SideScroll<Content: View>: View {
    var spacing: CGFloat = 12
    @ViewBuilder var content: Content
    var body: some View {
        ScrollView(.horizontal) { LazyHStack(alignment: .top, spacing: spacing) { content }.padding(.horizontal) }.scrollIndicators(.hidden)
    }
}

struct PosterRow: View {
    let heading: String
    var note: String?
    let titles: [Title]
    /// Where "See all" goes on after these.
    var more: Endless.Source?
    var isNew = false

    var body: some View {
        if !titles.isEmpty {
            let all = more.map { Route.endless(heading, titles, $0, isNew: isNew) } ?? .titles(heading, titles)
            VStack(alignment: .leading, spacing: 12) {
                Heading(heading, note: note, all: all)
                SideScroll {
                    ForEach(titles.prefix(40)) { PosterCard(title: $0) }
                    if more != nil || titles.count > 40 {
                        NavigationLink(value: all) {
                            VStack(spacing: 8) {
                                Image(systemName: "arrow.right").font(.title3.weight(.semibold))
                                Text("See more").font(.footnote.weight(.semibold))
                            }
                            .foregroundStyle(Color.amber).frame(width: 118, height: 177).background(Color.card, in: .rect(cornerRadius: 11))
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
    }
}

struct PosterGrid: View {
    let titles: [Title]
    var body: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 104), spacing: 12, alignment: .top)], spacing: 18) {
            ForEach(titles) { PosterCard(title: $0, width: nil) }
        }
    }
}

/// Posters that go on as far as someone scrolls.
struct EndlessGrid: View {
    @Environment(AppModel.self) private var model
    let source: Endless.Source
    var start: [Title] = []
    /// Leaves out what's in the library.
    var isNew = false
    @State private var added: [Title] = []
    @State private var list: Endless?
    @State private var page = 0
    @State private var blanks = 0
    @State private var isDone = false
    @State private var problem: String?

    var body: some View {
        VStack(spacing: 18) {
            PosterGrid(titles: start + added).padding(.horizontal)
            if let problem {
                VStack(spacing: 10) {
                    Text(problem).font(.footnote).foregroundStyle(Color.quiet).multilineTextAlignment(.center)
                    Button("Try again") { Task { await more() } }.font(.footnote.weight(.semibold)).foregroundStyle(Color.amber)
                }
                .frame(maxWidth: .infinity).padding()
            } else if !isDone {
                // Coming on screen is what loads the next page.
                LazyVStack { ProgressView().padding(30).id(page).task(id: page) { await more() } }
            }
        }
    }

    private func more() async {
        problem = nil
        let list = list ?? Endless(source, after: start, simkl: model.simkl, catalog: model.catalog)
        self.list = list
        do {
            let new = try await list.next()
            added += isNew ? new.filter { model.marks[$0] == nil } : new
            // A few pages in a row with nothing to show is as good as the end.
            blanks = new.isEmpty ? blanks + 1 : 0
            isDone = await list.isDone || blanks >= 6
            page += 1
        } catch {
            guard !Task.isCancelled else { return }
            problem = error.localizedDescription
        }
    }
}

/// Plays a title, or with nothing to play yet, says where it is.
struct RoundPlay: View {
    @Environment(AppModel.self) private var model
    @Environment(TVModel.self) private var tv
    let title: Title
    var episode: Episode?
    var look = RoundIcon.Look.dark

    var body: some View {
        Button { tv.play(title, episode: episode, recordIn: model) } label: { RoundIcon(symbol: "play.fill", look: look) }
            .buttonStyle(.plain)
            .accessibilityLabel("Play \(title.name) on TV")
    }
}

/// Opens a title's trailer in the app.
struct TrailerButton<Content: View>: View {
    let title: Title
    var trailers: [Trailer] = []
    @ViewBuilder var label: Content
    @State private var isOpen = false

    var body: some View {
        Button { isOpen = true } label: { label }
            .accessibilityLabel("Trailer")
            .sheet(isPresented: $isOpen) { TrailerSheet(title: title, trailers: trailers) }
    }
}

struct Bell: View {
    @Environment(Reminders.self) private var reminders
    let title: Title
    let kind: Reminders.Kind
    let day: Day?

    var body: some View {
        let isOn = reminders.has(title, kind)
        Button { Task { await reminders.toggle(title, kind, day: day) } } label: { RoundIcon(symbol: isOn ? "bell.fill" : "bell", look: isOn ? .amber : .dark) }
            .buttonStyle(.plain)
            .accessibilityLabel(isOn ? "Remove the reminder for \(title.name)" : "Remind me about \(title.name)")
    }
}

/// A movie that isn't out yet.
struct ComingRow: View {
    let release: MovieRelease

    var body: some View {
        HStack(spacing: 14) {
            NavigationLink(value: release.title) {
                HStack(spacing: 14) {
                    if let day = release.dates.first { DateTile(day: day) }
                    VStack(alignment: .leading, spacing: 2) {
                        Text(release.title.name).font(.subheadline.weight(.semibold)).foregroundStyle(Color.ink).lineLimit(2)
                        Text(release.dates.skipsTheaters ? "Out to watch at home" : "Opens in theaters").font(.caption).foregroundStyle(Color.quiet)
                        MarkText(title: release.title)
                    }
                    Spacer(minLength: 0)
                }
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            Bell(title: release.title, kind: release.dates.skipsTheaters ? .home : .theaters, day: release.dates.first)
        }
        .padding(.vertical, 10)
    }
}

struct ComingList: View {
    let releases: [MovieRelease]
    var body: some View {
        VStack(spacing: 0) {
            ForEach(releases) { release in
                Hairline()
                ComingRow(release: release)
            }
        }
        .padding(.horizontal)
    }
}

struct Problem: View {
    let text: String
    var body: some View {
        Label(text, systemImage: "exclamationmark.triangle").font(.footnote).foregroundStyle(Color.quiet).padding(.horizontal)
    }
}
