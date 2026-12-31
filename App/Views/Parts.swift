import CompanionKit
import SwiftUI

/// A picture from the web, kept once loaded.
struct WebImage: View {
    let url: URL?
    @State private var image: UIImage?
    private static let cache = NSCache<NSURL, UIImage>()

    var body: some View {
        // The picture fills whatever space it's given without changing its size.
        Rectangle().fill(.quaternary)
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
    }
}

extension Title {
    /// Simkl's library has no picture for some titles; this one is found by IMDb id.
    var anyPoster: URL? { poster ?? ids.imdb.flatMap { URL(string: "https://images.metahub.space/poster/medium/\($0)/img") } }
    var anyBackground: URL? { background ?? ids.imdb.flatMap { URL(string: "https://images.metahub.space/background/medium/\($0)/img") } }
    var facts: String { [year, runtime, rating.map { "★ \($0)" }].compactMap { $0 }.joined(separator: " · ") }
}

struct PosterCard: View {
    let title: Title
    var width: CGFloat? = 116
    var note: String?

    var body: some View {
        NavigationLink(value: title) {
            VStack(alignment: .leading, spacing: 6) {
                WebImage(url: title.anyPoster).aspectRatio(2 / 3, contentMode: .fit).clipShape(.rect(cornerRadius: 10))
                Text(title.name).font(.caption).lineLimit(1)
                Text(note ?? title.year ?? " ").font(.caption2).foregroundStyle(.secondary).lineLimit(1)
            }
            .frame(width: width)
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("poster")
    }
}

struct PosterRow: View {
    let heading: String
    let titles: [Title]

    var body: some View {
        if !titles.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                Text(heading).font(.title3.bold()).padding(.horizontal)
                ScrollView(.horizontal) {
                    LazyHStack(alignment: .top, spacing: 12) { ForEach(titles) { PosterCard(title: $0) } }.padding(.horizontal)
                }
                .scrollIndicators(.hidden)
            }
        }
    }
}

struct PosterGrid: View {
    let titles: [Title]
    var body: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 104), spacing: 12, alignment: .top)], spacing: 16) {
            ForEach(titles) { PosterCard(title: $0, width: nil) }
        }
    }
}

/// The TV's state in the corner of each tab, and the way to settings.
struct TopButtons: ViewModifier {
    @Environment(TVModel.self) private var tv
    @State private var showsTV = false
    @State private var showsSettings = false

    func body(content: Content) -> some View {
        content
            .toolbar {
                ToolbarItemGroup(placement: .topBarTrailing) {
                    Button("TV", systemImage: tv.isConnected ? "tv.fill" : "tv.slash") { showsTV = true }
                        .tint(tv.isConnected ? .green : .secondary)
                    Button("Settings", systemImage: "gearshape") { showsSettings = true }
                }
            }
            .sheet(isPresented: $showsTV) { TVSheet() }
            .sheet(isPresented: $showsSettings) { SettingsView() }
    }
}

extension View {
    func topButtons() -> some View { modifier(TopButtons()) }
    func titlePages() -> some View { navigationDestination(for: Title.self) { DetailView(title: $0) } }
}
