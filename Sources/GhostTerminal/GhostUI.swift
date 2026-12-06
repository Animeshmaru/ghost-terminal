import AppKit
import Carbon.HIToolbox

// Ghost's own controls. Design rules used throughout (see README › Design):
// one accent colour, quiet secondary text, 8-pt spacing grid, 28-pt hit targets, hover + pressed
// feedback on everything clickable, tooltips that name the shortcut, state shown by the icon
// itself (filled = on), nothing on screen that isn't needed right now.

enum Metrics {
    static let header: CGFloat = 40
    static let grid: CGFloat = 8
    static let button: CGFloat = 28
    static let corner: CGFloat = 8
}

/// The ghost mark: rounded head, wavy hem, two eyes.
final class GhostGlyph: NSView {
    var color: NSColor = .white { didSet { needsDisplay = true } }

    /// Gentle pulse while a session wants your attention.
    var pulsing = false {
        didSet {
            guard pulsing != oldValue else { return }
            wantsLayer = true
            layer?.removeAnimation(forKey: "pulse")
            if pulsing {
                let a = CABasicAnimation(keyPath: "opacity")
                a.fromValue = 1; a.toValue = 0.3; a.duration = 0.8
                a.autoreverses = true; a.repeatCount = .infinity
                layer?.add(a, forKey: "pulse")
            }
        }
    }
    /// Idle glide: drifts up and down with a slight sway and blinks now and then (welcome screen).
    var floating = false {
        didSet {
            guard floating != oldValue else { return }
            startOrStopFloating()
        }
    }
    private var blinkTimer: Timer?

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        startOrStopFloating()
    }

    private func startOrStopFloating() {
        wantsLayer = true
        layer?.removeAnimation(forKey: "float")
        blinkTimer?.invalidate()
        blinkTimer = nil
        guard floating, window != nil else { return }
        let glide = CAKeyframeAnimation(keyPath: "transform.translation")
        glide.values = [CGSize(width: 0, height: 0), CGSize(width: 3, height: 7), CGSize(width: 0, height: 10),
                        CGSize(width: -3, height: 7), CGSize(width: 0, height: 0)].map { NSValue(size: $0) }
        glide.keyTimes = [0, 0.25, 0.5, 0.75, 1]
        glide.duration = 4
        glide.repeatCount = .infinity
        glide.calculationMode = .cubic
        layer?.add(glide, forKey: "float")
        blinkTimer = Timer.scheduledTimer(withTimeInterval: 3.6, repeats: true) { [weak self] _ in self?.blink() }
    }

    /// Where the eyes look (-1…1 on each axis) and whether they're mid-blink.
    private var gaze = CGPoint.zero { didSet { needsDisplay = true } }
    private var blinking = false { didSet { needsDisplay = true } }
    private var tracking: NSTrackingArea?

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let tracking { removeTrackingArea(tracking) }
        // A little larger than the glyph so the hover feels easy to hit.
        let t = NSTrackingArea(rect: bounds.insetBy(dx: -8, dy: -8),
                               options: [.mouseEnteredAndExited, .mouseMoved, .activeAlways], owner: self)
        addTrackingArea(t)
        tracking = t
    }

    /// Hover: the ghost floats gently, blinks, and its eyes follow the pointer.
    override func mouseEntered(with event: NSEvent) {
        wantsLayer = true
        let bob = CAKeyframeAnimation(keyPath: "transform.translation.y")
        bob.values = [0, 2.5, 0, -1, 0]
        bob.keyTimes = [0, 0.3, 0.6, 0.8, 1]
        bob.duration = 1.8
        bob.repeatCount = .infinity
        bob.timingFunctions = Array(repeating: CAMediaTimingFunction(name: .easeInEaseOut), count: 4)
        layer?.add(bob, forKey: "bob")
        blink()
        look(at: event)
    }

    override func mouseMoved(with event: NSEvent) { look(at: event) }

    override func mouseExited(with event: NSEvent) {
        layer?.removeAnimation(forKey: "bob")
        NSAnimationContext.runAnimationGroup { _ in gaze = .zero }
    }

    /// Click: the ghost glides off to the side and drifts back, then the window drag still works.
    override func mouseDown(with event: NSEvent) {
        wantsLayer = true
        let glide = CAKeyframeAnimation(keyPath: "transform.translation")
        glide.values = [CGSize.zero, CGSize(width: 7, height: 4), CGSize(width: -3, height: 1), CGSize.zero]
            .map { NSValue(size: $0) }
        glide.keyTimes = [0, 0.35, 0.7, 1]
        glide.duration = 0.7
        glide.timingFunctions = Array(repeating: CAMediaTimingFunction(name: .easeInEaseOut), count: 3)
        let fade = CAKeyframeAnimation(keyPath: "opacity")
        fade.values = [1, 0.55, 0.9, 1]
        fade.keyTimes = glide.keyTimes
        fade.duration = glide.duration
        layer?.add(glide, forKey: "glide")
        if !pulsing { layer?.add(fade, forKey: "glideFade") }
        blink()
        window?.performDrag(with: event)
    }

    private func look(at event: NSEvent) {
        let p = convert(event.locationInWindow, from: nil)
        let dx = (p.x - bounds.midX) / max(bounds.width * 2, 1)
        let dy = (p.y - bounds.midY) / max(bounds.height * 2, 1)
        gaze = CGPoint(x: max(-1, min(1, dx)), y: max(-1, min(1, dy)))
    }

    private func blink() {
        blinking = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) { [weak self] in self?.blinking = false }
    }

    override func draw(_ dirtyRect: NSRect) {
        let w = bounds.width, h = bounds.height
        let p = NSBezierPath()
        let r = w / 2
        p.move(to: NSPoint(x: 0, y: h - r))
        p.appendArc(withCenter: NSPoint(x: r, y: h - r), radius: r, startAngle: 180, endAngle: 0, clockwise: true)
        p.line(to: NSPoint(x: w, y: h * 0.12))
        // hem: three scallops
        let step = w / 3
        for i in 0..<3 {
            let x1 = w - CGFloat(i) * step
            p.curve(to: NSPoint(x: x1 - step, y: h * 0.12),
                    controlPoint1: NSPoint(x: x1 - step * 0.25, y: -h * 0.06),
                    controlPoint2: NSPoint(x: x1 - step * 0.75, y: h * 0.30))
        }
        p.close()
        color.setFill()
        p.fill()
        // eyes are cut out
        NSGraphicsContext.current?.compositingOperation = .destinationOut
        let eye = w * 0.16
        let eyeH = blinking ? eye * 0.25 : eye * 1.35
        let ox = gaze.x * w * 0.07, oy = gaze.y * h * 0.06 + (eye * 1.35 - eyeH) / 2
        NSBezierPath(ovalIn: NSRect(x: w * 0.27 + ox, y: h * 0.48 + oy, width: eye, height: eyeH)).fill()
        NSBezierPath(ovalIn: NSRect(x: w * 0.57 + ox, y: h * 0.48 + oy, width: eye, height: eyeH)).fill()
    }
}

