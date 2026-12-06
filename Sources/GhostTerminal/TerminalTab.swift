import AppKit
import SwiftTerm

/// One shell session: a SwiftTerm view running the user's login shell in a PTY.
/// SwiftTerm sends the new window size (TIOCSWINSZ -> SIGWINCH) to the child on every resize.
/// The process keeps running while the tab is not shown or the window is hidden.
/// Something live dictation can type into: a session tab or the quick prompt bar.
protocol DictationTarget: AnyObject {
    func showLive(_ text: String)
    func endLive()
    func submit()
}

final class TerminalTab: NSObject, LocalProcessTerminalViewDelegate, DictationTarget {
    let view: GhostTerminalView
    var title = "shell"
    var onExit: ((TerminalTab) -> Void)?
    var onTitle: ((TerminalTab) -> Void)?
    /// Claude finished a stretch of work or rang the bell: it probably wants you.
    var onAttention: ((TerminalTab) -> Void)?
    var needsAttention = false

    // "Busy" = output kept flowing for a while (Claude's spinner redraws constantly while it works).
    // When a busy stretch of at least `minBusy` seconds goes quiet for `quiet` seconds, Claude is done.
    private var busySince: Date?
    private var lastOutput = Date.distantPast
    private var idleCheck: DispatchWorkItem?
    private let minBusy: TimeInterval = 4
    private let quiet: TimeInterval = 2.5

    /// `command`: run this first (through an interactive login shell, so PATH and your rc files
    /// apply), then drop into a normal login shell when it exits.
    init(frame: NSRect, directory: String, command: String?, extraEnv: [String: String] = [:]) {
        view = GhostTerminalView(frame: frame)
        super.init()
        view.processDelegate = self
        view.autoresizingMask = [.width, .height]
        view.onOutput = { [weak self] in self?.outputArrived() }
        view.onBell = { [weak self] in
            guard let self else { return }
            DispatchQueue.main.async { self.onAttention?(self) }
        }
        applySettings()

        let shell = ProcessInfo.processInfo.environment["SHELL"] ?? "/bin/zsh"
        title = (shell as NSString).lastPathComponent
        var env = TerminalTab.cleanEnvironment(shell: shell)
        var isDir: ObjCBool = false
        let cwd = FileManager.default.fileExists(atPath: directory, isDirectory: &isDir) && isDir.boolValue
            ? directory : NSHomeDirectory()
        title = (cwd as NSString).lastPathComponent

        var args = ["-l"]
        env.merge(extraEnv) { _, new in new }
        if let command, !command.trimmingCharacters(in: .whitespaces).isEmpty {
            args = ["-l", "-i", "-c", "\(command); exec \(shell) -l"]
        }
        let envList = env.map { "\($0.key)=\($0.value)" }
        view.startProcess(executable: shell, args: args, environment: envList,
                          execName: nil, currentDirectory: cwd)
    }

    /// Like Terminal.app: start from a minimal environment and let the login shell build the rest.
    /// Never pass through whatever launched Ghost (e.g. CLAUDE_CODE_* markers from a Claude Code
    /// session, which make `claude` think it is a child session and turn off transcript saving).
    static func cleanEnvironment(shell: String) -> [String: String] {
        let inherited = ProcessInfo.processInfo.environment
        var env: [String: String] = [:]
        for key in ["HOME", "USER", "LOGNAME", "TMPDIR", "SSH_AUTH_SOCK", "__CF_USER_TEXT_ENCODING", "LANG", "LC_ALL", "LC_CTYPE"] {
            if let v = inherited[key] { env[key] = v }
        }
        env["HOME"] = env["HOME"] ?? NSHomeDirectory()
        env["USER"] = env["USER"] ?? NSUserName()
        env["LOGNAME"] = env["LOGNAME"] ?? NSUserName()
        env["SHELL"] = shell
        env["PATH"] = "/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin"   // login shell adds path_helper + your rc files
        env["LANG"] = env["LANG"] ?? "en_US.UTF-8"
        env["TERM"] = "xterm-256color"
        env["COLORTERM"] = "truecolor"
        env["TERM_PROGRAM"] = "GhostTerminal"
        return env
    }

    func applySettings() {
        let s = Settings.shared
        let t = s.theme
        view.font = s.font
        view.nativeBackgroundColor = t.background
        view.nativeForegroundColor = t.foreground
        view.caretColor = t.cursor
        view.selectedTextBackgroundColor = t.accent.withAlphaComponent(0.35)
        view.layer?.backgroundColor = t.background.cgColor
    }

    /// Types text into the shell, as if pasted (bracketed when the program asked for it).
    func type(_ text: String, pressEnter: Bool) {
        if view.getTerminal().bracketedPasteMode {
            view.send(txt: "\u{1b}[200~" + text + "\u{1b}[201~")
        } else {
            view.send(txt: text)
        }
        // Enter a moment after a paste, so the program has finished taking the pasted text.
        if pressEnter { DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) { [weak self] in self?.view.send(txt: "\r") } }
    }

    private func outputArrived() {
        let now = Date()
        if busySince == nil || now.timeIntervalSince(lastOutput) > quiet { busySince = now }
        lastOutput = now
        idleCheck?.cancel()
        let work = DispatchWorkItem { [weak self] in
            guard let self, let start = self.busySince else { return }
            self.busySince = nil
            if self.lastOutput.timeIntervalSince(start) >= self.minBusy { self.onAttention?(self) }
        }
        idleCheck = work
        DispatchQueue.main.asyncAfter(deadline: .now() + quiet, execute: work)
    }

    func submit() { view.send(txt: "\r") }

    /// Text typed so far by live dictation in this tab.
    private var liveText = ""

    /// Make the dictated text in the input read `text`: erase only the part that changed since the
    /// last update, then type the new ending. Assumes you don't type in this tab while dictating.
    func showLive(_ text: String) {
        let old = Array(liveText), new = Array(text)
        var common = 0
        while common < old.count && common < new.count && old[common] == new[common] { common += 1 }
        let erase = old.count - common
        if erase > 0 { view.send(txt: String(repeating: "\u{7f}", count: erase)) }
        let add = String(new[common...])
        if !add.isEmpty { view.send(txt: add) }
        liveText = text
    }

    /// Stop tracking: the dictated text stays in the input as normal typed text.
    func endLive() { liveText = "" }

    func close() { view.terminate() }

    // MARK: LocalProcessTerminalViewDelegate
    func sizeChanged(source: LocalProcessTerminalView, newCols: Int, newRows: Int) {}
    func setTerminalTitle(source: LocalProcessTerminalView, title: String) {
        if !title.isEmpty { self.title = title }
        onTitle?(self)
    }
    func hostCurrentDirectoryUpdate(source: TerminalView, directory: String?) {}
    func processTerminated(source: TerminalView, exitCode: Int32?) { onExit?(self) }
}
