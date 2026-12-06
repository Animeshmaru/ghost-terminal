import Foundation

/// A coding assistant Ghost can open in each new tab. Ghost never installs or signs in for you:
/// it detects what's there, shows the official install command, and lets the tool run its own sign-in.
struct Assistant: Equatable {
    let id: String
    let name: String
    let maker: String
    /// The command on PATH ("" for the plain shell / custom entries).
    let command: String
    let install: String
    let docs: String
    let modelFlag: String?
    let modelSuggestions: [String]
    /// What happens when you aren't signed in yet.
    let signIn: String
    /// Files under ~ whose presence means you're signed in.
    let credentialFiles: [String]
    /// Environment variables (from your shell profile) that also count as signed in.
    let keyVars: [String]

    static let shell = Assistant(id: "shell", name: "Plain shell", maker: "No assistant", command: "", install: "", docs: "",
                                 modelFlag: nil, modelSuggestions: [], signIn: "", credentialFiles: [], keyVars: [])
    static let custom = Assistant(id: "custom", name: "Custom command", maker: "Anything you type", command: "", install: "", docs: "",
                                  modelFlag: nil, modelSuggestions: [], signIn: "", credentialFiles: [], keyVars: [])

    static let all: [Assistant] = [
        Assistant(id: "claude", name: "Claude Code", maker: "Anthropic", command: "claude",
                  install: "curl -fsSL https://claude.ai/install.sh | bash",
                  docs: "https://docs.claude.com/en/docs/claude-code/setup",
                  modelFlag: "--model", modelSuggestions: ["opus", "sonnet", "haiku"],
                  signIn: "Claude opens a sign-in page in your browser the first time it starts.",
                  credentialFiles: [".claude/.credentials.json"], keyVars: ["ANTHROPIC_API_KEY"]),
        Assistant(id: "codex", name: "Codex CLI", maker: "OpenAI", command: "codex",
                  install: "npm install -g @openai/codex",
                  docs: "https://github.com/openai/codex",
                  modelFlag: "--model", modelSuggestions: [],
                  signIn: "Codex asks you to sign in with ChatGPT or an API key the first time it starts.",
                  credentialFiles: [".codex/auth.json"], keyVars: ["OPENAI_API_KEY"]),
        Assistant(id: "gemini", name: "Gemini CLI", maker: "Google", command: "gemini",
                  install: "npm install -g @google/gemini-cli",
                  docs: "https://github.com/google-gemini/gemini-cli",
                  modelFlag: "--model", modelSuggestions: [],
                  signIn: "Gemini asks you to sign in with Google the first time it starts.",
                  credentialFiles: [".gemini/oauth_creds.json"], keyVars: ["GEMINI_API_KEY", "GOOGLE_API_KEY"]),
        Assistant(id: "copilot", name: "Copilot CLI", maker: "GitHub", command: "copilot",
                  install: "npm install -g @github/copilot",
                  docs: "https://github.com/github/copilot-cli",
                  modelFlag: "--model", modelSuggestions: [],
                  signIn: "If Copilot says you're signed out, type /login inside it.",
                  credentialFiles: [], keyVars: ["GH_TOKEN", "GITHUB_TOKEN"]),
        Assistant(id: "cursor", name: "Cursor Agent", maker: "Cursor", command: "cursor-agent",
                  install: "curl https://cursor.com/install -fsS | bash",
                  docs: "https://cursor.com/cli",
                  modelFlag: "--model", modelSuggestions: [],
                  signIn: "If Cursor Agent says you're signed out, run: cursor-agent login",
                  credentialFiles: [], keyVars: ["CURSOR_API_KEY"]),
        Assistant(id: "opencode", name: "opencode", maker: "Any model provider", command: "opencode",
                  install: "curl -fsSL https://opencode.ai/install | bash",
                  docs: "https://opencode.ai/docs",
                  modelFlag: "--model", modelSuggestions: [],
                  signIn: "Add a provider with: opencode auth login",
                  credentialFiles: [".local/share/opencode/auth.json"], keyVars: ["ANTHROPIC_API_KEY", "OPENAI_API_KEY"]),
        Assistant(id: "aider", name: "Aider", maker: "Any model provider", command: "aider",
                  install: "python3 -m pip install aider-install && aider-install",
                  docs: "https://aider.chat/docs/install.html",
                  modelFlag: "--model", modelSuggestions: [],
                  signIn: "Aider needs an API key, e.g. export ANTHROPIC_API_KEY=… in ~/.zshrc",
                  credentialFiles: [], keyVars: ["ANTHROPIC_API_KEY", "OPENAI_API_KEY", "GEMINI_API_KEY"]),
    ]

    static func find(_ id: String) -> Assistant {
        all.first { $0.id == id } ?? (id == "custom" ? custom : id == "shell" ? shell : all[0])
    }

    var isRealTool: Bool { !command.isEmpty }
}

/// What's installed and signed in, found by asking your login shell (so your PATH and ~/.zshrc apply).
struct AssistantStatus {
    enum SignIn { case yes, no, unknown }
    var paths: [String: String] = [:]      // command -> full path
    var keys: Set<String> = []             // env var names that are set (values are never read)

    func installed(_ a: Assistant) -> Bool { !a.isRealTool || paths[a.command] != nil }