/// Borderless SF Symbol button with hover and pressed states.
final class IconButton: NSButton {
    private var hovering = false { didSet { updateLayer() } }
    var tint: NSColor = .secondaryLabelColor { didSet { updateTint() } }
    var activeTint: NSColor = .controlAccentColor { didSet { updateTint() } }
    var isActive = false { didSet { updateTint() } }
    var symbol: String { didSet { updateImage() } }
    var activeSymbol: String? { didSet { updateImage() } }
    var hoverFill: NSColor = NSColor.white.withAlphaComponent(0.10)

    init(symbol: String, tooltip: String, target: AnyObject?, action: Selector) {
        self.symbol = symbol
        super.init(frame: NSRect(x: 0, y: 0, width: Metrics.button, height: Metrics.button))
        self.target = target
        self.action = action
        toolTip = tooltip
        isBordered = false
        bezelStyle = .regularSquare
        imagePosition = .imageOnly
        wantsLayer = true
        layer?.cornerRadius = Metrics.corner
        setAccessibilityLabel(tooltip)
        updateImage()
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self))
    }

    required init?(coder: NSCoder) { fatalError() }
    override var wantsUpdateLayer: Bool { true }
    override var intrinsicContentSize: NSSize { NSSize(width: Metrics.button, height: Metrics.button) }

    private func updateImage() {
        let name = isActive ? (activeSymbol ?? symbol) : symbol
        let cfg = NSImage.SymbolConfiguration(pointSize: 13, weight: .medium)
        image = NSImage(systemSymbolName: name, accessibilityDescription: toolTip)?.withSymbolConfiguration(cfg)
        updateTint()
    }

    private func updateTint() {
        let name = isActive ? (activeSymbol ?? symbol) : symbol
        if image?.name() != name {
            let cfg = NSImage.SymbolConfiguration(pointSize: 13, weight: .medium)
            image = NSImage(systemSymbolName: name, accessibilityDescription: toolTip)?.withSymbolConfiguration(cfg)
        }
        contentTintColor = isActive ? activeTint : tint
    }

    override func updateLayer() {
        layer?.backgroundColor = (isHighlighted ? hoverFill.withAlphaComponent(0.2) : hovering ? hoverFill : .clear).cgColor
    }

    override func mouseEntered(with event: NSEvent) { hovering = true }
    override func mouseExited(with event: NSEvent) { hovering = false }
}

