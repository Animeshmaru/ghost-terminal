import AppKit
import Carbon.HIToolbox

/// Preferences window (itself a GhostWindow, so it is hidden from capture too).
final class PreferencesController: NSObject {
    let window = GhostWindow(contentRect: NSRect(x: 0, y: 0, width: 520, height: 520), title: "Ghost Preferences")
    private let s = Settings.shared
    private var hotkeyRows: [HotkeyAction: (mods: [NSButton], key: NSPopUpButton)] = [:]
    private let hotkeyWarning = NSTextField(labelWithString: "")
    private let folderLabel = NSTextField(labelWithString: "")
    var onHotkeysChanged: (() -> [HotkeyAction])?   // returns actions that failed to register
    var onChooseAssistant: (() -> Void)?
    private let assistantLabel = NSTextField(labelWithString: "")

    override init() {
        super.init()
        window.styleMask.remove(.resizable)
        window.collectionBehavior = [.transient, .ignoresCycle, .fullScreenAuxiliary, .moveToActiveSpace]
        window.isExcludedFromWindowsMenu = true
        build()
    }

    func show() {
        window.level = .floating + 1
        window.center()
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
    }

    private func check(_ title: String, _ on: Bool, _ action: Selector) -> NSButton {
        let b = NSButton(checkboxWithTitle: title, target: self, action: action)
        b.state = on ? .on : .off
        return b
    }

    private func label(_ s: String) -> NSTextField {
        let l = NSTextField(labelWithString: s)
        l.alignment = .right
        return l
    }

