import CompanionKit
import SwiftUI

struct RemoteView: View {
    @Environment(TVModel.self) private var tv
    @Environment(\.horizontalSizeClass) private var width

    var body: some View {
        NavigationStack {
            Group { if width == .regular { WideRemote() } else { PhoneRemote() } }
                .background(Color.page)
                .toolbar(.hidden, for: .navigationBar)
                .pages()
                .sensoryFeedback(.impact(weight: .light), trigger: tv.presses)
        }
    }
}

// MARK: The keys

/// One key of the remote.
struct RemoteKey: View {
    @Environment(TVModel.self) private var tv
    let code: KeyCode
    var width: CGFloat?
    var height: CGFloat
    var corner: CGFloat
    var fill: Color
    var showsName: Bool

    /// Round.
    init(_ code: KeyCode, size: CGFloat = 66, fill: Color = .control) { self.init(code, width: size, height: size, corner: size / 2, fill: fill) }

    /// As wide as it can be when no width is given.
    init(_ code: KeyCode, width: CGFloat? = nil, height: CGFloat, corner: CGFloat = 22, fill: Color = .control, showsName: Bool = false) {
        self.code = code
        self.width = width
        self.height = height
        self.corner = corner
        self.fill = fill
        self.showsName = showsName
    }

    var body: some View {
        Button { tv.press(code) } label: {
            HStack(spacing: 10) {
                Image(systemName: code.symbol).font(.system(size: height * 0.34, weight: .medium))
                if showsName { Text(code.name).font(.headline) }
            }
            .foregroundStyle(fill == .amber ? Color.onAmber : Color.ink)
            .frame(width: width, height: height)
            .frame(maxWidth: width == nil ? .infinity : nil)
            .background(fill, in: .rect(cornerRadius: corner))
            .contentShape(.rect(cornerRadius: corner))
        }
        .buttonStyle(.plain)
        .buttonRepeatBehavior(code.repeats ? .enabled : .disabled)
        .accessibilityLabel(code.name)
    }
}

private extension KeyCode {
    var repeats: Bool { [.dpadUp, .dpadDown, .dpadLeft, .dpadRight, .volumeUp, .volumeDown].contains(self) }

    var name: String {
        switch self {
        case .power: "Power"
        case .mute: "Mute"
        case .dpadUp: "Up"
        case .dpadDown: "Down"
        case .dpadLeft: "Left"
        case .dpadRight: "Right"
        case .dpadCenter: "OK"
        case .back: "Back"
        case .home: "TV home"
        case .playPause: "Play or pause"
        case .rewind: "Rewind"
        case .fastForward: "Fast forward"
        case .volumeUp: "Volume up"
        case .volumeDown: "Volume down"
        default: "\(self)"
        }
    }

    var symbol: String {
        switch self {
        case .power: "power"
        case .mute: "speaker.slash"
        case .dpadUp: "chevron.up"
        case .dpadDown: "chevron.down"
        case .dpadLeft: "chevron.left"
        case .dpadRight: "chevron.right"
        case .back: "arrow.uturn.backward"
        case .home: "house"
        case .playPause: "playpause.fill"
        case .rewind: "backward.fill"
        case .fastForward: "forward.fill"
        case .volumeUp: "speaker.plus"
        case .volumeDown: "speaker.minus"
        default: "circle"
        }
    }
}

/// Volume down and up in one piece.
private struct VolumeKeys: View {
    var isUpright = false
    /// The short side.
    let size: CGFloat

    var body: some View {
        let layout = isUpright ? AnyLayout(VStackLayout(spacing: 0)) : AnyLayout(HStackLayout(spacing: 0))
        layout {
            RemoteKey(isUpright ? .volumeUp : .volumeDown, size: size, fill: .clear)
            Spacer(minLength: 0)
            Text("Volume").font(.footnote.weight(.semibold)).foregroundStyle(Color.quiet).fixedSize()
            Spacer(minLength: 0)
            RemoteKey(isUpright ? .volumeDown : .volumeUp, size: size, fill: .clear)
        }
        .frame(width: isUpright ? size : nil, height: isUpright ? nil : size)
        .background(Color.control, in: .rect(cornerRadius: isUpright ? size / 2 : 22))
    }
}

