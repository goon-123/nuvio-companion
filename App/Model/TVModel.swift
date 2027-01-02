import CompanionKit
import Foundation
import Observation
import UIKit

/// The TV: finding it, pairing with it, controlling it, and opening titles on it.
@MainActor @Observable
final class TVModel {
    enum Phase: Equatable { case none, connecting, connected, needsPairing, askingForCode, awaitingCode, offline(String) }
    enum Debugging: Equatable { case off, checking, asking, ready, failed(String) }
    enum Activity: Equatable { case working(String), done(String), failed(String) }

    struct SavedTV: Codable, Equatable { var name: String; var host: String }

    let isDemo: Bool
    private(set) var tv: SavedTV?
    private(set) var phase: Phase = .none
    private(set) var found: [TVDiscovery.Found] = []
    private(set) var debugging: Debugging = .off
    var activity: Activity?
    /// Set while the app waits to press Play, so it can be stopped.
    private(set) var isWaitingToPressPlay = false

    var useDebugging: Bool { didSet { UserDefaults.standard.set(useDebugging, forKey: "useDebugging") } }
    var pressPlay: Bool { didSet { UserDefaults.standard.set(pressPlay, forKey: "pressPlay") } }
    var playDelay: Int { didSet { UserDefaults.standard.set(playDelay, forKey: "playDelay") } }

    @ObservationIgnored private var remote: RemoteSession?
    @ObservationIgnored private var pairing: PairingSession?
    @ObservationIgnored private let discovery = TVDiscovery()
    @ObservationIgnored private var connecting: Task<Void, Never>?
    @ObservationIgnored private var playing: Task<Void, Never>?
    @ObservationIgnored private var isOn = true
    @ObservationIgnored private var retries = 0

    init(demo: Bool = false) {
        isDemo = demo
        let saved = UserDefaults.standard
        useDebugging = demo || saved.bool(forKey: "useDebugging")
        pressPlay = saved.object(forKey: "pressPlay") as? Bool ?? true
        playDelay = saved.object(forKey: "playDelay") as? Int ?? 5
        if demo {
            tv = SavedTV(name: "Living Room TV", host: "192.168.1.20")
            phase = .connected
            debugging = .ready
        } else {
            tv = saved.data(forKey: "tv").flatMap { try? JSONDecoder().decode(SavedTV.self, from: $0) }
            discovery.onChange = { [weak self] found in Task { @MainActor in self?.didFind(found) } }
        }
    }

    var isConnected: Bool { phase == .connected }

    // MARK: Finding and connecting

    func startLooking() { if !isDemo { discovery.start() } }

    private func didFind(_ found: [TVDiscovery.Found]) {
        self.found = found
        // The router can give the TV a new address; its name stays.
        if case .offline = phase, let tv, let same = found.first(where: { $0.name == tv.name }) {
            Task {
                guard let host = await TVDiscovery.resolveHost(same.endpoint), host != self.tv?.host else { return }
                save(SavedTV(name: tv.name, host: host))
                connect()
            }
        }
    }

    func choose(_ found: TVDiscovery.Found) async {
        phase = .connecting
        guard let host = await TVDiscovery.resolveHost(found.endpoint) else {
            phase = .offline("\(found.name) didn't answer. Make sure it's on.")
            return
        }
        choose(name: found.name, host: host)
    }

    func choose(name: String, host: String) {
        debugging = .off
        useDebugging = false
        save(SavedTV(name: name, host: host))
        connect()
    }

    private func save(_ tv: SavedTV) {
        self.tv = tv
        UserDefaults.standard.set(try? JSONEncoder().encode(tv), forKey: "tv")
    }

    func forget() {
        disconnect()
        tv = nil
        phase = .none
        debugging = .off
        useDebugging = false
        UserDefaults.standard.removeObject(forKey: "tv")
    }

    func disconnect() {
        connecting?.cancel()
        connecting = nil
        remote?.disconnect()
        remote = nil
    }

    /// Coming back to the app: iOS ends connections while it's away.
    func resume() {
        guard !isDemo, tv != nil else { return }
        switch phase {
        case .connected, .askingForCode, .awaitingCode, .needsPairing: return
        case .connecting where connecting != nil: return
        default: connect()
        }
    }

    /// Leaving the app. iOS ends the connection without telling anyone, and a key pressed into it later would be lost.
    func suspend() {
        guard !isDemo, playing == nil, phase == .connected || phase == .connecting else { return }
        disconnect()
        phase = .none
    }

