import AppKit

/// Every window Ghost Terminal creates must be a GhostWindow (or go through `GhostWindow.protect`),
/// so that capture exclusion can never be switched off by accident.
final class GhostWindow: NSWindow {
    init(contentRect: NSRect, title: String = "Ghost") {
        super.init(
            contentRect: contentRect,
            styleMask: [.titled, .closable, .miniaturizable, .resizable],
            backing: .buffered,
            defer: false
        )
        super.sharingType = GhostWindow.exclusion
        self.title = title
        isReleasedWhenClosed = false
    }

    /// Pinned to `.none`: any attempt to change it is ignored.
    override var sharingType: NSWindow.SharingType {
        get { super.sharingType }
        set { super.sharingType = GhostWindow.exclusion }
    }

    /// `.none` always, except the `--capturable` launch flag used only to take design screenshots.
    static let exclusion: NSWindow.SharingType =
        CommandLine.arguments.contains("--capturable") ? .readOnly : .none

    /// Apply the same protection to a window we did not create ourselves (panels, popovers).
    static func protect(_ window: NSWindow) {
        window.sharingType = .none
    }
}