/// The arrows around OK.
private struct ArrowRing: View {
    @Environment(TVModel.self) private var tv
    let size: CGFloat

    private var middle: CGFloat { size * 0.4 }
    /// How deep and how wide the part of the ring is that stands for one arrow.
    private var depth: CGFloat { size * 0.3 }
    private var breadth: CGFloat { size * 0.52 }

    var body: some View {
        ZStack {
            Circle().fill(Color.control)
            arrow(.dpadUp, width: breadth, height: depth).frame(maxHeight: .infinity, alignment: .top)
            arrow(.dpadDown, width: breadth, height: depth).frame(maxHeight: .infinity, alignment: .bottom)
            arrow(.dpadLeft, width: depth, height: breadth).frame(maxWidth: .infinity, alignment: .leading)
            arrow(.dpadRight, width: depth, height: breadth).frame(maxWidth: .infinity, alignment: .trailing)
            okKey
        }
        .frame(width: size, height: size)
    }

    private var okKey: some View {
        Button { tv.press(.dpadCenter) } label: {
            Text("OK").font(.system(size: middle * 0.25, weight: .bold).width(.expanded)).foregroundStyle(Color.onAmber)
                .frame(width: middle, height: middle).background(Color.amber, in: .circle).contentShape(.circle)
        }
        .buttonStyle(.plain)
        .padding(size * 0.02)
        .background(Color.page, in: .circle)
    }

    private func arrow(_ code: KeyCode, width: CGFloat, height: CGFloat) -> some View {
        Button { tv.press(code) } label: {
            Image(systemName: code.symbol).font(.system(size: size * 0.075, weight: .semibold)).foregroundStyle(Color.ink)
                .frame(width: width, height: height).contentShape(.rect)
        }
        .buttonStyle(.plain)
        .buttonRepeatBehavior(.enabled)
        .accessibilityLabel(code.name)
    }
}

/// Swipe to move, tap for OK. Going on without lifting the finger keeps moving.
private struct SwipePad: View {
    @Environment(TVModel.self) private var tv
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var steps = SwipeSteps()
    @GestureState private var finger: CGSize?

    var body: some View {
        pad
            .contentShape(.rect(cornerRadius: 36))
            .highPriorityGesture(swipe)
            // A swipe the system takes over never ends; the next one starts afresh.
            .onChange(of: finger == nil) { _, isUp in if isUp { steps = SwipeSteps() } }
            .accessibilityElement()
            .accessibilityLabel("Swipe pad")
            .accessibilityAddTraits(.isButton)
            .accessibilityAction { tv.press(.dpadCenter) }
            .accessibilityAction(named: "Up") { tv.press(.dpadUp) }
            .accessibilityAction(named: "Down") { tv.press(.dpadDown) }
            .accessibilityAction(named: "Left") { tv.press(.dpadLeft) }
            .accessibilityAction(named: "Right") { tv.press(.dpadRight) }
    }

    private var swipe: some Gesture {
        DragGesture(minimumDistance: 0)
            .updating($finger) { value, finger, _ in finger = value.translation }
            .onChanged { value in
                let keys = steps.move(x: Double(value.translation.width), y: Double(value.translation.height))
                for key in keys { tv.press(key) }
            }
            .onEnded { value in
                if let key = steps.end(x: Double(value.translation.width), y: Double(value.translation.height)) { tv.press(key) }
            }
    }

    private var pad: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 36).fill(Color.control)
            ZStack {
                hint("chevron.up", .top)
                hint("chevron.down", .bottom)
                hint("chevron.left", .leading)
                hint("chevron.right", .trailing)
            }
            .padding(20)
            VStack(spacing: 6) {
                dot
                Text("Swipe to move").font(.wide(.title3)).foregroundStyle(Color.ink)
                Text("Tap for OK").font(.subheadline).foregroundStyle(Color.quiet)
            }
        }
    }

    private var dot: some View {
        Circle().fill(Color.amber).frame(width: 64, height: 64).padding(.bottom, 10)
            .scaleEffect(finger == nil ? 1 : 0.85)
            .offset(x: near(finger?.width), y: near(finger?.height))
            .animation(reduceMotion ? nil : .snappy(duration: 0.15), value: finger)
    }

    private func near(_ distance: CGFloat?) -> CGFloat {
        let some: CGFloat = (distance ?? 0) * 0.3
        return min(max(some, -40), 40)
    }

    private func hint(_ symbol: String, _ edge: Alignment) -> some View {
        Image(systemName: symbol).font(.title2).foregroundStyle(Color.quiet.opacity(0.6)).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: edge)
    }
}

