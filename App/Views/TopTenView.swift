import CompanionKit
import SwiftUI

struct TopTenView: View {
    enum Chart: Hashable { case today, week, month, past }

    @Environment(AppModel.self) private var model
    @State var kind: Title.Kind
    @State private var chart = Chart.today
    /// The month being looked back at, or the whole year when it has none.
    @State private var year = Day.today.monthOfYear.adding(-1).year
    @State private var month: Int? = Day.today.monthOfYear.adding(-1).month
    @State private var past: [Title] = []
    @State private var loaded: String?
    @State private var isLoading = false
    @State private var problem: String?

    private var titles: [Title] {
        switch chart {
        case .today: model.topTen(kind, .today)
        case .week: model.topTen(kind, .week)
        case .month: model.topTen(kind, .month)
        case .past: past
        }
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 14) {
                Segments(options: [(Title.Kind.movie, "Movies"), (.series, "Shows")], selection: $kind)
                Segments(options: [(Chart.today, "Today"), (.week, "Week"), (.month, "Month"), (.past, "Past")], selection: $chart, isAmber: true)
                if chart == .past { lookBack }
                VStack(spacing: 0) {
                    ForEach(Array(titles.enumerated()), id: \.element.id) { index, title in
                        Hairline()
                        row(index + 1, title)
                    }
                }
            }
            .padding()
        }
        .pushedPage("Top 10")
        .task(id: asked) { if chart == .past, loaded != asked { await load() } }
    }

    private var asked: String { "\(kind) \(chart) \(year) \(month ?? 0)" }

    private var lookBack: some View {
        VStack(spacing: 10) {
            HStack(spacing: 10) {
                step("Earlier", "chevron.left", -1)
                Menu {
                    Picker("Month", selection: $month) {
                        Text("Whole year").tag(Int?.none)
                        ForEach(1...12, id: \.self) { number in
                            if Month(year, number) <= Day.today.monthOfYear { Text(Self.name(number)).tag(Int?.some(number)) }
                        }
                    }
                } label: { choice(month.map(Self.name) ?? "Whole year") }
                Menu {
                    Picker("Year", selection: Binding(get: { year }, set: { new in
                        year = new
                        if let month, Month(new, month) > Day.today.monthOfYear { self.month = Day.today.month }
                    })) { ForEach(Array((1930...Day.today.year).reversed()), id: \.self) { Text(verbatim: "\($0)") } }
                } label: { choice("\(year)") }
                step("Later", "chevron.right", 1)
            }
            Text("The best known \(kind == .movie ? "movies that came out" : "shows that started") then. Nobody keeps what was watched most in past months.")
                .font(.caption).foregroundStyle(Color.quiet).multilineTextAlignment(.center)
            if isLoading { ProgressView().padding(.top, 30) }
            if let problem { Text(problem).font(.footnote).foregroundStyle(Color.amber).multilineTextAlignment(.center).padding(.top, 20) }
        }
    }

    private static func name(_ month: Int) -> String { Calendar.current.standaloneMonthSymbols[month - 1] }

    private func choice(_ text: String) -> some View {
        HStack(spacing: 6) {
            Text(text).font(.subheadline.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.8)
            Image(systemName: "chevron.down").font(.caption2.weight(.bold)).foregroundStyle(Color.amber)
        }
        .foregroundStyle(Color.ink).frame(maxWidth: .infinity, minHeight: 44).background(Color.card, in: .rect(cornerRadius: 12))
    }

    private func step(_ name: String, _ symbol: String, _ by: Int) -> some View {
        let next = month.map { Month(year, $0).adding(by) } ?? Month(year + by, 1)
        return Button {
            year = next.year
            if month != nil { month = next.month }
        } label: { RoundIcon(symbol: symbol) }
            .buttonStyle(.plain).disabled(next > Day.today.monthOfYear || next.year < 1930).opacity(next > Day.today.monthOfYear ? 0.35 : 1).accessibilityLabel(name)
    }

    private func load() async {
        past = []
        problem = nil
        isLoading = true
        do {
            let found = try await model.biggest(kind, year: year, month: month)
            guard !Task.isCancelled else { return }
            past = Array(found.prefix(10))
            loaded = asked
            if past.isEmpty { problem = "Nothing known came out then." }
        } catch {
            guard !Task.isCancelled else { return }
            problem = error.localizedDescription
        }
        isLoading = false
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
                        MarkText(title: title)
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
            NavigationLink(value: release.title) { WebImage(url: release.title.anyPoster).frame(width: 104, height: 156).clipShape(.rect(cornerRadius: 11)).libraryMark(release.title) }
                .buttonStyle(.plain).accessibilityLabel(release.title.name).accessibilityValue(model.marks[release.title]?.mark.name ?? "")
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
