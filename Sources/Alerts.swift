import Foundation

/// When to warn about a low battery.
struct AlertSettings: Codable, Equatable {
    var enabled = true
    var below = 15
    var repeatHours = 2.0
    /// Wait until both halves are low, rather than either.
    var needsBoth = false
}

/// Decides when a warning is due. Halves are identified by their report ID.
struct AlertSchedule: Codable, Equatable {
    /// When each half was last mentioned. This is kept when a half is no longer low, so a
    /// level that wobbles around the limit does not warn again and again.
    private(set) var lastSent: [UInt8: Date] = [:]

    /// Returns the halves to warn about, or none if no warning is due.
    mutating func due(low: Set<UInt8>, settings: AlertSettings, at now: Date) -> Set<UInt8> {
        guard settings.enabled, !low.isEmpty, !settings.needsBoth || low.count == Dongle.halfReportIDs.count,
              low.contains(where: { lastSent[$0].map { now.timeIntervalSince($0) >= settings.repeatHours * 3600 } ?? true })
        else { return [] }
        low.forEach { lastSent[$0] = now }
        return low
    }
}

/// Decides when to say that a half is charged: once it shows 100%, or when its charger stops near
/// that. The charger does not say why it stopped, so a half unplugged near 100% also counts.
struct ChargedSchedule: Codable, Equatable {
    /// A full cell can end up slightly below the 4.2 V that ZMK calls 100%.
    static let full = 95
    static let used = 90
    /// The halves that were announced and have not been used much since. Plugging a full half in
    /// again makes the charger start and stop, which is not news.
    private(set) var announced: Set<UInt8> = []

    mutating func isDue(_ id: UInt8, from old: Reading?, to half: Half) -> Bool {
        guard let new = half.reading, !new.isOff else { return false }
        if new.level < ChargedSchedule.used { announced.remove(id) }
        guard new.charging ? half.shown == 100 : old?.charging == true && new.level >= ChargedSchedule.full
        else { return false }
        return announced.insert(id).inserted
    }
}

/// The wording of a warning, which always names the halves it is about.
struct AlertText: Equatable {
    let title: String
    let body: String

    init(_ halves: [(name: String, level: String)]) {
        title = halves.count == 1 ? "\(halves[0].name) half is low" : "Both halves are low"
        body = halves.count == 1 ? "About \(halves[0].level) left."
            : halves.map { "\($0.name): \($0.level)" }.joined(separator: ", ")
    }
}
