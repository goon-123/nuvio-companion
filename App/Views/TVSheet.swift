import CompanionKit
import SwiftUI

/// Choosing the TV and pairing with it.
struct TVSheet: View {
    @Environment(TVModel.self) private var tv
    @Environment(\.dismiss) private var dismiss
    @State private var address = ""
    @State private var code = ""
    @State private var problem: String?
    @State private var isChecking = false

    var body: some View {
        NavigationStack {
            Form {
                if let saved = tv.tv {
                    Section(saved.name) {
                        status
                        Button("Forget this TV", role: .destructive) { tv.forget() }
                    }
                }
                Section {
                    ForEach(tv.found) { found in
                        Button(found.name) { Task { await tv.choose(found) } }
                    }
                    if tv.found.isEmpty { HStack(spacing: 10) { ProgressView(); Text("Looking on your Wi-Fi…").foregroundStyle(.secondary) } }
                } header: { Text(tv.tv == nil ? "Choose your TV" : "Other TVs") } footer: {
                    Text("The TV has to be on, and on the same Wi-Fi as this phone. If iOS asks to find devices on your network, choose Allow.")
                }
                Section {
                    TextField("192.168.1.20", text: $address).keyboardType(.decimalPad)
                    Button("Use this address") { tv.choose(name: "TV", host: address) }
                        .disabled(address.wholeMatch(of: /\d{1,3}(\.\d{1,3}){3}/) == nil)
                } header: { Text("Not listed?") } footer: { Text("On the TV: Settings, Network & Internet, then your Wi-Fi's name.") }
            }
            .navigationTitle("TV")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { Button("Done") { dismiss() } }
            .onAppear { tv.startLooking() }
            .onDisappear { tv.cancelPairing() }
        }
    }

    @ViewBuilder private var status: some View {
        switch tv.phase {
        case .none: EmptyView()
        case .connecting, .askingForCode: HStack(spacing: 10) { ProgressView(); Text("Connecting…") }
        case .connected: Label("Connected", systemImage: "checkmark.circle.fill").foregroundStyle(.green)
        case .needsPairing:
            Text("Pair once so the TV knows this phone.")
            Button("Show a code on the TV") {
                code = ""
                problem = nil
                Task { await tv.startPairing() }
            }
        case .awaitingCode:
            TextField("The 6 characters on the TV", text: $code).textInputAutocapitalization(.characters).autocorrectionDisabled()
            Button("Pair") {
                isChecking = true
                Task {
                    problem = await tv.finishPairing(code: code.trimmingCharacters(in: .whitespaces))
                    isChecking = false
                }
            }
            .disabled(isChecking || code.trimmingCharacters(in: .whitespaces).count != 6)
        case .offline(let reason):
            Text(reason).foregroundStyle(.secondary)
            Button("Try again") { tv.connect() }
        }
        if let problem { Text(problem).font(.footnote).foregroundStyle(.orange) }
    }
}
