# Capture-exclusion research (macOS 26.6.1, Darwin 25)

## The one public switch
`NSWindow.sharingType = .none` asks the WindowServer to leave a window out of other processes' captures. There is no other public per-window exclusion API on macOS. Ghost Terminal sets it on every window and pins it (`GhostWindow` overrides the setter).

## What is reported per capture path (to be confirmed by `ghost-capture-test`)
| Path | Used by | Reported behaviour with `sharingType = .none` |
|---|---|---|
| `CGWindowListCreateImage`, `CGDisplayCreateImage`, `CGDisplayStream` (CoreGraphics) | old recorders, `screencapture` before macOS 14 | Honoured: window omitted. These APIs are deprecated (unavailable to Swift from macOS 15 SDK) but still ship. |
| ScreenCaptureKit (`SCStream`, `SCScreenshotManager`, `SCContentSharingPicker`) | Zoom, Teams, Chrome/Meet, OBS, QuickTime, Cmd+Shift+5, Loom, CleanShot on current macOS | **Widely reported as ignored since macOS 15**: the composited display is captured with the window in it (Apple Developer Forums ScreenCaptureKit tag; tauri-apps/tauri#14200; Electron `setContentProtection` notes). |
| `AVCaptureScreenInput` | legacy apps | Deprecated; on recent macOS it is backed by the same system capture service. |

## Mitigations considered (public API only)
- **Recorder-side exclusion** (`SCContentFilter(display:excludingApplications:…)`) is chosen by the recording app, not by us. Not something Ghost can control.
- **Window level / `NSPanel` / non-activating windows**: change stacking, not capture. Not expected to help; tested where cheap.
- **Single-window or single-app sharing** in Zoom/Meet/Teams: the share only contains the chosen window, so Ghost is never in it. This is the dependable option and Ghost will guide you to it.
- **Separate, unshared display**: share display 1, keep Ghost on display 2.
- **Leak warning + auto-hide**: when a recorder that is known to capture Ghost starts, show a badge or hide Ghost.
- Not used: private CGS/SkyLight calls, injecting into other apps, disabling SIP.
