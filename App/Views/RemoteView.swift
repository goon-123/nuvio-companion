import CompanionKit
import SwiftUI

struct RemoteView: View {
    @Environment(TVModel.self) private var tv
    @State private var showsTV = false
    @State private var text = ""
    @State private var presses = 0

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 26) {
                    if !tv.isConnected {
                        Button { showsTV = true } label: { Label(tv.tv == nil ? "Choose your TV" : "TV not connected", systemImage: "tv") }
                            .buttonStyle(.borderedProminent)
                    }
                    controls.disabled(!tv.isConnected).opacity(tv.isConnected ? 1 : 0.4)
                }
                .padding()
                .frame(maxWidth: 420)
                .frame(maxWidth: .infinity)
            }
            .navigationTitle(tv.tv?.name ?? "Remote")
            .topButtons()
            .sheet(isPresented: $showsTV) { TVSheet() }
            .sensoryFeedback(.impact(weight: .light), trigger: presses)
        }
    }

    private var controls: some View {
        VStack(spacing: 26) {
            HStack {
                key(.power, "Power", "power")
                Spacer()
                key(.mute, "Mute", "speaker.slash")
            }
            VStack(spacing: 10) {
                key(.dpadUp, "Up", "chevron.up")
                HStack(spacing: 10) {
                    key(.dpadLeft, "Left", "chevron.left")
                    Button { press(.dpadCenter) } label: { Text("OK").font(.title3.bold()).frame(width: 96, height: 96).background(.tint, in: .circle) }
                        .buttonStyle(.plain)
                    key(.dpadRight, "Right", "chevron.right")
                }
                key(.dpadDown, "Down", "chevron.down")
            }
            HStack {
                key(.back, "Back", "arrow.uturn.backward")
                Spacer()
                key(.home, "Home", "house")
                Spacer()
                key(.playPause, "Play or pause", "playpause.fill")
            }
            HStack {
                key(.rewind, "Rewind", "backward.fill")
                Spacer()
                key(.volumeDown, "Volume down", "speaker.minus")
                Spacer()
                key(.volumeUp, "Volume up", "speaker.plus")
                Spacer()
                key(.fastForward, "Fast forward", "forward.fill")
            }
            HStack {
                TextField("Type on the TV", text: $text).textFieldStyle(.roundedBorder).autocorrectionDisabled().onSubmit(send)
                Button("Send", action: send).disabled(text.isEmpty)
            }
        }
    }

    private func key(_ code: KeyCode, _ name: String, _ symbol: String) -> some View {
        Button { press(code) } label: { Image(systemName: symbol).font(.title2).frame(width: 66, height: 66).background(.quaternary, in: .circle) }
            .buttonStyle(.plain)
            .buttonRepeatBehavior([.dpadUp, .dpadDown, .dpadLeft, .dpadRight, .volumeUp, .volumeDown].contains(code) ? .enabled : .disabled)
            .accessibilityLabel(name)
    }

    private func press(_ code: KeyCode) {
        presses += 1
        tv.press(code)
    }

    private func send() {
        tv.type(text)
        text = ""
    }
}
