import CompanionKit
import SwiftUI

struct CalendarView: View {
    @Environment(AppModel.self) private var model
    @State private var month = Day.today.monthOfYear
    @State private var selected = Day.today
    @State private var showsSimkl = false

    private var range: ClosedRange<Month> { Day.today.monthOfYear.adding(-12)...Day.today.monthOfYear.adding(3) }

    var body: some View {
        let airings = model.airings(in: month)
        let openings = model.openings(in: month)
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    header
                    grid(airings, openings)
                    HStack(spacing: 18) {
                        legend("Your shows", .sky)
                        legend("In theaters", .amber)
                    }
                    .padding(.horizontal)
                    if !model.isConnected { ConnectCard { showsSimkl = true }.padding(.horizontal) }
                    dayList(airings.filter { $0.day == selected }, openings.filter { $0.dates.theaters == selected })
                    let coming = openings.filter { $0.dates.theaters! > .today }
                    if !coming.isEmpty {
                        Heading("Opening in theaters", note: "Tap the bell for a reminder")
                        ComingList(releases: coming)
                    }
                }
                .padding(.bottom, 90)
            }
            .clockShade()
            .background(Color.page)
            .toolbar(.hidden, for: .navigationBar)
            .pages()
            .sheet(isPresented: $showsSimkl) { SimklSheet() }
            .task(id: month) { await model.loadAirings(month) }
        }
    }

    private var header: some View {
        HStack(spacing: 8) {
            Text(month.first.date().formatted(month.year == Day.today.year ? .dateTime.month(.wide) : .dateTime.month(.wide).year()))
                .font(.wide(.title, .heavy)).foregroundStyle(Color.ink).lineLimit(1).minimumScaleFactor(0.6).accessibilityAddTraits(.isHeader)
            Spacer()
            step(-1, "chevron.left", "Previous month")
            step(1, "chevron.right", "Next month")
        }
        .padding(.horizontal).padding(.top, 8)
    }

    private func step(_ by: Int, _ symbol: String, _ name: String) -> some View {
        Button {
            month = month.adding(by)
            selected = month == Day.today.monthOfYear ? .today : month.first
        } label: { RoundIcon(symbol: symbol) }
            .buttonStyle(.plain).disabled(!range.contains(month.adding(by))).opacity(range.contains(month.adding(by)) ? 1 : 0.35).accessibilityLabel(name)
    }

    private func legend(_ text: String, _ color: Color) -> some View {
        HStack(spacing: 7) {
            Circle().fill(color).frame(width: 8, height: 8)
            Text(text).font(.footnote).foregroundStyle(Color.ink)
        }
    }

    private func grid(_ airings: [Airing], _ openings: [MovieRelease]) -> some View {
        let first = Calendar.current.firstWeekday
        let blanks = (month.first.weekday - first + 7) % 7
        let letters = Calendar.current.veryShortStandaloneWeekdaySymbols
        let shows = Set(airings.map(\.day)), movies = Set(openings.compactMap(\.dates.theaters))
        return LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 0), count: 7), spacing: 6) {
            ForEach(0..<7, id: \.self) { Text(letters[($0 + first - 1) % 7]).font(.caption.weight(.medium)).foregroundStyle(Color.quiet).accessibilityHidden(true) }
            ForEach(0..<blanks, id: \.self) { _ in Color.clear.frame(height: 46).accessibilityHidden(true) }
            ForEach(month.days, id: \.self) { day in cell(day, hasShow: shows.contains(day), hasMovie: movies.contains(day)) }
        }
        .padding(.horizontal, 10)
    }

    private func cell(_ day: Day, hasShow: Bool, hasMovie: Bool) -> some View {
        let isOn = day == selected
        let isBusy = hasShow || hasMovie
        return Button { selected = day } label: {
            VStack(spacing: 3) {
                Text("\(day.day)").font(.callout.weight(isBusy || isOn ? .bold : .regular))
                    .foregroundStyle(isOn ? Color.page : day == .today ? Color.amber : isBusy ? Color.ink : Color.quiet)
                HStack(spacing: 3) {
                    if hasShow { Circle().fill(Color.sky).frame(width: 6, height: 6) }
                    if hasMovie { Circle().fill(Color.amber).frame(width: 6, height: 6) }
                }
                .frame(height: 6)
            }
            .frame(width: 46, height: 46)
            .background(isOn ? Color.ink : Color.clear, in: .circle)
            .frame(maxWidth: .infinity)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(day.date().formatted(date: .long, time: .omitted) + (hasShow ? ", your shows" : "") + (hasMovie ? ", in theaters" : ""))
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }

    private func dayList(_ airings: [Airing], _ openings: [MovieRelease]) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Heading(selected.date().formatted(.dateTime.month(.wide).day()))
            ForEach(airings) { airing in
                let hasAired = airing.time.map { $0 <= .now } ?? (airing.day <= .today)
                DayCard(title: airing.title,
                        note: [airing.code, airing.isSeasonFinale ? "Finale" : nil, airing.time?.formatted(date: .omitted, time: .shortened)].compactMap { $0 }.joined(separator: " · "),
                        color: .sky, episode: airing.season.map { Episode(season: $0, number: airing.number) }, canPlay: hasAired)
            }
            ForEach(openings) { DayCard(title: $0.title, note: selected > .today ? "Opens in theaters" : "Opened in theaters", color: .amber, episode: nil, canPlay: false) }
            if airings.isEmpty && openings.isEmpty { Text("Nothing on this day.").font(.subheadline).foregroundStyle(Color.quiet).padding(.horizontal) }
        }
    }
}

private struct DayCard: View {
    let title: Title
    let note: String
    let color: Color
    let episode: Episode?
    let canPlay: Bool

    var body: some View {
        HStack(spacing: 14) {
            NavigationLink(value: title) {
                HStack(spacing: 14) {
                    WebImage(url: title.anyPoster).frame(width: 52, height: 78).clipShape(.rect(cornerRadius: 8))
                    VStack(alignment: .leading, spacing: 3) {
                        Text(title.name).font(.subheadline.weight(.semibold)).foregroundStyle(Color.ink).lineLimit(2).multilineTextAlignment(.leading)
                        Text(note).font(.footnote).foregroundStyle(color)
                        // The episodes are all of shows being followed.
                        if episode == nil { MarkText(title: title) }
                    }
                    Spacer(minLength: 0)
                }
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            if canPlay { RoundPlay(title: title, episode: episode) }
        }
        .padding(12)
        .background(Color.card, in: .rect(cornerRadius: 16))
        .padding(.horizontal)
    }
}
