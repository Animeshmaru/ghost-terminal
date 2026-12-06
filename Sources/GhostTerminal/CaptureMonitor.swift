import AppKit

/// Watches for running screen-sharing / recording apps.
/// macOS has no public API that says "a capture is active right now", so this tracks known
/// recorder processes. A running app is not proof that it is sharing — it is a warning signal.
final class CaptureMonitor {
    struct Recorder: Hashable {
        let name: String
        let bundleIDs: [String]
        /// Dedicated recorders/meeting apps can trigger auto-hide. Browsers and chat apps that are
        /// usually open all day are shown in the badge but never trigger auto-hide.
        let dedicated: Bool
    }

    static let known: [Recorder] = [
        Recorder(name: "Zoom", bundleIDs: ["us.zoom.xos"], dedicated: true),
        Recorder(name: "Webex", bundleIDs: ["com.cisco.webexmeetingsapp", "Cisco-Systems.Spark"], dedicated: true),
        Recorder(name: "OBS", bundleIDs: ["com.obsproject.obs-studio"], dedicated: true),
        Recorder(name: "Loom", bundleIDs: ["com.loom.desktop"], dedicated: true),
        Recorder(name: "QuickTime", bundleIDs: ["com.apple.QuickTimePlayerX"], dedicated: true),
        Recorder(name: "CleanShot", bundleIDs: ["pl.maketheweb.cleanshotx"], dedicated: true),
        Recorder(name: "macOS Screenshot / Recording", bundleIDs: ["com.apple.screencaptureui"], dedicated: true),
        Recorder(name: "Microsoft Teams", bundleIDs: ["com.microsoft.teams2", "com.microsoft.teams"], dedicated: false),
        Recorder(name: "Slack", bundleIDs: ["com.tinyspeck.slackmacgap"], dedicated: false),
        Recorder(name: "Chrome (Meet)", bundleIDs: ["com.google.Chrome"], dedicated: false),
        Recorder(name: "Arc (Meet)", bundleIDs: ["company.thebrowser.Browser"], dedicated: false),
        Recorder(name: "Safari (Meet)", bundleIDs: ["com.apple.Safari"], dedicated: false),
    ]

    private(set) var running: [Recorder] = []
    /// Called with the full running list, plus the recorders that just launched.
    var onChange: ((_ running: [Recorder], _ launched: [Recorder]) -> Void)?
    private var observers: [NSObjectProtocol] = []

    func start() {
        let nc = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.didLaunchApplicationNotification, NSWorkspace.didTerminateApplicationNotification] {
            observers.append(nc.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in self?.scan() })
        }
        scan()
    }

    func scan() {
        let ids = Set(NSWorkspace.shared.runningApplications.compactMap(\.bundleIdentifier))
        let now = CaptureMonitor.known.filter { r in r.bundleIDs.contains(where: ids.contains) }
        let launched = now.filter { !running.contains($0) }
        running = now
        onChange?(now, launched)
    }

    static func isVerified(_ r: Recorder) -> Bool { Settings.shared.verifiedRecorders.contains(r.name) }

    /// Badge text for the status bar, and whether it is a warning.
    func badge() -> (String, Bool) {
        if running.isEmpty { return ("● Hidden from capture — no recorder detected", false) }
        let unverified = running.filter { !CaptureMonitor.isVerified($0) }
        var parts: [String] = []
        let v = running.filter(CaptureMonitor.isVerified).map(\.name)
        if !v.isEmpty { parts.append("verified: " + v.joined(separator: ", ")) }
        if !unverified.isEmpty { parts.append("NOT verified: " + unverified.map(\.name).joined(separator: ", ")) }
        return ((unverified.isEmpty ? "● " : "⚠︎ ") + "Recorders open — " + parts.joined(separator: " / "), !unverified.isEmpty)
    }
}
