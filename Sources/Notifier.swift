import AppKit
import UserNotifications

/// Sends notifications and knows whether macOS lets them through.
final class Notifier: NSObject, UNUserNotificationCenterDelegate {
    private let center = UNUserNotificationCenter.current()
    /// Called on the main queue with whether macOS lets notifications through.
    var onPermission: (Bool) -> Void = { _ in }

    override init() {
        super.init()
        center.delegate = self
    }

    /// Asks for permission the first time. macOS remembers the answer.
    func prepare() {
        center.requestAuthorization(options: [.alert, .sound]) { granted, error in
            if let error { NSLog("BatteryBro: notifications refused: \(error.localizedDescription)") }
            DispatchQueue.main.async { self.onPermission(granted) }
        }
    }

    /// Notices a change made in System Settings. Before the first question, nothing is blocked.
    func checkPermission() {
        center.getNotificationSettings { settings in
            DispatchQueue.main.async { self.onPermission(settings.authorizationStatus != .denied) }
        }
    }

    /// The same identifier replaces the previous notification instead of piling up.
    func send(_ identifier: String = "low-battery", title: String, body: String) {
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        content.sound = .default
        center.add(UNNotificationRequest(identifier: identifier, content: content, trigger: nil)) { error in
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
