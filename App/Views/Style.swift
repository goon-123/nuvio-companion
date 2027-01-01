import CompanionKit
import SwiftUI

extension Color {
    init(rgb hex: UInt32) {
        self.init(red: Double(hex >> 16 & 0xff) / 255, green: Double(hex >> 8 & 0xff) / 255, blue: Double(hex & 0xff) / 255)
    }
    static let page = Color(rgb: 0x0b0c10)
    static let ink = Color(rgb: 0xf4f2ed)
    static let quiet = Color(rgb: 0xa9abb5)
    static let card = Color(rgb: 0x191b22)
    static let control = Color(rgb: 0x2a2c35)
    static let hairline = Color(rgb: 0x23262f)
    static let amber = Color(rgb: 0xffb52e)
    static let onAmber = Color(rgb: 0x1b1200)
    static let seen = Color(rgb: 0x62d98b)
    static let sky = Color(rgb: 0x79c4ff)
}

extension Font {
    /// The wide headings.
    static func wide(_ style: Font.TextStyle, _ weight: Font.Weight = .bold) -> Font { .system(style, weight: weight).width(.expanded) }
}

/// The wide buttons: amber for the main one, dark for the others.
struct BigButton: ButtonStyle {
    var isMain = true
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.subheadline.weight(.semibold))
            .lineLimit(1).minimumScaleFactor(0.8)
            .padding(.horizontal, 14)
            .frame(minHeight: 50)
            .foregroundStyle(isMain ? Color.onAmber : Color.ink)
            .background(isMain ? Color.amber : Color.control, in: .rect(cornerRadius: 13))
            .opacity(configuration.isPressed ? 0.7 : isEnabled ? 1 : 0.45)
    }
}

/// A round button with only a symbol.
struct RoundIcon: View {
    enum Look { case dark, amber, green, outline }
    let symbol: String
    var look = Look.dark
    var size: CGFloat = 42

    var body: some View {
        Image(systemName: symbol)
            .font(.system(size: size * 0.38, weight: .semibold))
            .foregroundStyle(look == .dark ? Color.ink : look == .outline ? Color.quiet : Color.onAmber)
            .frame(width: size, height: size)
            .background(look == .dark ? Color.control : look == .amber ? Color.amber : look == .green ? Color.seen : Color.clear, in: .circle)
            .overlay { if look == .outline { Circle().strokeBorder(Color.quiet.opacity(0.6), lineWidth: 2) } }
            .contentShape(.circle)
    }
}

/// Two or three choices side by side.
struct Segments<Value: Hashable>: View {
    let options: [(Value, String)]
    @Binding var selection: Value
    var isAmber = false

    var body: some View {
        HStack(spacing: 2) {
            ForEach(options, id: \.0) { value, name in
                let isOn = value == selection
                Button { selection = value } label: {
                    Text(name).font(.footnote.weight(.semibold)).lineLimit(1).frame(maxWidth: .infinity, minHeight: 38)
                        .foregroundStyle(isOn ? (isAmber ? Color.onAmber : Color.page) : Color.ink)
                        .background(isOn ? (isAmber ? Color.amber : Color.ink) : Color.clear, in: .rect(cornerRadius: 10))
                        .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(isOn ? .isSelected : [])
            }
        }
        .padding(4)
        .background(Color.card, in: .rect(cornerRadius: 14))
    }
}

/// A row of choices that scrolls.
struct Chips<Value: Hashable>: View {
    let options: [(Value, String)]
    @Binding var selection: Value

    var body: some View {
        ScrollView(.horizontal) {
            HStack(spacing: 8) {
                ForEach(options, id: \.0) { value, name in
                    let isOn = value == selection
                    Button { selection = value } label: {
                        Text(name).font(.footnote.weight(.semibold)).padding(.horizontal, 16).frame(minHeight: 42)
                            .foregroundStyle(isOn ? Color.page : Color.ink)
                            .background(isOn ? Color.ink : Color.card, in: .capsule)
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(isOn ? .isSelected : [])
                }
            }
            .padding(.horizontal)
        }
        .scrollIndicators(.hidden)
    }
}

/// A section's name, with a way to the rest of it.
struct Heading<Trailing: View>: View {
    let text: String
    var note: String?
    @ViewBuilder var trailing: Trailing

    var body: some View {
        HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(text).font(.wide(.title3)).foregroundStyle(Color.ink).fixedSize(horizontal: false, vertical: true)
                if let note { Text(note).font(.caption).foregroundStyle(Color.quiet) }
            }
            Spacer(minLength: 0)
            trailing.font(.footnote.weight(.semibold)).foregroundStyle(Color.amber)
        }
        .padding(.horizontal)
    }
}

extension Heading where Trailing == EmptyView {
    init(_ text: String, note: String? = nil) { self.init(text: text, note: note) { EmptyView() } }
}

