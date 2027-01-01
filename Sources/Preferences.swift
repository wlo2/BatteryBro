import Foundation

/// The user's choices, saved as they change.
final class Preferences: ObservableObject {
    private let defaults: UserDefaults
    var onChange: () -> Void = {}

    @Published var iconOnly: Bool { didSet { defaults.set(iconOnly, forKey: "iconOnly"); onChange() } }
    /// Which half was paired first is up to the dongle, so the user can swap them.
    @Published var swapped: Bool { didSet { defaults.set(swapped, forKey: "swapped"); onChange() } }
    @Published var alerts: AlertSettings { didSet { save(alerts, "alerts"); onChange() } }
    @Published var chargedAlerts: Bool { didSet { defaults.set(chargedAlerts, forKey: "chargedAlerts"); onChange() } }
    var wantsNotifications: Bool { alerts.enabled || chargedAlerts }
    var schedule: AlertSchedule { didSet { if schedule != oldValue { save(schedule, "alertSchedule") } } }
    var chargedSchedule: ChargedSchedule { didSet { if chargedSchedule != oldValue { save(chargedSchedule, "chargedSchedule") } } }

    init(_ defaults: UserDefaults = .standard) {
        func load<T: Decodable>(_ key: String) -> T? {
            defaults.data(forKey: key).flatMap { try? JSONDecoder().decode(T.self, from: $0) }
        }
        self.defaults = defaults
        iconOnly = defaults.bool(forKey: "iconOnly")
        swapped = defaults.bool(forKey: "swapped")
        alerts = load("alerts") ?? AlertSettings()
        chargedAlerts = defaults.object(forKey: "chargedAlerts") as? Bool ?? true
        schedule = load("alertSchedule") ?? AlertSchedule()
        chargedSchedule = load("chargedSchedule") ?? ChargedSchedule()
    }

    private func save<T: Encodable>(_ value: T, _ key: String) {
        defaults.set(try? JSONEncoder().encode(value), forKey: key)
    }
}
