import AppKit
import SwiftUI
import UniformTypeIdentifiers

final class AppDelegate: NSObject, NSApplicationDelegate, NSPopoverDelegate {
    private let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    private let popover = NSPopover()
    private var popoverClosedAt: TimeInterval = 0
    private let source = HIDSource()
    private let store = HistoryStore()
    private let notifier = Notifier()
    private let preferences = Preferences()
    private let status = PanelStatus()
    private let statistics = StatisticsModel()
    private var window: NSWindow?
    private var halves: [UInt8: Half] = [:]
    private var usage: [UInt8: UsageModel] = [:]
    private var timer: Timer?
    /// When a half came back with a doubtful 100%.
    private var doubtfulSince: [UInt8: Date] = [:]

    private var sides: [(name: String, id: UInt8, half: Half)] {
        let ids = preferences.swapped ? Dongle.halfReportIDs.reversed() : Dongle.halfReportIDs
        return zip(["Left", "Right"], ids).map { ($0, $1, halves[$1] ?? Half()) }
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        setUpPanel()
        setUpMenu()
        for id in Dongle.halfReportIDs { usage[id] = UsageModel(store[id]) }

        source.onReport = { [weak self] id, reading in self?.update(id, reading) }
        source.onDevicesChanged = { [weak self] in
            guard let self else { return }
            if self.source.devices.isEmpty { self.halves = [:] }
            self.show()
        }
        source.start()

        timer = .scheduledTimer(withTimeInterval: 300, repeats: true) { [weak self] _ in self?.source.refresh() }
        NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didWakeNotification, object: nil, queue: .main
        ) { [weak self] _ in self?.source.refresh() }