    func connect() {
        guard !isDemo, let host = tv?.host else { return }
        disconnect()
        phase = .connecting
        connecting = Task {
            do {
                let session = RemoteSession(host: host, identity: try ClientIdentity.loadOrCreate())
                session.onEvent = { [weak self] event in Task { @MainActor in self?.handle(event, from: session) } }
                remote = session
                try await session.connect()
                guard !Task.isCancelled else { return }
                phase = .connected
                retries = 0
            } catch {
                guard !Task.isCancelled else { return }
                remote = nil
                let reason = error.localizedDescription
                // A TV that doesn't know this phone turns its certificate down.
                if reason.contains("certificate") || reason.contains("not paired") {
                    phase = .needsPairing
                } else {
                    goOffline("Can't reach \(tv?.name ?? "the TV"). Make sure it's on and on the same Wi-Fi.")
                }
            }
            connecting = nil
        }
    }

    private func goOffline(_ reason: String) {
        phase = .offline(reason)
        retries += 1
        guard retries <= 5 else { return }
        Task {
            try? await Task.sleep(for: .seconds(min(2 * retries, 10)))
            if case .offline = phase { connect() }
        }
    }

    private func handle(_ event: RemoteEvent, from session: RemoteSession) {
        guard session === remote else { return }
        switch event {
        case .poweredOn(let on): isOn = on
        case .disconnected where phase == .connected:
            remote = nil
            goOffline("The TV closed the connection.")
        default: break
        }
    }

    // MARK: Pairing

    func startPairing() async {
        guard let host = tv?.host else { return }
        disconnect()
        phase = .askingForCode
        do {
            let session = PairingSession(host: host, identity: try ClientIdentity.loadOrCreate())
            pairing = session
            try await session.start()
            phase = .awaitingCode
        } catch {
            pairing = nil
            phase = .offline("The TV didn't show a code: \(error.localizedDescription)")
        }
    }

    /// Returns what went wrong, if anything.
    func finishPairing(code: String) async -> String? {
        guard let pairing else { return nil }
        defer { self.pairing = nil }
        do {
            try await pairing.finish(code: code)
            retries = 0
            connect()
            return nil
        } catch {
            pairing.cancel()
            phase = .needsPairing
            return "That code didn't match. Ask for a new one and try again."
        }
    }

    func cancelPairing() {
        pairing?.cancel()
        pairing = nil
        if phase == .awaitingCode || phase == .askingForCode { phase = .needsPairing }
    }

    // MARK: USB debugging

    private func debugConnection(wait: Int) async throws -> AdbConnection {
        guard let host = tv?.host else { throw ServiceError("Choose a TV first.") }
        let stream: NetworkAdbStream
        do { stream = try await NetworkAdbStream.connect(host: host, timeout: 3) } catch {
            throw ServiceError("USB debugging isn't on, or the TV is off. It's in the TV's Developer options.")
        }
        let stored: Data
        if let known = Keychain.read("adb") { stored = known } else {
            stored = try SecurityAdbKey.generate()
            Keychain.write("adb", stored)
        }
        // Closing it is what ends a wait for someone to choose Allow.
        let limit = Task {
            try await Task.sleep(for: .seconds(wait))
            stream.close()
        }
        defer { limit.cancel() }
        do {
            return try await AdbConnection.open(stream, key: SecurityAdbKey(stored: stored)) {
                Task { @MainActor in if self.debugging == .checking { self.debugging = .asking } }
            }
        } catch {
            stream.close()
            throw error is AdbError && error as? AdbError != .closed ? error : AdbError.notAllowed
        }
    }

    func checkDebugging() async {
        if isDemo { return }
        debugging = .checking
        do {
            let connection = try await debugConnection(wait: 60)
            defer { connection.close() }
            guard Nuvio.component(in: try await connection.shell(Nuvio.findCommand)) != nil else {
                debugging = .failed("Connected, but Nuvio isn't installed on this TV.")
                return
            }
            debugging = .ready
            useDebugging = true
        } catch {
            debugging = .failed(error.localizedDescription)
            useDebugging = false
        }
    }

    // MARK: Playing

    func play(_ title: Title, episode: Episode?, recordIn model: AppModel) {
        // Over pairing Nuvio picks the episode, so which one it was isn't known.
        if tv != nil { model.remember(title, episode: useDebugging ? episode : nil) }
        send(.play(episode), of: title)
    }

    /// Opens the title's page in Nuvio, without playing anything.
    func showPage(of title: Title) { send(.page, of: title) }

    /// Plays the title's trailer in Nuvio.
    func playTrailer(of title: Title) { send(.trailer, of: title) }

    /// Plays this trailer in the TV's YouTube app.
    func playInYouTube(_ trailer: Trailer, of title: Title) { send(.youTube(trailer), of: title) }

