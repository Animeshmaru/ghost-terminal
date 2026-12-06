import AppKit

/// High-contrast checkerboard used by `ghost-capture-test` to find a window in a captured image.
final class MarkerView: NSView {
    let colorA: NSColor
    let colorB: NSColor
    let cell: CGFloat = 10

    init(frame: NSRect, colorA: NSColor, colorB: NSColor) {
        self.colorA = colorA
        self.colorB = colorB
        super.init(frame: frame)
    }

    required init?(coder: NSCoder) { fatalError() }

    override func draw(_ dirtyRect: NSRect) {
        let cols = Int(ceil(bounds.width / cell))
        let rows = Int(ceil(bounds.height / cell))
        for r in 0..<rows {
            for c in 0..<cols {
                ((r + c) % 2 == 0 ? colorA : colorB).setFill()
                NSRect(x: CGFloat(c) * cell, y: CGFloat(r) * cell, width: cell, height: cell).fill()
            }
        }
    }

    static let ghostA = NSColor(srgbRed: 1, green: 0, blue: 1, alpha: 1)    // magenta
    static let ghostB = NSColor(srgbRed: 0, green: 1, blue: 1, alpha: 1)    // cyan
    static let controlA = NSColor(srgbRed: 1, green: 1, blue: 0, alpha: 1)  // yellow
    static let controlB = NSColor(srgbRed: 0, green: 0, blue: 1, alpha: 1)  // blue
}
