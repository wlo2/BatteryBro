import AppKit
import SwiftUI

/// The histories of both halves, by report ID, kept between launches.
final class HistoryStore {
    private static let folder = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("BatteryBro")
    private let file = HistoryStore.folder.appendingPathComponent("history.json")
    private(set) var histories: [String: History] = [:]
    private var lastSave = Date.distantPast

    init() {
        guard let data = try? Data(contentsOf: file) else { return }
        do {
            histories = try JSONDecoder().decode([String: History].self, from: data)
        } catch {
            // Keep the unreadable file rather than overwriting months of data.
            NSLog("BatteryBro: unreadable history: \(error)")
            let backup = HistoryStore.folder.appendingPathComponent("history-\(Int(Date().timeIntervalSince1970)).json")
            try? FileManager.default.moveItem(at: file, to: backup)
        }
    }

    subscript(id: UInt8) -> History { histories[String(id)] ?? History() }

    func record(_ reading: Reading, for id: UInt8, at now: Date) {
        let isNew = histories[String(id), default: History()].record(reading, at: now)
        if isNew || now.timeIntervalSince(lastSave) > 1800 { save(at: now) }
    }

    func save(at now: Date = Date()) {
        lastSave = now
        do {
            try FileManager.default.createDirectory(at: HistoryStore.folder, withIntermediateDirectories: true)
            try JSONEncoder().encode(histories).write(to: file, options: .atomic)
        } catch {
            NSLog("BatteryBro: could not save the history: \(error)")
        }
    }
}

/// A menu item that runs a closure.
final class ActionItem: NSMenuItem {
    private let run: () -> Void

    init(_ title: String, on: Bool = false, run: @escaping () -> Void) {
        self.run = run
        super.init(title: title, action: #selector(runAction), keyEquivalent: "")
        target = self
        state = on ? .on : .off
    }

    required init(coder: NSCoder) { fatalError("not used") }

    @objc private func runAction() { run() }
}

final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    private let source = HIDSource()
    private let store = HistoryStore()
    private let notifier = Notifier()
    private let statistics = StatisticsModel()
    private var window: NSWindow?
    private var halves: [UInt8: Half] = [:]
    private var usage: [UInt8: UsageModel] = [:]
    private var timer: Timer?

    // MARK: Settings

    /// Which half was paired first is up to the dongle, so the user can swap them.
    private var swapped: Bool {
        get { UserDefaults.standard.bool(forKey: "swapped") }
        set { UserDefaults.standard.set(newValue, forKey: "swapped") }
    }

    private var iconOnly: Bool {
        get { UserDefaults.standard.bool(forKey: "iconOnly") }
        set { UserDefaults.standard.set(newValue, forKey: "iconOnly") }
    }

    private var alerts: AlertSettings {
        get { load("alerts") ?? AlertSettings() }
        set { save(newValue, "alerts") }
    }

    private var schedule: AlertSchedule {
        get { load("alertSchedule") ?? AlertSchedule() }
        set { save(newValue, "alertSchedule") }
    }

    private func load<T: Decodable>(_ key: String) -> T? {
        UserDefaults.standard.data(forKey: key).flatMap { try? JSONDecoder().decode(T.self, from: $0) }
    }

    private func save<T: Encodable>(_ value: T, _ key: String) {
        UserDefaults.standard.set(try? JSONEncoder().encode(value), forKey: key)
    }

    // MARK: Updates

