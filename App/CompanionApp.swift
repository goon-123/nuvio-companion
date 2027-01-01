import CompanionKit
import SwiftUI

@main
struct CompanionApp: App {
    @State private var model: AppModel
    @State private var tv: TVModel
    @State private var reminders: Reminders
    @Environment(\.scenePhase) private var scenePhase

    init() {
        let demo = ProcessInfo.processInfo.arguments.contains("-demo")
        _model = State(initialValue: AppModel(demo: demo))
        _tv = State(initialValue: TVModel(demo: demo))
        _reminders = State(initialValue: Reminders(demo: demo))
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(model)
                .environment(tv)
                .environment(reminders)
                .preferredColorScheme(.dark)
        }
        .onChange(of: scenePhase, initial: true) { _, phase in
            if phase == .background {
                tv.suspend()
                reminders.scheduleLook()
            }
            guard phase == .active else { return }
            tv.resume()
            Task {
                await model.refresh()
                await reminders.update(using: model)
            }
        }
        .backgroundTask(.appRefresh(Reminders.task)) {
            await reminders.update(using: model)
            await reminders.scheduleLook()
        }
    }
}

struct RootView: View {
    @Environment(AppModel.self) private var model
    @Environment(Reminders.self) private var reminders
    @Environment(TVModel.self) private var tv
    @Environment(\.horizontalSizeClass) private var width
    @State private var showsRemote = false

    var body: some View {
        @Bindable var model = model
        @Bindable var reminders = reminders
        TabView(selection: $model.tab) {
            HomeView().tabItem { Label("Home", systemImage: "house") }.tag(AppModel.Tab.home)
            ExploreView().tabItem { Label("Explore", systemImage: "magnifyingglass") }.tag(AppModel.Tab.explore)
            CalendarView().tabItem { Label("Calendar", systemImage: "calendar") }.tag(AppModel.Tab.calendar)
            LibraryView().tabItem { Label("Library", systemImage: "books.vertical") }.tag(AppModel.Tab.library)
            RemoteView().tabItem { Label("Remote", systemImage: "av.remote") }.tag(AppModel.Tab.remote)
        }
        .tint(Color.amber)
        .alert("Notifications are off", isPresented: Binding(get: { reminders.problem != nil }, set: { if !$0 { reminders.problem = nil } })) {
            Button("OK") {}
        } message: { Text(reminders.problem ?? "") }
        .overlay(alignment: .bottomTrailing) {
            // There's room beside the page on an iPad. The Remote tab has the big one.
            if width == .regular, model.tab != .remote { SideRemote(isOpen: $showsRemote) }
        }
        .overlay(alignment: .bottom) {
            if let activity = tv.activity {
                ActivityBanner(activity: activity).frame(maxWidth: 520).padding(.horizontal).padding(.bottom, 64)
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
        .background(Color.control, in: .rect(cornerRadius: 18))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("activity")
    }
}
