import SwiftUI

/// What the panel shows besides the preferences.
final class PanelStatus: ObservableObject {
    struct Side: Identifiable {
        var name: String
        var half: Half
        var id: String { name }
    }

    /// Empty while no dongle reports battery levels.
    @Published var halves: [Side] = []
    @Published var alertsBlocked = false
    @Published var openAtLogin = false
    @Published var loginRefused = false
}

/// The panel under the menu bar icon.
struct PanelView: View {
    struct Actions {
        var setOpenAtLogin: (Bool) -> Void = { _ in }
        var openLoginItems = {}
        var openNotificationSettings = {}
        var sendTest = {}
        var openStatistics = {}
    }

    @ObservedObject var status: PanelStatus
    @ObservedObject var preferences: Preferences
    let actions: Actions

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if status.halves.isEmpty {
                Label("No battery data from the dongle", systemImage: "exclamationmark.triangle.fill")
                    .font(.callout)
                    .foregroundStyle(.orange)
            } else {
                HStack(alignment: .top) {
                    ForEach(status.halves) { side in
                        if side.id != status.halves.first?.id { Spacer() }
                        HalfView(side: side, lowBelow: preferences.alerts.below)
                    }
                }
            }
            Divider()
            notifications
            Divider()
            options
            Divider()
            HStack {
                Button("Statistics…", action: actions.openStatistics)
                Spacer()
                Button("Quit") { NSApp.terminate(nil) }
            }
            .buttonStyle(.borderless)
        }
        .padding(14)
        .frame(width: 300)
    }

    private var notifications: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Low Battery Notifications").font(.headline)
                Spacer()
                miniSwitch("Low battery notifications", $preferences.alerts.enabled)
            }
            VStack(spacing: 6) {
                choice("When below", $preferences.alerts.below, stride(from: 5, through: 50, by: 5).map { ("\($0)%", $0) })
                choice("For", $preferences.alerts.needsBoth, [("Either half", false), ("Both halves", true)])
                choice("Repeat every", $preferences.alerts.repeatHours, [
                    ("30 minutes", 0.5), ("Hour", 1), ("2 hours", 2), ("4 hours", 4), ("8 hours", 8), ("Day", 24),
                ])
            }
            .disabled(!preferences.alerts.enabled)
            .opacity(preferences.alerts.enabled ? 1 : 0.5)
            HStack {
                Text("Fully Charged Notifications").font(.headline)
                Spacer()
                miniSwitch("Fully charged notifications", $preferences.chargedAlerts)
            }
            .padding(.top, 4)
            if preferences.wantsNotifications {
                if status.alertsBlocked {
                    warning("macOS blocks notifications from BatteryBro.", "Open Settings…", actions.openNotificationSettings)
                } else {
                    Button("Send a Test", action: actions.sendTest).buttonStyle(.borderless).font(.callout)
                }
            }
        }
    }

    private var options: some View {
        VStack(alignment: .leading, spacing: 8) {
            option("Show only the icon in the menu bar", $preferences.iconOnly)
            option("Swap left and right", $preferences.swapped)
            option("Open at login", Binding(get: { status.openAtLogin }, set: { wanted in
                actions.setOpenAtLogin(wanted)
                status.loginRefused = status.openAtLogin != wanted
            }))
            if status.loginRefused {
                warning("macOS refused the change. If BatteryBro is already in Login Items, remove it there and try again.",
                        "Open Login Items…", actions.openLoginItems)
            }
        }
    }

    private func miniSwitch(_ title: String, _ value: Binding<Bool>) -> some View {
        Toggle(title, isOn: value).toggleStyle(.switch).controlSize(.mini).labelsHidden()
    }

    private func option(_ title: String, _ value: Binding<Bool>) -> some View {
        HStack {
            Text(title)
            Spacer()
            miniSwitch(title, value)
        }
    }

    private func choice<T: Hashable>(_ title: String, _ value: Binding<T>, _ options: [(name: String, value: T)]) -> some View {
        HStack {
            Text(title)
            Spacer()
            Picker(title, selection: value) {
                ForEach(options, id: \.value) { Text($0.name).tag($0.value) }
            }
            .labelsHidden()
            .controlSize(.small)
            .fixedSize()
        }
    }

    private func warning(_ text: String, _ button: String, _ action: @escaping () -> Void) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(text)
                .font(.footnote)
                .foregroundStyle(.red)
                .fixedSize(horizontal: false, vertical: true)
            Button(button, action: action).buttonStyle(.borderless).font(.callout)
        }
    }
}

/// A half: its name and a battery with the percentage inside.
private struct HalfView: View {
    let side: PanelStatus.Side
    let lowBelow: Int

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 8) {
                Text(side.name).font(.headline)
                BatteryView(level: side.half.isOn ? side.half.shown : nil, isCharging: side.half.isCharging,
                            isLow: side.half.isLow(below: lowBelow), text: text)
            }
            if !side.half.isOn, let last = side.half.shown {
                Text("Last seen at \(last)%").font(.caption).foregroundStyle(.secondary)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(side.name): \(side.half.long)" + (side.half.isCharging ? ", charging" : ""))
    }

    private var text: String {
        if side.half.isOn { return side.half.short }
        return side.half.reading == nil ? "–" : "Off"
    }
}

struct BatteryView: View {
    /// Nil draws an empty battery.
    let level: Int?
    let isCharging: Bool
    let isLow: Bool
    let text: String

    var body: some View {
        HStack(spacing: 1.5) {
            ZStack(alignment: .leading) {
                RoundedRectangle(cornerRadius: 6).strokeBorder(.secondary, lineWidth: 1)
                GeometryReader { space in
                    if let level {
                        RoundedRectangle(cornerRadius: 4)
                            .fill(tint.opacity(0.45))
                            .frame(width: max(4, space.size.width * CGFloat(level) / 100))
                    }
                }
                .padding(2)
                HStack(spacing: 1) {
                    if isCharging { Image(systemName: "bolt.fill").imageScale(.small) }
                    Text(text).monospacedDigit()
                }
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(level == nil ? .secondary : .primary)
                .frame(maxWidth: .infinity)
            }
            .frame(width: 52, height: 22)
            Capsule().fill(.secondary).frame(width: 2, height: 8)
        }
    }

    private var tint: Color { isCharging ? .green : isLow ? .red : .primary }
}
