import CompanionKit
import SwiftUI

struct TopTenView: View {
    @Environment(AppModel.self) private var model
    @State var kind: Title.Kind
    @State private var isToday = true

    var body: some View {
        ScrollView {
            VStack(spacing: 14) {
                Segments(options: [(Title.Kind.movie, "Movies"), (.series, "Shows")], selection: $kind)
                Segments(options: [(true, "Today"), (false, "This week")], selection: $isToday, isAmber: true)
                VStack(spacing: 0) {
                    ForEach(Array(model.topTen(kind, today: isToday).enumerated()), id: \.element.id) { index, title in
                        Hairline()
                        row(index + 1, title)
                    }
                }
            }
            .padding()
        }
        .pushedPage("Top 10")
    }

    private func row(_ place: Int, _ title: Title) -> some View {
        let release = model.release(of: title)
        let isInTheaters = release?.dates.isInTheaters(on: .today) ?? false
        return HStack(spacing: 12) {
            NavigationLink(value: title) {
                HStack(spacing: 12) {
                    Text("\(place)").font(.wide(.title2, .heavy)).foregroundStyle(place <= 3 ? Color.amber : Color.ink).lineLimit(1).minimumScaleFactor(0.6).frame(width: 46)
                    WebImage(url: title.anyPoster).frame(width: 50, height: 75).clipShape(.rect(cornerRadius: 7))
                    VStack(alignment: .leading, spacing: 3) {
                        Text(title.name).font(.subheadline.weight(.semibold)).foregroundStyle(Color.ink).lineLimit(2).multilineTextAlignment(.leading)
                        Text(isInTheaters ? "In theaters, opened \(release?.dates.theaters?.short ?? "")" : [title.year, title.genres.first].compactMap { $0 }.joined(separator: " · "))
                            .font(.caption).foregroundStyle(Color.quiet)
                    }
                    Spacer(minLength: 0)
                }
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            if isInTheaters {
                NavigationLink(value: title) { RoundIcon(symbol: "ticket") }.buttonStyle(.plain).accessibilityLabel("In theaters")
            } else {
                RoundPlay(title: title)
            }
        }
        .padding(.vertical, 9)
    }
}

struct TheatersView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 22) {
                ForEach(model.inTheaters.prefix(20)) { release in card(release).padding(.horizontal) }
                if model.inTheaters.isEmpty { ContentUnavailableView("Nothing loaded", systemImage: "ticket", description: Text("Pull down on Home to try again.")) }
                Heading("Opening soon", note: "Tap the bell for a reminder").padding(.top, 10)
                ComingList(releases: model.opening)
            }
            .padding(.vertical)
        }
        .pushedPage("In theaters")
    }

    private func card(_ release: MovieRelease) -> some View {
        HStack(alignment: .center, spacing: 16) {
            NavigationLink(value: release.title) { WebImage(url: release.title.anyPoster).frame(width: 104, height: 156).clipShape(.rect(cornerRadius: 11)) }
                .buttonStyle(.plain).accessibilityLabel(release.title.name)
            VStack(alignment: .leading, spacing: 5) {
                Text(release.title.name).font(.wide(.headline)).foregroundStyle(Color.ink).lineLimit(3)
                if let day = release.dates.theaters {
                    Text("Opened \(day.long)").font(.footnote.weight(.semibold)).foregroundStyle(Color.amber)
                    Text(day.timeInTheaters).font(.footnote).foregroundStyle(Color.quiet)
                }
                if let home = release.dates.atHome { Text("At home \(home.long)").font(.footnote).foregroundStyle(Color.quiet) }
                TrailerButton(title: release.title) {
                    Label("Trailer", systemImage: "film").font(.footnote.weight(.semibold)).foregroundStyle(Color.ink)
                        .padding(.horizontal, 14).frame(height: 38).background(Color.control, in: .capsule)
                }
                .buttonStyle(.plain).padding(.top, 5)
            }
            Spacer(minLength: 0)
        }
    }
}

extension Day {
    var timeInTheaters: String {
        let days = days(until: .today)
        switch days {
        case ..<1: return "Opened today"
        case 1..<7: return "First week"
        case 7..<14: return "1 week in theaters"
        default: return "\(days / 7) weeks in theaters"
        }
    }
}
