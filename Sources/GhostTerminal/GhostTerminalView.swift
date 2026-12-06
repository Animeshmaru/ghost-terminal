import AppKit
import SwiftTerm

/// SwiftTerm view with terminal-correct scrolling and Mac text-editing shortcuts.
///
/// SwiftTerm 1.10's `scrollWheel` only moves its own scrollback. Full-screen TUIs like Claude Code
/// draw on the alternate screen and/or turn on mouse reporting, where there is no scrollback, so
/// the wheel did nothing. Like iTerm2 and Terminal.app, this view:
///   • sends wheel events to the program when it asked for mouse reporting,
///   • sends ↑/↓ keys on the alternate screen ("alternate scroll"),
///   • otherwise scrolls the scrollback.
final class GhostTerminalView: LocalProcessTerminalView {
    private var pending: CGFloat = 0
    /// Set by ⌘A; the next Delete clears the input line instead of deleting one character.
    private var selectAllArmed = false
    /// Called on every chunk of program output / on the terminal bell (used for "Claude is done").
    var onOutput: (() -> Void)?
    var onBell: (() -> Void)?

    override func dataReceived(slice: ArraySlice<UInt8>) {
        super.dataReceived(slice: slice)
        onOutput?()
    }

    /// No beep (it would be heard in the meeting); the tab shows a dot instead.
    override func bell(source: Terminal) { onBell?() }

    /// Called from Ghost's scroll-wheel event monitor (SwiftTerm's `scrollWheel` is not overridable).
    /// Returns false when SwiftTerm should handle the event itself (normal scrollback).
    func handleScroll(_ event: NSEvent) -> Bool {
        let t = getTerminal()
        let reporting = allowMouseReporting && t.mouseMode != .off
        guard reporting || t.isCurrentBufferAlternate else { return false }
        // Trackpads report pixels; wheels report lines.
        pending += event.hasPreciseScrollingDeltas ? event.scrollingDeltaY / 12 : event.scrollingDeltaY
        let steps = Int(pending)
        guard steps != 0 else { return true }
        pending -= CGFloat(steps)
        let count = min(abs(steps), 8)
        let up = steps > 0

        if reporting {
            let p = convert(event.locationInWindow, from: nil)
            let cellW = bounds.width / CGFloat(max(t.cols, 1))
            let cellH = bounds.height / CGFloat(max(t.rows, 1))
            let col = min(max(Int(p.x / cellW), 0), t.cols - 1)
            let row = min(max(Int((bounds.height - p.y) / cellH), 0), t.rows - 1)
            let f = event.modifierFlags
            let flags = t.encodeButton(button: up ? 4 : 5, release: false,
                                       shift: f.contains(.shift), meta: f.contains(.option), control: f.contains(.control))
            for _ in 0..<count { t.sendEvent(buttonFlags: flags, x: col, y: row) }
        } else {
            let seq = up ? (t.applicationCursor ? "\u{1b}OA" : "\u{1b}[A")
                         : (t.applicationCursor ? "\u{1b}OB" : "\u{1b}[B")
            for _ in 0..<count { send(txt: seq) }
        }
        return true
    }

    /// Mac-style editing keys, mapped to what shells and Claude Code understand
    /// (the same mapping as iTerm2's "Natural Text Editing"). Returns true if handled.
    func handleEditingShortcut(_ e: NSEvent) -> Bool {
        let f = e.modifierFlags.intersection([.command, .option, .control, .shift])
        let deleteKey: UInt16 = 51, forwardDelete: UInt16 = 117, left: UInt16 = 123, right: UInt16 = 124

        // ⌘A then Delete → clear the line you're typing.
        if selectAllArmed {
            selectAllArmed = false
            if f.isEmpty && (e.keyCode == deleteKey || e.keyCode == forwardDelete) {
                selectNone()
                send(txt: "\u{05}\u{15}")      // Ctrl+E (end of line), Ctrl+U (delete to start)
                return true
            }
        }
        switch (f, e.keyCode) {
        case ([.command], deleteKey):  send(txt: "\u{15}"); return true          // delete to line start
        case ([.option], deleteKey):   send(txt: "\u{17}"); return true          // delete previous word
        case ([.command], left):       send(txt: "\u{01}"); return true          // line start
        case ([.command], right):      send(txt: "\u{05}"); return true          // line end
        case ([.option], left):        send(txt: "\u{1b}b"); return true         // word left
        case ([.option], right):       send(txt: "\u{1b}f"); return true         // word right
        default: return false
        }
    }

    /// Hide SwiftTerm's vertical scroll bar (the wheel/trackpad still scrolls).
    func hideScroller() {
        for case let s as NSScroller in subviews { s.isHidden = true }
    }

    override func layout() {
        super.layout()
        hideScroller()
    }

    /// ⌘A: select all terminal text (for copying) and arm "Delete clears the input line".
    func selectAllAndArm() {
        selectAll(nil)
        selectAllArmed = true
    }
}
