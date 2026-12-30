import SwiftUI

// Draws the menu bar title, the menu rows and the statistics window with sample data, in light and dark.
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

let learned = StatisticsModel()
learned.halves = [
    statistics("Left", half(32), history(cycles: 7, days: 12, chargeHours: 1.8, wear: 0.015, last: 32)),
    statistics("Right", half(41, charging: true), history(cycles: 7, days: 14, chargeHours: 1.8, wear: 0.005, last: 41)),
]
let starting = StatisticsModel()
starting.halves = [
    statistics("Left", half(32), history(cycles: 0, days: 12, chargeHours: 2, wear: 0, last: 60)),
    statistics("Right", half(41), History()),
]

struct Rows: View {
    let halves: [(String, Half)]
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Image(nsImage: Icons.split())
            Image(nsImage: Icons.split(color: .systemRed))
            ForEach(halves.indices, id: \.self) { index in
                let half = halves[index].1
                HStack {
                    Image(nsImage: Icons.battery(level: half.shown!, charging: half.isCharging, color: half.isLow(below: 15) ? .systemRed : nil))
                    Text("\(halves[index].0): \(half.long)")
                }
            }
            TitleView(title: MenuBarTitle.make([("Left", half(12)), ("Right", half(41, charging: true))], lowBelow: 15))
                .frame(width: 140, height: 20)
        }
        .padding(16)
        .frame(width: 190, alignment: .leading)
    }
}

struct TitleView: NSViewRepresentable {
    let title: NSAttributedString
    func makeNSView(context: Context) -> NSTextField { NSTextField(labelWithAttributedString: title) }
    func updateNSView(_ view: NSTextField, context: Context) {}
}

let sheet = HStack(alignment: .top, spacing: 0) {
    Rows(halves: [("Left", half(12)), ("Right", half(41, charging: true)), ("Full", half(100)), ("Half", half(50)),
                  ("Low", half(5, charging: true)), ("Full", half(100, charging: true))])
    StatisticsView(model: learned)
    StatisticsView(model: starting)
}
.fixedSize()

var images: [NSBitmapImageRep] = []
for name in [NSAppearance.Name.aqua, .darkAqua] {
    let view = NSHostingView(rootView: sheet.background(Color(nsColor: .windowBackgroundColor)))
    let window = NSWindow(contentRect: .zero, styleMask: .borderless, backing: .buffered, defer: false)
    window.appearance = NSAppearance(named: name)
    window.contentView = view
    view.frame = NSRect(origin: .zero, size: view.fittingSize)
    window.setContentSize(view.fittingSize)
    view.layoutSubtreeIfNeeded()
    RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.3))
    let image = view.bitmapImageRepForCachingDisplay(in: view.bounds)!
    view.cacheDisplay(in: view.bounds, to: image)
    images.append(image)
}
let size = images[0].size
let result = NSImage(size: NSSize(width: size.width, height: size.height * 2), flipped: false) { _ in
    images[0].draw(in: NSRect(x: 0, y: size.height, width: size.width, height: size.height))
    images[1].draw(in: NSRect(origin: .zero, size: size))
    return true
}
let bitmap = NSBitmapImageRep(data: result.tiffRepresentation!)!
try bitmap.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: CommandLine.arguments[1]))
