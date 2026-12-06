import AppKit

/// First-run setup (and ⋯ › Choose Assistant…): welcome → default assistant → ready.
/// Hidden from capture like every Ghost window. Ghost never installs anything or signs in for you:
/// a missing tool gets its official install command typed into the first tab, ready for you to run.
final class OnboardingController: NSObject, NSWindowDelegate {
    let window = GhostWindow(contentRect: NSRect(x: 0, y: 0, width: 580, height: 600))
    /// Called when setup finishes. `installCommand` is set when the chosen tool isn't installed yet.
    var onFinish: ((_ installCommand: String?) -> Void)?
    /// Closing never saves anything: setup only finishes from the last page's button.
    /// During first run Ghost keeps running quietly and shows setup again next time it's opened.
    var onClose: (() -> Void)?
    /// Re-registers Ghost's hotkeys; returns the ones another app already uses.
    var onHotkeysChanged: (() -> [HotkeyAction])?
    /// Pause Ghost's hotkeys while a new shortcut is being typed.
    var onRecordingShortcut: ((Bool) -> Void)?

    private let s = Settings.shared
    private let page = NSView()
    private var status: AssistantStatus?
    private var selectedID: String
    private var folder: String
    private var rows: [AssistantRow] = []
    private let detail = NSStackView()
    private let shortcutMessage = NSTextField(labelWithString: "")
    private var firstRun = true

    private var look: Theme { s.theme }
    private var selected: Assistant { Assistant.find(selectedID) }
    private var choices: [Assistant] { Assistant.all + [.shell] }

    override init() {
        selectedID = Settings.shared.assistantID
        folder = Settings.shared.startFolder
        super.init()
        window.styleMask = [.titled, .closable, .fullSizeContentView]
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.isMovableByWindowBackground = true
        window.isExcludedFromWindowsMenu = true
        window.collectionBehavior = [.transient, .ignoresCycle, .fullScreenAuxiliary, .moveToActiveSpace]
        window.standardWindowButton(.miniaturizeButton)?.isHidden = true
        window.standardWindowButton(.zoomButton)?.isHidden = true
        window.delegate = self
        window.backgroundColor = .clear
        window.isOpaque = false

        let fx = NSVisualEffectView()
        fx.material = .hudWindow
        fx.blendingMode = .behindWindow
        fx.state = .active
        window.contentView = fx
        page.translatesAutoresizingMaskIntoConstraints = false
        fx.addSubview(page)
        NSLayoutConstraint.activate([
            page.topAnchor.constraint(equalTo: fx.topAnchor, constant: 44),
            page.leadingAnchor.constraint(equalTo: fx.leadingAnchor, constant: 44),
            page.trailingAnchor.constraint(equalTo: fx.trailingAnchor, constant: -44),
            page.bottomAnchor.constraint(equalTo: fx.bottomAnchor, constant: -28),
        ])
        window.appearance = NSAppearance(named: look.dark ? .vibrantDark : .vibrantLight)
    }

    /// `firstRun`: start at the welcome page; otherwise go straight to choosing an assistant.
    func show(firstRun: Bool) {
        self.firstRun = firstRun
        firstRun ? showWelcome() : showChoose()
        window.level = .floating + 1
        window.center()
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
        refreshStatus()
    }

    private func refreshStatus() {
        status = nil
        rows.forEach { $0.update(status: nil) }
        updateDetail()
        AssistantStatus.detect { [weak self] st in
            guard let self else { return }
            self.status = st
            // First run with nothing chosen yet: pick the first installed tool.
            if self.firstRun && !self.s.onboarded && !st.installed(self.selected),
               let found = Assistant.all.first(where: st.installed) {
                self.selectedID = found.id
            }
            self.rows.forEach { $0.update(status: st); $0.isSelected = $0.assistant.id == self.selectedID }
            self.updateDetail()
        }
    }

    // MARK: Pages