/// A tab as a capsule: title, and a close × that appears on hover or when selected.
final class TabChip: NSView {
    let index: Int
    var onSelect: ((Int) -> Void)?
    var onClose: ((Int) -> Void)?
    private let label = NSTextField(labelWithString: "")
    private let close = NSButton()
    private var hovering = false { didSet { refresh() } }
    private let selected: Bool
    private let look: Theme

    private let dot = NSView()

    init(index: Int, title: String, selected: Bool, attention: Bool = false, look: Theme) {
        self.index = index
        self.selected = selected
        self.look = look
        super.init(frame: .zero)
        wantsLayer = true
        layer?.cornerRadius = 13
        label.stringValue = title
        label.font = .systemFont(ofSize: 12, weight: selected ? .semibold : .regular)
        label.lineBreakMode = .byTruncatingTail
        label.translatesAutoresizingMaskIntoConstraints = false
        addSubview(label)
        dot.wantsLayer = true
        dot.layer?.cornerRadius = 3.5
        dot.layer?.backgroundColor = look.accent.cgColor
        dot.isHidden = !attention
        dot.translatesAutoresizingMaskIntoConstraints = false
        addSubview(dot)

        close.image = NSImage(systemSymbolName: "xmark", accessibilityDescription: "Close tab")?
            .withSymbolConfiguration(.init(pointSize: 8, weight: .bold))
        close.isBordered = false
        close.target = self
        close.action = #selector(closeTapped)
        close.toolTip = "Close tab (⌘W)"
        close.translatesAutoresizingMaskIntoConstraints = false
        addSubview(close)

        translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            heightAnchor.constraint(equalToConstant: 26),
            widthAnchor.constraint(lessThanOrEqualToConstant: 180),
            widthAnchor.constraint(greaterThanOrEqualToConstant: 64),
            dot.widthAnchor.constraint(equalToConstant: 7), dot.heightAnchor.constraint(equalToConstant: 7),
            dot.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 10),
            dot.centerYAnchor.constraint(equalTo: centerYAnchor),
            label.leadingAnchor.constraint(equalTo: leadingAnchor, constant: attention ? 22 : 12),
            label.centerYAnchor.constraint(equalTo: centerYAnchor),
            close.leadingAnchor.constraint(equalTo: label.trailingAnchor, constant: 4),
            close.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -8),
            close.centerYAnchor.constraint(equalTo: centerYAnchor),
            close.widthAnchor.constraint(equalToConstant: 14),
        ])
        toolTip = attention ? "\(title) — Claude is done or needs you" : "\(title) — ⌘\(index + 1)"
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self))
        refresh()
    }

    required init?(coder: NSCoder) { fatalError() }

    private func refresh() {
        let bg: NSColor = selected ? look.accent.withAlphaComponent(0.22)
            : hovering ? look.foreground.withAlphaComponent(0.08) : .clear
        layer?.backgroundColor = bg.cgColor
        label.textColor = selected ? look.foreground : look.dim
        close.contentTintColor = look.dim
        close.alphaValue = (selected || hovering) ? 1 : 0
    }

    override func mouseEntered(with event: NSEvent) { hovering = true }
    override func mouseExited(with event: NSEvent) { hovering = false }
    override func mouseDown(with event: NSEvent) { onSelect?(index) }
    @objc private func closeTapped() { onClose?(index) }
}