private struct TypeField: View {
    @Environment(TVModel.self) private var tv
    var height: CGFloat = 48
    @State private var text = ""

    var body: some View {
        HStack(spacing: 12) {
            TextField("Type on the TV", text: $text).autocorrectionDisabled().onSubmit(send)
                .padding(.horizontal, 16).frame(height: height).background(Color.card, in: .rect(cornerRadius: height * 0.28))
            Button("Send", action: send).fontWeight(.semibold).disabled(text.isEmpty)
                .padding(.horizontal, height > 50 ? 26 : 4).frame(height: height)
                .background(height > 50 ? Color.control : Color.clear, in: .rect(cornerRadius: height * 0.28))
        }
    }

    private func send() {
        guard !text.isEmpty else { return }
        tv.type(text)
        text = ""
    }
}

/// Shown while there's nothing to control.
private struct ConnectTV: View {
    @Environment(TVModel.self) private var tv
    @State private var showsTV = false

    var body: some View {
        // The sheet belongs to the outside, so it stays open when pairing is done.
        ZStack {
            if !tv.isConnected {
                Button { showsTV = true } label: { Label(tv.tv == nil ? "Choose your TV" : "TV not connected", systemImage: "tv") }
                    .buttonStyle(BigButton())
            }
        }
        .sheet(isPresented: $showsTV) { TVSheet() }
    }
}

// MARK: iPhone

private struct PhoneRemote: View {
    @Environment(TVModel.self) private var tv

    var body: some View {
        ScrollView {
            TabHeader(name: "Remote").padding(.top, 8)
            VStack(spacing: 0) {
                ConnectTV().padding(.bottom, tv.isConnected ? 0 : 26)
                controls.disabled(!tv.isConnected).opacity(tv.isConnected ? 1 : 0.4)
            }
            .padding()
            .frame(maxWidth: 420)
            .frame(maxWidth: .infinity)
        }
        .clockShade()
    }

    private var controls: some View {
        VStack(spacing: 26) {
            HStack {
                RemoteKey(.power)
                Spacer()
                RemoteKey(.mute)
            }
            VStack(spacing: 10) {
                RemoteKey(.dpadUp)
                HStack(spacing: 10) {
                    RemoteKey(.dpadLeft)
                    Button { tv.press(.dpadCenter) } label: { Text("OK").font(.wide(.title3)).foregroundStyle(Color.onAmber).frame(width: 96, height: 96).background(Color.amber, in: .circle) }
                        .buttonStyle(.plain)
                    RemoteKey(.dpadRight)
                }
                RemoteKey(.dpadDown)
            }
            HStack {
                RemoteKey(.back)
                Spacer()
                RemoteKey(.home)
                Spacer()
                RemoteKey(.playPause)
            }
            HStack {
                RemoteKey(.rewind)
                Spacer()
                RemoteKey(.volumeDown)
                Spacer()
                RemoteKey(.volumeUp)
                Spacer()
                RemoteKey(.fastForward)
            }
            TypeField()
        }
    }
}

// MARK: iPad

/// Fills the screen: what was sent to the TV and playing on one side, moving around on the other. Held upright, one
/// is above the other.
private struct WideRemote: View {
    @Environment(TVModel.self) private var tv
    @AppStorage("remoteSwipes") private var swipes = false

    var body: some View {
        GeometryReader { space in
            let isSideways = space.size.width > space.size.height
            // The keyboard, or a small window, leaves too little room: then it scrolls.
            let least: CGFloat = isSideways ? 600 : 970
            let size = CGSize(width: space.size.width, height: max(space.size.height, least))
            ScrollView {
                VStack(spacing: isSideways ? 16 : 24) {
                    TabHeader(name: "Remote", showsPower: tv.isConnected).padding(.horizontal, -16)
                    Group { if isSideways { sideways(size) } else { upright(size) } }
                    TypeField(height: 60).disabled(!tv.isConnected).opacity(tv.isConnected ? 1 : 0.4)
                }
                .padding(.horizontal, 32)
                .padding(.top, 8)
                .padding(.bottom, 20)
                .frame(height: size.height)
            }
            .scrollDisabled(space.size.height >= least)
        }
    }

