import CompanionKit
import SwiftUI

struct LibraryView: View {
    enum Section: String, CaseIterable { case watching = "Watching", planned = "Planned", history = "History", sent = "Sent to TV" }

    @Environment(AppModel.self) private var model
    @State private var section = Section.watching
    @State private var showsSimkl = false

    var body: some View {
        NavigationStack {
            List {
                Picker("Show", selection: $section) { ForEach(Section.allCases, id: \.self) { Text($0.rawValue) } }
                    .pickerStyle(.segmented).listRowSeparator(.hidden).listRowBackground(Color.clear)
                if section == .sent {
                    ForEach(model.played) { entry in
                        LibraryRow(title: entry.title, detail: [entry.episode?.code, ago(entry.at)].compactMap { $0 }.joined(separator: " · "))
                    }
                    if model.played.isEmpty { empty("Titles you play on the TV from this app show up here.") }
                } else if model.isConnected {
                    let items = shown
                    ForEach(items) { LibraryRow(title: $0.title, detail: detail($0)) }
                    if items.isEmpty { empty(model.simklProblem ?? "Nothing here on Simkl yet.") }
                } else {
                    ConnectCard { showsSimkl = true }.listRowSeparator(.hidden).listRowInsets(.init())
                }
            }
            .listStyle(.plain)
            .refreshable { await model.syncLibrary(force: true) }
            .navigationTitle("Library")
            .topButtons()
            .titlePages()
            .sheet(isPresented: $showsSimkl) { SimklSheet() }
        }
    }

    private var shown: [LibraryItem] {
        switch section {
        case .watching: model.library.items(.watching)
        case .planned: model.library.items(.plantowatch)
        default: model.library.history
        }
    }

    private func detail(_ item: LibraryItem) -> String {
        var parts: [String?] = []
        switch section {
        case .watching: parts = [item.next.map { "Next: \($0.code)" }, item.totalEpisodes > 0 ? "\(item.watchedEpisodes) of \(item.totalEpisodes)" : nil]
        case .planned: parts = [item.title.year, item.title.kind == .movie ? "Movie" : "Series"]
        default: parts = [item.lastWatched?.code, item.lastWatchedAt.map(ago), item.userRating.map { "You: \($0)/10" }]
        }
        return parts.compactMap { $0 }.joined(separator: " · ")
    }

    private func ago(_ date: Date) -> String { date.formatted(.relative(presentation: .named)) }
    private func empty(_ text: String) -> some View { Text(text).font(.subheadline).foregroundStyle(.secondary).listRowSeparator(.hidden) }
}

private struct LibraryRow: View {
    let title: Title
    let detail: String

    var body: some View {
        NavigationLink(value: title) {
            HStack(spacing: 12) {
                WebImage(url: title.anyPoster).frame(width: 46, height: 69).clipShape(.rect(cornerRadius: 6))
                VStack(alignment: .leading, spacing: 3) {
                    Text(title.name).font(.subheadline.weight(.medium)).lineLimit(2)
                    Text(detail).font(.caption).foregroundStyle(.secondary)
                }
            }
        }
    }
}