    private var sides: [(name: String, id: UInt8, half: Half)] {
        let ids = swapped ? Dongle.halfReportIDs.reversed() : Dongle.halfReportIDs
        return zip(["Left", "Right"], ids).map { ($0, $1, halves[$1] ?? Half()) }
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        let menu = NSMenu()
        menu.delegate = self
        item.menu = menu
        for id in Dongle.halfReportIDs { usage[id] = UsageModel(store[id]) }

        source.onReport = { [weak self] id, reading in self?.update(id, reading) }
        source.onDevicesChanged = { [weak self] in
            guard let self else { return }
            if self.source.devices.isEmpty { self.halves = [:] }
            self.updateTitle()
        }
        source.start()

        timer = .scheduledTimer(withTimeInterval: 300, repeats: true) { [weak self] _ in self?.source.refresh() }
        NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didWakeNotification, object: nil, queue: .main
        ) { [weak self] _ in self?.source.refresh() }
        if alerts.enabled { notifier.prepare() }
        updateTitle()
    }

    func applicationWillTerminate(_ notification: Notification) { store.save() }

    private func update(_ id: UInt8, _ reading: Reading) {
        let old = halves[id]?.reading
        store.record(reading, for: id, at: Date())
        if old != reading { usage[id] = UsageModel(store[id]) }
        halves[id, default: Half()].update(reading, estimate: usage[id]!.percent(atLevel: reading.level))
        updateTitle()
        sendAlertIfDue()
        if window?.isVisible == true { updateStatistics() }
    }

    private func sendAlertIfDue() {
        // At launch, wait until both halves have been read, so one notification covers both.
        guard halves.count == Dongle.halfReportIDs.count else { return }
        let settings = alerts
        let low = Set(sides.filter { $0.half.isLow(below: settings.below) }.map(\.id))
        var schedule = schedule
        let due = schedule.due(low: low, settings: settings, at: Date())
        guard !due.isEmpty else { return }
        self.schedule = schedule
        let text = AlertText(sides.filter { due.contains($0.id) }.map { ($0.name, $0.half.short) })
        notifier.send(title: text.title, body: text.body)
    }

    private func updateTitle() {
        guard let button = item.button else { return }
        let limit = alerts.below
        let noData = source.devices.isEmpty
        button.appearsDisabled = noData
        if iconOnly || noData {
            button.image = Icons.split(color: sides.contains { $0.half.isLow(below: limit) } ? .systemRed : nil)
            button.attributedTitle = NSAttributedString()
        } else {
            button.image = nil
            button.attributedTitle = MenuBarTitle.make(sides.map { ($0.name, $0.half) }, lowBelow: limit)
        }
        button.toolTip = noData ? "No battery data from the dongle"
            : sides.map { "\($0.name): \($0.half.long)" + ($0.half.isCharging ? ", charging" : "") }.joined(separator: "\n")
        button.setAccessibilityLabel("BatteryBro, " + (button.toolTip ?? ""))
    }

    // MARK: Menu

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        if source.devices.isEmpty {
            menu.addItem(withTitle: "No battery data from the dongle", action: nil, keyEquivalent: "")
        } else {
            for side in sides {
                // Items without an action are grayed out, so these open the statistics too.
                let row = ActionItem("\(side.name): \(side.half.long)") { [weak self] in self?.showStatistics() }
                row.image = Icons.battery(
                    level: side.half.isOn ? side.half.shown ?? 0 : 0, charging: side.half.isCharging,
                    color: side.half.isLow(below: alerts.below) ? .systemRed : nil)
                if side.half.isCharging { row.setAccessibilityLabel(row.title + ", charging") }
                menu.addItem(row)
            }
        }
        menu.addItem(.separator())
        menu.addItem(ActionItem("Statistics…") { [weak self] in self?.showStatistics() })
        menu.addItem(.separator())
        menu.addItem(ActionItem("Show Only the Icon in the Menu Bar", on: iconOnly) { [weak self] in
            self?.iconOnly.toggle()
            self?.updateTitle()
        })
        menu.addItem(withTitle: "Low Battery Notifications", action: nil, keyEquivalent: "").submenu = alertMenu()
        menu.addItem(ActionItem("Swap Left and Right", on: swapped) { [weak self] in
            self?.swapped.toggle()
            self?.updateTitle()
            self?.updateStatistics()
        })
        menu.addItem(ActionItem("Open at Login", on: LoginItem.isEnabled) { LoginItem.toggle() })
        menu.addItem(.separator())
        menu.addItem(withTitle: "Quit BatteryBro", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
    }

    private func alertMenu() -> NSMenu {
        let menu = NSMenu()
        let settings = alerts
        menu.addItem(ActionItem("Notify Me", on: settings.enabled) { [weak self] in
            self?.change { $0.enabled.toggle() }
            if self?.alerts.enabled == true { self?.notifier.prepare() }
        })
        if settings.enabled, notifier.isBlocked {
            menu.addItem(ActionItem("Blocked by macOS: Open Settings…") { Notifier.openSettings() })
        }
        menu.addItem(.separator())

        func choice<T: Equatable>(_ title: String, _ key: WritableKeyPath<AlertSettings, T>, _ options: [(String, T)]) {
            let submenu = NSMenu()
            for (name, value) in options {
                submenu.addItem(ActionItem(name, on: settings[keyPath: key] == value) { [weak self] in
                    self?.change { $0[keyPath: key] = value }
                })
            }
            let current = options.first { $0.1 == settings[keyPath: key] }?.0 ?? ""
            menu.addItem(withTitle: "\(title): \(current)", action: nil, keyEquivalent: "").submenu = submenu
        }
        choice("When Below", \.below, stride(from: 5, through: 50, by: 5).map { ("\($0)%", $0) })
        choice("For", \.needsBoth, [("Either Half", false), ("Both Halves", true)])
        choice("Repeat Every", \.repeatHours, [
            ("30 Minutes", 0.5), ("Hour", 1), ("2 Hours", 2), ("4 Hours", 4), ("8 Hours", 8), ("Day", 24),
        ])
        menu.addItem(.separator())
        menu.addItem(ActionItem("Send a Test Notification") { [weak self] in
            guard let self else { return }
            self.notifier.prepare()
            let text = AlertText(self.sides.map { ($0.name, $0.half.short) })
            self.notifier.send(title: "Test notification", body: text.body)
        })
        return menu
    }

    private func change(_ edit: (inout AlertSettings) -> Void) {
        edit(&alerts)
        updateTitle()
        sendAlertIfDue()
    }

    // MARK: Statistics

    private func updateStatistics() {
        let now = Date()
        statistics.halves = sides.map {
            HalfStatistics(
                name: $0.name, half: $0.half, level: store[$0.id].samples.last?.level,
                usage: usage[$0.id]!, charge: ChargeModel(store[$0.id]), now: now)
        }
    }

    private func showStatistics() {
        updateStatistics()
        if window == nil {
            let window = NSWindow(contentViewController: NSHostingController(rootView: StatisticsView(model: statistics)))
            window.title = "BatteryBro Statistics"
            window.styleMask = [.titled, .closable]
            window.isReleasedWhenClosed = false
            window.center()
            self.window = window
        }
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
    }
}

// `BatteryBro --watch [seconds]` prints the raw reports, for checking the firmware.
if let flag = CommandLine.arguments.firstIndex(of: "--watch") {
    setvbuf(stdout, nil, _IOLBF, 0)
    let seconds = CommandLine.arguments.dropFirst(flag + 1).first.flatMap(Double.init) ?? 5
    let source = HIDSource()
    source.log = { print($0) }
    source.onReport = { id, reading in
        print("  half \(id - 0x90): level \(reading.level)% charging \(reading.charging)")
    }
    source.start()
    RunLoop.main.run(until: Date(timeIntervalSinceNow: seconds))
    print("\(source.devices.count) battery interface(s)")
    exit(source.devices.isEmpty ? 1 : 0)
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