    private func upright(_ size: CGSize) -> some View {
        let side: CGFloat = min(104, size.width * 0.125)
        // What's left beside the keys, and under the card.
        let across: CGFloat = size.width - 120 - 2 * side
        let down: CGFloat = size.height - 610
        let ring: CGFloat = min(across, down, 600)
        return VStack(spacing: 24) {
            VStack(spacing: 20) {
                LastSent(height: 140)
                playKeys(height: 88).controls(tv)
            }
            .padding(20)
            .background(Color.card, in: .rect(cornerRadius: 28))
            choice
            Spacer(minLength: 0)
            HStack {
                VStack(spacing: 20) {
                    RemoteKey(.back, size: side)
                    RemoteKey(.home, size: side)
                    RemoteKey(.mute, size: side)
                }
                .controls(tv)
                Spacer(minLength: 0)
                mover(width: ring, height: ring)
                Spacer(minLength: 0)
                VolumeKeys(isUpright: true, size: side).frame(height: 3 * side + 40).controls(tv)
            }
            Spacer(minLength: 0)
        }
    }

    private func sideways(_ size: CGSize) -> some View {
        let half: CGFloat = (size.width - 104) / 2
        // Under the heading and above the typing.
        let room: CGFloat = size.height - 158
        let ring: CGFloat = min(room - 150, half, 560)
        return HStack(spacing: 40) {
            VStack(spacing: 16) {
                LastSent(height: nil)
                playKeys(height: 100).controls(tv)
                HStack(spacing: 12) {
                    RemoteKey(.mute, width: half * 0.28, height: 80)
                    VolumeKeys(size: 80)
                }
                .controls(tv)
            }
            .frame(width: half)
            VStack(spacing: 0) {
                choice
                Spacer(minLength: 8)
                mover(width: swipes ? half : ring, height: ring)
                Spacer(minLength: 8)
                HStack(spacing: 16) {
                    RemoteKey(.back, height: 72, showsName: true)
                    RemoteKey(.home, height: 72, showsName: true)
                }
                .frame(maxWidth: 420)
                .controls(tv)
            }
            .frame(width: half)
        }
        .frame(maxHeight: .infinity)
    }

    private var choice: some View {
        Segments(options: [(false, "Arrows"), (true, "Swipe")], selection: $swipes).frame(width: 230)
    }

    private func mover(width: CGFloat, height: CGFloat) -> some View {
        Group { if swipes { SwipePad() } else { ArrowRing(size: height) } }
            .frame(width: width, height: height)
            .controls(tv)
            .overlay { ConnectTV() }
    }

    private func playKeys(height: CGFloat) -> some View {
        HStack(spacing: 12) {
            RemoteKey(.rewind, height: height)
            RemoteKey(.playPause, height: height, fill: .amber)
            RemoteKey(.fastForward, height: height)
        }
    }
}

private extension View {
    func controls(_ tv: TVModel) -> some View { disabled(!tv.isConnected).opacity(tv.isConnected ? 1 : 0.4) }
}

/// What this app last opened on the TV. What's playing right now isn't known. With a height it's a row with the
/// poster, without one it's a picture that fills the space.
private struct LastSent: View {
    @Environment(AppModel.self) private var model
    let height: CGFloat?

    var body: some View {
        if let last = model.played.first {
            NavigationLink(value: last.title) {
                if let height {
                    HStack(spacing: 20) {
                        WebImage(url: last.title.anyPoster, name: last.title.name).frame(width: height * 2 / 3, height: height).clipShape(.rect(cornerRadius: 12))
                        LastSentText(last: last)
                        Spacer(minLength: 0)
                    }
                    .contentShape(.rect)
                } else {
                    Color.card
                        .overlay { WebImage(url: last.title.anyBackground) }
                        .overlay { LinearGradient(colors: [.page.opacity(0), .page.opacity(0.9)], startPoint: .init(x: 0.5, y: 0.3), endPoint: .bottom) }
                        .overlay(alignment: .bottomLeading) { LastSentText(last: last).padding(20) }
                        .clipShape(.rect(cornerRadius: 26))
                        .contentShape(.rect)
                }
            }
            .buttonStyle(.plain)
        } else {
            VStack(spacing: 8) {
                Image(systemName: "play.tv").font(.largeTitle).foregroundStyle(Color.amber)
                Text("Nothing sent yet").font(.wide(.title3)).foregroundStyle(Color.ink)
                Text("What you play on the TV from this app shows up here.").font(.subheadline).foregroundStyle(Color.quiet).multilineTextAlignment(.center)
            }
            .padding(.horizontal)
            .frame(maxWidth: .infinity, maxHeight: height ?? .infinity)
            .background(height == nil ? Color.card : Color.clear, in: .rect(cornerRadius: 26))
        }
    }
}

