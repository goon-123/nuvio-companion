import CompanionKit
import SwiftUI

struct SettingsView: View {
    @Environment(AppModel.self) private var model
    @Environment(TVModel.self) private var tv
    @Environment(\.dismiss) private var dismiss
    @State private var showsSimkl = false
    @State private var showsTV = false

    var body: some View {
        @Bindable var tv = tv
        NavigationStack {
            Form {
                Section("Simkl") {
                    if model.isConnected {
                        Label("Connected", systemImage: "checkmark.circle.fill").foregroundStyle(.green)
                        LabeledContent("Titles", value: "\(model.library.items.count)")
                        Button("Disconnect", role: .destructive) { Task { await model.signOut() } }
                    } else {
                        Button("Connect Simkl") { showsSimkl = true }
                    }
                }
                Section {
                    LabeledContent("Library Source", value: "Simkl")
                    LabeledContent("Watch Progress", value: "Simkl")
                } header: { Text("Same library in Nuvio") } footer: {
                    Text("On the TV, open Nuvio's Settings, Tracking, Sources, and choose these two. Then what you mark here shows up in Nuvio, and what you watch in Nuvio shows up here. Titles saved only in Nuvio's own library don't.")
                }
                Section("TV") {
                    Button { showsTV = true } label: { LabeledContent("Your TV", value: tv.tv?.name ?? "None") }
                }
                Section {
                    Toggle("Press Play for me", isOn: $tv.pressPlay)
                    if tv.pressPlay { Stepper("After \(tv.playDelay) seconds", value: $tv.playDelay, in: 2...20) }
                } header: { Text("Playing over pairing") } footer: {
                    Text("Nuvio opens the title's page, then this app presses OK on its Play button. If it presses too early on your TV, give it more seconds.\n\nIf Nuvio asks who's watching, turn on Remember Last Profile in its advanced settings. Otherwise OK picks the profile and nothing plays.")
                }
                Section {
                    switch tv.debugging {
                    case .checking: HStack(spacing: 10) { ProgressView(); Text("Connecting…") }
                    case .asking: Label("Choose Always allow on the TV", systemImage: "tv")
                    case .failed(let reason): Text(reason).foregroundStyle(.orange)
                    case .off, .ready: EmptyView()
                    }
                    if tv.useDebugging {
                        Label("On", systemImage: "checkmark.circle.fill").foregroundStyle(.green)
                        Button("Turn off", role: .destructive) { tv.useDebugging = false }
                    } else {
                        Button("Connect") { Task { await tv.checkDebugging() } }.disabled(tv.tv == nil || tv.debugging == .checking || tv.debugging == .asking)
                    }
                } header: { Text("USB debugging") } footer: {
                    Text("Goes straight to the exact episode's streams. On the TV: Settings, System, About, press OK on “Android TV OS build” seven times. Then System, Developer options, turn on USB debugging.\n\nTo start by itself, choose the first stream in Nuvio's playback settings: Stream selection in Essential mode, Auto Stream Selection in Advanced.\n\nAny device on your Wi-Fi can ask the TV for this access, so only allow ones you know.")
                }
                Section { } footer: { Text("Companion \(Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "") (\(Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "")). Not made by Nuvio or Simkl. Catalog data from Simkl and Cinemeta.") }
            }
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { Button("Done") { dismiss() } }
            .sheet(isPresented: $showsSimkl) { SimklSheet() }
            .sheet(isPresented: $showsTV) { TVSheet() }
        }
    }
}

/// Signing in to Simkl with a code.
struct SimklSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    @State private var draft = ""
    @State private var code: SimklCode?
    @State private var isWorking = false
    @State private var problem: String?

    var body: some View {
        NavigationStack {
            Form {
                if let code {
                    Section {
                        Text(code.code).font(.system(.largeTitle, design: .monospaced).bold()).frame(maxWidth: .infinity).textSelection(.enabled)
                        Button("Copy the code and open Simkl") {
                            UIPasteboard.general.string = code.code
                            openURL(code.page)
                        }
                        HStack(spacing: 10) { ProgressView(); Text("Waiting for you to approve it…").foregroundStyle(.secondary) }
                    } footer: { Text("Approve it on Simkl, entering the code if it asks, then come back here.") }
                } else {
                    Section {
                        TextField("Client ID", text: $draft).font(.system(.body, design: .monospaced)).textInputAutocapitalization(.never).autocorrectionDisabled()
                        Button(isWorking ? "Connecting…" : "Connect") { Task { await start() } }
                            .disabled(isWorking || draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    } header: { Text("Your Simkl Client ID") } footer: {
                        Text("Free, and needed once. Make an app in Simkl's developer settings with any name. When it asks for the kind, choose “TV, devices & command line”. Then copy its Client ID. This app never needs the Client Secret.")
                    }
                    Section { Link("Open Simkl's developer settings", destination: URL(string: "https://simkl.com/settings/developer/")!) }
                }
                if let problem { Section { Text(problem).foregroundStyle(.orange) } }
            }
            .navigationTitle("Connect Simkl")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { Button("Cancel") { dismiss() } }
            .onAppear { draft = model.clientID }
            .task(id: code?.code) { await wait() }
        }
    }

    private func start() async {
        isWorking = true
        defer { isWorking = false }
        problem = nil
        model.clientID = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        await model.simkl.use(clientID: model.clientID)
        do { code = try await model.simkl.startSignIn() } catch { problem = error.localizedDescription }
    }

    private func wait() async {
        guard let code else { return }
        while !Task.isCancelled {
            try? await Task.sleep(for: .seconds(code.interval))
            guard !Task.isCancelled else { return }
            do {
                guard try await model.simkl.checkSignIn(code) else { continue }
                dismiss()
                // Its own task: closing this sheet ends this one.
                Task { await model.didSignIn() }
                return
            } catch let error as SimklError {
                if case .server = error { continue }
                problem = error.localizedDescription
                self.code = nil
                return
            } catch {
                // Safari was in front, or the connection dropped for a moment: keep asking.
            }
        }
    }
}
