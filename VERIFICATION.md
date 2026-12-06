# Verification — macOS 26.6.1 (25G76), Apple Silicon, 2026-12-06

Ghost window: `sharingType = .none` (rawValue 0). Test setup: `GhostTerminal --marker` shows the Ghost window with a magenta/cyan band and an unprotected yellow/blue "control" window next to it.

## Manual results (observed by the user)
| Recorder / share | Mode | Visible to me | Visible in share | Visible in recording | Listed in picker |
|---|---|---|---|---|---|
| Meeting screen share (app not recorded) | full screen | yes | **no ✅** (control window was visible) | **no ✅** | not checked |
| macOS screenshot | screen area | yes | — | **no ✅** (window absent from the image) | — |
| Zoom | full screen / window | | | | |
| Microsoft Teams | full screen / window | | | | |
| Google Meet (Chrome) | full screen / window | | | | |
| QuickTime screen recording | full screen | | | | |
| OBS (macOS Screen Capture source) | display / window | | | | |
| Loom | full screen / window | | | | |

## Other surfaces (checked with CGWindowList metadata)
- Main Ghost window: on screen at layer 3 (floating), `kCGWindowSharingState = 0` (none) ✅
- Menu-bar status item: not owned by Ghost's process on macOS 26 (Control Center draws it), so its `sharingType` can't be set and it is **capturable**. That's why the icon is off by default.

## Automated results (`ghost-capture-test`)
Not run yet. The first run on 2026-12-06 got no images because Screen Recording permission had not been granted to the process running the test. Every method returned "permission declined" or an empty image, so that run proves nothing either way.
Re-run after granting the permission:

```
.build/release/ghost-capture-test --out capture-out
```
