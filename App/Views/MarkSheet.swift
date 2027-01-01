import CompanionKit
import SwiftUI

/// How much of a title has been seen, and what it was worth.
struct MarkSheet: View {
    enum Choice: Hashable { case whole, season, upTo, dropped }

    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let title: Title
    /// What's out so far, without specials.
    let episodes: [Episode]
    let season: Int
    @State var upTo: Episode?
    @State private var choice = Choice.whole
    @State private var rating: Int?
    @State private var isSaving = false
    @State private var asksToRemove = false
    @State private var problem: String?

    private var saved: SavedTitle? { model.library.item(for: title) }
    private var isMovie: Bool { title.kind == .movie }
    private var earlier: [Episode] { episodes.filter { $0.season <= season } }
    private var before: [Episode] { upTo.map { end in episodes.filter { ($0.season, $0.number) <= (end.season, end.number) } } ?? [] }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                HStack(alignment: .top) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(isMovie ? "Have you seen it?" : "How much have you seen?").font(.wide(.title3)).foregroundStyle(Color.ink)
                        Text(title.name).font(.subheadline).foregroundStyle(Color.quiet)
                    }
                    Spacer()
                    Button { dismiss() } label: { RoundIcon(symbol: "xmark") }.buttonStyle(.plain).accessibilityLabel("Close")
                }
                .padding(.bottom, 6)
                choices
                Text("Your rating").font(.wide(.subheadline)).foregroundStyle(Color.ink).padding(.top, 10)
                stars
                if let problem { Text(problem).font(.footnote).foregroundStyle(Color.amber) }
                Button { Task { await save() } } label: {
                    Group { if isSaving { ProgressView().tint(Color.onAmber) } else { Text(saveName) } }.frame(maxWidth: .infinity)
                }
                .buttonStyle(BigButton()).disabled(isSaving).padding(.top, 8)
                if saved != nil {
                    Button("Take it off all my lists", role: .destructive) { asksToRemove = true }.font(.footnote.weight(.semibold)).frame(maxWidth: .infinity, minHeight: 44)
                }
            }
            .padding(20)
        }
        .background(Color.card)
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
        .onAppear { rating = saved?.userRating }
        .confirmationDialog("Take \(title.name) off all your lists?", isPresented: $asksToRemove, titleVisibility: .visible) {
            Button("Remove it and its history", role: .destructive) { Task { await remove() } }
        } message: { Text("Simkl forgets what you watched of it, so Nuvio does too.") }
    }

    @ViewBuilder private var choices: some View {
        if isMovie {
            row(.whole, "I've seen it", "Moves to Completed")
        } else {
            row(.whole, "The whole show", episodes.isEmpty ? "Everything that's out" : "All \(episodes.count) episodes that are out")
            if season > 0, !earlier.isEmpty {
                row(.season, season == 1 ? "Season 1" : "Season \(season) and earlier", earlier.count == 1 ? "1 episode" : "\(earlier.count) episodes")
            }
            if let upTo {
                row(.upTo, "Up to \(upTo.code)", upTo.name ?? "Carry on from the next one")
                if choice == .upTo { picker }
            }
        }
        row(.dropped, "I stopped watching it", "Moves to Dropped")
    }

    private var picker: some View {
        HStack {
            Text("Last one you saw").font(.footnote).foregroundStyle(Color.quiet)
            Spacer()
            Menu {
                ForEach(Array(Set(episodes.map(\.season))).sorted(), id: \.self) { number in
                    Menu("Season \(number)") {
                        ForEach(episodes.filter { $0.season == number }) { episode in
                            Button("\(episode.number). \(episode.name ?? "Episode \(episode.number)")") { upTo = episode }
                        }
                    }
                }
            } label: {
                HStack(spacing: 5) {
                    Text(upTo?.code ?? "")
                    Image(systemName: "chevron.up.chevron.down").font(.caption2)
                }
                .font(.footnote.weight(.semibold)).foregroundStyle(Color.amber).padding(.horizontal, 12).frame(height: 36).background(Color.control, in: .capsule)
            }
        }
        .padding(.horizontal, 6)
    }

    private func row(_ value: Choice, _ name: String, _ note: String) -> some View {
        let isOn = choice == value
        return Button { choice = value } label: {
            HStack {
                VStack(alignment: .leading, spacing: 3) {
                    Text(name).font(.subheadline.weight(.semibold)).foregroundStyle(Color.ink)
                    Text(note).font(.caption).foregroundStyle(Color.quiet).lineLimit(1)
                }
                Spacer()
                RoundIcon(symbol: "checkmark", look: isOn ? .amber : .outline, size: 28)
            }
            .padding(.horizontal, 16).frame(minHeight: 66)
            .background(isOn ? Color.amber.opacity(0.18) : Color.control.opacity(0.7), in: .rect(cornerRadius: 15))
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(isOn ? [.isButton, .isSelected] : .isButton)
    }

    private var stars: some View {
        HStack(spacing: 5) {
            ForEach(1...10, id: \.self) { number in
                let isOn = number <= rating ?? 0
                Button { rating = rating == number && saved?.userRating == nil ? nil : number } label: {
                    Text("\(number)").font(.footnote.weight(.bold)).frame(maxWidth: .infinity, minHeight: 44)
                        .foregroundStyle(isOn ? Color.onAmber : Color.ink)
                        .background(isOn ? Color.amber : Color.control, in: .rect(cornerRadius: 9))
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Rate \(number) of 10")
            }
        }
    }

    private var saveName: String {
        switch choice {
        case .whole: isMovie ? "Mark movie as watched" : "Mark show as completed"
        case .season: season == 1 ? "Mark season 1" : "Mark \(season) seasons"
        case .upTo: "Mark up to \(upTo?.code ?? "here")"
        case .dropped: "Move to Dropped"
        }
    }

    private func save() async {
        isSaving = true
        defer { isSaving = false }
        do {
            switch choice {
            case .whole: try await model.markWatched(title, episodes: episodes)
            case .season: try await model.mark(earlier, of: title, watched: true)
            case .upTo: try await model.mark(before, of: title, watched: true)
            case .dropped: try await model.move(title, to: .dropped)
            }
            if let rating, rating != saved?.userRating { try await model.rate(title, rating) }
            dismiss()
        } catch {
            problem = error.localizedDescription
        }
    }

    private func remove() async {
        do {
            try await model.remove(title)
            dismiss()
        } catch {
            problem = error.localizedDescription
        }
    }
}
