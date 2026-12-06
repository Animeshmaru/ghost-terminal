import AppKit
import Carbon.HIToolbox

/// A global hotkey: Carbon virtual key code + Carbon modifier mask.
struct Hotkey: Codable, Equatable {
    var keyCode: UInt32
    var modifiers: UInt32

    static let keyNames: [(String, Int)] = [
        ("A", kVK_ANSI_A), ("B", kVK_ANSI_B), ("C", kVK_ANSI_C), ("D", kVK_ANSI_D), ("E", kVK_ANSI_E),
        ("F", kVK_ANSI_F), ("G", kVK_ANSI_G), ("H", kVK_ANSI_H), ("I", kVK_ANSI_I), ("J", kVK_ANSI_J),
        ("K", kVK_ANSI_K), ("L", kVK_ANSI_L), ("M", kVK_ANSI_M), ("N", kVK_ANSI_N), ("O", kVK_ANSI_O),
        ("P", kVK_ANSI_P), ("Q", kVK_ANSI_Q), ("R", kVK_ANSI_R), ("S", kVK_ANSI_S), ("T", kVK_ANSI_T),
        ("U", kVK_ANSI_U), ("V", kVK_ANSI_V), ("W", kVK_ANSI_W), ("X", kVK_ANSI_X), ("Y", kVK_ANSI_Y),
        ("Z", kVK_ANSI_Z), ("0", kVK_ANSI_0), ("1", kVK_ANSI_1), ("2", kVK_ANSI_2), ("3", kVK_ANSI_3),
        ("4", kVK_ANSI_4), ("5", kVK_ANSI_5), ("6", kVK_ANSI_6), ("7", kVK_ANSI_7), ("8", kVK_ANSI_8),
        ("9", kVK_ANSI_9), ("Space", kVK_Space), ("`", kVK_ANSI_Grave), (".", kVK_ANSI_Period), (",", kVK_ANSI_Comma),
    ]

    var keyName: String { Hotkey.keyNames.first { UInt32($0.1) == keyCode }?.0 ?? "key \(keyCode)" }

    var display: String {
        var s = ""
        if modifiers & UInt32(controlKey) != 0 { s += "⌃" }
        if modifiers & UInt32(optionKey) != 0 { s += "⌥" }
        if modifiers & UInt32(shiftKey) != 0 { s += "⇧" }
        if modifiers & UInt32(cmdKey) != 0 { s += "⌘" }
        return s + keyName
    }

    /// Readable form for setup: "Control + Option + Command + O".
    var spelled: String {
        var parts: [String] = []
        if modifiers & UInt32(controlKey) != 0 { parts.append("Control") }
        if modifiers & UInt32(optionKey) != 0 { parts.append("Option") }
        if modifiers & UInt32(shiftKey) != 0 { parts.append("Shift") }
        if modifiers & UInt32(cmdKey) != 0 { parts.append("Command") }
        let key = [".": "Period", ",": "Comma", "`": "Backtick"][keyName] ?? keyName
        return (parts + [key]).joined(separator: " + ")
    }

    static let ctrlOptCmd = UInt32(controlKey | optionKey | cmdKey)
}

enum HotkeyAction: String, CaseIterable {
    case toggle, panic, clickThrough, voice, quickPrompt

    var title: String {
        switch self {
        case .toggle: return "Show / hide Ghost"
        case .panic: return "Panic hide (everything)"
        case .clickThrough: return "Toggle click-through"
        case .voice: return "Voice input (start / stop)"
        case .quickPrompt: return "Quick prompt bar"
        }
    }

    var defaultHotkey: Hotkey {
        switch self {
        case .toggle: return Hotkey(keyCode: UInt32(kVK_ANSI_O), modifiers: Hotkey.ctrlOptCmd)
        case .panic: return Hotkey(keyCode: UInt32(kVK_ANSI_P), modifiers: Hotkey.ctrlOptCmd)
        case .clickThrough: return Hotkey(keyCode: UInt32(kVK_ANSI_Comma), modifiers: Hotkey.ctrlOptCmd)
        case .voice: return Hotkey(keyCode: UInt32(kVK_ANSI_Period), modifiers: Hotkey.ctrlOptCmd)
        case .quickPrompt: return Hotkey(keyCode: UInt32(kVK_Space), modifiers: Hotkey.ctrlOptCmd)
        }
    }
}

/// A "look" for the Ghost window. Glass looks blur whatever is behind the window.
struct Theme {
    let name: String
    let material: NSVisualEffectView.Material?   // nil = solid
    let dark: Bool
    let background: NSColor        // terminal default background (clear on glass)
    let solid: NSColor             // window colour for solid looks
    let foreground: NSColor
    let dim: NSColor
    let accent: NSColor
    let cursor: NSColor

    static func hex(_ v: UInt32, _ a: CGFloat = 1) -> NSColor {
        NSColor(srgbRed: CGFloat((v >> 16) & 0xff) / 255, green: CGFloat((v >> 8) & 0xff) / 255,
                blue: CGFloat(v & 0xff) / 255, alpha: a)
    }

