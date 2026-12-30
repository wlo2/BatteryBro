import AppKit

/// The levels as shown in the menu bar, such as "L 30%  R 45%" with a bolt while charging.
enum MenuBarTitle {
    static func make(_ sides: [(name: String, half: Half)], lowBelow limit: Int) -> NSAttributedString {
        let font = NSFont.monospacedDigitSystemFont(ofSize: NSFont.systemFontSize, weight: .regular)
        let title = NSMutableAttributedString()
        for (index, side) in sides.enumerated() {
            var attributes: [NSAttributedString.Key: Any] = [.font: font]
            if side.half.isLow(below: limit) { attributes[.foregroundColor] = NSColor.systemRed }
            // The variation selector asks for the plain bolt, not the emoji.
            let bolt = side.half.isCharging ? "\u{26A1}\u{FE0E}" : ""
            title.append(NSAttributedString(
                string: (index > 0 ? "  " : "") + "\(side.name.prefix(1)) \(side.half.short)\(bolt)", attributes: attributes))
        }
        return title
    }
}