/// Floating pill at the bottom of the window: shows only while listening or for a short message.
final class VoiceCapsule: NSVisualEffectView {
    private let dot = NSView()
    private let label = NSTextField(labelWithString: "")
    private var hideWork: DispatchWorkItem?
    /// Calm mint: reads as "live", not as "recording/error".
    static let listeningColor = NSColor(srgbRed: 0.37, green: 0.92, blue: 0.75, alpha: 1)

    init() {
        super.init(frame: .zero)
        material = .hudWindow
        blendingMode = .withinWindow
        state = .active
        wantsLayer = true
        layer?.cornerRadius = 17
        alphaValue = 0
        isHidden = true

        dot.wantsLayer = true
        dot.layer?.cornerRadius = 4
        dot.layer?.backgroundColor = NSColor.systemRed.cgColor
        label.font = .systemFont(ofSize: 13, weight: .medium)
        label.lineBreakMode = .byTruncatingTail
        label.textColor = .white
        for v in [dot, label] { v.translatesAutoresizingMaskIntoConstraints = false; addSubview(v) }
        NSLayoutConstraint.activate([
            dot.widthAnchor.constraint(equalToConstant: 8), dot.heightAnchor.constraint(equalToConstant: 8),
            dot.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 16),
            dot.centerYAnchor.constraint(equalTo: centerYAnchor),
            label.leadingAnchor.constraint(equalTo: dot.trailingAnchor, constant: 10),
            label.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -16),
            label.centerYAnchor.constraint(equalTo: centerYAnchor),
        ])
    }

    required init?(coder: NSCoder) { fatalError() }

    var preferredWidth: CGFloat { max(150, min(label.intrinsicContentSize.width + 52, 520)) }

    /// `listening`: red pulsing dot. Otherwise a message that fades after a few seconds.
    func show(_ text: String, listening: Bool, accent: NSColor) {
        hideWork?.cancel()
        label.stringValue = text
        dot.layer?.backgroundColor = (listening ? VoiceCapsule.listeningColor : NSColor.systemOrange).cgColor
        dot.layer?.removeAllAnimations()
        if listening {
            let pulse = CABasicAnimation(keyPath: "opacity")
            pulse.fromValue = 1; pulse.toValue = 0.25; pulse.duration = 0.7
            pulse.autoreverses = true; pulse.repeatCount = .infinity
            dot.layer?.add(pulse, forKey: "pulse")
        }
        isHidden = false
        superview?.needsLayout = true
        NSAnimationContext.runAnimationGroup { $0.duration = 0.15; animator().alphaValue = 1 }
        if !listening {
            let work = DispatchWorkItem { [weak self] in self?.dismiss() }
            hideWork = work
            DispatchQueue.main.asyncAfter(deadline: .now() + 4, execute: work)
        }
    }

    func dismiss() {
        hideWork?.cancel()
        NSAnimationContext.runAnimationGroup({ $0.duration = 0.2; animator().alphaValue = 0 },
                                             completionHandler: { [weak self] in self?.isHidden = true })
    }
}

