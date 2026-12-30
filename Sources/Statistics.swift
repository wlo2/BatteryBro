import SwiftUI

/// The statistics of one half, ready to show. A figure without enough data says what it needs.
struct HalfStatistics: Identifiable {
    struct Figure {
        var value: String
        var note = ""
        var isKnown = true

        static func waiting(_ note: String) -> Figure { Figure(value: "Learning…", note: note, isKnown: false) }
    }

    let id: String
    let icon: NSImage
    let level: String
    let levelNote: String
    let health: Figure
    let fullLife: Figure
    let lifeLeft: Figure
    let chargeTime: Figure

    init(name: String, half: Half, level: Int?, usage: UsageModel, charge: ChargeModel, now: Date) {
        id = name
        icon = Icons.battery(level: half.shown ?? 0, charging: half.isCharging)
        self.level = half.long
        levelNote = usage.isCalibrated ? "Calibrated" : "Calibrating: \(Int(usage.observed / UsageModel.full * 100))% done"

        if let health = charge.health {
            self.health = Figure(value: "About \(Int((health * 20).rounded()) * 5)%", note: "Of your first charges")
        } else {
            health = .waiting("\(charge.fullHours.count) of \(ChargeModel.chargesForHealth) full charges seen")
        }

        if let full = usage.fullHours, let level, let left = usage.hoursLeft(atLevel: Double(level)) {
            let note = usage.isCalibrated ? "" : "Rough until calibrated"
            fullLife = Figure(value: HalfStatistics.duration(full), note: note)
            lifeLeft = Figure(value: HalfStatistics.duration(left), note: note)
        } else {
            fullLife = .waiting("Needs a quarter of a charge")
            lifeLeft = .waiting("Needs a quarter of a charge")
        }

        if let level, let hours = charge.hoursToFull(fromLevel: level, at: now) {
            chargeTime = Figure(value: HalfStatistics.duration(hours), note: half.isCharging ? "Until full" : "If you plug it in now")
        } else {
            chargeTime = .waiting("Needs one full charge")
        }
    }

    static func duration(_ hours: Double) -> String {
        if hours >= 240 { return "\(Int((hours / 24).rounded())) days" }
        if hours >= 36 { return String(format: "%.1f days", hours / 24) }
        if hours >= 10 { return "\(Int(hours.rounded())) hours" }
        let minutes = max(5, Int((hours * 12).rounded()) * 5)
        return minutes < 60 ? "\(minutes) min" : "\(minutes / 60) h" + (minutes % 60 == 0 ? "" : " \(minutes % 60) min")
    }
}

final class StatisticsModel: ObservableObject {
    @Published var halves: [HalfStatistics] = []
    @Published var isEmpty = true
}

struct StatisticsView: View {
    struct Actions {
        var export = {}
        var importFile = {}
        var reset = {}
    }

    @ObservedObject var model: StatisticsModel
    let actions: Actions
    var version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "dev"

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            Grid(alignment: .topLeading, horizontalSpacing: 28, verticalSpacing: 14) {
                GridRow {
                    Text("")
                    ForEach(model.halves) { half in
                        VStack(alignment: .leading, spacing: 4) {
                            Text(half.id).font(.headline)
                            HStack(spacing: 6) {
                                Image(nsImage: half.icon)
                                Text(half.level).monospacedDigit()
                            }
                            Text(half.levelNote).font(.caption).foregroundStyle(.secondary)
                        }
                    }
                }
                Divider()
                row("Battery health", \.health)
                row("Lasts on a full charge", \.fullLife)
                row("Left on this charge", \.lifeLeft)
                row("Time to full charge", \.chargeTime)
            }
            Text("Estimates are based on how each half has drained and charged since BatteryBro started watching, so they follow your usual days, including nights and weekends.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            HStack {
                Button("Export…", action: actions.export)
                    .disabled(model.isEmpty)
                    .help("Save the statistics to a file, for example to move them to a new Mac")
                Button("Import…", action: actions.importFile)
                    .help("Replace the statistics with an exported file")
                Spacer()
                Button("Reset…", action: actions.reset)
                    .disabled(model.isEmpty)
                    .help("Forget everything and start learning again")
            }
            VStack(spacing: 4) {
                Link("v\(version) · GitHub", destination: URL(string: "https://github.com/wlo2/BatteryBro")!)
                Text("gggggJJJJJJJJJJJJJEEEEEEEBBBBbbbBDDDDDDDDdddddddDDDDT Industries 2026")
                    .foregroundStyle(.tertiary)
            }
            .font(.caption2)
            .frame(maxWidth: .infinity)
        }
        .padding(22)
        .frame(width: 560)
    }

    private func row(_ title: String, _ figure: KeyPath<HalfStatistics, HalfStatistics.Figure>) -> some View {
        GridRow {
            Text(title)
            ForEach(model.halves) { half in
                VStack(alignment: .leading, spacing: 2) {
                    Text(half[keyPath: figure].value)
                        .fontWeight(half[keyPath: figure].isKnown ? .semibold : .regular)
                        .foregroundStyle(half[keyPath: figure].isKnown ? .primary : .secondary)
                    if !half[keyPath: figure].note.isEmpty {
                        Text(half[keyPath: figure].note).font(.caption).foregroundStyle(.secondary)
                    }
                }
            }
        }
    }
}
