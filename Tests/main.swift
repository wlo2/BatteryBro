import Foundation

var failures = 0
func check(_ condition: Bool, _ name: String) {
    print((condition ? "ok   " : "FAIL ") + name)
    if !condition { failures += 1 }
}
func near(_ value: Double?, _ expected: Double, _ tolerance: Double, _ name: String) {
    check(value.map { abs($0 - expected) <= tolerance } ?? false, "\(name): \(value.map { String(format: "%.2f", $0) } ?? "nil"), expected \(expected)")
}

// MARK: Reports and steps of 5%

check(Reading(report: [0x91, 85, 0]) == Reading(level: 85, charging: false), "half 1 discharging")
check(Reading(report: [0x92, 40, 1]) == Reading(level: 40, charging: true), "half 2 charging")
check(Reading(report: [0x90, 85, 0]) == nil, "dongle's own report is ignored")
check(Reading(report: [0x91, 200, 0]) == nil, "level out of range is ignored")
check(Reading(report: [0x91, 85]) == nil, "short report is ignored")

func half(_ levels: Int..., charging: Bool = false) -> Half {
    var half = Half()
    for level in levels { half.update(Reading(level: level, charging: charging), estimate: Double(level)) }
    return half
}
check(Half().short == "–" && Half().long == "no data yet", "no data")
check(half(32).short == "30%" && half(41).short == "40%" && half(43).short == "45%", "rounds to 5%")
check(half(1).short == "5%" && half(100).short == "100%", "a half that is on never shows 0%")
check(half(32, 33, 32, 33).short == "30%", "wobbling between two steps does not flicker")
check(half(32, 34).short == "35%" && half(80, 35).short == "35%", "moves on once clearly closer to the next step")
check(half(78, 0).short == "–" && half(78, 0).long == "off (last seen at 80%)", "switched off keeps last level")
check(half(14).isLow(below: 15) && !half(15).isLow(below: 15), "low only below the limit")
check(!half(10, charging: true).isLow(below: 15) && !half(10, 0).isLow(below: 15), "charging or off is not low")

var empty = half(78, 0)
empty.update(Reading(level: 0, charging: true), estimate: 0)
check(empty.isOn && empty.isCharging && empty.long == "0%" && !empty.isLow(below: 15), "an empty half on a charger is charging, not off")
empty.update(Reading(level: 2, charging: true), estimate: 2)
check(empty.short == "5%", "an empty half moves on with its first real level")
let full = Reading(level: 100, charging: false)
check(half(40, 0).isDoubtful(full), "100% from a half that was off is doubtful")
check(!Half().isDoubtful(full) && !half(99).isDoubtful(full) && !half(40, 0).isDoubtful(Reading(level: 40, charging: false))
    && !half(40, 0).isDoubtful(Reading(level: 100, charging: true)), "any other reading is taken at once")

// MARK: Notifications

let t0 = Date(timeIntervalSince1970: 1_800_000_000)
func at(_ hours: Double) -> Date { t0 + hours * 3600 }
let left: UInt8 = 0x92, right: UInt8 = 0x91
var settings = AlertSettings()
check(settings == AlertSettings(enabled: true, below: 15, repeatHours: 2, needsBoth: false), "defaults: either half, 15%, 2 h")
var schedule = AlertSchedule()
check(schedule.due(low: [], settings: settings, at: at(0)).isEmpty, "nothing low, nothing sent")
check(schedule.due(low: [left], settings: settings, at: at(0)) == [left], "one low half is sent and named")
check(schedule.due(low: [left], settings: settings, at: at(1.9)).isEmpty, "not again before 2 h")
check(schedule.due(low: [], settings: settings, at: at(1.95)).isEmpty
    && schedule.due(low: [left], settings: settings, at: at(1.96)).isEmpty, "wobbling around the limit does not send again")