    private func build() {
        // Appearance
        let theme = NSPopUpButton()
        theme.addItems(withTitles: Theme.all.map(\.name))
        theme.selectItem(withTitle: s.themeName)
        theme.target = self; theme.action = #selector(themeChanged(_:))

        let font = NSPopUpButton()
        font.addItem(withTitle: "System Monospaced")
        let mono = NSFontManager.shared.availableFontNames(with: .fixedPitchFontMask) ?? []
        font.addItems(withTitles: mono.filter { !$0.hasPrefix(".") }.sorted())
        if s.fontName.isEmpty { font.selectItem(at: 0) } else { font.selectItem(withTitle: s.fontName) }
        font.target = self; font.action = #selector(fontChanged(_:))

        let size = NSStepper()
        size.minValue = 8; size.maxValue = 32; size.increment = 1
        size.doubleValue = s.fontSize
        let sizeLabel = NSTextField(labelWithString: "\(Int(s.fontSize)) pt")
        size.target = self; size.action = #selector(sizeChanged(_:))
        sizeLabel.tag = 99
        let sizeRow = NSStackView(views: [size, sizeLabel])

        let opacity = NSSlider(value: s.opacity, minValue: 0.2, maxValue: 1, target: self, action: #selector(opacityChanged(_:)))
        opacity.isContinuous = true

        folderLabel.stringValue = (s.startFolder as NSString).abbreviatingWithTildeInPath
        folderLabel.lineBreakMode = .byTruncatingMiddle
        folderLabel.widthAnchor.constraint(equalToConstant: 230).isActive = true
        let choose = NSButton(title: "Choose…", target: self, action: #selector(chooseFolder))
        let folderRow = NSStackView(views: [folderLabel, choose])

        assistantLabel.widthAnchor.constraint(equalToConstant: 230).isActive = true
        assistantLabel.lineBreakMode = .byTruncatingTail
        updateAssistantLabel()
        NotificationCenter.default.addObserver(forName: Settings.changed, object: nil, queue: .main) { [weak self] _ in
            self?.updateAssistantLabel()
        }
        let assistantRow = NSStackView(views: [assistantLabel, NSButton(title: "Change…", target: self, action: #selector(changeAssistant))])

        let grid = NSGridView(views: [
            [label("Start folder:"), folderRow],
            [label("Assistant:"), assistantRow],
            [label("Theme:"), theme],
            [label("Font:"), font],
            [label("Size:"), sizeRow],
            [label("Opacity:"), opacity],
            [NSGridCell.emptyContentView, check("Always on top", s.alwaysOnTop, #selector(toggleTop(_:)))],
            [NSGridCell.emptyContentView, check("Show menu bar icon", s.showMenuBarIcon, #selector(toggleIcon(_:)))],
            [NSGridCell.emptyContentView, check("Auto-hide when an unverified recorder starts", s.autoHideUnverified, #selector(toggleAutoHide(_:)))],
            [NSGridCell.emptyContentView, check("Voice mode", s.voiceEnabled, #selector(toggleVoice(_:)))],
            [NSGridCell.emptyContentView, check("Press Enter after voice text", s.voiceAutoEnter, #selector(toggleAutoEnter(_:)))],
        ])

        // Hotkeys
        for action in HotkeyAction.allCases {
            let hk = s.hotkey(action)
            let mods: [(String, Int)] = [("⌃", controlKey), ("⌥", optionKey), ("⇧", shiftKey), ("⌘", cmdKey)]
            let boxes = mods.map { (t, m) -> NSButton in
                let b = NSButton(checkboxWithTitle: t, target: self, action: #selector(hotkeyChanged(_:)))
                b.state = hk.modifiers & UInt32(m) != 0 ? .on : .off
                b.tag = m
                return b
            }
            let key = NSPopUpButton()
            key.addItems(withTitles: Hotkey.keyNames.map(\.0))
            key.selectItem(withTitle: hk.keyName)
            key.target = self; key.action = #selector(hotkeyChanged(_:))
            hotkeyRows[action] = (boxes, key)
            let row = NSStackView(views: boxes + [key])
            row.spacing = 4
            grid.addRow(with: [label(action.title + ":"), row])
        }
        hotkeyWarning.textColor = .systemRed
        grid.addRow(with: [NSGridCell.emptyContentView, hotkeyWarning])
        grid.column(at: 0).xPlacement = .trailing
        grid.rowSpacing = 8
        grid.columnSpacing = 10

        let content = NSView()
        grid.translatesAutoresizingMaskIntoConstraints = false
        content.addSubview(grid)
        NSLayoutConstraint.activate([
            grid.topAnchor.constraint(equalTo: content.topAnchor, constant: 20),
            grid.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 20),
            grid.trailingAnchor.constraint(lessThanOrEqualTo: content.trailingAnchor, constant: -20),
            grid.bottomAnchor.constraint(lessThanOrEqualTo: content.bottomAnchor, constant: -20),
        ])
        window.contentView = content
        window.setContentSize(grid.fittingSize.insetBy(40))
    }

    @objc private func chooseFolder() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        panel.directoryURL = URL(fileURLWithPath: s.startFolder)
        panel.prompt = "Use Folder"
        panel.beginSheetModal(for: window) { [weak self] resp in
            guard resp == .OK, let url = panel.url, let self else { return }
            self.s.startFolder = url.path
            self.folderLabel.stringValue = (url.path as NSString).abbreviatingWithTildeInPath
        }
    }
    private func updateAssistantLabel() {
        let a = Assistant.find(s.assistantID)
        let model = s.assistantModel.isEmpty ? "" : " · \(s.assistantModel)"
        assistantLabel.stringValue = a.id == "custom" ? "Custom: \(s.startCommand)" : a.name + (a.modelFlag == nil ? "" : model)
    }
    @objc private func changeAssistant() {
        window.orderOut(nil)
        onChooseAssistant?()
    }
    @objc private func themeChanged(_ p: NSPopUpButton) { s.themeName = p.titleOfSelectedItem ?? "Dark" }
    @objc private func fontChanged(_ p: NSPopUpButton) { s.fontName = p.indexOfSelectedItem == 0 ? "" : (p.titleOfSelectedItem ?? "") }
    @objc private func sizeChanged(_ st: NSStepper) {
        s.fontSize = st.doubleValue
        (st.superview?.viewWithTag(99) as? NSTextField)?.stringValue = "\(Int(st.doubleValue)) pt"
    }
    @objc private func opacityChanged(_ sl: NSSlider) { s.opacity = sl.doubleValue }
    @objc private func toggleTop(_ b: NSButton) { s.alwaysOnTop = b.state == .on }
    @objc private func toggleIcon(_ b: NSButton) { s.showMenuBarIcon = b.state == .on }
    @objc private func toggleAutoHide(_ b: NSButton) { s.autoHideUnverified = b.state == .on }
    @objc private func toggleVoice(_ b: NSButton) { s.voiceEnabled = b.state == .on }
    @objc private func toggleAutoEnter(_ b: NSButton) { s.voiceAutoEnter = b.state == .on }

    @objc private func hotkeyChanged(_ sender: Any) {
        for (action, row) in hotkeyRows {
            let mods = row.mods.filter { $0.state == .on }.reduce(UInt32(0)) { $0 | UInt32($1.tag) }
            let name = row.key.titleOfSelectedItem ?? "T"
            let code = UInt32(Hotkey.keyNames.first { $0.0 == name }?.1 ?? kVK_ANSI_T)
            let hk = Hotkey(keyCode: code, modifiers: mods)
            if hk != s.hotkey(action) { s.setHotkey(hk, for: action) }
        }
        let failed = onHotkeysChanged?() ?? []
        hotkeyWarning.stringValue = failed.isEmpty ? "" : "Already in use by another app: " + failed.map(\.title).joined(separator: ", ")
    }
}

private extension NSSize {
    func insetBy(_ d: CGFloat) -> NSSize { NSSize(width: width + d, height: height + d) }
}
