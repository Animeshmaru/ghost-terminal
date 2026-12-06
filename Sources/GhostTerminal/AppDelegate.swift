import AppKit
import ServiceManagement

final class AppDelegate: NSObject, NSApplicationDelegate {
    var term: TerminalController!
    var statusItem: NSStatusItem?
    let monitor = CaptureMonitor()
    let voice = VoiceInput()
    var prefs: PreferencesController?
    var marker: MarkerMode?
    private var keyMonitor: Any?
    private var scrollMonitor: Any?
    /// Where live dictation is typing (a tab or the quick prompt bar), fixed when listening starts.
    private var liveTarget: DictationTarget?
    let quickPrompt = QuickPromptPanel()
    private var onboarding: OnboardingController?

    func applicationDidFinishLaunching(_ notification: Notification) {
        let markerMode = CommandLine.arguments.contains("--marker")
        let testCopy = markerMode || CommandLine.arguments.contains("--capturable")
        NSApp.setActivationPolicy(.accessory)   // also LSUIElement in Info.plist: no Dock icon, not in ⌘Tab

        // Only one Ghost at a time: a second launch (from another folder, Spotlight, etc.) just
        // brings the running Ghost forward and exits.
        let showNote = Notification.Name("local.ghostterminal.show")
        let others = NSRunningApplication.runningApplications(withBundleIdentifier: Bundle.main.bundleIdentifier ?? "local.ghostterminal")
            .filter { $0.processIdentifier != ProcessInfo.processInfo.processIdentifier }
        if !others.isEmpty && !testCopy {
            DistributedNotificationCenter.default().postNotificationName(showNote, object: nil, userInfo: nil, deliverImmediately: true)
            NSApp.terminate(nil)
            return
        }
        if !testCopy {
            DistributedNotificationCenter.default().addObserver(forName: showNote, object: nil, queue: .main) { [unowned self] _ in
                self.showWindow()
            }
        }

        // First run: set up the assistant before the first tab starts.
        let needsSetup = !Settings.shared.onboarded && !testCopy
        term = TerminalController(markerMode: markerMode, startTab: !needsSetup)
        term.menuProvider = { [unowned self] in self.buildMenu() }
        term.onAction = { [unowned self] action, sender in self.headerAction(action, sender) }
        if markerMode, let m = term.markerView { marker = MarkerMode(ghost: term.window, ghostMarker: m) }

        updateStatusItem()
        registerHotkeys()
        installKeyMonitor()

        monitor.onChange = { [unowned self] _, launched in
            self.updateBadge()
            if Settings.shared.autoHideUnverified,
               launched.contains(where: { $0.dedicated && !CaptureMonitor.isVerified($0) }) {
                self.panicHide()
            }
        }
        monitor.start()

        // Words appear in Claude's input box as you speak, and get corrected in place as
        // recognition refines them. The capsule just says "Listening…".
        // Saying "send it" or "scratch that" at the end acts at once, without waiting for silence.
        voice.onPartial = { [unowned self] text in
            let (kept, command) = Self.parseVoiceCommand(text)
            if let command {
                self.voice.cancel()
                self.finishDictation(kept, command: command)
            } else {
                self.liveTarget?.showLive(text)
            }
        }
        voice.onFinal = { [unowned self] text in
            let (kept, command) = Self.parseVoiceCommand(text)
            self.finishDictation(kept, command: command)
        }
        quickPrompt.onSend = { [unowned self] text in
            guard let tab = self.term.activeTab else { return }
            tab.type(text, pressEnter: true)
        }
        voice.onError = { [unowned self] msg in
            Log.write("voice: shown error: \(msg)")
            self.flashVoice(msg)
        }
        // Ask for Microphone + Speech Recognition up front, so the first hotkey press just works.
        if Settings.shared.voiceEnabled && !needsSetup { requestVoicePermissions() }

        NotificationCenter.default.addObserver(forName: Settings.changed, object: nil, queue: .main) { [unowned self] _ in
            self.term.applySettings()
            self.updateStatusItem()
            self.updateBadge()
        }
        if needsSetup { showOnboarding(firstRun: true) } else { showWindow() }
    }