        notifier.onPermission = { [weak self] allowed in self?.status.alertsBlocked = !allowed }
        if preferences.wantsNotifications { notifier.prepare() }
        preferences.onChange = { [weak self] in
            // The new value is in place only after the change has been announced.
            DispatchQueue.main.async { self?.preferencesChanged() }
        }
        show()
    }

    func applicationWillTerminate(_ notification: Notification) { store.save() }

    /// Opening the app again shows the panel, in case the icon is hidden behind the notch.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if !popover.isShown { togglePanel() }
        return false
    }

    // MARK: Updates

    private func update(_ id: UInt8, _ reading: Reading) {
        if halves[id]?.isDoubtful(reading) == true {
            guard let since = doubtfulSince[id] else {
                doubtfulSince[id] = Date()
                DispatchQueue.main.asyncAfter(deadline: .now() + 10) { [weak self] in self?.source.refresh() }
                return
            }
            guard Date().timeIntervalSince(since) >= 9 else { return }
        }
        doubtfulSince[id] = nil
        let old = halves[id]?.reading
        store.record(reading, for: id, at: Date())
        if old != reading { usage[id] = UsageModel(store[id]) }
        halves[id, default: Half()].update(reading, estimate: usage[id]!.percent(atLevel: reading.level))
        show()
        sendAlertIfDue()
        if preferences.chargedSchedule.isDue(id, from: old, to: halves[id]!), preferences.chargedAlerts,
           let name = sides.first(where: { $0.id == id })?.name {
            notifier.send("charged-\(id)", title: "\(name) half is charged", body: "You can unplug it.")
        }
    }

    private func preferencesChanged() {
        if preferences.wantsNotifications { notifier.prepare() }
        show()
        sendAlertIfDue()
    }

    private func sendAlertIfDue() {
        // At launch, wait until both halves have been read, so one notification covers both.
        guard halves.count == Dongle.halfReportIDs.count else { return }
        let settings = preferences.alerts
        let low = Set(sides.filter { $0.half.isLow(below: settings.below) }.map(\.id))
        let due = preferences.schedule.due(low: low, settings: settings, at: Date())
        guard !due.isEmpty else { return }
        let text = AlertText(sides.filter { due.contains($0.id) }.map { ($0.name, $0.half.short) })
        notifier.send(title: text.title, body: text.body)
    }

    /// Brings the menu bar, the panel and the statistics up to date.
    private func show() {
        let limit = preferences.alerts.below
        let noData = source.devices.isEmpty
        let named = sides.map { (name: $0.name, half: $0.half) }
        status.halves = noData ? [] : named.map { PanelStatus.Side(name: $0.name, half: $0.half) }
        if window?.isVisible == true { updateStatistics() }

        guard let button = item.button else { return }
        button.appearsDisabled = noData
        if preferences.iconOnly || noData {
            button.image = Icons.split(color: named.contains { $0.half.isLow(below: limit) } ? .systemRed : nil)
            button.attributedTitle = NSAttributedString()
        } else {
            button.image = nil
            button.attributedTitle = MenuBarTitle.make(named, lowBelow: limit)
        }
        button.toolTip = noData ? "No battery data from the dongle"
            : named.map { "\($0.name): \($0.half.long)" + ($0.half.isCharging ? ", charging" : "") }.joined(separator: "\n")
        button.setAccessibilityLabel("BatteryBro, " + (button.toolTip ?? ""))
    }

    // MARK: Panel

    private func setUpPanel() {
        item.button?.target = self
        item.button?.action = #selector(togglePanel)
        let panel = NSHostingController(rootView: PanelView(status: status, preferences: preferences, actions: .init(
            setOpenAtLogin: { [weak self] in self?.status.openAtLogin = LoginItem.setEnabled($0) },
            openLoginItems: LoginItem.openSettings,
            openNotificationSettings: Notifier.openSettings,
            sendTest: { [weak self] in
                guard let self else { return }
                let text = AlertText(self.sides.map { ($0.name, $0.half.short) })
                self.notifier.send(title: "Test notification", body: text.body)
            },
            openStatistics: { [weak self] in
                self?.popover.performClose(nil)
                self?.showStatistics()
            })))
        panel.sizingOptions = .preferredContentSize
        popover.contentViewController = panel
        popover.behavior = .transient
        popover.delegate = self
    }

    func popoverWillClose(_ notification: Notification) {
        popoverClosedAt = ProcessInfo.processInfo.systemUptime
    }

    @objc private func togglePanel() {
        guard let button = item.button else { return }
        if popover.isShown {
            popover.performClose(nil)
        } else if ProcessInfo.processInfo.systemUptime - popoverClosedAt > 0.08 {
            // A click on the icon is also a click outside the panel, and macOS may close the panel
            // just before the click gets here. Such a click must not open it again.
            status.openAtLogin = LoginItem.isEnabled
            status.loginRefused = false
            notifier.checkPermission()
            source.refresh()
            NSApp.activate(ignoringOtherApps: true)
            popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
            popover.contentViewController?.view.window?.makeKey()
        }
    }

    /// Never visible for a menu bar app, but it makes these keys work in its windows.
    private func setUpMenu() {
        let menu = NSMenu()
        for (title, name, action, key) in [
            ("BatteryBro", "Quit BatteryBro", #selector(NSApplication.terminate(_:)), "q"),
            ("Window", "Close", #selector(NSWindow.performClose(_:)), "w"),
        ] {
            let submenu = NSMenu(title: title)
            submenu.addItem(withTitle: name, action: action, keyEquivalent: key)
            menu.addItem(withTitle: title, action: nil, keyEquivalent: "").submenu = submenu
        }
        NSApp.mainMenu = menu
    }

    // MARK: Statistics

    private func updateStatistics() {
        let now = Date()
        statistics.halves = sides.map {
            HalfStatistics(
                name: $0.name, half: $0.half, level: store[$0.id].samples.last?.level,
                usage: usage[$0.id]!, charge: ChargeModel(store[$0.id]), now: now)
        }
        statistics.isEmpty = store.isEmpty
    }

    private func exportStatistics() {
        guard let window else { return }
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.json]
        let day = Date().formatted(.iso8601.year().month().day())
        panel.nameFieldStringValue = "BatteryBro Statistics \(day).json"
        panel.beginSheetModal(for: window) { [weak self] response in
            guard let self, response == .OK, let url = panel.url else { return }
            do { try self.store.export(to: url) } catch { self.report(error, "The statistics could not be exported") }
        }
    }

    private func importStatistics() {
        guard let window else { return }
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.json]
        panel.beginSheetModal(for: window) { [weak self] response in
            guard let self, response == .OK, let url = panel.url else { return }
            panel.orderOut(nil)
            do {
                let new = try HistoryStore.read(url)
                self.confirm("Replace the statistics on this Mac?",
                             "What BatteryBro has learned here is replaced with the file. This cannot be undone.",
                             button: "Replace") { self.replaceStatistics(with: new) }
            } catch {
                self.report(error, "The file could not be imported")
            }
        }
    }

    private func resetStatistics() {
        confirm("Reset the statistics of both halves?",
                "BatteryBro forgets everything it has learned and starts again. This cannot be undone, but you can export the statistics first.",
                button: "Reset") { [weak self] in self?.replaceStatistics(with: [:]) }
    }

    private func replaceStatistics(with new: [String: History]) {
        store.replace(with: new)
        let readings = halves.compactMapValues(\.reading)
        halves = [:]
        for id in Dongle.halfReportIDs { usage[id] = UsageModel(store[id]) }
        // Show the current levels again, now by the new history.
        for (id, reading) in readings { update(id, reading) }
        updateStatistics()
    }

    private func confirm(_ title: String, _ text: String, button: String, _ action: @escaping () -> Void) {
        guard let window else { return }
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = text
        alert.addButton(withTitle: button).hasDestructiveAction = true
        alert.addButton(withTitle: "Cancel")
        alert.beginSheetModal(for: window) { if $0 == .alertFirstButtonReturn { action() } }
    }

    private func report(_ error: Error, _ title: String) {
        guard let window else { return }
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = error.localizedDescription
        alert.beginSheetModal(for: window)
    }

    private func showStatistics() {
        updateStatistics()
        if window == nil {
            let window = NSWindow(contentViewController: NSHostingController(rootView: StatisticsView(model: statistics, actions: .init(
                export: { [weak self] in self?.exportStatistics() },
                importFile: { [weak self] in self?.importStatistics() },
                reset: { [weak self] in self?.resetStatistics() }))))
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
