import SwiftUI
import UserNotifications
import BackgroundTasks

/// iPhone notifications, all made on the phone (the free signing has no push).
/// Gallery reminders are planned weeks ahead, so they arrive even without the server.
/// Trouble alerts need iOS to wake the app in the background, so they can be late.
enum Reminders {
    static let task = "com.example.pocketdash.refresh"
    static let hour = 17
    private static var center: UNUserNotificationCenter { .current() }

    static func setUp() {
        let extend = UNNotificationAction(identifier: "extend30", title: "Extend 30 days", options: [.authenticationRequired])
        let restart = UNNotificationAction(identifier: "restart", title: "Restart it", options: [.authenticationRequired])
        center.setNotificationCategories([
            UNNotificationCategory(identifier: "app", actions: [restart], intentIdentifiers: []),
            UNNotificationCategory(identifier: "gallery", actions: [extend], intentIdentifiers: []),
        ])
    }

    static func ask() async { _ = try? await center.requestAuthorization(options: [.alert, .sound, .badge]) }

    static func allowed() async -> Bool { await center.notificationSettings().authorizationStatus == .authorized }

    /// Replans every gallery reminder from the latest data: 7 days and 1 day before, at 17:00.
    /// Galleries closing on the same day share one notification.
    static func plan(_ data: J, hidden: Set<String>) async {
        guard data["galleries"]["ok"].b else { return }
        let items = data["galleries"]["schedule"].list.filter { !hidden.contains("expiry:\($0.galleryID):\($0["date"].s ?? "")") }
        var wanted: [UNNotificationRequest] = []
        for (until, group) in Dictionary(grouping: items, by: { $0["until"].s ?? "" }) {
            guard let close = Extend.day.date(from: until) else { continue }
            for before in [7, 1] {
                guard let d = Calendar.current.date(byAdding: .day, value: -before, to: close),
                      let at = Calendar.current.date(bySettingHour: hour, minute: 0, second: 0, of: d), at > .now else { continue }
                wanted.append(UNNotificationRequest(
                    identifier: "gallery:\(until):\(before)", content: content(group, until: until, close: close, before: before),
                    trigger: UNCalendarNotificationTrigger(
                        dateMatching: Calendar.current.dateComponents([.year, .month, .day, .hour, .minute], from: at), repeats: false)))
            }
        }
        let ids = Set(wanted.map(\.identifier))
        let stale = await center.pendingNotificationRequests().map(\.identifier).filter { $0.hasPrefix("gallery:") && !ids.contains($0) }
        center.removePendingNotificationRequests(withIdentifiers: stale)
        for r in wanted { try? await center.add(r) }
        if ProcessInfo.processInfo.arguments.contains("-printReminders") {
            for r in await center.pendingNotificationRequests() {
                print("REMINDER", (r.trigger as? UNCalendarNotificationTrigger)?.nextTriggerDate()?.formatted(date: .abbreviated, time: .shortened) ?? "-", "|", r.content.title, "|", r.content.body)
            }
        }
    }

    static func content(_ group: [J], until: String, close: Date, before: Int) -> UNMutableNotificationContent {
        let c = UNMutableNotificationContent()
        let names = group.map(\.name), when = before == 1 ? "tomorrow" : "in \(before) days"
        c.title = group.count == 1 ? "\(names[0]) closes \(when)" : "\(group.count) galleries close \(when)"
        c.body = group.count == 1 ? "The client's link stops working on \(Extend.short(close)). Hold to extend it."
                                  : "\(names.formatted(.list(type: .and).locale(Fmt.en))). Hold to extend them all."
        c.sound = .default
        c.categoryIdentifier = "gallery"
        c.threadIdentifier = "galleries"
        c.userInfo = ["ids": group.map(\.galleryID), "until": until, "tab": "notifications"]
        return c
    }

    /// "Extend 30 days" pressed on the notification itself.
    static func extendFromNotification(_ info: [AnyHashable: Any]) async {
        guard let ids = info["ids"] as? [Int], let s = info["until"] as? String, let until = Extend.day.date(from: s) else { return }
        let to = Extend.later(than: until, .day, 30)
        var problem: String?
        for id in ids { if let p = await Extend.send(id: id, until: to) { problem = p } }
        let c = UNMutableNotificationContent()
        c.title = problem == nil ? "Extended until \(Extend.short(to))" : "Not extended"
        c.body = problem ?? (ids.count == 1 ? "The client's link keeps working." : "All \(ids.count) links keep working.")
        c.userInfo = ["tab": problem == nil ? "galleries" : "notifications"]
        try? await center.add(UNNotificationRequest(identifier: "extend-result", content: c, trigger: nil))
        if let j = await Store.fetchOnce() { await plan(j, hidden: Store.hiddenIDs) }
    }

