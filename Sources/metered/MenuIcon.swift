import AppKit

/// "Capped bars": three usage bars under a dashed limit line, on an 18 pt grid.
/// A template image, so macOS tints it for light, dark and highlighted menu bars.
func menuBarIcon() -> NSImage {
    let image = NSImage(size: NSSize(width: 18, height: 18), flipped: true) { _ in
        NSColor.black.setFill()
        func pill(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat, radius: CGFloat) {
            NSBezierPath(roundedRect: NSRect(x: x, y: y, width: w, height: h), xRadius: radius, yRadius: radius).fill()
        }
        for i in 0..<4 {
            pill(2 + CGFloat(i) * 3.8, 1.8, 2.6, 1.4, radius: 0.7)
        }
        pill(2, 11, 3.6, 5, radius: 1)
        pill(7.2, 8, 3.6, 8, radius: 1)
        pill(12.4, 5, 3.6, 11, radius: 1)
        return true
    }
    image.isTemplate = true
    image.accessibilityDescription = "metered"
    return image
}
