import Foundation

/// The USB identity and report layout of the dongle firmware (ZMK PR #3458,
/// one HID interface per battery).
enum Dongle {
    static let vendorID = 0x1D50
    static let productID = 0x615E
    static let usagePage = 0xFF00
    static let usage = 0x14
    /// Report 0x90 is the dongle itself (hidden), so the halves are 0x91 and 0x92.
    static let halfReportIDs: [UInt8] = [0x91, 0x92]
}

/// What a half reports. ZMK maps 3.45-4.2 V to 0-100% in a straight line.
struct Reading: Equatable {
    var level: Int
    var charging: Bool

    /// The dongle reports 0% and not charging for a half that is switched off or out of range.
    /// An empty half on a charger is also at 0%, but it is charging.
    var isOff: Bool { level == 0 && !charging }

    /// Parses `[report ID, level, charging]`.
    init?(report: [UInt8]) {
        guard report.count >= 3, Dongle.halfReportIDs.contains(report[0]), report[1] <= 100
        else { return nil }
        level = Int(report[1])
        charging = report[2] != 0
    }

    init(level: Int, charging: Bool) {
        self.level = level
        self.charging = charging
    }
}

/// What the app shows for a half.
struct Half: Equatable {
    /// Nil until the dongle has reported this half.
    private(set) var reading: Reading?
    /// The best estimate of the charge left, in percent.
    private(set) var estimate = 0.0
    /// The estimate in steps of 5%, kept while the half is off.
    private(set) var shown: Int?

    var isOn: Bool { reading.map { !$0.isOff } ?? false }
    var isCharging: Bool { isOn && reading!.charging }

    mutating func update(_ reading: Reading, estimate: Double) {
        self.reading = reading
        guard !reading.isOff else { return }
        self.estimate = estimate
        shown = reading.level == 0 ? 0 : Half.step(estimate, from: shown == 0 ? nil : shown)
    }

    /// A half that has just started says 100% until it has measured its battery, usually for less
    /// than a second. So a half that comes back with 100% needs a second look.
    func isDoubtful(_ new: Reading) -> Bool {
        reading?.isOff == true && new == Reading(level: 100, charging: false)
    }

    func isLow(below limit: Int) -> Bool { isOn && !isCharging && estimate < Double(limit) }

    /// Voltage is too rough a measure for single percents. The old step is kept until the
    /// estimate is clearly closer to another one, so the number does not flicker.
    static func step(_ estimate: Double, from old: Int?) -> Int {
        if let old, abs(estimate - Double(old)) < 3.5 { return old }
        return min(100, max(5, Int((estimate / 5).rounded()) * 5))
    }

    var short: String { isOn ? "\(shown!)%" : "–" }

    var long: String {
        guard reading != nil else { return "no data yet" }
        if isOn { return short }
        return "off" + (shown.map { " (last seen at \($0)%)" } ?? "")
    }
}
