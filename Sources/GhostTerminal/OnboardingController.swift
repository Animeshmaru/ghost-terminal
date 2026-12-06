import AppKit
import Carbon.HIToolbox

/// First-run setup (and ⋯ › Choose Assistant…): welcome → choose assistant (+ model) → ready.
/// Hidden from capture like every Ghost window. Ghost never installs anything or signs in for you:
/// a missing tool gets its official install command typed into the first tab, ready for you to run.
final class OnboardingController: NSObject, NSWindowDelegate {
    let window = GhostWindow(contentRect: NSRect(x: 0, y: 0, width: 600, height: 620))
    /// Called when setup finishes. `installCommand` is set when the chosen tool isn't installed yet.
    var onFinish: ((_ installCommand: String?) -> Void)?

    private let s = Settings.shared
    private let page = NSView()
    private var status: AssistantStatus?
    private var selectedID: String
    private var model: String
    private var customCommand: String
    private var voiceOn: Bool
    private var folder: String
    private var rows: [AssistantRow] = []
    private let detail = NSStackView()
    private let modelBox = NSComboBox()
    private let customField = NSTextField()
    private var continueButton: NSButton?
    private var firstRun = true

    private var look: Theme { s.theme }
    private var selected: Assistant { Assistant.find(selectedID) }

