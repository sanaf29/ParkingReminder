import Foundation
import UserNotifications

/// Sends "Did you pay for parking?" and handles the answer.
@MainActor
final class Reminder: NSObject, UNUserNotificationCenterDelegate {
    static let shared = Reminder()

    enum Answer: String { case paid, snooze, free, never }

    private static let notificationID = "parking"
    private let center = UNUserNotificationCenter.current()

    /// Must run every time the app launches, including when iOS launches it in the background.
    func setUp() {
        center.delegate = self
        let actions = [
            UNNotificationAction(identifier: Answer.paid.rawValue, title: "Yes, I paid", options: []),
            UNNotificationAction(identifier: Answer.snooze.rawValue, title: "Remind me in 5 minutes", options: []),
            UNNotificationAction(identifier: Answer.free.rawValue, title: "Free parking", options: []),
            UNNotificationAction(identifier: Answer.never.rawValue, title: "Never ask here", options: [])
        ]
        center.setNotificationCategories([
            UNNotificationCategory(identifier: "parking", actions: actions, intentIdentifiers: [], options: [])
        ])
    }

    func askPermission() async {
        _ = try? await center.requestAuthorization(options: [.alert, .sound])
    }

    func isAllowed() async -> Bool {
        await center.notificationSettings().authorizationStatus == .authorized
    }

    func ask(placeName: String?, after delay: TimeInterval = 1) async {
        clear()
        let content = UNMutableNotificationContent()
        content.title = "Did you pay for parking?"
        content.body = placeName.map { "You're near \($0)." } ?? "It looks like you just parked."
        content.sound = .default
        content.categoryIdentifier = "parking"
        let trigger = UNTimeIntervalNotificationTrigger(timeInterval: delay, repeats: false)
        try? await center.add(UNNotificationRequest(identifier: Self.notificationID, content: content, trigger: trigger))
    }

    func clear() {
        center.removePendingNotificationRequests(withIdentifiers: [Self.notificationID])
        center.removeDeliveredNotifications(withIdentifiers: [Self.notificationID])
    }

    /// Used by both the notification buttons and the buttons in the app.
    func handle(_ answer: Answer) async {
        let store = Store.shared
        switch answer {
        case .paid:
            clear()
            store.lastParking?.status = .paid
        case .free:
            clear()
            store.lastParking?.status = .free
        case .never:
            clear()
            store.lastParking?.status = .free
            if let parking = store.lastParking, let latitude = parking.latitude, let longitude = parking.longitude {
                store.neverAsk(latitude: latitude, longitude: longitude, name: parking.placeName ?? "Saved place")
            }
        case .snooze:
            await ask(placeName: store.lastParking?.placeName, after: 5 * 60)
        }
    }

    // MARK: iOS calls these

    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse,
        withCompletionHandler completionHandler: @escaping () -> Void
    ) {
        let answer = Answer(rawValue: response.actionIdentifier) // nil when the notification itself was tapped
        Task { @MainActor in
            if let answer { await self.handle(answer) }
            completionHandler()
        }
    }

    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification,
        withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
    ) {
        completionHandler([.banner, .list, .sound])
    }
}
