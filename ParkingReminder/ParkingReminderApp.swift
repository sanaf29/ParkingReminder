import SwiftUI

@main
struct ParkingReminderApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    var body: some Scene {
        WindowGroup { ContentView() }
    }
}

/// Runs at every launch, including when iOS starts the app in the background because you moved.
final class AppDelegate: NSObject, UIApplicationDelegate {
    func application(
        _ application: UIApplication,
        didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil
    ) -> Bool {
        Reminder.shared.setUp()
        ParkingMonitor.shared.startWaiting()
        return true
    }
}