private struct LastSentText: View {
    let last: AppModel.Played
    var isSmall = false

    var body: some View {
        VStack(alignment: .leading, spacing: isSmall ? 2 : 5) {
            Text("Last sent to your TV").font((isSmall ? Font.caption2 : .subheadline).weight(.semibold)).foregroundStyle(Color.amber)
            Text(last.title.name).font(isSmall ? .headline : .wide(.title2)).foregroundStyle(Color.ink).lineLimit(isSmall ? 1 : 2).multilineTextAlignment(.leading)
            if let note = last.episode.map({ [$0.code, $0.name].compactMap { $0 }.joined(separator: " · ") }) ?? last.title.year {
                Text(note).font(isSmall ? .caption : .body).foregroundStyle(Color.quiet).lineLimit(1)
            }
        }
    }
}

/// On an iPad, a remote that slides in beside whatever page is open.
struct SideRemote: View {
    @Environment(AppModel.self) private var model
    @Environment(TVModel.self) private var tv
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Binding var isOpen: Bool

    var body: some View {
        GeometryReader { space in
            ZStack(alignment: .bottomTrailing) {
                Color.clear.allowsHitTesting(false)
                if isOpen {
                    panel(height: min(space.size.height - 24, 800))
                        .transition(reduceMotion ? .opacity : .move(edge: .trailing).combined(with: .opacity))
                } else {
                    Button { isOpen = true } label: {
                        RoundIcon(symbol: "av.remote", look: .amber, size: 60).shadow(color: .black.opacity(0.5), radius: 10, y: 4)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Open the remote")
                    .padding(24)
                    .transition(.opacity)
                }
            }
            .animation(.snappy, value: isOpen)
        }
        .sensoryFeedback(.impact(weight: .light), trigger: tv.presses)
    }

    private func panel(height: CGFloat) -> some View {
        // Everything but the arrows comes to about this much.
        let ring: CGFloat = min(300, max(height - 470, 180))
        return VStack(spacing: 0) {
            HStack {
                TVChip()
                Spacer()
                Button { isOpen = false } label: { RoundIcon(symbol: "xmark") }.buttonStyle(.plain).accessibilityLabel("Close the remote")
            }
            Spacer(minLength: 10)
            if let last = model.played.first {
                HStack(spacing: 12) {
                    WebImage(url: last.title.anyPoster).frame(width: 46, height: 69).clipShape(.rect(cornerRadius: 8))
                    LastSentText(last: last, isSmall: true)
                    Spacer(minLength: 0)
                }
                .accessibilityElement(children: .combine)
                Spacer(minLength: 10)
            }
            ArrowRing(size: ring).controls(tv).overlay { ConnectTV() }
            Spacer(minLength: 10)
            VStack(spacing: 12) {
                HStack(spacing: 12) { RemoteKey(.back, height: 64); RemoteKey(.home, height: 64); RemoteKey(.mute, height: 64) }
                HStack(spacing: 12) { RemoteKey(.rewind, height: 72); RemoteKey(.playPause, height: 72, fill: .amber); RemoteKey(.fastForward, height: 72) }
                VolumeKeys(size: 64)
            }
            .controls(tv)
        }
        .padding(18)
        .frame(width: 336, height: height)
        .background { RoundedRectangle(cornerRadius: 32).fill(Color.card).shadow(color: .black.opacity(0.55), radius: 30) }
        .overlay { RoundedRectangle(cornerRadius: 32).strokeBorder(Color.control, lineWidth: 1).allowsHitTesting(false) }
        .contentShape(.rect(cornerRadius: 32))
        .padding(12)
    }
}