/// Header strip: drag area for the window.
final class HeaderView: NSView {
    override var mouseDownCanMoveWindow: Bool { true }
    override func mouseDown(with event: NSEvent) {
        if event.clickCount == 2 { window?.performZoom(nil) } else { window?.performDrag(with: event) }
    }
}

/// Click, then press a new shortcut (needs two or more of ⌃ ⌥ ⇧ ⌘). Esc cancels.
final class ShortcutRecorder: NSButton {
    let hotkeyAction: HotkeyAction
    /// Return an error to show (and keep the old shortcut), or nil when the new one was saved.
    var onChange: ((Hotkey) -> String?)?
    /// Ghost's own hotkeys are paused while recording, so pressing one doesn't trigger it.
    var onRecording: ((Bool) -> Void)?
    var onMessage: ((String) -> Void)?
    private var monitor: Any?
    private let look: Theme

    init(action: HotkeyAction, look: Theme) {
        hotkeyAction = action
        self.look = look
        super.init(frame: .zero)
        isBordered = false
        wantsLayer = true
        layer?.cornerRadius = 6
        target = self
        self.action = #selector(startRecording)
        toolTip = "Click, then press a new shortcut"
        translatesAutoresizingMaskIntoConstraints = false
        widthAnchor.constraint(equalToConstant: 120).isActive = true
        heightAnchor.constraint(equalToConstant: 26).isActive = true
        show(Settings.shared.hotkey(action).display, recording: false)
    }

    required init?(coder: NSCoder) { fatalError() }

    private func show(_ text: String, recording: Bool) {
        attributedTitle = NSAttributedString(string: text, attributes: [
            .font: NSFont.monospacedSystemFont(ofSize: 12, weight: .medium),
            .foregroundColor: recording ? look.foreground : look.accent,
        ])
        layer?.backgroundColor = (recording ? look.accent.withAlphaComponent(0.25) : look.foreground.withAlphaComponent(0.08)).cgColor
        layer?.borderWidth = recording ? 1 : 0
        layer?.borderColor = look.accent.cgColor
    }

    @objc private func startRecording() {
        guard monitor == nil else { return }
        show("Press keys…", recording: true)
        onRecording?(true)
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] e in
            self?.handle(e)
            return nil
        }
    }

    private func handle(_ e: NSEvent) {
        if e.keyCode == 53 { stop(); return }   // Esc
        let f = e.modifierFlags
        var mods: UInt32 = 0
        if f.contains(.control) { mods |= UInt32(controlKey) }
        if f.contains(.option) { mods |= UInt32(optionKey) }
        if f.contains(.shift) { mods |= UInt32(shiftKey) }
        if f.contains(.command) { mods |= UInt32(cmdKey) }
        guard mods.nonzeroBitCount >= 2 else {
            onMessage?("Use at least two of ⌃ ⌥ ⇧ ⌘, so it doesn't clash with normal typing.")
            return
        }
        guard Hotkey.keyNames.contains(where: { UInt16($0.1) == e.keyCode }) else {
            onMessage?("Use a letter, number, Space, . , or `.")
            return
        }
        let hk = Hotkey(keyCode: UInt32(e.keyCode), modifiers: mods)
        stop()
        if let error = onChange?(hk) { onMessage?(error) } else { onMessage?("") }
        show(Settings.shared.hotkey(hotkeyAction).display, recording: false)
    }

    func stop() {
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
        show(Settings.shared.hotkey(hotkeyAction).display, recording: false)
        onRecording?(false)
    }
}