check(schedule.due(low: [left], settings: settings, at: at(2)) == [left], "again after 2 h")
check(schedule.due(low: [left, right], settings: settings, at: at(2.5)) == [left, right], "the other half going low is sent at once")
settings.needsBoth = true
schedule = AlertSchedule()
check(schedule.due(low: [left], settings: settings, at: at(0)).isEmpty, "both: one low half is not enough")
check(schedule.due(low: [left, right], settings: settings, at: at(0)) == [left, right], "both: sent when both are low")
settings.enabled = false
check(schedule.due(low: [left, right], settings: settings, at: at(9)).isEmpty, "turned off")
check(AlertText([("Left", "10%")]).title == "Left half is low" && AlertText([("Left", "10%")]).body == "About 10% left.", "text for one half")
check(AlertText([("Left", "10%"), ("Right", "15%")]).body == "Left: 10%, Right: 15%", "text for both halves")

let low = Reading(level: 40, charging: true), topUp = Reading(level: 97, charging: true)
let done = half(97)
var charged = ChargedSchedule()
check(!charged.isDue(left, from: low, to: half(93, 97, charging: true)), "not charged while it shows 95% and charges")
check(charged.isDue(left, from: topUp, to: half(93, 97, 99, charging: true)), "charged once it shows 100%, also if the charger still runs")
check(!charged.isDue(left, from: topUp, to: half(99, charging: true)) && !charged.isDue(left, from: topUp, to: done),
      "charged is said once, not again when the charger stops")
check(!charged.isDue(left, from: done.reading, to: half(99, charging: true)), "not again after plugging a full half in again")
check(!charged.isDue(left, from: done.reading, to: half(97, 0)) && !charged.isDue(left, from: topUp, to: done),
      "not again after switching a full half off and on")
check(charged.isDue(right, from: low, to: done), "the other half is separate, and is charged when its charger stops near 100%")
check(!charged.isDue(left, from: done.reading, to: half(89)) && charged.isDue(left, from: topUp, to: done),
      "charged again after some use")
charged = ChargedSchedule()
check(!charged.isDue(left, from: low, to: half(60)), "unplugged early is not charged")
check(!charged.isDue(left, from: nil, to: half(100)) && !charged.isDue(left, from: Reading(level: 0, charging: false), to: half(100)),
      "a full half that connects without a charger has not just been charged")
check(charged.isDue(left, from: nil, to: half(99, charging: true)), "charged if it already shows 100% on the charger when the app starts")

