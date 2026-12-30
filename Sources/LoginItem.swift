import AppKit
import ServiceManagement

enum LoginItem {
    static var isEnabled: Bool { SMAppService.mainApp.status == .enabled }

    static func toggle() {
        let wanted = !isEnabled
        do {
            if wanted { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
        } catch {
            NSLog("BatteryBro: login item: \(error.localizedDescription)")
        }
        guard isEnabled != wanted else { return }

        let alert = NSAlert()
        alert.messageText = "macOS refused the change"
        alert.informativeText = "If BatteryBro is already in Login Items, remove it there and try again."
        alert.addButton(withTitle: "Open Login Items…")
        alert.addButton(withTitle: "Cancel")
        NSApp.activate(ignoringOtherApps: true)
        if alert.runModal() == .alertFirstButtonReturn { SMAppService.openSystemSettingsLoginItems() }
    }
}
