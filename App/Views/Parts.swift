import CompanionKit
import SwiftUI

/// A picture from the web, kept once loaded.
struct WebImage: View {
    let url: URL?
    @State private var image: UIImage?
    private static let cache = NSCache<NSURL, UIImage>()

    var body: some View {
        // The picture fills whatever space it's given without changing its size.
        Rectangle().fill(Color.card)
            .overlay { if let image { Image(uiImage: image).resizable().scaledToFill() } }
            .clipped()
            .task(id: url) {
                guard let url else { return image = nil }
                if let kept = Self.cache.object(forKey: url as NSURL) { return image = kept }
                image = nil
                guard let (data, _) = try? await URLSession.shared.data(from: url), let loaded = UIImage(data: data),
                      let ready = await loaded.byPreparingForDisplay(), !Task.isCancelled else { return }
                Self.cache.setObject(ready, forKey: url as NSURL)
                image = ready
            }
            .accessibilityHidden(true)
    }
}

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
    case topTen(Title.Kind), theaters, genre(String), titles(String, [Title])
}

extension View {
    /// The pages every tab can open.
    func pages() -> some View {
        navigationDestination(for: Title.self) { DetailView(title: $0) }
            .navigationDestination(for: Route.self) { route in
                switch route {
                case .topTen(let kind): TopTenView(kind: kind)
                case .theaters: TheatersView()
                case .genre(let name): GenreView(genre: name)
                case .titles(let name, let titles):
                    ScrollView { PosterGrid(titles: titles).padding() }.pushedPage(name)
                }
            }
    }

    func pushedPage(_ name: String) -> some View {
        frame(maxWidth: .infinity).background(Color.page).navigationTitle(name).navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .principal) { Text(name).font(.wide(.headline)).foregroundStyle(Color.ink) } }
    }
}

struct PosterCard: View {
    let title: Title
    var width: CGFloat? = 118
    var note: String?
    var noteColor = Color.quiet
    var progress: Double?

    var body: some View {
        NavigationLink(value: title) {
            VStack(alignment: .leading, spacing: 5) {
                WebImage(url: title.anyPoster).aspectRatio(2 / 3, contentMode: .fit)
                    .overlay(alignment: .bottom) { if let progress { ProgressLine(value: progress) } }
                    .clipShape(.rect(cornerRadius: 11))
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

    var body: some View {
        if !titles.isEmpty {
            VStack(alignment: .leading, spacing: 12) {
                Heading(heading, note: note, all: .titles(heading, titles))
                SideScroll { ForEach(titles.prefix(20)) { PosterCard(title: $0) } }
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
