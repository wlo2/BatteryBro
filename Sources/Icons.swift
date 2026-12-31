import AppKit

/// The app's icons, drawn from simple shapes. Without a color they are template
/// images, which macOS tints to suit the menu.
enum Icons {
    /// The menu bar icon: a battery split in two. The app icon has the same shape, in
    /// Icon/AppIcon.icon/Assets/battery.svg.
    static func split(color: NSColor? = nil) -> NSImage {
        image(NSSize(width: 18, height: 18), color) {
            let battery = rounded(0.5, 4, 15, 10, 2.5)
            battery.append(rounded(16, 7, 1.5, 4, 0.75))
            clipped(to: polygon([(0, 0), (6, 0), (9, 18), (0, 18)])) { battery.fill() }
            clipped(to: polygon([(8, 0), (18, 0), (18, 18), (11, 18)])) { battery.fill() }
        }
    }

    /// A battery filled to `level` percent, with a bolt while it charges.
    static func battery(level: Int, charging: Bool, color: NSColor? = nil) -> NSImage {
        image(NSSize(width: 26, height: 14), color) {
            let outline = rounded(0.6, 1.1, 21.8, 11.8, 3.2)
            outline.lineWidth = 1.2
            outline.stroke()
            rounded(23.6, 4.75, 1.6, 4.5, 0.8).fill()

            let fill = rounded(2.4, 2.9, max(2, 18.2 * CGFloat(level) / 100), 8.2, 1.6)
            guard charging else { return fill.fill() }
            // A gap around the bolt keeps it readable on the filled part.
            let gap = NSBezierPath(rect: NSRect(x: 0, y: 0, width: 26, height: 14))
            gap.append(bolt(scale: 1.55))
            gap.windingRule = .evenOdd
            clipped(to: gap) { fill.fill() }
            bolt(scale: 1).fill()
        }
    }

    private static func bolt(scale: CGFloat) -> NSBezierPath {
        polygon([(1, 5), (-3, -0.75), (-0.4, -0.75), (-1, -5), (3, 0.75), (0.4, 0.75)]
            .map { (11.5 + $0.0 * scale, 7 + $0.1 * (scale == 1 ? 1 : 1.35)) })
    }

    private static func image(_ size: NSSize, _ color: NSColor?, _ draw: @escaping () -> Void) -> NSImage {
        let image = NSImage(size: size, flipped: false) { _ in
            (color ?? .black).set()
            draw()
            return true
        }
        image.isTemplate = color == nil
        return image
    }

    private static func rounded(_ x: CGFloat, _ y: CGFloat, _ width: CGFloat, _ height: CGFloat, _ radius: CGFloat) -> NSBezierPath {
        NSBezierPath(roundedRect: NSRect(x: x, y: y, width: width, height: height), xRadius: radius, yRadius: radius)
    }

    private static func polygon(_ points: [(CGFloat, CGFloat)]) -> NSBezierPath {
        let path = NSBezierPath()
        path.move(to: NSPoint(x: points[0].0, y: points[0].1))
        points.dropFirst().forEach { path.line(to: NSPoint(x: $0.0, y: $0.1)) }
        path.close()
        return path
    }

    private static func clipped(to path: NSBezierPath, _ draw: () -> Void) {
        NSGraphicsContext.saveGraphicsState()
        path.addClip()
        draw()
        NSGraphicsContext.restoreGraphicsState()
    }
}
