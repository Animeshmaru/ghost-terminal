import AppKit

/// The Ghost window: a glass panel with a slim header (ghost mark, session tabs, a few icon
/// controls) and the session area. No status bar — state lives in the header icons, and voice
/// feedback appears in a floating capsule only while it's needed.
final class TerminalController: NSObject, NSWindowDelegate {
    enum Action { case newTab, voice, pin, hide, menu, safety, quit }

    let window: GhostWindow
    var onAction: ((Action, NSView) -> Void)?
    var menuProvider: (() -> NSMenu)?

    private let root = RootView()
    private let glass = NSVisualEffectView()
    private let header = HeaderView()
    private let glyph = GhostGlyph()
    private let tabStack = NSStackView()
    private let iconStack = NSStackView()
    private let container = NSView()
    private let capsule = VoiceCapsule()
    private(set) var markerView: MarkerView?

    private lazy var plusButton = IconButton(symbol: "plus", tooltip: "New session (⌘T)", target: self, action: #selector(tapNew))
    private lazy var safetyButton = IconButton(symbol: "checkmark.shield", tooltip: "Capture safety", target: self, action: #selector(tapSafety))
    private lazy var clickThroughIcon = IconButton(symbol: "cursorarrow.slash", tooltip: "Click-through is on", target: nil, action: #selector(tapNoop))
    private lazy var micButton = IconButton(symbol: "mic", tooltip: "Voice input", target: self, action: #selector(tapVoice))
    private lazy var pinButton = IconButton(symbol: "pin", tooltip: "Keep on top", target: self, action: #selector(tapPin))
    private lazy var hideButton = IconButton(symbol: "eye.slash", tooltip: "Hide Ghost", target: self, action: #selector(tapHide))
    private lazy var moreButton = IconButton(symbol: "ellipsis", tooltip: "More", target: self, action: #selector(tapMore))
    private lazy var quitButton = IconButton(symbol: "power", tooltip: "Quit Ghost (⌘Q)", target: self, action: #selector(tapQuit))

    private(set) var tabs: [TerminalTab] = []
    private(set) var activeIndex = 0
    var activeTab: TerminalTab? { tabs.indices.contains(activeIndex) ? tabs[activeIndex] : nil }
    private(set) var clickThrough = false
    private(set) var listening = false

    init(markerMode: Bool, startTab: Bool = true) {
        window = GhostWindow(contentRect: NSRect(x: 0, y: 0, width: 920, height: 580))
        super.init()
        window.delegate = self
        window.styleMask.insert(.fullSizeContentView)
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        for b in [NSWindow.ButtonType.closeButton, .miniaturizeButton, .zoomButton] {
            window.standardWindowButton(b)?.isHidden = true
        }
        window.minSize = NSSize(width: 420, height: 240)
        window.isExcludedFromWindowsMenu = true
        window.collectionBehavior = [.transient, .ignoresCycle, .fullScreenAuxiliary, .moveToActiveSpace]
        window.isOpaque = false
        window.hasShadow = true
        window.contentView = root
        root.controller = self

        glass.blendingMode = .behindWindow
        glass.state = .active
        root.addSubview(glass)

        tabStack.orientation = .horizontal
        tabStack.alignment = .centerY
        tabStack.spacing = 6
        // + is a round pill the same height as a tab chip, so the row reads as one set.
        plusButton.layer?.cornerRadius = 13
        plusButton.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([plusButton.widthAnchor.constraint(equalToConstant: 26),
                                     plusButton.heightAnchor.constraint(equalToConstant: 26)])
        iconStack.orientation = .horizontal
        iconStack.spacing = 2
        for v in [clickThroughIcon, safetyButton, micButton, pinButton, hideButton, moreButton, quitButton] {
            iconStack.addArrangedSubview(v)
        }
        clickThroughIcon.isHidden = true
        micButton.activeSymbol = "mic.fill"
        pinButton.activeSymbol = "pin.fill"
        header.addSubview(glyph)
        header.addSubview(tabStack)
        header.addSubview(iconStack)
        root.addSubview(header)
        root.addSubview(container)
        root.addSubview(capsule)

        if markerMode {
            let m = MarkerView(frame: .zero, colorA: MarkerView.ghostA, colorB: MarkerView.ghostB)
            root.addSubview(m)
            markerView = m
        }

        if !window.setFrameUsingName("GhostMain") { window.center() }
        window.setFrameAutosaveName("GhostMain")
        if startTab { newTab() }
        applySettings()
    }

    // MARK: Layout

    final class RootView: NSView {
        weak var controller: TerminalController?
        override func layout() {
            super.layout()
            controller?.layoutViews(in: bounds)
        }
    }

    fileprivate func layoutViews(in b: NSRect) {
        let g = Metrics.grid
        let h = Metrics.header
        let markerH: CGFloat = markerView == nil ? 0 : 100
        glass.frame = b
        header.frame = NSRect(x: 0, y: b.height - h, width: b.width, height: h)
        glyph.frame = NSRect(x: g * 2, y: (h - 18) / 2, width: 16, height: 18)
        let icons = iconStack.fittingSize
        iconStack.frame = NSRect(x: b.width - icons.width - g, y: (h - icons.height) / 2, width: icons.width, height: icons.height)
        let tabsX = glyph.frame.maxX + g * 1.5
        tabStack.frame = NSRect(x: tabsX, y: (h - 28) / 2, width: max(0, iconStack.frame.minX - tabsX - g), height: 28)
        markerView?.frame = NSRect(x: 0, y: b.height - h - markerH, width: b.width, height: markerH)
        container.frame = NSRect(x: g * 1.5, y: g, width: b.width - g * 1.5, height: b.height - h - markerH - g)
        activeTab?.view.frame = container.bounds
        let cw = min(capsule.preferredWidth, b.width - g * 4)
        capsule.frame = NSRect(x: (b.width - cw) / 2, y: g * 2, width: cw, height: 34)
    }

    // MARK: Sessions (tabs)

    /// New tab in the start folder; opens your chosen assistant unless `plain`.
    /// `typing`: text to type at the shell prompt without pressing Enter (e.g. an install command).
    func newTab(plain: Bool = false, typing: String? = nil) {
        let s = Settings.shared
        let launch = plain ? (command: nil, env: [:]) : Launch.current()
        let tab = TerminalTab(frame: container.bounds, directory: s.startFolder,
                              command: launch.command, extraEnv: launch.env)
        if let typing {
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) { tab.type(typing, pressEnter: false) }
        }
        tab.onExit = { [weak self] t in self?.removeTab(t) }
        tab.onTitle = { [weak self] _ in self?.rebuildTabs() }
        tab.onAttention = { [weak self] t in self?.attention(t) }
        tabs.append(tab)
        select(tabs.count - 1)
    }

    func closeActiveTab() {
        guard let t = activeTab else { return }
        t.close()
        removeTab(t)
    }

    private func closeTab(at i: Int) {
        guard tabs.indices.contains(i) else { return }
        let t = tabs[i]
        t.close()
        removeTab(t)
    }

    private func removeTab(_ tab: TerminalTab) {
        guard let i = tabs.firstIndex(of: tab) else { return }
        tab.view.removeFromSuperview()
        tabs.remove(at: i)
        if tabs.isEmpty { newTab(); return }   // always keep one live session
        select(min(i, tabs.count - 1))
    }

    func select(_ index: Int) {
        guard tabs.indices.contains(index) else { return }
        activeTab?.view.removeFromSuperview()
        activeIndex = index
        let v = tabs[index].view
        v.frame = container.bounds
        v.autoresizingMask = [.width, .height]
        container.addSubview(v)
        window.makeFirstResponder(v)
        if window.isKeyWindow { tabs[index].needsAttention = false }
        rebuildTabs()
    }

    func selectNext(_ delta: Int) {
        guard !tabs.isEmpty else { return }
        select((activeIndex + delta + tabs.count) % tabs.count)
    }

    private func rebuildTabs() {
        tabStack.arrangedSubviews.forEach { $0.removeFromSuperview() }
        let look = Settings.shared.theme
        for (i, tab) in tabs.enumerated() {
            let chip = TabChip(index: i, title: tab.title, selected: i == activeIndex, attention: tab.needsAttention, look: look)
            chip.onSelect = { [weak self] in self?.select($0) }
            chip.onClose = { [weak self] in self?.closeTab(at: $0) }
            tabStack.addArrangedSubview(chip)
        }
        tabStack.addArrangedSubview(plusButton)
        glyph.pulsing = tabs.contains { $0.needsAttention }
        glyph.toolTip = glyph.pulsing ? "A session is done or needs you" : nil
        root.needsLayout = true
    }

    // MARK: Look and state

    func applySettings() {
        let s = Settings.shared
        let look = s.theme
        window.level = s.alwaysOnTop ? .floating : .normal
        window.alphaValue = CGFloat(s.opacity)
        window.appearance = NSAppearance(named: look.dark ? .darkAqua : .aqua)
        if let m = look.material {
            glass.isHidden = false
            glass.material = m
            window.backgroundColor = .clear
        } else {
            glass.isHidden = true
            window.backgroundColor = look.solid
        }
        glyph.color = look.accent
        for b in [plusButton, safetyButton, clickThroughIcon, micButton, pinButton, hideButton, moreButton, quitButton] {
            b.tint = look.dim
            b.activeTint = look.accent
            b.hoverFill = look.foreground.withAlphaComponent(0.10)
        }
        plusButton.hoverFill = look.foreground.withAlphaComponent(0.08)   // same as a hovered tab chip
        micButton.activeTint = VoiceCapsule.listeningColor
        pinButton.isActive = s.alwaysOnTop
        pinButton.toolTip = s.alwaysOnTop ? "Kept on top — click to release" : "Keep on top"
        micButton.symbol = s.voiceEnabled ? "mic" : "mic.slash"
        micButton.toolTip = s.voiceEnabled ? "Voice input (\(s.hotkey(.voice).display))" : "Voice mode is off"
        hideButton.toolTip = "Hide Ghost (\(s.hotkey(.toggle).display)) · panic \(s.hotkey(.panic).display)"
        clickThroughIcon.toolTip = "Click-through on — \(s.hotkey(.clickThrough).display) to turn off"
        tabs.forEach { $0.applySettings() }
        rebuildTabs()
    }

    func setClickThrough(_ on: Bool) {
        clickThrough = on
        window.ignoresMouseEvents = on
        clickThroughIcon.isHidden = !on
        clickThroughIcon.isActive = on
        root.needsLayout = true
    }

    func setCaptureStatus(_ text: String, warning: Bool) {
        safetyButton.symbol = warning ? "exclamationmark.shield.fill" : "checkmark.shield"
        safetyButton.tint = warning ? .systemOrange : Settings.shared.theme.dim
        safetyButton.toolTip = text
    }

    func setListening(_ on: Bool, text: String? = nil) {
        listening = on
        micButton.isActive = on
        if on { capsule.show(text ?? "Listening…", listening: true, accent: Settings.shared.theme.accent) }
        else { capsule.dismiss() }
    }

    func flash(_ message: String) {
        capsule.show(message, listening: false, accent: Settings.shared.theme.accent)
    }

    // MARK: Header actions

    @objc private func tapNew() { onAction?(.newTab, plusButton) }
    @objc private func tapVoice() { onAction?(.voice, micButton) }
    @objc private func tapPin() { onAction?(.pin, pinButton) }
    @objc private func tapHide() { onAction?(.hide, hideButton) }
    @objc private func tapSafety() { onAction?(.safety, safetyButton) }
    @objc private func tapNoop() {}
    @objc private func tapQuit() { onAction?(.quit, quitButton) }
    @objc private func tapMore() {
        guard let menu = menuProvider?() else { return }
        menu.popUp(positioning: nil, at: NSPoint(x: 0, y: moreButton.bounds.height + 4), in: moreButton)
    }

    func windowDidResize(_ notification: Notification) { root.needsLayout = true }

    /// Mark a tab as wanting you, unless you're already looking at it.
    private func attention(_ tab: TerminalTab) {
        let looking = NSApp.isActive && window.isKeyWindow && window.isVisible && tab === activeTab
        guard !looking, !tab.needsAttention else { return }
        tab.needsAttention = true
        rebuildTabs()
    }

    /// Looking at the window clears the dot on the tab you're on.
    func windowDidBecomeKey(_ notification: Notification) {
        if let t = activeTab, t.needsAttention { t.needsAttention = false; rebuildTabs() }
    }
}
