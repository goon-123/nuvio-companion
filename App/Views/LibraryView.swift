import CompanionKit
import SwiftUI

struct LibraryView: View {
    enum Shelf: Hashable { case list(SimklStatus), sent }

    @Environment(AppModel.self) private var model
    @State private var shelf = Shelf.list(.watching)
    @State private var showsSimkl = false
    @State private var showsHelp = false
    @State private var isSyncing = false

    private let options: [(Shelf, String)] = [(.list(.watching), "Watching"), (.list(.plantowatch), "Planned"), (.list(.completed), "Completed"),
                                              (.list(.hold), "On hold"), (.list(.dropped), "Dropped"), (.sent, "Sent to TV")]

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    TabHeader(name: "Library").padding(.top, 8)
                    if model.isConnected { strip } else { ConnectCard { showsSimkl = true }.padding(.horizontal) }
                    if let problem = model.simklProblem { Problem(text: problem) }
                    Chips(options: options, selection: $shelf)
                    grid.padding(.horizontal)
                }
                .padding(.bottom, 90)
            }
            .refreshable { await model.syncLibrary(force: true) }
            .clockShade()
            .background(Color.page)
            .toolbar(.hidden, for: .navigationBar)
            .pages()
            .sheet(isPresented: $showsSimkl) { SimklSheet() }
            .alert("One library for both", isPresented: $showsHelp) { Button("OK") {} } message: {
                Text("On the TV, open Nuvio's Settings, Tracking, Sources. Set Library Source and Watch Progress to Simkl. What you mark here then shows up in Nuvio, and the other way around.")
            }
        }
    }

    private var strip: some View {
        HStack(spacing: 14) {
            Image(systemName: "arrow.triangle.2.circlepath").font(.body.weight(.semibold)).foregroundStyle(Color.seen)
            Button { showsHelp = true } label: {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Shared with Nuvio through Simkl").font(.subheadline.weight(.semibold)).foregroundStyle(Color.ink)
                    Text("How to set it up in Nuvio").font(.caption).foregroundStyle(Color.quiet).underline()
                }
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            Spacer(minLength: 0)
            Button {
                Task {
                    isSyncing = true
                    await model.syncLibrary(force: true)
                    isSyncing = false
                }
            } label: { if isSyncing { ProgressView() } else { Text("Refresh").font(.footnote.weight(.semibold)).foregroundStyle(Color.amber) } }
                .disabled(isSyncing)
        }
        .padding(16)
        .background(Color.card, in: .rect(cornerRadius: 16))
        .padding(.horizontal)
    }

    private struct Entry: Identifiable {
        let id: String
        let title: Title
        let note: String
        var progress: Double?
    }

    private var entries: [Entry] {
        switch shelf {
        case .sent:
            return model.played.map { Entry(id: $0.id, title: $0.title, note: [$0.episode?.code, $0.at.formatted(.relative(presentation: .named))].compactMap { $0 }.joined(separator: " · ")) }
        case .list(let status):
            var out = model.library.items(status).map { item in
                Entry(id: item.id, title: item.title, note: note(item), progress: status == .watching && item.totalEpisodes > 0 ? Double(item.watchedEpisodes) / Double(item.totalEpisodes) : nil)
            }
            if status == .watching {
                // Movies stopped partway aren't on a list of Simkl's, but they're being watched.
                let paused = model.library.paused.filter { item in item.title.kind == .movie && item.percent >= 1 && !out.contains { $0.title.isSame(as: item.title) } }
                out = paused.map { Entry(id: "paused|\($0.id)", title: $0.title, note: "\(Int($0.percent))% watched", progress: $0.percent / 100) } + out
            }
            return out
        }
    }

    private func note(_ item: SavedTitle) -> String {
        switch item.status {
        case .watching: item.next.map { "Up next \($0.code)" } ?? (item.totalEpisodes > 0 ? "\(item.watchedEpisodes) of \(item.totalEpisodes)" : "Watching")
        case .completed: item.userRating.map { "You gave it \($0)" } ?? item.title.year ?? " "
        default: item.title.year ?? " "
        }
    }

    @ViewBuilder private var grid: some View {
        let entries = entries
        if entries.isEmpty {
            Text(shelf == .sent ? "Titles you play on the TV from this app show up here." : model.isConnected ? "Nothing here yet." : "")
                .font(.subheadline).foregroundStyle(Color.quiet).frame(maxWidth: .infinity).padding(.top, 40)
        } else {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 104), spacing: 12, alignment: .top)], spacing: 18) {
                ForEach(entries) { PosterCard(title: $0.title, width: nil, note: $0.note, progress: $0.progress, showsMark: shelf == .sent) }
            }
        }
    }
}
