import Foundation
import UserNotifications

/// Tells when a tomato or a rest ends. The notification is scheduled when the timer starts, so it
/// arrives with every window closed and without the server.
@MainActor
final class FocusAlerts: NSObject {
    private unowned let model: AppModel
    private static let id = "focus.end"
    /// What is scheduled, so that asking the server again does not schedule it again.
    private var scheduled: String?
    /// When that was or will be said, by the Mac's clock.
    private var due: Date?
    private var state: Focus.State?

    init(model: AppModel) { self.model = model }

    static var enabled: Bool { UserDefaults.standard.object(forKey: Prefs.focusAlerts) as? Bool ?? true }

    func install() {
        let center = UNUserNotificationCenter.current()
        center.delegate = self
        let rest = UNNotificationAction(identifier: "rest", title: L("focus.rest"))
        let again = UNNotificationAction(identifier: "again", title: L("focus.again"))
        let finish = UNNotificationAction(identifier: "finish", title: L("focus.finish"))
        center.setNotificationCategories([
            UNNotificationCategory(identifier: "focus.item", actions: [rest, again, finish], intentIdentifiers: []),
            UNNotificationCategory(identifier: "focus.free", actions: [rest, again], intentIdentifiers: []),
        ])
    }

    /// Called whenever the timer's state is known anew.
    func update(_ focus: Focus?) {
        let session = focus?.session
        let runs = (focus?.state == .work || focus?.state == .rest) && Self.enabled
        let key = runs ? session.map { "\($0.id) \($0.end) \($0.itemId ?? "") \($0.title)" } : nil
        let answered = state == .over && focus?.state != .over
        state = focus?.state
        let center = UNUserNotificationCenter.current()
        // Its question has been answered.
        if answered || focus == nil { center.removeDeliveredNotifications(withIdentifiers: [Self.id]) }
        guard key != scheduled else { return }
        scheduled = key
        guard let key, let focus, let session else {
            // Stopped before its end it is not to be said. One that ran out is just being said.
            if focus == nil || !Self.ranOut(due, now: Date()) { center.removePendingNotificationRequests(withIdentifiers: [Self.id]) }
            return
        }
        let content = UNMutableNotificationContent()
        content.sound = .default
        content.interruptionLevel = .timeSensitive
        if focus.state == .work {
            content.title = L("focus.earned", focus.tomatoesToday + 1)
            content.body = session.title.isEmpty ? L("focus.free") : session.title
            content.categoryIdentifier = session.itemId == nil ? "focus.free" : "focus.item"
        } else {
            content.title = M("alert.restOver")
        }
        let due = Date().addingTimeInterval(FocusMath.secondsLeft(end: session.end, now: focus.now))
        self.due = due
        Task {
            guard (try? await center.requestAuthorization(options: [.alert, .sound])) == true, scheduled == key else { return }
            // Being asked for permission takes as long as it takes.
            let trigger = UNTimeIntervalNotificationTrigger(timeInterval: max(1, due.timeIntervalSinceNow), repeats: false)
            try? await center.add(UNNotificationRequest(identifier: Self.id, content: content, trigger: trigger))
            // The timer may have been stopped while the request was on its way.
            if scheduled != key, !Self.ranOut(due, now: Date()) { center.removePendingNotificationRequests(withIdentifiers: [Self.id]) }
        }
    }

    /// Whether a timer reached its end, give or take the second in which the server is asked again.
    nonisolated static func ranOut(_ due: Date?, now: Date) -> Bool {
        due.map { now >= $0.addingTimeInterval(-1) } ?? false
    }

    /// The setting changed: schedule or withdraw what is running now.
    func refresh() {
        scheduled = nil
        UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: [Self.id])
        update(model.focus)
    }

    /// Answers a notification. The tomato it was about must still be the one waiting.
    private func answer(_ action: String) async {
        // Started by the notification, the app may not have loaded its session yet.
        for _ in 0..<50 where model.phase != .signedIn { try? await Task.sleep(for: .milliseconds(200)) }
        await model.refreshFocus()
        guard let focus = model.focus, focus.state == .over, let session = focus.session else { return }
        switch action {
        case "rest": await model.focusAction { try await $0.restFocus() }
        case "again": await model.focusAction { try await $0.startFocus(itemId: session.itemId, title: session.title, projectId: session.projectId) }
        case "finish":
            guard let id = session.itemId else { return }
            _ = await model.write { try await $0.updateItem(id, ItemPatch(status: .set(.done))) }
        default: break
        }
    }
}

extension FocusAlerts: UNUserNotificationCenterDelegate {
    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification) async -> UNNotificationPresentationOptions {
        [.banner, .sound, .list]
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse) async {
        let action = response.actionIdentifier
        if action == UNNotificationDefaultActionIdentifier {
            await MainActor.run { Services.shared.showMainWindow() }
        } else {
            await answer(action)
        }
    }
}