    private enum Request { case play(Episode?), page, trailer, youTube(Trailer) }

    private func send(_ request: Request, of title: Title) {
        playing?.cancel()
        // Asks iOS for the few seconds this takes, in case the phone is locked right after.
        let extra = UIApplication.shared.beginBackgroundTask()
        playing = Task {
            await open(title, request)
            if !Task.isCancelled {
                // Lets the last key get out before the connection can close.
                try? await Task.sleep(for: .milliseconds(500))
                playing = nil
                if UIApplication.shared.applicationState == .background { suspend() }
            }
            UIApplication.shared.endBackgroundTask(extra)
        }
    }

    func stopWaiting() {
        playing?.cancel()
        playing = nil
        isWaitingToPressPlay = false
        activity = nil
    }

    private func open(_ title: Title, _ request: Request) async {
        let name: String, done: String
        switch request {
        case .play(let episode):
            name = title.name + (episode.map { " \($0.code)" } ?? "")
            done = "\(name) is open in Nuvio"
        case .page:
            name = "\(title.name)'s page"
            done = "\(name) is open in Nuvio"
        case .trailer:
            name = "\(title.name)'s trailer"
            done = "\(name) is on in Nuvio"
        case .youTube:
            name = "\(title.name)'s trailer"
            done = "\(name) is on in YouTube"
        }
        guard let tv else {
            activity = .failed("Choose your TV first.")
            return
        }
        if case .trailer = request, useDebugging {
            activity = .working("Opening \(title.name) in Nuvio, then pressing Play trailer once it's there…")
        } else {
            activity = .working("Opening \(name) on \(tv.name)…")
        }
        if isDemo {
            try? await Task.sleep(for: .seconds(1))
            finish(done)
            return
        }
        if useDebugging {
            do {
                let connection = try await debugConnection(wait: 8)
                defer { connection.close() }
                switch request {
                case .play(let episode): try await connection.play(title, episode: episode)
                case .page: try await connection.showPage(of: title)
                case .trailer: try await connection.playTrailer(of: title)
                case .youTube(let trailer): try await connection.play(trailer)
                }
                finish(done)
                return
            } catch AdbError.refused(let reason) {
                activity = .failed(reason)
                return
            } catch {
                guard !Task.isCancelled else { return }
                // Pairing can still open the title's page.
                guard isConnected else {
                    activity = .failed(error.localizedDescription)
                    return
                }
            }
        }
        var target = Nuvio.link(for: title)
        if case .youTube(let trailer) = request { target = trailer.link }
        guard let link = target else {
            activity = .failed("Nuvio can't open this title: it has no IMDb or TMDB id.")
            return
        }
        guard await waitForConnection(), let remote else {
            guard !Task.isCancelled else { return }
            activity = .failed(phase == .needsPairing ? "Pair with \(tv.name) first." : "Can't reach \(tv.name). Make sure it's on.")
            return
        }
        if !isOn {
            remote.sendKey(.power)
            try? await Task.sleep(for: .seconds(4))
        }
        guard !Task.isCancelled else { return }
        remote.launch(appLink: link)
        if case .trailer = request {
            // Plain remote keys can't see which button is selected, so pressing one could do anything.
            activity = .failed(useDebugging ? "USB debugging didn't answer, so only Nuvio's page is open. Choose Play trailer there."
                : "Nuvio's page is open. Choose Play trailer there. To have it pressed for you, turn on USB debugging in this app's settings.")
            return
        }
        guard pressPlay, case .play = request else {
            finish(done)
            return
        }
        activity = .working("Nuvio is opening \(title.name). Pressing Play in a moment…")
        isWaitingToPressPlay = true
        try? await Task.sleep(for: .seconds(playDelay))
        isWaitingToPressPlay = false
        guard !Task.isCancelled else { return }
        self.remote?.sendKey(.dpadCenter)
        finish("Pressed Play on \(title.name)")
    }

    private func finish(_ message: String) {
        let done = Activity.done(message)
        activity = done
        Task {
            try? await Task.sleep(for: .seconds(4))
            if activity == done { activity = nil }
        }
    }

    private func waitForConnection() async -> Bool {
        resume()
        for _ in 0..<80 where phase == .connecting || !isConnected {
            if phase == .needsPairing || Task.isCancelled { return false }
            try? await Task.sleep(for: .milliseconds(100))
        }
        return isConnected
    }

    // MARK: Remote

    /// Counts the keys pressed by hand, each of which is felt.
    private(set) var presses = 0

    func press(_ key: KeyCode, _ direction: KeyDirection = .short) {
        presses += 1
        remote?.sendKey(key, direction: direction)
    }
    func type(_ text: String) { remote?.type(text) }
}
