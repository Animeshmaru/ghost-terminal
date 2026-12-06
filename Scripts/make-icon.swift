// Renders Resources/AppIcon.icns: a white ghost on a deep violet glass tile.
// Usage: swift Scripts/make-icon.swift <output-dir>
import AppKit

let out = URL(fileURLWithPath: CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "Resources")
let iconset = FileManager.default.temporaryDirectory.appendingPathComponent("AppIcon.iconset")
try? FileManager.default.removeItem(at: iconset)
try! FileManager.default.createDirectory(at: iconset, withIntermediateDirectories: true)

func render(_ px: Int) -> Data {
    let s = CGFloat(px)
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: px, pixelsHigh: px, bitsPerSample: 8,
                               samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                               colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)

    // Tile (macOS icon grid: 824/1024 body, centred)
    let inset = s * 100 / 1024
    let tile = NSRect(x: inset, y: inset, width: s - inset * 2, height: s - inset * 2)
    let tilePath = NSBezierPath(roundedRect: tile, xRadius: tile.width * 0.225, yRadius: tile.width * 0.225)
    NSGradient(colors: [NSColor(srgbRed: 0.28, green: 0.20, blue: 0.55, alpha: 1),
                        NSColor(srgbRed: 0.08, green: 0.06, blue: 0.16, alpha: 1)])!
        .draw(in: tilePath, angle: -90)
    NSColor.white.withAlphaComponent(0.10).setStroke()
    tilePath.lineWidth = max(1, s / 256)
    tilePath.stroke()

    // Ghost
    let gw = tile.width * 0.52, gh = gw * 1.15
    let gx = tile.midX - gw / 2, gy = tile.midY - gh / 2 - tile.height * 0.01
    let r = gw / 2
    let p = NSBezierPath()
    p.move(to: NSPoint(x: gx, y: gy + gh - r))
    p.appendArc(withCenter: NSPoint(x: gx + r, y: gy + gh - r), radius: r, startAngle: 180, endAngle: 0, clockwise: true)
    p.line(to: NSPoint(x: gx + gw, y: gy + gh * 0.12))
    let step = gw / 3
    for i in 0..<3 {
        let x1 = gx + gw - CGFloat(i) * step
        p.curve(to: NSPoint(x: x1 - step, y: gy + gh * 0.12),
                controlPoint1: NSPoint(x: x1 - step * 0.25, y: gy - gh * 0.06),
                controlPoint2: NSPoint(x: x1 - step * 0.75, y: gy + gh * 0.30))
    }
    p.close()
    NSGradient(colors: [NSColor.white, NSColor(srgbRed: 0.84, green: 0.80, blue: 1, alpha: 1)])!.draw(in: p, angle: -90)

    let eye = gw * 0.15
    NSColor(srgbRed: 0.14, green: 0.10, blue: 0.28, alpha: 1).setFill()
    NSBezierPath(ovalIn: NSRect(x: gx + gw * 0.27, y: gy + gh * 0.50, width: eye, height: eye * 1.35)).fill()
    NSBezierPath(ovalIn: NSRect(x: gx + gw * 0.58, y: gy + gh * 0.50, width: eye, height: eye * 1.35)).fill()

    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])!
}

for base in [16, 32, 128, 256, 512] {
    try! render(base).write(to: iconset.appendingPathComponent("icon_\(base)x\(base).png"))
    try! render(base * 2).write(to: iconset.appendingPathComponent("icon_\(base)x\(base)@2x.png"))
}
let p = Process()
p.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
p.arguments = ["-c", "icns", iconset.path, "-o", out.appendingPathComponent("AppIcon.icns").path]
try! p.run(); p.waitUntilExit()
print(p.terminationStatus == 0 ? "wrote \(out.path)/AppIcon.icns" : "iconutil failed")
