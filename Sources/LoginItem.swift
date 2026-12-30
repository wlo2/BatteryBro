import ServiceManagement

enum LoginItem {
    static var isEnabled: Bool { SMAppService.mainApp.status == .enabled }

    /// Returns the real state afterwards, which is unchanged if macOS refuses.
    static func setEnabled(_ enabled: Bool) -> Bool {
        do {
            if enabled { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
        } catch {
            NSLog("BatteryBro: login item: \(error.localizedDescription)")
        }
        return isEnabled
    }

    static func openSettings() { SMAppService.openSystemSettingsLoginItems() }
}