    /// First-run setup, or ⋯ › Choose Assistant… later. Finishing opens a tab with the choice.
    func showOnboarding(firstRun: Bool) {
        let o = onboarding ?? OnboardingController()
        onboarding = o
        o.onFinish = { [unowned self] install in
            if let install {
                self.term.newTab(plain: true, typing: install)   // typed, not run: you press Return
            } else {
                self.term.newTab()
            }
            self.showWindow()
            if Settings.shared.voiceEnabled { self.requestVoicePermissions() }
            self.onboarding = nil
        }
        o.onClose = { [unowned self] in self.onboarding = nil }
        o.onHotkeysChanged = { [unowned self] in self.registerHotkeys() }
        o.onRecordingShortcut = { [unowned self] recording in
            if recording {
                for i in HotkeyAction.allCases.indices { HotkeyCenter.shared.unregister(id: UInt32(i + 1)) }
            } else {
                self.registerHotkeys()
            }
        }
        o.show(firstRun: firstRun)
    }

    /// Opening Ghost again (Spotlight, Finder, Launchpad) while it runs shows the window.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        showWindow()
        return true
    }

    // MARK: Show / hide

    func showWindow() {
        // Setup isn't finished yet (first run, or closed without finishing): show it instead.
        if let o = onboarding, o.window.isVisible {
            NSApp.activate(ignoringOtherApps: true)
            o.window.makeKeyAndOrderFront(nil)
            return
        }
        if !Settings.shared.onboarded && term.tabs.isEmpty {
            showOnboarding(firstRun: true)
            return
        }
        NSApp.activate(ignoringOtherApps: true)
        term.window.makeKeyAndOrderFront(nil)
        if let v = term.activeTab?.view { term.window.makeFirstResponder(v) }
    }

    func hideWindow() {
        term.window.orderOut(nil)
        NSApp.hide(nil)   // gives focus back to the app you were in
    }

    func toggleWindow() {
        if term.window.isVisible && NSApp.isActive && term.window.isKeyWindow { hideWindow() } else { showWindow() }
    }

    /// Hide every Ghost window immediately and stop listening. Shells keep running.
    func panicHide() {
        voice.cancel()
        liveTarget?.endLive()
        liveTarget = nil
        term.setListening(false)
        quickPrompt.dismiss()
        for w in NSApp.windows where w is GhostWindow { w.orderOut(nil) }
        NSApp.hide(nil)
    }

    // MARK: Hotkeys

    /// Registers all global hotkeys; returns the actions whose combination is taken by another app.
    @discardableResult
    func registerHotkeys() -> [HotkeyAction] {
        var failed: [HotkeyAction] = []
        for (i, action) in HotkeyAction.allCases.enumerated() {
            let ok = HotkeyCenter.shared.register(id: UInt32(i + 1), hotkey: Settings.shared.hotkey(action)) { [unowned self] in
                self.perform(action)
            }
            if !ok { failed.append(action) }
        }
        return failed
    }

    func perform(_ action: HotkeyAction) {
        switch action {
        case .toggle: toggleWindow()
        case .panic: panicHide()
        case .clickThrough: term.setClickThrough(!term.clickThrough)
        case .voice:
            guard Settings.shared.voiceEnabled else {
                flashVoice("Voice mode is off — turn it on in ⋯ › Voice Mode")
                return
            }
            // Press to start, press again to stop.
            if voice.isListening {
                term.setListening(false)
                voice.stop()
            } else {
                liveTarget = quickPrompt.isVisible ? quickPrompt : term.activeTab
                liveTarget?.endLive()
                term.setListening(true, text: "Listening…")
                voice.start()
            }
        case .quickPrompt:
            if quickPrompt.isVisible { quickPrompt.dismiss(); return }
            quickPrompt.applyLook(Settings.shared.theme)
            quickPrompt.present()
        }
    }

    enum VoiceCommand { case send, clear }

    /// Finds a spoken command at the end of the dictation and returns the text without it.
    static func parseVoiceCommand(_ text: String) -> (String, VoiceCommand?) {
        let edge = CharacterSet.whitespacesAndNewlines.union(.punctuationCharacters)
        let t = text.trimmingCharacters(in: edge)
        let lower = t.lowercased()
        let phrases: [(String, VoiceCommand)] = [("send it", .send), ("send message", .send),
                                                 ("scratch that", .clear), ("clear that", .clear)]
        for (phrase, command) in phrases where lower.hasSuffix(phrase) {
            let before = lower.dropLast(phrase.count)
            if let c = before.last, c.isLetter || c.isNumber { continue }   // "resend it" is not a command
            var kept = String(t.dropLast(phrase.count)).trimmingCharacters(in: .whitespaces)
            while let c = kept.last, c == "," || c == ";" { kept.removeLast() }
            return (kept, command)
        }
        return (text, nil)
    }

    private func finishDictation(_ text: String, command: VoiceCommand?) {
        term.setListening(false)
        guard let target = liveTarget ?? term.activeTab else { return }
        liveTarget = nil
        switch command {
        case .clear:
            target.showLive("")
            target.endLive()
        case .send:
            target.showLive(text)
            target.endLive()
            target.submit()
        case nil:
            target.showLive(text)
            target.endLive()
            if Settings.shared.voiceAutoEnter && !text.isEmpty { target.submit() }
        }
    }

    private func requestVoicePermissions() {
        voice.authorize { [weak self] ok, msg in if !ok { self?.flashVoice(msg) } }
    }

    private func flashVoice(_ msg: String) {
        term.setListening(false)
        term.flash(msg)
    }

    private func headerAction(_ action: TerminalController.Action, _ sender: NSView) {
        switch action {
        case .newTab: term.newTab()
        case .voice: perform(.voice)
        case .pin: Settings.shared.alwaysOnTop.toggle()
        case .hide: hideWindow()
        case .menu: break
        case .quit: confirmQuit()
        case .safety:
            let m = captureSafetyMenu()
            m.popUp(positioning: nil, at: NSPoint(x: 0, y: sender.bounds.height + 4), in: sender)
        }
    }

    // MARK: Window-local shortcuts (the app has no visible menu bar)

    private func installKeyMonitor() {
        scrollMonitor = NSEvent.addLocalMonitorForEvents(matching: .scrollWheel) { [unowned self] e in
            guard e.window === self.term.window, let v = self.term.activeTab?.view,
                  v.bounds.contains(v.convert(e.locationInWindow, from: nil)) else { return e }
            return v.handleScroll(e) ? nil : e
        }
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [unowned self] e in
            guard let w = e.window, w is GhostWindow else { return e }
            if w === self.term.window, let v = self.term.activeTab?.view, w.firstResponder === v {
                if v.handleEditingShortcut(e) { return nil }
                if e.modifierFlags.intersection([.command, .option, .control, .shift]) == [.command],
                   e.charactersIgnoringModifiers?.lowercased() == "a" {
                    v.selectAllAndArm()
                    return nil
                }
            }
            guard e.modifierFlags.contains(.command) else { return e }
            let shift = e.modifierFlags.contains(.shift)
            let key = e.charactersIgnoringModifiers?.lowercased() ?? ""
            let isMain = w === self.term.window
            switch key {
            case "c": NSApp.sendAction(#selector(NSText.copy(_:)), to: nil, from: nil)
            case "v": NSApp.sendAction(#selector(NSText.paste(_:)), to: nil, from: nil)
            case "a": NSApp.sendAction(#selector(NSText.selectAll(_:)), to: nil, from: nil)
            case "t" where isMain: self.term.newTab()
            case "w":
                if isMain { self.term.closeActiveTab() } else { w.orderOut(nil) }
            case "q": self.confirmQuit()
            case "h": self.hideWindow()
            case ",": self.openPreferences()
            case "=", "+": Settings.shared.fontSize += 1
            case "-": Settings.shared.fontSize -= 1
            case "]" where shift && isMain, "}" where isMain: self.term.selectNext(1)
            case "[" where shift && isMain, "{" where isMain: self.term.selectNext(-1)
            case _ where isMain && key.count == 1 && "123456789".contains(key):
                self.term.select(Int(key)! - 1)
            default: return e
            }
            return nil
        }
    }

    // MARK: Menu bar icon and menu

    private func updateStatusItem() {
        if Settings.shared.showMenuBarIcon {
            if statusItem == nil {
                let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
                item.button?.image = NSImage(systemSymbolName: "terminal", accessibilityDescription: "Ghost Terminal")
                item.menu = buildMenu()
                statusItem = item
                // Best effort only: on macOS 26 the icon is composited by Control Center and stays capturable.
                DispatchQueue.main.async { item.button?.window?.sharingType = .none }
            }
            statusItem?.menu = buildMenu()
        } else if let item = statusItem {
            NSStatusBar.system.removeStatusItem(item)
            statusItem = nil
        }
    }

    private func updateBadge() {
        let (text, warn) = monitor.badge()
        term.setCaptureStatus(text, warning: warn)
    }

    func buildMenu() -> NSMenu {
        let s = Settings.shared
        let m = NSMenu()
        m.autoenablesItems = false
        @discardableResult
        func item(_ title: String, _ action: Selector, key: String = "", on: Bool? = nil) -> NSMenuItem {
            let i = NSMenuItem(title: title, action: action, keyEquivalent: key)
            i.target = self
            if let on { i.state = on ? .on : .off }
            m.addItem(i)
            return i
        }
        item("Show / Hide Ghost   \(s.hotkey(.toggle).display)", #selector(menuToggle))
        item("Panic Hide   \(s.hotkey(.panic).display)", #selector(menuPanic))
        let assistant = Assistant.find(s.assistantID)
        item(assistant.isRealTool ? "New Tab (\(assistant.name))   ⌘T" : "New Tab   ⌘T", #selector(menuNewTab))
        item("New Plain Shell Tab", #selector(menuNewPlainTab))
        item("Choose Assistant…", #selector(menuChooseAssistant))
        m.addItem(.separator())
        item("Always on Top", #selector(menuTop), on: s.alwaysOnTop)
        item("Click-through   \(s.hotkey(.clickThrough).display)", #selector(menuClickThrough), on: term.clickThrough)

        let opacityItem = NSMenuItem()
        let box = NSView(frame: NSRect(x: 0, y: 0, width: 220, height: 28))
        let lbl = NSTextField(labelWithString: "Opacity")
        lbl.frame = NSRect(x: 20, y: 6, width: 60, height: 16)
        let slider = NSSlider(value: s.opacity, minValue: 0.2, maxValue: 1, target: self, action: #selector(menuOpacity(_:)))
        slider.frame = NSRect(x: 80, y: 4, width: 125, height: 20)
        slider.isContinuous = true
        box.addSubview(lbl); box.addSubview(slider)
        opacityItem.view = box
        m.addItem(opacityItem)

        let displays = NSMenuItem(title: "Move to Display", action: nil, keyEquivalent: "")
        let dm = NSMenu()
        for (i, screen) in NSScreen.screens.enumerated() {
            let di = NSMenuItem(title: "\(i + 1). \(screen.localizedName)", action: #selector(menuMoveToDisplay(_:)), keyEquivalent: "")
            di.target = self
            di.tag = i
            di.state = term.window.screen == screen ? .on : .off
            dm.addItem(di)
        }
        displays.submenu = dm
        m.addItem(displays)
        m.addItem(.separator())

        item("Voice Mode   \(s.hotkey(.voice).display)", #selector(menuVoice), on: s.voiceEnabled)
        item("Press Enter After Voice Text", #selector(menuAutoEnter), on: s.voiceAutoEnter).indentationLevel = 1
        m.addItem(.separator())

        let looks = NSMenuItem(title: "Look", action: nil, keyEquivalent: "")
        let lm = NSMenu()
        for t in Theme.all {
            let li = NSMenuItem(title: t.name + (t.material == nil ? "" : "  · glass"), action: #selector(menuLook(_:)), keyEquivalent: "")
            li.target = self
            li.representedObject = t.name
            li.state = s.themeName == t.name ? .on : .off
            lm.addItem(li)
        }
        looks.submenu = lm
        m.addItem(looks)
        item("Quiet Claude (no tips, no folder path)", #selector(menuQuiet), on: s.quietClaude)
        let cap = NSMenuItem(title: "Capture Safety", action: nil, keyEquivalent: "")
        let cm = captureSafetyMenu()
        cap.submenu = cm
        m.addItem(cap)
        item("Open at Login", #selector(menuLoginItem), on: SMAppService.mainApp.status == .enabled)
        item("Preferences…", #selector(openPreferences))
        m.addItem(.separator())
        item("Quit Ghost   ⌘Q", #selector(menuQuit))
        return m
    }

    func captureSafetyMenu() -> NSMenu {
        let cm = NSMenu()
        cm.autoenablesItems = false
        let (badge, _) = monitor.badge()
        let top = NSMenuItem(title: badge, action: nil, keyEquivalent: "")
        top.isEnabled = false
        cm.addItem(top)
        cm.addItem(.separator())
        let hdr = NSMenuItem(title: "Ticked = you checked Ghost is hidden in it", action: nil, keyEquivalent: "")
        hdr.isEnabled = false
        cm.addItem(hdr)
        for (i, r) in CaptureMonitor.known.enumerated() {
            let running = monitor.running.contains(r)
            let ri = NSMenuItem(title: r.name + (running ? "  (open)" : ""), action: #selector(menuVerify(_:)), keyEquivalent: "")
            ri.target = self
            ri.tag = i
            ri.state = CaptureMonitor.isVerified(r) ? .on : .off
            cm.addItem(ri)
        }
        cm.addItem(.separator())
        let ah = NSMenuItem(title: "Auto-hide When an Unverified Recorder Starts", action: #selector(menuAutoHide), keyEquivalent: "")
        ah.target = self
        ah.state = Settings.shared.autoHideUnverified ? .on : .off
        cm.addItem(ah)
        let guide = NSMenuItem(title: "Share-safe Guide…", action: #selector(menuGuide), keyEquivalent: "")
        guide.target = self
        cm.addItem(guide)
        return cm
    }

    @objc private func menuLook(_ i: NSMenuItem) { Settings.shared.themeName = i.representedObject as? String ?? "Phantom" }
    @objc private func menuQuiet() { Settings.shared.quietClaude.toggle() }
    @objc private func menuToggle() { toggleWindow() }
    @objc private func menuPanic() { panicHide() }
    @objc private func menuNewTab() { showWindow(); term.newTab() }
    @objc private func menuNewPlainTab() { showWindow(); term.newTab(plain: true) }
    @objc private func menuChooseAssistant() { showOnboarding(firstRun: false) }
    @objc private func menuTop() { Settings.shared.alwaysOnTop.toggle() }
    @objc private func menuClickThrough() { term.setClickThrough(!term.clickThrough); updateStatusItem() }
    @objc private func menuOpacity(_ s: NSSlider) { Settings.shared.opacity = s.doubleValue }
    @objc private func menuVoice() {
        Settings.shared.voiceEnabled.toggle()
        if Settings.shared.voiceEnabled { requestVoicePermissions() }
    }
    @objc private func menuAutoEnter() { Settings.shared.voiceAutoEnter.toggle() }
    @objc private func menuAutoHide() { Settings.shared.autoHideUnverified.toggle() }
    @objc private func menuQuit() { confirmQuit() }

    /// Quitting ends every session, so ask first (Return = Quit, Esc = Cancel).
    func confirmQuit() {
        let a = NSAlert()
        a.messageText = "Quit Ghost?"
        let n = term.tabs.count
        a.informativeText = n == 1 ? "Your Claude session will end. You can pick it up again later with claude --resume."
                                   : "All \(n) sessions will end. You can pick Claude sessions up again later with claude --resume."
        a.addButton(withTitle: "Quit")
        a.addButton(withTitle: "Cancel")
        GhostWindow.protect(a.window)
        a.window.level = .floating + 1
        NSApp.activate(ignoringOtherApps: true)
        if a.runModal() == .alertFirstButtonReturn { NSApp.terminate(nil) }
    }

    @objc private func menuLoginItem() {
        let svc = SMAppService.mainApp
        do {
            if svc.status == .enabled { try svc.unregister() } else { try svc.register() }
        } catch {
            term.flash("Couldn't change Open at Login: \(error.localizedDescription)")
        }
    }

    @objc private func menuVerify(_ i: NSMenuItem) {
        let name = CaptureMonitor.known[i.tag].name
        var set = Settings.shared.verifiedRecorders
        if set.contains(name) { set.remove(name) } else { set.insert(name) }
        Settings.shared.verifiedRecorders = set
    }

    @objc private func menuMoveToDisplay(_ i: NSMenuItem) {
        guard NSScreen.screens.indices.contains(i.tag) else { return }
        let vf = NSScreen.screens[i.tag].visibleFrame
        var f = term.window.frame
        f.size.width = min(f.width, vf.width)
        f.size.height = min(f.height, vf.height)
        f.origin = NSPoint(x: vf.midX - f.width / 2, y: vf.midY - f.height / 2)
        term.window.setFrame(f, display: true)
        showWindow()
    }

    @objc func openPreferences() {
        if prefs == nil {
            let p = PreferencesController()
            p.onHotkeysChanged = { [unowned self] in self.registerHotkeys() }
            p.onChooseAssistant = { [unowned self] in self.showOnboarding(firstRun: false) }
            prefs = p
        }
        prefs?.show()
    }

    @objc func menuGuide() {
        let a = NSAlert()
        a.messageText = "Share-safe guide"
        a.informativeText = """
        Ghost asks macOS to keep its windows out of every capture. The most reliable extra protection is to share one window instead of your whole screen:

        • Zoom: Share Screen → pick the app window (not "Desktop").
        • Google Meet: Present now → "A window" or "A tab" (not "Your entire screen").
        • Microsoft Teams: Share → pick a Window (not Screen).

        With two displays, share display 1 and use "Move to Display" to keep Ghost on display 2.

        Menus opened from the menu-bar icon are drawn by macOS and can appear in a full-screen share — use the hotkeys during a meeting.

        Voice input uses your microphone, so meeting participants can hear you unless you are muted in the meeting.
        """
        a.addButton(withTitle: "OK")
        GhostWindow.protect(a.window)
        a.window.level = .floating + 1
        NSApp.activate(ignoringOtherApps: true)
        a.runModal()
    }
}
