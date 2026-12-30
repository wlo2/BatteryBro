import AppKit
import UserNotifications

/// Sends notifications and knows whether macOS lets them through.
final class Notifier: NSObject, UNUserNotificationCenterDelegate {
    private let center = UNUserNotificationCenter.current()
    private(set) var isBlocked = false

    override init() {
        super.init()
        center.delegate = self
    }

    /// Asks for permission the first time. macOS remembers the answer.
    func prepare() {
        center.requestAuthorization(options: [.alert, .sound]) { granted, error in
            if let error { NSLog("BatteryBro: notifications refused: \(error.localizedDescription)") }
            DispatchQueue.main.async { self.isBlocked = !granted }
        }
    }

    func send(title: String, body: String) {
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        content.sound = .default
        // The same identifier replaces the previous warning instead of piling up.
        center.add(UNNotificationRequest(identifier: "low-battery", content: content, trigger: nil)) { error in
            if let error { NSLog("BatteryBro: notification failed: \(error.localizedDescription)") }
        }
    }

    static func openSettings() {
        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.Notifications-Settings.extension")!)
    }

    func userNotificationCenter(
        _ center: UNUserNotificationCenter, willPresent notification: UNNotification,
        withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
    ) {
        completionHandler([.banner, .list, .sound])
    }
}
