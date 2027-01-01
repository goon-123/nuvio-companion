import BackgroundTasks
import CompanionKit
import Foundation
import Observation
import UserNotifications

/// Notifications for movies: the day one opens in theaters, or the day it can be watched at home.
@MainActor @Observable
final class Reminders {
    enum Kind: String, Codable { case theaters, home }

    struct Item: Codable, Identifiable, Hashable {
        var title: Title
        var kind: Kind
        /// Nothing until someone announces it.
        var day: Day?
        var id: String { "\(kind.rawValue)|\(title.id)" }
    }

    static let task = "com.nuviocompanion.dates"
    private(set) var items: [Item]
    var problem: String?
    private let disk: DiskStore
    private let isDemo: Bool

    init(demo: Bool = false) {
        isDemo = demo
        disk = DiskStore(name: demo ? "Demo" : "Companion")
        items = demo ? [] : disk.read("reminders", as: [Item].self) ?? []
    }

    func has(_ title: Title, _ kind: Kind) -> Bool { items.contains { $0.kind == kind && $0.title.isSame(as: title) } }

    func toggle(_ title: Title, _ kind: Kind, day: Day?) async {
        if let index = items.firstIndex(where: { $0.kind == kind && $0.title.isSame(as: title) }) {
            remove(items[index])
        } else {
            if !isDemo {
                let allowed = (try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound])) ?? false
                guard allowed else {
                    problem = "Reminders need notifications. Turn them on for Companion in the iPhone's Settings."
                    return
                }
            }
            let item = Item(title: title, kind: kind, day: day)
            items.append(item)
            schedule(item)
        }
        save()
    }

    /// Looks for dates that were announced or moved, and drops reminders that have passed.
    func update(using model: AppModel) async {
        guard !isDemo else { return }
        for item in items {
            if let day = item.day, day < .today {
                remove(item)
                continue
            }
            guard let dates = await model.facts(of: item.title, fresh: true)?.dates else { continue }
            let day = item.kind == .theaters ? dates.theaters : dates.atHome
            guard let day, day != item.day, let index = items.firstIndex(where: { $0.id == item.id }) else { continue }
            items[index].day = day
            schedule(items[index])
        }
        save()
    }

    private func remove(_ item: Item) {
        items.removeAll { $0.id == item.id }
        UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: [item.id])
    }

    private func schedule(_ item: Item) {
        guard !isDemo, let day = item.day else { return }
        let content = UNMutableNotificationContent()
        content.title = item.title.name
        content.body = item.kind == .theaters ? "Opens in theaters today." : "You can watch it at home now."
        content.sound = .default
        let morning = day.date(hour: 10)
        let trigger: UNNotificationTrigger = morning > Date()
            ? UNCalendarNotificationTrigger(dateMatching: Calendar.current.dateComponents([.year, .month, .day, .hour], from: morning), repeats: false)
            : UNTimeIntervalNotificationTrigger(timeInterval: 5, repeats: false)
        UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: item.id, content: content, trigger: trigger))
    }

    private func save() { if !isDemo { disk.write("reminders", items) } }

    /// Lets iOS wake the app now and then to look for new dates.
    func scheduleLook() {
        guard !isDemo, !items.isEmpty else { return }
        let request = BGAppRefreshTaskRequest(identifier: Self.task)
        request.earliestBeginDate = Date().addingTimeInterval(8 * 3600)
        try? BGTaskScheduler.shared.submit(request)
    }
}