    override init() {
        selectedID = Settings.shared.assistantID
        model = Settings.shared.assistantModel
        customCommand = Settings.shared.startCommand
        voiceOn = Settings.shared.voiceEnabled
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
            page.leadingAnchor.constraint(equalTo: fx.leadingAnchor, constant: 40),
            page.trailingAnchor.constraint(equalTo: fx.trailingAnchor, constant: -40),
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

    private func setPage(_ views: [NSView], buttons: [NSButton]) {
        page.subviews.forEach { $0.removeFromSuperview() }
        let body = NSStackView(views: views)
        body.orientation = .vertical
        body.alignment = .leading
        body.spacing = 14
        body.translatesAutoresizingMaskIntoConstraints = false
        let bar = NSStackView(views: [NSView()] + buttons)
        bar.orientation = .horizontal
        bar.spacing = 10
        bar.translatesAutoresizingMaskIntoConstraints = false
        page.addSubview(body)
        page.addSubview(bar)
        NSLayoutConstraint.activate([
            body.topAnchor.constraint(equalTo: page.topAnchor),
            body.leadingAnchor.constraint(equalTo: page.leadingAnchor),
            body.trailingAnchor.constraint(equalTo: page.trailingAnchor),
            bar.leadingAnchor.constraint(equalTo: page.leadingAnchor),
            bar.trailingAnchor.constraint(equalTo: page.trailingAnchor),
            bar.bottomAnchor.constraint(equalTo: page.bottomAnchor),
            body.bottomAnchor.constraint(lessThanOrEqualTo: bar.topAnchor, constant: -16),
        ])
        for v in views where v is NSStackView || v is NSScrollView || v is NSBox {
            v.widthAnchor.constraint(equalTo: body.widthAnchor).isActive = true
        }
    }

    private func showWelcome() {
        let glyph = GhostGlyph()
        glyph.color = look.accent
        glyph.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([glyph.widthAnchor.constraint(equalToConstant: 56),
                                     glyph.heightAnchor.constraint(equalToConstant: 63)])
        let features = [
            feature("eye.slash", "Hidden from screen shares and recordings", "You see Ghost. Zoom, Teams, Meet and recorders don't."),
            feature("sparkles", "Your AI assistant, ready in every tab", "Claude Code, Codex, Gemini, Copilot and more."),
            feature("keyboard", "Always one shortcut away", "\(s.hotkey(.toggle).display) shows or hides it from any app. \(s.hotkey(.panic).display) hides everything at once."),
            feature("mic", "Talk instead of typing", "\(s.hotkey(.voice).display) turns voice on and off. Words appear as you speak."),
        ]
        setPage([glyph, spacer(4), title("Welcome to Ghost"),
                 subtitle("A private window for your coding assistant. Set it up in under a minute."),
                 spacer(8)] + features,
                buttons: [primary("Get Started", #selector(goChoose))])
    }

    private func showChoose() {
        rows = (Assistant.all + [.shell, .custom]).map { a in
            let r = AssistantRow(assistant: a, look: look)
            r.onSelect = { [weak self] id in self?.select(id) }
            r.update(status: status)
            r.isSelected = a.id == selectedID
            return r
        }
        let list = NSStackView(views: rows)
        list.orientation = .vertical
        list.spacing = 2
        list.translatesAutoresizingMaskIntoConstraints = false
        let doc = FlippedView()
        doc.translatesAutoresizingMaskIntoConstraints = false
        doc.addSubview(list)
        let scroll = NSScrollView()
        scroll.drawsBackground = false
        scroll.hasVerticalScroller = false
        scroll.documentView = doc
        scroll.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            scroll.heightAnchor.constraint(equalToConstant: 268),
            doc.widthAnchor.constraint(equalTo: scroll.contentView.widthAnchor),
            list.topAnchor.constraint(equalTo: doc.topAnchor),
            list.leadingAnchor.constraint(equalTo: doc.leadingAnchor),
            list.trailingAnchor.constraint(equalTo: doc.trailingAnchor),
            list.bottomAnchor.constraint(equalTo: doc.bottomAnchor),
        ])
        rows.forEach { $0.widthAnchor.constraint(equalTo: list.widthAnchor).isActive = true }

        detail.orientation = .vertical
        detail.alignment = .leading
        detail.spacing = 8

        modelBox.placeholderString = "Default"
        modelBox.completes = true
        modelBox.target = self
        modelBox.action = #selector(modelChanged)
        modelBox.delegate = self
        modelBox.widthAnchor.constraint(equalToConstant: 200).isActive = true

        customField.placeholderString = "e.g. claude --model opus"
        customField.stringValue = customCommand
        customField.delegate = self
        customField.font = .monospacedSystemFont(ofSize: 12, weight: .regular)

        let next = primary("Continue", #selector(goReady))
        continueButton = next
        var buttons = [next]
        if firstRun { buttons.insert(plain("Back", #selector(goWelcome)), at: 0) }
        setPage([title("Choose your assistant"),
                 subtitle("Each new tab opens it in your start folder. Change it any time in ⋯ › Choose Assistant…"),
                 scroll, detail],
                buttons: buttons)
        updateDetail()
    }

    private func showReady() {
        let a = selected
        var notes: [NSView] = []
        let installed = status?.installed(a) ?? true
        if a.isRealTool && !installed {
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
        let folderRow = NSStackView(views: [icon("folder"), folderLabel, NSView(), plain("Choose…", #selector(chooseFolder))])
        folderRow.spacing = 8

        let voice = NSButton(checkboxWithTitle: "Voice typing (asks for Microphone and Speech Recognition once)",
                             target: self, action: #selector(toggleVoice(_:)))
        voice.state = voiceOn ? .on : .off

        let keys: [(HotkeyAction, String)] = [(.toggle, "Show / hide Ghost"), (.panic, "Panic hide"),
                                              (.voice, "Voice on / off"), (.quickPrompt, "Quick prompt bar"),
                                              (.clickThrough, "Click-through")]
        let keyGrid = NSGridView(views: keys.map { action, name in
            let k = NSTextField(labelWithString: s.hotkey(action).display)
            k.font = .monospacedSystemFont(ofSize: 12, weight: .medium)
            k.textColor = look.accent
            let n = NSTextField(labelWithString: name)
            n.textColor = look.dim
            return [k, n]
        })
        keyGrid.rowSpacing = 6
        keyGrid.columnSpacing = 16

        let tip = subtitle("Tip: the meeting still hears your microphone. Mute it there before dictating.")
        setPage([title("You're all set"),
                 subtitle("Opening \(a.isRealTool ? a.name : a.id == "custom" ? "your command" : "a plain shell") in:"),
                 folderRow] + notes + [spacer(2), voice, spacer(2), sectionLabel("SHORTCUTS"), keyGrid, spacer(2), tip],
                buttons: [plain("Back", #selector(goChoose)), primary(firstRun ? "Open Ghost" : "Open New Tab", #selector(finish))])
    }

    // MARK: Choose page state

    private func select(_ id: String) {
        selectedID = id
        rows.forEach { $0.isSelected = $0.assistant.id == id }
        if id != s.assistantID { model = "" }
        updateDetail()
    }

    private func updateDetail() {
        guard !rows.isEmpty else { return }
        detail.arrangedSubviews.forEach { $0.removeFromSuperview() }
        let a = selected
        continueButton?.isEnabled = true

        switch a.id {
        case "shell":
            detail.addArrangedSubview(subtitle("Tabs open a normal shell. Start any tool yourself."))
        case "custom":
            detail.addArrangedSubview(subtitle("Command to run in each new tab:"))
            detail.addArrangedSubview(customField)
            customField.widthAnchor.constraint(equalTo: detail.widthAnchor).isActive = true
            continueButton?.isEnabled = !customCommand.trimmingCharacters(in: .whitespaces).isEmpty
        default:
            guard let st = status else {
                detail.addArrangedSubview(subtitle("Checking what's installed…"))
                return
            }
            if !st.installed(a) {
                detail.addArrangedSubview(subtitle("\(a.name) isn't installed. Install it from Terminal or your first Ghost tab:"))
                let cmd = NSTextField(labelWithString: a.install)
                cmd.font = .monospacedSystemFont(ofSize: 12, weight: .regular)
                cmd.isSelectable = true
                cmd.textColor = look.foreground
                cmd.lineBreakMode = .byTruncatingTail
                cmd.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
                let copy = plain("Copy", #selector(copyInstall))
                let guide = plain("Install Guide", #selector(openDocs))
                let again = plain("Check Again", #selector(checkAgain))
                let row = NSStackView(views: [cmd, NSView(), copy, guide, again])
                row.spacing = 6
                detail.addArrangedSubview(row)
                row.widthAnchor.constraint(equalTo: detail.widthAnchor).isActive = true
            } else {
                let path = (st.paths[a.command].map { ($0 as NSString).abbreviatingWithTildeInPath }) ?? a.command
                let signIn: String
                switch st.signIn(a) {
                case .yes: signIn = "Signed in."
                case .no: signIn = a.signIn
                case .unknown: signIn = a.signIn
                }
                detail.addArrangedSubview(subtitle("Found at \(path). \(signIn)"))
            }
            if a.modelFlag != nil {
                modelBox.removeAllItems()
                modelBox.addItems(withObjectValues: a.modelSuggestions)
                modelBox.stringValue = model
                let hint = NSTextField(labelWithString: a.modelSuggestions.isEmpty
                                       ? "Type a model name, or leave empty for \(a.name)'s default."
                                       : "Pick one, type any model name, or leave empty for the default.")
                hint.textColor = look.dim
                hint.font = .systemFont(ofSize: 11)
                let row = NSStackView(views: [label("Model"), modelBox, hint])
                row.spacing = 10
                detail.addArrangedSubview(row)
            }
        }
    }

    @objc private func modelChanged() { model = Launch.cleanModel(modelBox.stringValue) }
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
    @objc private func goReady() {
        modelChanged()
        showReady()
    }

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

    @objc private func toggleVoice(_ b: NSButton) { voiceOn = b.state == .on }

    @objc private func finish() {
        let a = selected
        s.assistantID = a.id
        s.assistantModel = a.modelFlag == nil ? "" : model
        if a.id == "custom" { s.startCommand = customCommand.trimmingCharacters(in: .whitespacesAndNewlines) }
        var isDir: ObjCBool = false
        s.startFolder = FileManager.default.fileExists(atPath: folder, isDirectory: &isDir) && isDir.boolValue ? folder : NSHomeDirectory()
        s.voiceEnabled = voiceOn
        s.onboarded = true
        let needsInstall = a.isRealTool && !(status?.installed(a) ?? true)
        window.orderOut(nil)
        onFinish?(needsInstall ? a.install : nil)
    }

    /// Closing never saves anything: setup only finishes from the last page's button.
    /// During first run Ghost keeps running quietly and shows setup again next time it's opened.
    var onClose: (() -> Void)?
    func windowWillClose(_ notification: Notification) { onClose?() }

    // MARK: Small builders

    private func title(_ t: String) -> NSTextField {
        let l = NSTextField(labelWithString: t)
        l.font = .systemFont(ofSize: 24, weight: .semibold)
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
    private func label(_ t: String) -> NSTextField {
        let l = NSTextField(labelWithString: t)
        l.textColor = look.foreground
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
    private func feature(_ symbol: String, _ head: String, _ body: String) -> NSView {
        note(symbol, head, body, warn: false)
    }
    private func note(_ symbol: String, _ head: String, _ body: String, warn: Bool) -> NSView {
        let h = NSTextField(labelWithString: head)
        h.font = .systemFont(ofSize: 13, weight: .semibold)
        h.textColor = look.foreground
        let b = subtitle(body)
        let text = NSStackView(views: [h, b])
        text.orientation = .vertical
        text.alignment = .leading
        text.spacing = 2
        let row = NSStackView(views: [icon(symbol, color: warn ? .systemOrange : nil), text])
        row.alignment = .top
        row.spacing = 12
        return row
    }
    private func primary(_ t: String, _ action: Selector) -> NSButton {
        let b = NSButton(title: t, target: self, action: action)
        b.bezelStyle = .rounded
        b.keyEquivalent = "\r"
        b.bezelColor = look.accent
        b.controlSize = .large
        return b
    }
    private func plain(_ t: String, _ action: Selector) -> NSButton {
        let b = NSButton(title: t, target: self, action: action)
        b.bezelStyle = .rounded
        return b
    }
}

extension OnboardingController: NSComboBoxDelegate, NSTextFieldDelegate {
    func controlTextDidChange(_ obj: Notification) {
        if (obj.object as? NSTextField) === customField {
            customCommand = customField.stringValue
            continueButton?.isEnabled = !customCommand.trimmingCharacters(in: .whitespaces).isEmpty
        } else if (obj.object as? NSComboBox) === modelBox {
            modelChanged()
        }
    }
    func comboBoxSelectionDidChange(_ notification: Notification) {
        DispatchQueue.main.async { self.modelChanged() }
    }
}

private final class FlippedView: NSView {
    override var isFlipped: Bool { true }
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
        layer?.cornerRadius = 8
        translatesAutoresizingMaskIntoConstraints = false

        let name = NSTextField(labelWithString: assistant.name)
        name.font = .systemFont(ofSize: 13, weight: .medium)
        name.textColor = look.foreground
        let maker = NSTextField(labelWithString: assistant.maker)
        maker.font = .systemFont(ofSize: 11)
        maker.textColor = look.dim
        badge.font = .systemFont(ofSize: 11, weight: .medium)
        badge.alignment = .right

        let row = NSStackView(views: [mark, name, maker, NSView(), badge])
        row.spacing = 8
        row.translatesAutoresizingMaskIntoConstraints = false
        addSubview(row)
        NSLayoutConstraint.activate([
            heightAnchor.constraint(equalToConstant: 32),
            row.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 10),
            row.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -12),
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
            .withSymbolConfiguration(.init(pointSize: 13, weight: .regular))
        mark.contentTintColor = isSelected ? look.accent : look.dim
        let bg: NSColor = isSelected ? look.accent.withAlphaComponent(0.18)
            : hovering ? look.foreground.withAlphaComponent(0.06) : .clear
        layer?.backgroundColor = bg.cgColor
        setAccessibilityValue(isSelected)
    }

    override func mouseEntered(with event: NSEvent) { hovering = true }
    override func mouseExited(with event: NSEvent) { hovering = false }
    override func mouseDown(with event: NSEvent) { onSelect?(assistant.id) }
}