    private func setPage(_ views: [NSView], buttons: [NSButton], centered: Bool = false) {
        page.subviews.forEach { $0.removeFromSuperview() }
        let body = NSStackView(views: views)
        body.orientation = .vertical
        body.alignment = centered ? .centerX : .leading
        body.spacing = 14
        body.translatesAutoresizingMaskIntoConstraints = false
        // Every footer button is the same size; the last one is the primary action.
        for b in buttons {
            b.controlSize = .large
            b.translatesAutoresizingMaskIntoConstraints = false
            b.widthAnchor.constraint(equalToConstant: 128).isActive = true
        }
        if let main = buttons.last {
            main.keyEquivalent = "\r"
            main.bezelColor = look.accent
        }
        let bar = NSStackView(views: (centered ? [] : [NSView()]) + buttons)
        bar.orientation = .horizontal
        bar.spacing = 12
        bar.translatesAutoresizingMaskIntoConstraints = false
        page.addSubview(body)
        page.addSubview(bar)
        NSLayoutConstraint.activate([
            body.topAnchor.constraint(equalTo: page.topAnchor),
            body.leadingAnchor.constraint(equalTo: page.leadingAnchor),
            body.trailingAnchor.constraint(equalTo: page.trailingAnchor),
            bar.bottomAnchor.constraint(equalTo: page.bottomAnchor),
            body.bottomAnchor.constraint(lessThanOrEqualTo: bar.topAnchor, constant: -16),
        ])
        if centered {
            bar.centerXAnchor.constraint(equalTo: page.centerXAnchor).isActive = true
        } else {
            NSLayoutConstraint.activate([bar.leadingAnchor.constraint(equalTo: page.leadingAnchor),
                                         bar.trailingAnchor.constraint(equalTo: page.trailingAnchor)])
        }
        for v in views where v.identifier == fullWidth {
            v.widthAnchor.constraint(equalTo: body.widthAnchor).isActive = true
        }
    }

    private let fullWidth = NSUserInterfaceItemIdentifier("fullWidth")