    static let all: [Theme] = [
        Theme(name: "Phantom", material: .hudWindow, dark: true, background: .clear, solid: hex(0x14121C),
              foreground: hex(0xECEAF4), dim: hex(0x9A96AD), accent: hex(0xB4A2FF), cursor: hex(0xB4A2FF)),
        Theme(name: "Smoke", material: .underWindowBackground, dark: true, background: hex(0x000000, 0.28), solid: hex(0x101014),
              foreground: hex(0xE6E6EA), dim: hex(0x8E8E99), accent: hex(0x7DD3FC), cursor: hex(0x7DD3FC)),
        Theme(name: "Mist", material: .popover, dark: false, background: .clear, solid: hex(0xF5F4F9),
              foreground: hex(0x1C1A26), dim: hex(0x6C6880), accent: hex(0x6D4AFF), cursor: hex(0x6D4AFF)),
        Theme(name: "Midnight", material: nil, dark: true, background: hex(0x0E0D14), solid: hex(0x0E0D14),
              foreground: hex(0xE4E2EE), dim: hex(0x8A86A0), accent: hex(0x9D8CFF), cursor: hex(0x9D8CFF)),
    ]
}

/// All persisted preferences. Posts `Settings.changed` after any write.
final class Settings {
    static let shared = Settings()
    static let changed = Notification.Name("GhostSettingsChanged")
    private let d = UserDefaults.standard

    private init() {
        d.register(defaults: [
            "alwaysOnTop": true,
            "opacity": 1.0,
            "fontSize": 13.0,
            "fontName": "",
            "theme": "Phantom",
            // Off by default: on macOS 26 menu-bar icons are drawn by Control Center, so the icon
            // would show in a full-screen share. Everything is reachable from the window's ⋯ button.
            "showMenuBarIcon": false,
            "autoHideUnverified": false,
            "voiceEnabled": true,
            "startFolder": NSHomeDirectory() + "/Desktop/Projects",
            "startCommand": "claude",
            "runStartCommand": true,
            "voiceAutoEnter": false,
            "verifiedRecorders": ["macOS Screenshot / Recording"],
            "quietClaude": true,
            "onboarded": false,
        ])
        // Older Ghost versions stored only a start command: carry that choice over.
        if d.string(forKey: "assistantID") == nil {
            let cmd = d.string(forKey: "startCommand") ?? "claude"
            let id = !d.bool(forKey: "runStartCommand") ? "shell"
                : Assistant.all.first { $0.command == cmd }?.id ?? "shell"
            d.set(id, forKey: "assistantID")
        }
    }

    private func set(_ value: Any?, _ key: String) {
        d.set(value, forKey: key)
        NotificationCenter.default.post(name: Settings.changed, object: nil)
    }

    var alwaysOnTop: Bool { get { d.bool(forKey: "alwaysOnTop") } set { set(newValue, "alwaysOnTop") } }
    var opacity: Double { get { d.double(forKey: "opacity") } set { set(min(1, max(0.2, newValue)), "opacity") } }
    var fontSize: Double { get { d.double(forKey: "fontSize") } set { set(min(32, max(8, newValue)), "fontSize") } }
    var fontName: String { get { d.string(forKey: "fontName") ?? "" } set { set(newValue, "fontName") } }
    var themeName: String { get { d.string(forKey: "theme") ?? "Phantom" } set { set(newValue, "theme") } }
    /// Start Claude without spinner tips and without the folder path in its banner.
    var quietClaude: Bool { get { d.bool(forKey: "quietClaude") } set { set(newValue, "quietClaude") } }
    var showMenuBarIcon: Bool { get { d.bool(forKey: "showMenuBarIcon") } set { set(newValue, "showMenuBarIcon") } }
    var autoHideUnverified: Bool { get { d.bool(forKey: "autoHideUnverified") } set { set(newValue, "autoHideUnverified") } }
    var voiceEnabled: Bool { get { d.bool(forKey: "voiceEnabled") } set { set(newValue, "voiceEnabled") } }
    var voiceAutoEnter: Bool { get { d.bool(forKey: "voiceAutoEnter") } set { set(newValue, "voiceAutoEnter") } }
    /// Folder new tabs open in (falls back to home if it doesn't exist).
    var startFolder: String { get { d.string(forKey: "startFolder") ?? NSHomeDirectory() } set { set(newValue, "startFolder") } }
    /// Which assistant each new tab opens (see Assistant.all, or "shell").
    var assistantID: String { get { d.string(forKey: "assistantID") ?? "claude" } set { set(newValue, "assistantID") } }
    /// The first-run setup has been completed.
    var onboarded: Bool { get { d.bool(forKey: "onboarded") } set { set(newValue, "onboarded") } }
    var verifiedRecorders: Set<String> {
        get { Set(d.stringArray(forKey: "verifiedRecorders") ?? []) }
        set { set(Array(newValue).sorted(), "verifiedRecorders") }
    }

    var theme: Theme { Theme.all.first { $0.name == themeName } ?? Theme.all[0] }

    var font: NSFont {
        let size = CGFloat(fontSize)
        if !fontName.isEmpty, let f = NSFont(name: fontName, size: size) { return f }
        return NSFont.monospacedSystemFont(ofSize: size, weight: .regular)
    }

    func hotkey(_ action: HotkeyAction) -> Hotkey {
        if let data = d.data(forKey: "hotkey.\(action.rawValue)"),
           let hk = try? JSONDecoder().decode(Hotkey.self, from: data) { return hk }
        return action.defaultHotkey
    }

    func setHotkey(_ hk: Hotkey, for action: HotkeyAction) {
        set(try? JSONEncoder().encode(hk), "hotkey.\(action.rawValue)")
    }
}