    /// "Restart it" pressed on the notification.
    static func restartFromNotification(_ info: [AnyHashable: Any]) async {
        guard let raw = info["app"] as? String else { return }
        let problem = await Remote.send("restart", ["name": raw], timeout: 25)
        let c = UNMutableNotificationContent()
        c.title = problem == nil ? "\(Names.app(raw).name) restarted" : "\(Names.app(raw).name) not restarted"
        c.body = problem ?? "Open the app to see if it's healthy again."
        c.userInfo = ["tab": problem == nil ? "server" : "notifications"]
        try? await center.add(UNNotificationRequest(identifier: "restart-result", content: c, trigger: nil))
    }

    // MARK: background check

    static func scheduleCheck() {
        let r = BGAppRefreshTaskRequest(identifier: task)
        r.earliestBeginDate = .now.addingTimeInterval(30 * 60)
        try? BGTaskScheduler.shared.submit(r)
    }

    /// Tells once about each new problem, and only if it is still there 10 seconds later.
    static func check() async {
        scheduleCheck()
        guard let a = await Store.fetchOnce() else { return }
        await plan(a, hidden: Store.hiddenIDs)
        var now = troubles(a)
        if !now.isEmpty {
            try? await Task.sleep(for: .seconds(10))
            guard let b = await Store.fetchOnce() else { return }
            let still = Set(troubles(b).map(\.id))
            now = now.filter { still.contains($0.id) }
        }
        let told = Set(UserDefaults.standard.stringArray(forKey: "toldTroubles") ?? [])
        for n in now where !told.contains(n.id) && !Store.hiddenIDs.contains(n.id) {
            let c = UNMutableNotificationContent()
            c.title = n.kind == "drive" ? "\(n.title) drive is \(n.detail)" : n.kind == "system" ? "\(n.title) is late" : "\(n.title) is down"
            c.body = n.kind == "system" ? "The \(n.detail)." : n.kind == "app" ? "Status: \(n.detail.lowercased())." : n.kind == "site" ? "The site isn't answering." : "Time to clear some space."
            c.sound = .default
            c.threadIdentifier = "server"
            c.userInfo = ["tab": "notifications", "app": n.raw]
            if n.kind == "app" { c.categoryIdentifier = "app"; c.body += " Hold to restart it." }
            try? await center.add(UNNotificationRequest(identifier: "trouble:\(n.id)", content: c, trigger: nil))
        }
        UserDefaults.standard.set(now.map(\.id), forKey: "toldTroubles")   // solved ones may speak up again later
    }

    static func troubles(_ j: J) -> [Notice] {
        j["alerts"].list.map(Notice.init).filter { $0.kind != "expiry" && $0.level != "info" }
    }
}

final class AppDelegate: NSObject, UIApplicationDelegate, UNUserNotificationCenterDelegate {
    func application(_ app: UIApplication, didFinishLaunchingWithOptions o: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        UNUserNotificationCenter.current().delegate = self
        Reminders.setUp()
        return true
    }

    nonisolated func userNotificationCenter(_ c: UNUserNotificationCenter, willPresent n: UNNotification) async -> UNNotificationPresentationOptions {
        [.banner, .list, .sound]
    }

    nonisolated func userNotificationCenter(_ c: UNUserNotificationCenter, didReceive r: UNNotificationResponse) async {
        let info = r.notification.request.content.userInfo
        if r.actionIdentifier == "extend30" {
            await Reminders.extendFromNotification(info)
        } else if r.actionIdentifier == "restart" {
            await Reminders.restartFromNotification(info)
        } else if r.actionIdentifier == UNNotificationDefaultActionIdentifier, let tab = info["tab"] as? String {
            await MainActor.run { Router.shared.open(tab) }
        }
    }
}

@Observable @MainActor
final class Router {
    static let shared = Router()
    var tab: Section = .server
    func open(_ name: String) {
        switch name {
        case "storage": tab = .storage
        case "health": tab = .health
        case "galleries": tab = .galleries
        case "notifications": tab = .alerts
        default: tab = .server
        }
    }
}
