import AppKit

/// `--marker` test mode for ghost-capture-test: Ghost shows a magenta/cyan band, and an
/// unprotected yellow/blue control window proves each capture method can see ordinary windows.
final class MarkerMode {
    let ghost: GhostWindow
    let ghostMarker: MarkerView
    let control: NSWindow
    let controlMarker: MarkerView

    init(ghost: GhostWindow, ghostMarker: MarkerView) {
        self.ghost = ghost
        self.ghostMarker = ghostMarker
        let vf = NSScreen.screens.first?.visibleFrame ?? .zero
        ghost.setFrame(NSRect(x: 0, y: 0, width: 900, height: 560), display: false)
        ghost.setFrameTopLeftPoint(NSPoint(x: vf.minX + 40, y: vf.maxY - 40))

        control = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 320, height: 220),
                           styleMask: [.titled], backing: .buffered, defer: false)
        control.title = "Ghost control (capturable)"
        control.isReleasedWhenClosed = false
        control.level = .floating
        controlMarker = MarkerView(frame: NSRect(x: 0, y: 0, width: 320, height: 220),
                                   colorA: MarkerView.controlA, colorB: MarkerView.controlB)
        controlMarker.autoresizingMask = [.width, .height]
        control.contentView = controlMarker
        control.setFrameTopLeftPoint(NSPoint(x: ghost.frame.maxX + 30, y: vf.maxY - 40))
        control.orderFront(nil)

        for name in [NSWindow.didMoveNotification, NSWindow.didResizeNotification] {
            NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in self?.write() }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { [weak self] in self?.write() }
    }

    /// Writes window IDs and marker rects (global CoreGraphics coordinates: points, top-left origin).
    func write() {
        guard let primary = NSScreen.screens.first else { return }
        func cgRect(_ v: NSView, in w: NSWindow) -> [Double] {
            let r = w.convertToScreen(v.convert(v.bounds, to: nil))
            return [r.minX, primary.frame.maxY - r.maxY, r.width, r.height].map(Double.init)
        }
        let screen = ghost.screen ?? primary
        let displayID = (screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value ?? 0
        let info: [String: Any] = [
            "ghostWindowID": ghost.windowNumber,
            "controlWindowID": control.windowNumber,
            "ghostMarkerRect": cgRect(ghostMarker, in: ghost),
            "controlMarkerRect": cgRect(controlMarker, in: control),
            "displayID": displayID,
            "displayFrame": [screen.frame.minX, primary.frame.maxY - screen.frame.maxY,
                             screen.frame.width, screen.frame.height].map(Double.init),
            "ghostSharingType": ghost.sharingType.rawValue,
            "pid": ProcessInfo.processInfo.processIdentifier,
        ]
        let dir = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Caches/GhostTerminal")
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        if let data = try? JSONSerialization.data(withJSONObject: info, options: [.prettyPrinted, .sortedKeys]) {
            try? data.write(to: dir.appendingPathComponent("marker.json"))
        }
    }
}