extension Heading where Trailing == NavigationLink<Text, Never> {
    init(_ text: String, note: String? = nil, all route: Route) {
        self.init(text: text, note: note) { NavigationLink(value: route) { Text("See all") } }
    }
}

/// A big digit drawn as an outline.
struct Numeral: Shape {
    let text: String

    func path(in rect: CGRect) -> Path {
        let font = UIFont.systemFont(ofSize: 100, weight: .black, width: .expanded) as CTFont
        var characters = Array(text.utf16)
        var glyphs = [CGGlyph](repeating: 0, count: characters.count)
        guard CTFontGetGlyphsForCharacters(font, &characters, &glyphs, characters.count) else { return Path() }
        var out = Path()
        var x: CGFloat = 0
        for glyph in glyphs {
            var one = glyph
            if let shape = CTFontCreatePathForGlyph(font, glyph, nil) {
                // The font draws some digits with strokes that cross; only the outer edge is wanted.
                out.addPath(Path(shape.normalized(using: .winding)), transform: CGAffineTransform(a: 1, b: 0, c: 0, d: -1, tx: x, ty: 0))
            }
            x += CTFontGetAdvancesForGlyphs(font, .horizontal, &one, nil, 1) - 6
        }
        let box = out.boundingRect
        guard box.height > 0 else { return out }
        let scale = rect.height / box.height
        // Ends at the right edge, where the poster covers a little of it.
        return out.applying(CGAffineTransform(translationX: -box.maxX, y: -box.minY))
            .applying(CGAffineTransform(scaleX: scale, y: scale))
            .applying(CGAffineTransform(translationX: rect.maxX, y: rect.minY))
    }
}

/// "Jan 15" as a small tile.
struct DateTile: View {
    let day: Day
    var body: some View {
        VStack(spacing: 0) {
            Text(day.date().formatted(.dateTime.month(.abbreviated))).font(.caption2.weight(.semibold)).foregroundStyle(Color.amber)
            Text("\(day.day)").font(.wide(.headline)).foregroundStyle(Color.ink)
        }
        .frame(width: 52, height: 52)
        .background(Color.control, in: .rect(cornerRadius: 12))
        .accessibilityElement(children: .combine)
    }
}

extension View {
    /// Keeps the clock readable when a page scrolls under it.
    func clockShade() -> some View {
        overlay(alignment: .top) {
            GeometryReader { space in
                LinearGradient(stops: [.init(color: .page.opacity(0.9), location: 0), .init(color: .page.opacity(0.75), location: 0.7), .init(color: .page.opacity(0), location: 1)], startPoint: .top, endPoint: .bottom)
                    .frame(height: space.safeAreaInsets.top + 6)
                    .ignoresSafeArea(edges: .top)
            }
            .allowsHitTesting(false)
        }
    }
}

struct Hairline: View {
    var body: some View { Rectangle().fill(Color.hairline).frame(height: 1) }
}

extension Day {
    var short: String { date().formatted(.dateTime.month(.abbreviated).day()) }
    var long: String { date().formatted(.dateTime.month(.abbreviated).day().year()) }
    static var today: Day { Day(Date()) }
}

/// The TV and its state. Tapping it is how to choose or pair one.
struct TVChip: View {
    @Environment(TVModel.self) private var tv
    @State private var showsTV = false

    var body: some View {
        Button { showsTV = true } label: {
            HStack(spacing: 7) {
                Image(systemName: "tv").font(.caption)
                Text(tv.tv?.name ?? "Choose TV").font(.caption.weight(.semibold)).lineLimit(1)
                Circle().fill(tv.isConnected ? Color.seen : Color.quiet.opacity(0.6)).frame(width: 7, height: 7)
            }
            .foregroundStyle(Color.ink)
            .padding(.horizontal, 12).frame(height: 38).frame(maxWidth: 170)
            .fixedSize(horizontal: true, vertical: false)
            .background(Color.card.opacity(0.85), in: .capsule)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(tv.isConnected ? "TV connected" : "TV not connected")
        .sheet(isPresented: $showsTV) { TVSheet() }
    }
}

/// The top of each tab: its name, the TV and settings.
struct TabHeader: View {
    let name: String
    var showsPower = false
    @State private var showsSettings = false

    var body: some View {
        HStack(spacing: 8) {
            Text(name).font(.wide(name == "Companion" ? .headline : .title, .heavy)).foregroundStyle(Color.ink).lineLimit(1).minimumScaleFactor(0.7)
                .accessibilityAddTraits(.isHeader)
            Spacer(minLength: 4)
            TVChip()
            if showsPower { RemoteKey(.power, size: 38) }
            Button { showsSettings = true } label: { RoundIcon(symbol: "gearshape", size: 38) }.buttonStyle(.plain).accessibilityLabel("Settings")
        }
        .padding(.horizontal)
        .sheet(isPresented: $showsSettings) { SettingsView() }
    }
}