    func signIn(_ a: Assistant) -> SignIn {
        let home = NSHomeDirectory() as NSString
        if a.credentialFiles.contains(where: { FileManager.default.fileExists(atPath: home.appendingPathComponent($0)) }) { return .yes }
        if a.keyVars.contains(where: keys.contains) { return .yes }
        if a.id == "claude" && AssistantStatus.claudeSignedIn() { return .yes }
        return a.credentialFiles.isEmpty ? .unknown : .no
    }

    /// Claude Code on macOS keeps its login in the Keychain and notes the account in ~/.claude.json.
    private static func claudeSignedIn() -> Bool {
        let url = URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent(".claude.json")
        guard let data = try? Data(contentsOf: url),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return false }
        return json["oauthAccount"] != nil
    }

    /// Runs off the main thread; calls back on main. Gives up after 8 s (a slow ~/.zshrc).
    static func detect(_ done: @escaping (AssistantStatus) -> Void) {
        let shell = ProcessInfo.processInfo.environment["SHELL"] ?? "/bin/zsh"
        let commands = Assistant.all.map(\.command).joined(separator: " ")
        let vars = Set(Assistant.all.flatMap(\.keyVars)).sorted().joined(separator: " ")
        let script = """
        for c in \(commands); do p=$(command -v "$c" 2>/dev/null) && echo "@@GHOST cmd $c $p"; done
        for k in \(vars); do printenv "$k" >/dev/null 2>&1 && echo "@@GHOST key $k"; done
        """
        DispatchQueue.global(qos: .userInitiated).async {
            let p = Process()
            p.executableURL = URL(fileURLWithPath: shell)
            p.arguments = ["-l", "-i", "-c", script]
            p.environment = TerminalTab.cleanEnvironment(shell: shell)
            p.currentDirectoryURL = URL(fileURLWithPath: NSHomeDirectory())
            let out = Pipe()
            p.standardOutput = out
            p.standardError = FileHandle.nullDevice
            p.standardInput = FileHandle.nullDevice
            var status = AssistantStatus()
            do {
                try p.run()
                let killer = DispatchWorkItem { if p.isRunning { p.terminate() } }
                DispatchQueue.global().asyncAfter(deadline: .now() + 8, execute: killer)
                let data = out.fileHandleForReading.readDataToEndOfFile()
                p.waitUntilExit()
                killer.cancel()
                for line in String(decoding: data, as: UTF8.self).split(separator: "\n") {
                    let parts = line.split(separator: " ", maxSplits: 3).map(String.init)
                    guard parts.count >= 3, parts[0] == "@@GHOST" else { continue }
                    if parts[1] == "cmd", parts.count == 4 { status.paths[parts[2]] = parts[3] }
                    if parts[1] == "key" { status.keys.insert(parts[2]) }
                }
            } catch {
                Log.write("assistants: detection failed: \(error.localizedDescription)")
            }
            DispatchQueue.main.async { done(status) }
        }
    }
}

/// What a new tab runs. A missing tool prints how to install it instead of "command not found".
enum Launch {
    /// Characters allowed in a model name, so the field can't inject shell syntax.
    static func cleanModel(_ s: String) -> String {
        String(s.trimmingCharacters(in: .whitespaces).filter { $0.isLetter || $0.isNumber || "._:/-@".contains($0) })
    }

    /// Single-quote for the shell.
    static func quote(_ s: String) -> String { "'" + s.replacingOccurrences(of: "'", with: "'\\''") + "'" }

    /// Returns the command line for the tab (nil = plain shell) and extra environment.
    static func current() -> (command: String?, env: [String: String]) {
        let s = Settings.shared
        let a = Assistant.find(s.assistantID)
        switch a.id {
        case "shell":
            return (nil, [:])
        case "custom":
            let cmd = s.startCommand.trimmingCharacters(in: .whitespacesAndNewlines)
            guard let first = cmd.split(separator: " ").first else { return (nil, [:]) }
            let missing = "\n  Ghost: \"\(first)\" wasn't found on this Mac.\n  Check the command in ⋯ › Choose Assistant…\n\n"
            return ("if command -v \(quote(String(first))) >/dev/null 2>&1; then \(cmd); else printf %s \(quote(missing)); fi", [:])
        default:
            var cmd = a.command
            var env: [String: String] = [:]
            let model = cleanModel(s.assistantModel)
            if !model.isEmpty, let flag = a.modelFlag { cmd += " \(flag) \(model)" }
            if a.id == "claude" && s.quietClaude {
                // No spinner tips and no folder path in the banner. Permission mode stays yours (auto).
                cmd += " --settings '{\"spinnerTipsEnabled\":false}'"
                env["CLAUDE_CODE_HIDE_CWD"] = "1"
                env["CLAUDE_CODE_DISABLE_TERMINAL_TITLE"] = "1"   // keep the folder name as the tab title
            }
            let missing = """

              Ghost: \(a.name) isn't installed on this Mac yet.

              Install it by running:
                \(a.install)

              Then type  \(a.command)  to start it, or pick another assistant in ⋯ › Choose Assistant…
              Help: \(a.docs)


            """
            let ended = "\n  \(a.name) stopped. Type  \(a.command)  to start it again.\n\n"
            return ("if command -v \(a.command) >/dev/null 2>&1; then \(cmd) || printf %s \(quote(ended)); "
                    + "else printf %s \(quote(missing)); fi", env)
        }
    }
}
