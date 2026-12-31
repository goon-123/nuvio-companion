import CompanionKit
import SwiftUI

@main
struct CompanionApp: App {
    @State private var model: AppModel
    @State private var tv: TVModel
    @Environment(\.scenePhase) private var scenePhase

    init() {
        let demo = ProcessInfo.processInfo.arguments.contains("-demo")
        _model = State(initialValue: AppModel(demo: demo))
        _tv = State(initialValue: TVModel(demo: demo))
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(model)
                .environment(tv)
                .preferredColorScheme(.dark)
        }
        .onChange(of: scenePhase, initial: true) { _, phase in
            if phase == .background { tv.suspend() }
            guard phase == .active else { return }
            tv.resume()
            Task { await model.refresh() }
        }
    }
}

struct RootView: View {
    @Environment(TVModel.self) private var tv

    var body: some View {
        TabView {
            HomeView().tabItem { Label("Home", systemImage: "house") }
            SearchView().tabItem { Label("Search", systemImage: "magnifyingglass") }
            LibraryView().tabItem { Label("Library", systemImage: "books.vertical") }
            RemoteView().tabItem { Label("Remote", systemImage: "av.remote") }
        }
        .overlay(alignment: .bottom) {
            if let activity = tv.activity {
                ActivityBanner(activity: activity).padding(.horizontal).padding(.bottom, 64)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .animation(.snappy, value: tv.activity)
    }
}

/// What's happening on the TV after pressing Play.
struct ActivityBanner: View {
    @Environment(TVModel.self) private var tv
    let activity: TVModel.Activity

    var body: some View {
        HStack(spacing: 12) {
            switch activity {
            case .working(let text):
                ProgressView()
                Text(text)
            case .done(let text):
                Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
                Text(text)
            case .failed(let text):
                Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                Text(text)
            }
            Spacer(minLength: 0)
            if tv.isWaitingToPressPlay {
                Button("Don't press") { tv.stopWaiting() }.buttonStyle(.bordered)
            } else if case .failed = activity {
                Button("Close", systemImage: "xmark") { tv.activity = nil }.labelStyle(.iconOnly)
            }
        }
        .font(.subheadline)
        .padding()
        .background(.regularMaterial, in: .rect(cornerRadius: 18))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("activity")
    }
}
