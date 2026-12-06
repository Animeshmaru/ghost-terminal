import AppKit

/// A one-line glass box (like Spotlight) for sending a request to Claude without opening Ghost.
/// It never activates Ghost, so the app you are presenting stays in front.
/// Enter sends to the active tab, Esc or clicking elsewhere closes it, and voice can dictate into it.
final class QuickPromptPanel: NSPanel, NSTextFieldDelegate, NSWindowDelegate, DictationTarget {
    var onSend: ((String) -> Void)?
    private let field = NSTextField()
    private let glyph = GhostGlyph()
    /// Text that was in the box when dictation started; live words are appended to it.
    private var dictationBase: String?

    init() {
        super.init(contentRect: NSRect(x: 0, y: 0, width: 560, height: 52),
                   styleMask: [.borderless, .nonactivatingPanel, .fullSizeContentView],
                   backing: .buffered, defer: false)
        GhostWindow.protect(self)
        isFloatingPanel = true
        level = NSWindow.Level(rawValue: NSWindow.Level.floating.rawValue + 1)
        hidesOnDeactivate = false
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
        isMovableByWindowBackground = true
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient, .ignoresCycle]
        delegate = self

        let fx = NSVisualEffectView(frame: contentRect(forFrameRect: frame))
        fx.autoresizingMask = [.width, .height]
        fx.material = .hudWindow
        fx.blendingMode = .behindWindow
        fx.state = .active
        fx.wantsLayer = true
        fx.layer?.cornerRadius = 14
        fx.layer?.masksToBounds = true
        contentView = fx

        glyph.frame = NSRect(x: 16, y: 15, width: 22, height: 22)
        fx.addSubview(glyph)

        field.frame = NSRect(x: 48, y: 14, width: fx.bounds.width - 64, height: 24)
        field.autoresizingMask = [.width]
        field.isBordered = false
        field.drawsBackground = false
        field.focusRingType = .none
        field.font = .systemFont(ofSize: 17)
        field.textColor = .white
        field.placeholderAttributedString = NSAttributedString(
            string: "Ask Claude…",
            attributes: [.foregroundColor: NSColor.white.withAlphaComponent(0.4), .font: NSFont.systemFont(ofSize: 17)])
        field.cell?.usesSingleLineMode = true
        field.cell?.isScrollable = true
        field.lineBreakMode = .byTruncatingHead
        field.delegate = self
        fx.addSubview(field)
    }

    override var canBecomeKey: Bool { true }

    func applyLook(_ look: Theme) {
        glyph.color = look.accent
        appearance = NSAppearance(named: look.dark ? .vibrantDark : .vibrantLight)
        field.textColor = look.dark ? .white : .black
    }

    /// Show on the screen under the mouse, a third of the way down.
    func present() {
        let mouse = NSEvent.mouseLocation
        let screen = NSScreen.screens.first { $0.frame.contains(mouse) } ?? NSScreen.main
        if let v = screen?.visibleFrame {
            setFrameOrigin(NSPoint(x: v.midX - frame.width / 2, y: v.maxY - v.height / 3))
        }
        field.stringValue = ""
        dictationBase = nil
        makeKeyAndOrderFront(nil)
        makeFirstResponder(field)
    }

    func dismiss() {
        dictationBase = nil
        orderOut(nil)
    }

    private func send() {
        let text = field.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        dismiss()
        if !text.isEmpty { onSend?(text) }
    }

    func control(_ control: NSControl, textView: NSTextView, doCommandBy selector: Selector) -> Bool {
        switch selector {
        case #selector(NSResponder.insertNewline(_:)): send(); return true
        case #selector(NSResponder.cancelOperation(_:)): dismiss(); return true
        default: return false
        }
    }

    func windowDidResignKey(_ notification: Notification) { dismiss() }

    // MARK: DictationTarget

    func showLive(_ text: String) {
        if dictationBase == nil { dictationBase = field.stringValue }
        let base = dictationBase ?? ""
        let sep = base.isEmpty || base.hasSuffix(" ") || text.isEmpty ? "" : " "
        field.stringValue = base + sep + text
        field.currentEditor()?.selectedRange = NSRange(location: field.stringValue.utf16.count, length: 0)
    }

    func endLive() { dictationBase = nil }

    func submit() { send() }
}