    private func showWelcome() {
        let glyph = GhostGlyph()
        glyph.color = look.accent
        glyph.floating = true
        glyph.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([glyph.widthAnchor.constraint(equalToConstant: 64),
                                     glyph.heightAnchor.constraint(equalToConstant: 72)])
        // Room for the glide, so the ghost never touches the title.
        let stage = NSView()
        stage.translatesAutoresizingMaskIntoConstraints = false
        stage.addSubview(glyph)
        NSLayoutConstraint.activate([
            stage.heightAnchor.constraint(equalToConstant: 96), stage.widthAnchor.constraint(equalToConstant: 96),
            glyph.centerXAnchor.constraint(equalTo: stage.centerXAnchor),
            glyph.bottomAnchor.constraint(equalTo: stage.bottomAnchor, constant: -6),
        ])

        let heading = title("Welcome to Ghost")
        heading.alignment = .center
        let intro = subtitle("A private window for your coding assistant.\nYou see it. Your screen share doesn't.")
        intro.alignment = .center

        let features = NSStackView(views: [
            feature("eye.slash", "Invisible in screen shares", "Zoom, Teams, Meet, recordings and screenshots don't see it."),
            feature("sparkles", "Your assistant in every tab", "Claude Code, Codex, Gemini or Cursor, opened in your project."),
            feature("waveform", "Talk instead of typing", "Dictate a prompt and watch the words appear."),
            feature("checkmark.circle", "Knows when it's done", "A quiet signal when your assistant finishes. No sounds."),
        ])
        features.orientation = .vertical
        features.alignment = .leading
        features.spacing = 18
        features.edgeInsets = NSEdgeInsets(top: 20, left: 22, bottom: 20, right: 22)
        features.wantsLayer = true
        features.layer?.cornerRadius = 14
        features.layer?.backgroundColor = look.foreground.withAlphaComponent(0.05).cgColor
        features.identifier = fullWidth

        setPage([stage, heading, intro, spacer(6), features],
                buttons: [button("Get Started", #selector(goChoose))], centered: true)
    }

    private func showChoose() {
        rows = choices.map { a in
            let r = AssistantRow(assistant: a, look: look)
            r.onSelect = { [weak self] id in self?.select(id) }
            r.update(status: status)
            r.isSelected = a.id == selectedID
            return r
        }
        let list = NSStackView(views: rows)
        list.orientation = .vertical
        list.spacing = 4
        list.identifier = fullWidth
        rows.forEach { $0.widthAnchor.constraint(equalTo: list.widthAnchor).isActive = true }

        detail.orientation = .vertical
        detail.alignment = .leading
        detail.spacing = 8
        detail.identifier = fullWidth

        var buttons = [button("Continue", #selector(goReady))]
        if firstRun { buttons.insert(button("Back", #selector(goWelcome)), at: 0) }
        setPage([title("Choose your default assistant"),
                 subtitle("Every new tab opens it in your project folder. You can pick its model inside the tool, and change this any time in ⋯ › Choose Assistant…"),
                 spacer(2), list, spacer(2), detail],
                buttons: buttons)
        updateDetail()
    }

    private func showReady() {
        let a = selected
        var notes: [NSView] = []
        if a.isRealTool && !(status?.installed(a) ?? true) {
            notes.append(note("arrow.down.circle", "\(a.name) isn't installed yet",
                              "Your first tab will have its install command typed in. Check it, then press Return.", warn: true))
        } else if a.isRealTool, let st = status, st.signIn(a) != .yes {
            notes.append(note("person.crop.circle.badge.questionmark", "Sign in when it starts", a.signIn, warn: false))
        }

        let folderLabel = NSTextField(labelWithString: (folder as NSString).abbreviatingWithTildeInPath)
        folderLabel.lineBreakMode = .byTruncatingMiddle
        folderLabel.textColor = look.foreground
        folderLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        folderLabel.tag = 42
        let folderRow = NSStackView(views: [icon("folder"), folderLabel, NSView(), plainButton("Change…", #selector(chooseFolder))])
        folderRow.spacing = 10
        folderRow.identifier = fullWidth

        let names: [(HotkeyAction, String)] = [(.toggle, "Show / hide Ghost"), (.panic, "Panic hide everything"),
                                               (.voice, "Voice on / off"), (.quickPrompt, "Quick prompt bar"),
                                               (.clickThrough, "Click-through")]
        // Each row: the shortcut, then what it does right beside it (left-aligned, not stretched).
        let keyRows = NSStackView(views: names.map { action, name -> NSView in
            let r = ShortcutRecorder(action: action, look: look)
            r.onRecording = { [weak self] on in self?.onRecordingShortcut?(on) }
            r.onMessage = { [weak self] msg in self?.showShortcutMessage(msg) }
            r.onChange = { [weak self] hk in self?.apply(hk, to: action) }
            let n = NSTextField(labelWithString: name)
            n.textColor = look.foreground
            let row = NSStackView(views: [r, n])
            row.orientation = .horizontal
            row.alignment = .centerY
            row.spacing = 12
            return row
        })
        keyRows.orientation = .vertical
        keyRows.alignment = .leading
        keyRows.spacing = 8
        shortcutMessage.stringValue = ""
        shortcutMessage.textColor = .systemOrange
        shortcutMessage.font = .systemFont(ofSize: 11)

        let assistantText = a.isRealTool ? "New tabs open \(a.name) in:" : "New tabs open a plain shell in:"
        setPage([title("You're all set"), subtitle(assistantText), folderRow] + notes
                + [spacer(4), sectionLabel("SHORTCUTS"), subtitle("These work from any app. Click one to change it."),
                   keyRows, shortcutMessage],
                buttons: [button("Back", #selector(goChoose)), button(firstRun ? "Open Ghost" : "Open New Tab", #selector(finish))])
    }

    // MARK: Shortcuts

    /// Saves a new shortcut unless another Ghost action or another app already uses it.
    private func apply(_ hk: Hotkey, to action: HotkeyAction) -> String? {
        if let other = HotkeyAction.allCases.first(where: { $0 != action && s.hotkey($0) == hk }) {
            return "\(hk.spelled) is already used for “\(other.title)”."
        }
        let old = s.hotkey(action)
        s.setHotkey(hk, for: action)
        if onHotkeysChanged?().contains(action) == true {
            s.setHotkey(old, for: action)
            _ = onHotkeysChanged?()
            return "\(hk.spelled) is taken by another app. Try a different one."
        }
        return nil
    }

    private func showShortcutMessage(_ msg: String) { shortcutMessage.stringValue = msg }

    // MARK: Choose page state

    private func select(_ id: String) {
        selectedID = id
        rows.forEach { $0.isSelected = $0.assistant.id == id }
        updateDetail()
    }

    private func updateDetail() {
        guard !rows.isEmpty else { return }
        detail.arrangedSubviews.forEach { $0.removeFromSuperview() }
        let a = selected
        guard a.isRealTool else {
            detail.addArrangedSubview(subtitle("Tabs open a normal shell. Start any tool yourself."))
            return
        }
        guard let st = status else {
            detail.addArrangedSubview(subtitle("Checking what's installed…"))
            return
        }
        if !st.installed(a) {
            detail.addArrangedSubview(subtitle("\(a.name) isn't installed. Install it with:"))
            let cmd = NSTextField(labelWithString: a.install)
            cmd.font = .monospacedSystemFont(ofSize: 12, weight: .regular)
            cmd.isSelectable = true
            cmd.textColor = look.foreground
            cmd.lineBreakMode = .byTruncatingTail
            cmd.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
            let row = NSStackView(views: [cmd, NSView(), plainButton("Copy", #selector(copyInstall)),
                                          plainButton("Guide", #selector(openDocs)), plainButton("Check Again", #selector(checkAgain))])
            row.spacing = 6
            detail.addArrangedSubview(row)
            row.widthAnchor.constraint(equalTo: detail.widthAnchor).isActive = true
            detail.addArrangedSubview(subtitle("Or continue: your first tab will have the command typed in for you."))
        } else {
            let path = st.paths[a.command].map { ($0 as NSString).abbreviatingWithTildeInPath } ?? a.command
            detail.addArrangedSubview(subtitle("Found at \(path). " + (st.signIn(a) == .yes ? "Signed in." : a.signIn)))
        }
    }

    @objc private func copyInstall() {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(selected.install, forType: .string)
    }
    @objc private func openDocs() {
        if let url = URL(string: selected.docs) { NSWorkspace.shared.open(url) }
    }
    @objc private func checkAgain() { refreshStatus() }

    // MARK: Navigation

    @objc private func goWelcome() { showWelcome() }
    @objc private func goChoose() { showChoose() }
    @objc private func goReady() { showReady() }

    @objc private func chooseFolder() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.directoryURL = URL(fileURLWithPath: folder)
        panel.prompt = "Use Folder"
        panel.beginSheetModal(for: window) { [weak self] resp in
            guard resp == .OK, let url = panel.url, let self else { return }
            self.folder = url.path
            (self.page.viewWithTag(42) as? NSTextField)?.stringValue = (url.path as NSString).abbreviatingWithTildeInPath
        }
    }

    @objc private func finish() {
        let a = selected
        s.assistantID = a.id
        var isDir: ObjCBool = false
        s.startFolder = FileManager.default.fileExists(atPath: folder, isDirectory: &isDir) && isDir.boolValue ? folder : NSHomeDirectory()
        s.onboarded = true
        let needsInstall = a.isRealTool && !(status?.installed(a) ?? true)
        window.orderOut(nil)
        onFinish?(needsInstall ? a.install : nil)
    }

    func windowWillClose(_ notification: Notification) { onClose?() }

    // MARK: Small builders

    private func title(_ t: String) -> NSTextField {
        let l = NSTextField(labelWithString: t)
        l.font = .systemFont(ofSize: 26, weight: .semibold)
        l.textColor = look.foreground
        return l
    }
    private func subtitle(_ t: String) -> NSTextField {
        let l = NSTextField(wrappingLabelWithString: t)
        l.font = .systemFont(ofSize: 13)
        l.textColor = look.dim
        l.isSelectable = false
        return l
    }
    private func sectionLabel(_ t: String) -> NSTextField {
        let l = NSTextField(labelWithString: t)
        l.font = .systemFont(ofSize: 10, weight: .semibold)
        l.textColor = look.dim
        return l
    }
    private func spacer(_ h: CGFloat) -> NSView {
        let v = NSView()
        v.heightAnchor.constraint(equalToConstant: h).isActive = true
        return v
    }
    private func icon(_ symbol: String, color: NSColor? = nil) -> NSImageView {
        let v = NSImageView(image: NSImage(systemSymbolName: symbol, accessibilityDescription: nil)?
            .withSymbolConfiguration(.init(pointSize: 15, weight: .regular)) ?? NSImage())
        v.contentTintColor = color ?? look.accent
        v.setContentHuggingPriority(.required, for: .horizontal)
        v.widthAnchor.constraint(equalToConstant: 22).isActive = true
        return v
    }
    /// Welcome-page row: icon in a soft tile, vertically centred on its two lines of text.
    private func feature(_ symbol: String, _ head: String, _ body: String) -> NSView {
        let tile = NSView()
        tile.wantsLayer = true
        tile.layer?.cornerRadius = 9
        tile.layer?.backgroundColor = look.accent.withAlphaComponent(0.16).cgColor
        let img = icon(symbol)
        img.translatesAutoresizingMaskIntoConstraints = false
        tile.addSubview(img)
        tile.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            tile.widthAnchor.constraint(equalToConstant: 34), tile.heightAnchor.constraint(equalToConstant: 34),
            img.centerXAnchor.constraint(equalTo: tile.centerXAnchor), img.centerYAnchor.constraint(equalTo: tile.centerYAnchor),
        ])
        return textRow(leading: tile, head, body)
    }
    private func note(_ symbol: String, _ head: String, _ body: String, warn: Bool) -> NSView {
        textRow(leading: icon(symbol, color: warn ? .systemOrange : nil), head, body)
    }
    private func textRow(leading: NSView, _ head: String, _ body: String) -> NSView {
        let h = NSTextField(labelWithString: head)
        h.font = .systemFont(ofSize: 13, weight: .semibold)
        h.textColor = look.foreground
        let b = subtitle(body)
        let text = NSStackView(views: [h, b])
        text.orientation = .vertical
        text.alignment = .leading
        text.spacing = 2
        let row = NSStackView(views: [leading, text])
        row.alignment = .centerY
        row.spacing = 14
        return row
    }
    private func button(_ t: String, _ action: Selector) -> NSButton {
        let b = NSButton(title: t, target: self, action: action)
        b.bezelStyle = .rounded
        return b
    }
    private func plainButton(_ t: String, _ action: Selector) -> NSButton {
        let b = NSButton(title: t, target: self, action: action)
        b.bezelStyle = .rounded
        b.controlSize = .small
        return b
    }
}

/// One choice in the assistant list: radio mark, name, maker and an install/sign-in badge.
private final class AssistantRow: NSView {
    let assistant: Assistant
    var onSelect: ((String) -> Void)?
    var isSelected = false { didSet { refresh() } }
    private let look: Theme
    private let mark = NSImageView()
    private let badge = NSTextField(labelWithString: "")
    private var hovering = false { didSet { refresh() } }

    init(assistant: Assistant, look: Theme) {
        self.assistant = assistant
        self.look = look
        super.init(frame: .zero)
        wantsLayer = true
        layer?.cornerRadius = 10
        translatesAutoresizingMaskIntoConstraints = false

        let name = NSTextField(labelWithString: assistant.name)
        name.font = .systemFont(ofSize: 14, weight: .medium)
        name.textColor = look.foreground
        let maker = NSTextField(labelWithString: assistant.maker)
        maker.font = .systemFont(ofSize: 12)
        maker.textColor = look.dim
        badge.font = .systemFont(ofSize: 11, weight: .medium)
        badge.alignment = .right

        let row = NSStackView(views: [mark, name, maker, NSView(), badge])
        row.spacing = 10
        row.translatesAutoresizingMaskIntoConstraints = false
        addSubview(row)
        NSLayoutConstraint.activate([
            heightAnchor.constraint(equalToConstant: 40),
            row.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 12),
            row.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -14),
            row.centerYAnchor.constraint(equalTo: centerYAnchor),
            mark.widthAnchor.constraint(equalToConstant: 16),
        ])
        setAccessibilityRole(.radioButton)
        setAccessibilityLabel(assistant.name)
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self))
        refresh()
    }

    required init?(coder: NSCoder) { fatalError() }

    func update(status: AssistantStatus?) {
        guard assistant.isRealTool else { badge.stringValue = ""; return }
        guard let status else {
            badge.stringValue = "Checking…"
            badge.textColor = look.dim
            return
        }
        if !status.installed(assistant) {
            badge.stringValue = "Not installed"
            badge.textColor = look.dim
        } else {
            switch status.signIn(assistant) {
            case .yes: badge.stringValue = "● Ready"; badge.textColor = .systemGreen
            case .no: badge.stringValue = "Sign-in needed"; badge.textColor = .systemOrange
            case .unknown: badge.stringValue = "Installed"; badge.textColor = look.foreground
            }
        }
    }

    private func refresh() {
        let symbol = isSelected ? "largecircle.fill.circle" : "circle"
        mark.image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)?
            .withSymbolConfiguration(.init(pointSize: 14, weight: .regular))
        mark.contentTintColor = isSelected ? look.accent : look.dim
        let bg: NSColor = isSelected ? look.accent.withAlphaComponent(0.18)
            : hovering ? look.foreground.withAlphaComponent(0.06) : look.foreground.withAlphaComponent(0.03)
        layer?.backgroundColor = bg.cgColor
        setAccessibilityValue(isSelected)
    }

    override func mouseEntered(with event: NSEvent) { hovering = true }
    override func mouseExited(with event: NSEvent) { hovering = false }
    override func mouseDown(with event: NSEvent) { onSelect?(assistant.id) }
}
