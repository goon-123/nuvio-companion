import CompanionKit
import SwiftUI

struct HomeView: View {
    @Environment(AppModel.self) private var model
    @State private var showsSimkl = false

    var body: some View {
        NavigationStack {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 26) {
                    if !model.isConnected {
                        ConnectCard { showsSimkl = true }.padding(.horizontal)
                    } else if let problem = model.simklProblem {
                        Label(problem, systemImage: "exclamationmark.triangle").font(.footnote).foregroundStyle(.secondary).padding(.horizontal)
                    }
                    UpNextRow()
                    PosterRow(heading: "For you", titles: model.suggestions.forYou)
                    PosterRow(heading: "Trending movies", titles: Array(model.trending.movies.prefix(40)))
                    PosterRow(heading: "Trending series", titles: Array(model.trending.shows.prefix(40)))
                    ForEach(model.suggestions.rows) { PosterRow(heading: "Because you watched \($0.because.name)", titles: $0.titles) }
                    PosterRow(heading: "Trending anime", titles: Array(model.trending.anime.prefix(40)))
                    if let problem = model.catalogProblem {
                        ContentUnavailableView("Nothing loaded", systemImage: "wifi.slash", description: Text(problem))
                    } else if model.trending.isEmpty {
                        ProgressView().frame(maxWidth: .infinity).padding(.top, 80)
                    }
                }
                .padding(.vertical)
            }
            .refreshable { await model.refresh(force: true) }
            .navigationTitle("Home")
            .topButtons()
            .titlePages()
            .sheet(isPresented: $showsSimkl) { SimklSheet() }
        }
    }
}

struct ConnectCard: View {
    let action: () -> Void
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("See what you've watched").font(.headline)
            Text("Connect Simkl to get your history, what's up next and suggestions made for you.").font(.subheadline).foregroundStyle(.secondary)
            Button("Connect Simkl", action: action).buttonStyle(.borderedProminent)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding()
        .background(.quaternary, in: .rect(cornerRadius: 16))
    }
}

private struct UpNextRow: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let items = model.library.upNext
        if !items.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                Text("Up next").font(.title3.bold()).padding(.horizontal)
                ScrollView(.horizontal) {
                    LazyHStack(alignment: .top, spacing: 12) {
                        ForEach(items.prefix(20), id: \.title.id) { UpNextCard(title: $0.title, episode: $0.episode, percent: $0.percent) }
                    }
                    .padding(.horizontal)
                }
                .scrollIndicators(.hidden)
            }
        }
    }
}

private struct UpNextCard: View {
    @Environment(AppModel.self) private var model
    @Environment(TVModel.self) private var tv
    let title: Title
    let episode: Episode?
    let percent: Double?

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            NavigationLink(value: title) {
                WebImage(url: title.anyBackground).aspectRatio(16 / 9, contentMode: .fit)
                    .overlay(alignment: .bottom) {
                        if let percent { ProgressView(value: min(percent, 100), total: 100).padding(8) }
                    }
                    .clipShape(.rect(cornerRadius: 12))
            }
            .buttonStyle(.plain)
            .accessibilityLabel(title.name)
            .overlay(alignment: .topTrailing) {
                Button("Play \(title.name) on TV", systemImage: "play.fill") { tv.play(title, episode: episode, recordIn: model) }
                    .labelStyle(.iconOnly).font(.body).foregroundStyle(.white).frame(width: 40, height: 40)
                    .background(.black.opacity(0.6), in: .circle).padding(8)
            }
            Text(title.name).font(.subheadline.weight(.medium)).lineLimit(1)
            Text([episode?.code, percent.map { "\(Int($0))% watched" }].compactMap { $0 }.joined(separator: " · "))
                .font(.caption).foregroundStyle(.secondary)
        }
        .frame(width: 240)
    }
}
