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