let defaults = UserDefaults(suiteName: "local.batterybro.tests")!
defaults.removePersistentDomain(forName: "local.batterybro.tests")
defaults.set(Data(#"{"enabled":false,"repeatHours":8,"below":20,"needsBoth":true}"#.utf8), forKey: "alerts")
let updated = Preferences(defaults)
check(updated.chargedAlerts && updated.wantsNotifications, "charged notifications are on by default, also after an update")
check(updated.alerts == AlertSettings(enabled: false, below: 20, repeatHours: 8, needsBoth: true), "an update keeps the low battery settings")
updated.chargedAlerts = false
_ = updated.chargedSchedule.isDue(left, from: topUp, to: done)
check(!Preferences(defaults).chargedAlerts && !Preferences(defaults).wantsNotifications, "turning them off is kept after a restart")
check(Preferences(defaults).chargedSchedule.announced == [left], "what was announced is kept after a restart")
defaults.removePersistentDomain(forName: "local.batterybro.tests")

// MARK: A simulated cell

/// Drains evenly over `days` and charges in `chargeHours`. Its voltage curve is not the typical
/// one: the level reported for a charge q is 100 * q ^ bend, plus some noise.
struct Cell {
    var days = 10.0, chargeHours = 2.0, bend = 0.6, noise = 1.0
    var history = History()
    var hour = 0.0
    var charge = 1.0
    var seed: UInt64 = 7

    mutating func random() -> Double {
        seed = seed &* 6364136223846793005 &+ 1442695040888963407
        return Double(seed >> 33) / Double(1 << 31) * 2 - 1
    }
    var level: Double { 100 * pow(max(charge, 0), bend) }

    mutating func report(charging: Bool) {
        let shown = (charging ? min(100, level + 8) : level) + (charging ? 0 : noise * random())
        history.record(Reading(level: min(100, max(1, Int(shown.rounded()))), charging: charging), at: at(hour))
    }
    mutating func use(until end: Double, asleepAtNight: Bool = false) {
        while charge > end {
            hour += 1.0 / 12
            charge -= 1 / (days * 24 * 12)
            // The Mac sleeps for 8 hours a day: the cell drains, but nothing is recorded.
            if !asleepAtNight || hour.truncatingRemainder(dividingBy: 24) > 8 { report(charging: false) }
        }
    }
    mutating func plugIn(until end: Double = 1) {
        while charge < end {
            hour += 1.0 / 12
            charge = min(end, charge + 1 / (chargeHours * 12))
            report(charging: true)
        }
        if end == 1 { for _ in 0..<6 { hour += 1.0 / 12; report(charging: true) } }
        hour += 1.0 / 12
        report(charging: false)
    }
}

let fresh = UsageModel(History())
check(fresh.fullHours == nil && fresh.hoursLeft(atLevel: 50) == nil && fresh.percent(atLevel: 34) == 34, "no history: no estimates, ZMK's own percentage")

var cell = Cell()
cell.use(until: 0.75)
var model = UsageModel(cell.history)
check(model.fullHours == nil && model.percent(atLevel: 34) == 34, "too early for estimates after a quarter of this cell")
cell.use(until: 0.45)
model = UsageModel(cell.history)
check(!model.isCalibrated && model.percent(atLevel: 34) == 34, "not calibrated after half a charge")
near(model.fullHours.map { $0 / 24 }, 10, 7, "days per charge, rough after half a charge")

cell.use(until: 0.02)
model = UsageModel(cell.history)
check(model.isCalibrated, "calibrated after one full cycle")
near(model.fullHours.map { $0 / 24 }, 10, 0.6, "days per charge after one cycle")
var worstRaw = 0.0, worstCalibrated = 0.0
for charge in stride(from: 0.1, through: 0.9, by: 0.1) {
    let level = Int((100 * pow(charge, cell.bend)).rounded())
    worstRaw = max(worstRaw, abs(Double(level) - charge * 100))
    worstCalibrated = max(worstCalibrated, abs(model.percent(atLevel: level) - charge * 100))
}
check(worstCalibrated < 6 && worstRaw > 15, String(format: "calibration cuts the worst error from %.0f to %.1f points", worstRaw, worstCalibrated))
near(model.hoursLeft(atLevel: 100 * pow(0.5, cell.bend)).map { $0 / 24 }, 5, 0.75, "days left at half charge")

var napping = Cell()
napping.use(until: 0.02, asleepAtNight: true)
near(UsageModel(napping.history).fullHours.map { $0 / 24 }, 10, 0.8, "days per charge when the Mac sleeps at night")

var partial = Cell()
for _ in 0..<3 { partial.use(until: 0.5); partial.plugIn(); }
partial.use(until: 0.5); partial.plugIn(until: 0.55); partial.use(until: 0.05)
near(UsageModel(partial.history).fullHours.map { $0 / 24 }, 10, 1, "days per charge from partial cycles")
check(UsageModel(partial.history).isCalibrated, "partial cycles add up to a calibration")

var holiday = Cell()
holiday.use(until: 0.5)
holiday.hour += 14 * 24
holiday.use(until: 0.02)
near(UsageModel(holiday.history).fullHours.map { $0 / 24 }, 10, 1, "two weeks switched off do not count")

// MARK: Charging

var charging = Cell()
check(ChargeModel(charging.history).hoursToFull(fromLevel: 50, at: at(0)) == nil, "no charge seen: no estimate")
charging.use(until: 0.1); charging.plugIn(until: 0.6)
check(ChargeModel(charging.history).fullHours.isEmpty, "unplugged early does not count as a full charge")
charging.use(until: 0.1); charging.plugIn()
check(ChargeModel(charging.history).fullHours.count == 1, "one full charge counted")
charging.use(until: 0.1)
let emptyLevel = charging.history.samples.last!.level
let estimate = ChargeModel(charging.history).hoursToFull(fromLevel: emptyLevel, at: at(charging.hour))
near(estimate, 2.3, 0.3, "hours to full after one charge")
charging.plugIn(until: 0.55)
charging.history = { var h = History(); for s in charging.history.samples.dropLast() { h.record(Reading(level: s.level, charging: s.charging), at: s.start); h.record(Reading(level: s.level, charging: s.charging), at: s.end) }; return h }()
let during = ChargeModel(charging.history)
check(during.current != nil, "a charge going on is recognised")
near(during.hoursToFull(fromLevel: 60, at: at(charging.hour)), 1.4, 0.4, "hours to full halfway through a charge")

var aging = Cell()
for cycle in 0..<10 {
    let capacity = 1 - 0.02 * Double(cycle)
    aging.days = 10 * capacity
    aging.chargeHours = 2 * capacity
    aging.use(until: 0.1)
    if cycle == 5 { check(ChargeModel(aging.history).health == nil, "no health before six full charges") }
    aging.plugIn()
}
near(ChargeModel(aging.history).health, 0.86, 0.05, "health after a loss of 14% between the first and last charges")

// MARK: Storage

let copy = try JSONDecoder().decode(History.self, from: JSONEncoder().encode(aging.history))
check(copy.samples.count == aging.history.samples.count, "history survives saving (\(aging.history.samples.count) samples for 10 cycles)")
var wobble = History()
for (hour, level) in [60, 61, 60, 62, 59, 61, 58].enumerated() {
    wobble.record(Reading(level: level, charging: false), at: at(Double(hour)))
}
check(wobble.samples.map(\.level) == [60, 59, 58], "wobbles add no samples")
var off = History()
off.record(Reading(level: 0, charging: false), at: at(0))
off.record(Reading(level: 0, charging: true), at: at(0))
check(off.samples.isEmpty, "a half that is off or empty adds nothing")

// MARK: Moving to another Mac

let folder = FileManager.default.temporaryDirectory.appendingPathComponent("BatteryBroTests-\(UUID().uuidString)")
let oldMac = HistoryStore(folder: folder.appendingPathComponent("old"))
check(oldMac.isEmpty, "a new store is empty")
oldMac.replace(with: ["145": aging.history, "146": charging.history])
let exported = folder.appendingPathComponent("export.json")
try oldMac.export(to: exported)
let newMac = HistoryStore(folder: folder.appendingPathComponent("new"))
newMac.record(Reading(level: 50, charging: false), for: left, at: at(0))
newMac.replace(with: try HistoryStore.read(exported))
check(newMac.histories == oldMac.histories, "an exported file gives the same history on another Mac")
check(HistoryStore(folder: folder.appendingPathComponent("new")).histories == oldMac.histories, "an import is kept after a restart")
near(ChargeModel(newMac[right]).health, 0.86, 0.05, "the imported history gives the same health")
newMac.replace()
check(newMac.isEmpty && HistoryStore(folder: folder.appendingPathComponent("new")).isEmpty, "a reset is kept after a restart")
for (text, name) in [
    ("hello", "text"), ("{}", "an empty file"), (#"{"a": 1}"#, "other JSON"),
    (#"{"7": {"samples": []}}"#, "an unknown half"),
    (#"{"145": {"samples": [{"start": 9, "end": 5, "level": 50, "charging": false}]}}"#, "times in the wrong order"),
    (#"{"145": {"samples": [{"start": 5, "end": 9, "level": 500, "charging": false}]}}"#, "an impossible level"),
] {
    let file = folder.appendingPathComponent("bad.json")
    try Data(text.utf8).write(to: file)
    check((try? HistoryStore.read(file)) == nil, "refuses \(name)")
}
try FileManager.default.removeItem(at: folder)

exit(failures == 0 ? 0 : 1)
