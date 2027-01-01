import SwiftUI

// Draws the menu bar title, the panel and the statistics window with sample data: preview-light.png and
// preview-dark.png show them in several states, statistics.png is for the README.
_ = NSApplication.shared

func half(_ level: Int, charging: Bool = false) -> Half {
    var half = Half()
    half.update(Reading(level: level, charging: charging), estimate: Double(level))
    return half
}

/// A history of `cycles` discharges down to `low` percent of the level, each followed by a full charge.
func history(cycles: Int, days: Double, chargeHours: Double, wear: Double, last: Int) -> History {
    var history = History()
    var now = Date(timeIntervalSinceNow: -Double(cycles + 1) * (days + 1) * 86400)
    func step(_ hours: Double, _ level: Int, _ charging: Bool) {
        history.record(Reading(level: level, charging: charging), at: now)
        now += hours * 3600
        history.record(Reading(level: level, charging: charging), at: now)
    }
    for cycle in 0...cycles {
        let capacity = 1 - wear * Double(cycle)
        for level in stride(from: 99, through: cycle == cycles ? last : 15, by: -1) { step(days * 24 * capacity / 85, level, false) }
        guard cycle < cycles else { break }
        for level in 25...100 { step(chargeHours * capacity / 75, level, true) }
        step(0.4, 100, true)
    }
    return history
}

func statistics(_ name: String, _ half: Half, _ history: History) -> HalfStatistics {
    HalfStatistics(name: name, half: half, level: history.samples.last?.level,
                   usage: UsageModel(history), charge: ChargeModel(history), now: Date())
}

let version = NSDictionary(contentsOfFile: "Info.plist")!["CFBundleShortVersionString"] as! String
let learned = StatisticsModel()
learned.halves = [
    statistics("Left", half(32), history(cycles: 7, days: 12, chargeHours: 1.8, wear: 0.015, last: 32)),
    statistics("Right", half(41, charging: true), history(cycles: 7, days: 14, chargeHours: 1.8, wear: 0.005, last: 41)),
]
learned.isEmpty = false
let starting = StatisticsModel()
starting.isEmpty = false
starting.halves = [
    statistics("Left", half(32), history(cycles: 0, days: 12, chargeHours: 2, wear: 0, last: 60)),
    statistics("Right", half(41), History()),
]

func panel(_ halves: [Half], _ edit: (Preferences, PanelStatus) -> Void = { _, _ in }) -> some View {
    let preferences = Preferences(UserDefaults(suiteName: "local.batterybro.preview")!)
    preferences.alerts = AlertSettings()
    preferences.chargedAlerts = true
    let status = PanelStatus()
    status.halves = zip(["Left", "Right"], halves).map { PanelStatus.Side(name: $0, half: $1) }
    edit(preferences, status)
    return PanelView(status: status, preferences: preferences, actions: .init())
}

struct MenuBar: View {
    var body: some View {
        HStack(spacing: 24) {
            Image(nsImage: Icons.split())
            Image(nsImage: Icons.split(color: .systemRed))
            TitleView(title: MenuBarTitle.make([("Left", half(12)), ("Right", half(41, charging: true))], lowBelow: 15))
                .frame(width: 140, height: 20)
        }
        .padding(16)
    }
}

struct TitleView: NSViewRepresentable {
    let title: NSAttributedString
    func makeNSView(context: Context) -> NSTextField { NSTextField(labelWithAttributedString: title) }
    func updateNSView(_ view: NSTextField, context: Context) {}
}

var off = half(32)
off.update(Reading(level: 0, charging: false), estimate: 0)

let sheet = VStack(alignment: .leading, spacing: 0) {
    MenuBar()
    HStack(alignment: .top, spacing: 0) {
        panel([half(32), half(41, charging: true)]) { $1.openAtLogin = true }
        panel([half(8), half(100)]) { $1.alertsBlocked = true; $1.loginRefused = true }
        panel([off, Half()]) { preferences, _ in preferences.alerts.enabled = false; preferences.chargedAlerts = false }
        panel([half(0, charging: true), half(5)]) { preferences, _ in preferences.alerts.enabled = false }
        panel([])
    }
    HStack(alignment: .top, spacing: 0) {
        StatisticsView(model: learned, actions: .init(), version: version)
        StatisticsView(model: starting, actions: .init(), version: version)
    }
}
.fixedSize()

func draw(_ view: some View, _ appearance: NSAppearance.Name, to name: String) throws {
    let host = NSHostingView(rootView: view.environment(\.controlActiveState, .key).background(Color(nsColor: .windowBackgroundColor)))
    let window = NSWindow(contentRect: .zero, styleMask: .borderless, backing: .buffered, defer: false)
    window.appearance = NSAppearance(named: appearance)
    window.contentView = host
    window.setContentSize(host.fittingSize)
    host.layoutSubtreeIfNeeded()
    RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.3))
    let image = host.bitmapImageRepForCachingDisplay(in: host.bounds)!
    host.cacheDisplay(in: host.bounds, to: image)
    try image.representation(using: .png, properties: [:])!
        .write(to: URL(fileURLWithPath: CommandLine.arguments[1]).appendingPathComponent(name))
}

try draw(sheet, .aqua, to: "preview-light.png")
try draw(sheet, .darkAqua, to: "preview-dark.png")

// The README shows the statistics in their real window, on a transparent background.
let window = NSWindow(contentViewController: NSHostingController(rootView: StatisticsView(model: learned, actions: .init(), version: version)))
window.title = "BatteryBro Statistics"
window.styleMask = [.titled, .closable]
window.appearance = NSAppearance(named: .darkAqua)
RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.3))
let frame = window.contentView!.superview!
let image = frame.bitmapImageRepForCachingDisplay(in: frame.bounds)!
frame.cacheDisplay(in: frame.bounds, to: image)
try image.representation(using: .png, properties: [:])!
    .write(to: URL(fileURLWithPath: CommandLine.arguments[1]).appendingPathComponent("statistics.png"))
UserDefaults.standard.removePersistentDomain(forName: "local.batterybro.preview")
