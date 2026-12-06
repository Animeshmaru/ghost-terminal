# Ghost Terminal

A macOS terminal you can see but screen shares, recordings and screenshots can't capture. It's built for running a coding assistant (Claude Code, Codex, Gemini CLI and others) during meetings.
Every Ghost window is set to `NSWindow.sharingType = .none`, and that setting can't be switched back on. Results on this Mac are in [VERIFICATION.md](VERIFICATION.md), and the background is in [RESEARCH.md](RESEARCH.md).

## Install
Requires macOS 14 or later (Apple silicon or Intel). Website: https://Animeshmaru.github.io/ghost-terminal

**One command** (downloads the latest release, checks its SHA-256, installs to `~/Applications`; [read the script](docs/install.sh)):

```bash
curl -fsSL https://Animeshmaru.github.io/ghost-terminal/install.sh | bash
```

**Or download** `Ghost.dmg` from [Releases](https://github.com/Animeshmaru/ghost-terminal/releases/latest) and drag Ghost to Applications. Ghost isn't signed by Apple (it's free; Apple charges for that), so the first time you open it: click **Done** on the warning, then **System Settings › Privacy & Security › Open Anyway**.

Because of that, macOS asks again for Microphone and Speech Recognition after each update.

**Build it yourself** (Xcode / Swift 5.9+):

```bash
make install      # builds Ghost.app and copies it to ~/Applications
make release      # universal, ad-hoc signed dist/Ghost.zip + Ghost.dmg + .sha256 files
```

### Publishing a new version
1. Bump `CFBundleShortVersionString` and `CFBundleVersion` in `Resources/Info.plist`.
2. `make release`
3. `gh release create vX.Y.Z dist/Ghost.zip dist/Ghost.zip.sha256 dist/Ghost.dmg dist/Ghost.dmg.sha256 --title "Ghost X.Y.Z" --notes "…"`

The website is `docs/` on GitHub Pages; `install.sh` and the Download button always fetch the latest release.

## Open

Open **Ghost** from Spotlight (⌘Space → "Ghost"), Launchpad or `~/Applications`. To start it automatically, use ⋯ › Open at Login.
Ghost has no Dock icon and doesn't appear in ⌘Tab. That's on purpose: the Dock is visible in screen shares. Bring it up with ⌃⌥⌘O.

## Hotkeys (global, changeable in Preferences)
| Hotkey | Action |
|---|---|
| ⌃⌥⌘O | Show / hide Ghost (focus returns to the app you were in) |
| ⌃⌥⌘P | Panic hide: every Ghost window disappears and voice stops. Shells keep running. |
| ⌃⌥⌘, | Click-through on/off: the window ignores the mouse so you can click what's behind it |
| ⌃⌥⌘. | Voice: press to start listening, press again to stop. Words appear as you speak. |
| ⌃⌥⌘Space | Quick prompt bar: a one-line box that sends to Claude without opening Ghost. Enter sends; Esc closes. |

Text editing (works in Claude and the shell): ⌘⌫ delete to line start · ⌥⌫ delete word · ⌘← / ⌘→ line start / end · ⌥← / ⌥→ word left / right · ⌘A selects all text (to copy), and pressing ⌫ right after clears the line you're typing. Scrolling inside Claude is passed to Claude.

Inside the window: ⌘T new tab · ⌘W close tab · ⌘1–9 / ⌘⇧[ ⌘⇧] switch tabs · ⌘+ / ⌘− font size · ⌘, preferences · ⌘H hide · ⌘C / ⌘V copy / paste.

## Features
- **First-run setup:** a short three-step window (welcome, choose your assistant, ready). Reopen it any time from ⋯ › Choose Assistant… or Preferences.
  - Choose your default assistant: Claude Code (`claude`), Codex CLI (`codex`), Gemini CLI (`gemini`), Cursor Agent (`cursor-agent`) or a plain shell. Ghost checks your login shell and shows each as **Ready**, **Sign-in needed**, **Installed** (sign-in can't be checked) or **Not installed**. Pick a model inside the tool itself (e.g. `/model` in Claude Code).
  - The last page shows your global shortcuts; click one and press a new combination to change it.
  - Closing the setup window saves nothing; Ghost shows setup again the next time you open it.
  - **Not installed:** the setup shows the official install command (Copy, Install Guide, Check Again). If you continue anyway, your first tab has the install command typed in for you to check and run with Return. Ghost never runs an installer by itself.
  - **Not signed in:** each tool runs its own sign-in the first time it starts; Ghost tells you what to expect. Ghost never sees your password or keys (it only checks whether a key variable is set, never its value).
  - **Tool missing later** (uninstalled, PATH changed): the tab prints how to install it instead of "command not found", and leaves you in a shell. If the tool exits with an error, the tab tells you how to start it again.
- **Opens your assistant for you:** every new tab opens in the start folder (default `~/Desktop/Projects`) and runs the assistant you chose. When it exits you're left in a normal shell. ⋯ › New Plain Shell Tab opens a tab without it.
- Tabs, each with its own login shell (`$SHELL -l`, xterm-256color, truecolor). Sessions keep running while Ghost is hidden.
- Always on top (default on), opacity 20–100%, click-through.
- Themes, font and size. Window position and settings are remembered.
- **Voice mode** (on by default; permissions are requested when Ghost starts): uses Apple's speech recognition, on-device when available, and switches to online recognition if on-device fails. Errors appear in a small capsule at the bottom of the window, and voice events (never the spoken text) are logged to `~/Library/Logs/GhostTerminal.log`. Text is pasted into the active tab. Choose whether Enter is pressed automatically ("Press Enter After Voice Text", off by default, so you can read before sending).
- **Capture safety shield** (header): green when no untested recorder is open, orange when one is. Click it to see which apps are open and tick the ones you have checked. "Auto-hide when an unverified recorder starts" panic-hides Ghost when Zoom, OBS, Loom, QuickTime, Webex, CleanShot or the macOS screenshot tool opens and isn't ticked.
- **Share-safe guide** and **Move to Display** for sharing one window or keeping Ghost on an unshared monitor.
- Never posts notifications, so terminal text can't leak through Notification Center banners.

- **Voice commands:** end with "send it" (or "send message") to press Enter, or "scratch that" (or "clear that") to erase what you just dictated.
- **Quick prompt bar** (⌃⌥⌘Space): a hidden-from-capture glass box that doesn't take focus from the app you're presenting. Voice dictates into it while it's open.
- **"Claude is done" signal:** when a tab has been busy and goes quiet, its tab gets a dot and the ghost mark in the header pulses until you look at it. A terminal bell does the same, silently.

## Design
Ghost is a translucent glass panel, not a terminal skin. The window is a slim header (ghost mark, session tabs, five icons) above your session. There is no status bar.
Looks (⋯ › Look): **Phantom** (dark glass, default), **Smoke** (darker glass), **Mist** (light glass), **Midnight** (solid).

The 20 principles it follows:
1. **Clarity:** one job per control, plain labels.
2. **Minimalism:** only the session and five icons are visible. No status bar, no hints.
3. **Visual hierarchy:** the session gets almost all the space, and the header stays quiet.
4. **Consistency:** one icon set (SF Symbols), one corner radius, one accent colour.
5. **Feedback:** every button reacts on hover and click. Voice shows a live capsule while it listens.
6. **Visibility of state:** filled icons mean "on" (pin, mic). The shield turns orange when an unverified recorder is open.
7. **Affordance:** tabs are capsules you can click, and × appears where you can close one.
8. **Progressive disclosure:** rarely used options live in ⋯ and Preferences.
9. **Recognition over recall:** every tooltip names its keyboard shortcut.
10. **Error prevention:** Panic hide, auto-hide for untested recorders, and voice off unless you press the hotkey.
11. **Error recovery:** voice problems appear in plain words and fade away.
12. **Fitts's law:** 28-pt hit targets, with the most-used actions at the header edges.
13. **8-pt spacing grid** for all padding and gaps.
14. **Contrast and legibility:** text colours are tuned per look for glass backgrounds.
15. **Colour restraint:** one accent per look. Red means recording or listening, orange means warning.
16. **Gestalt grouping:** sessions on the left, controls on the right.
17. **Motion with purpose:** a short fade for the voice capsule and a pulse only while listening.
18. **Accessibility:** every icon has an accessibility label, and the font size is adjustable (⌘+ / ⌘−).
19. **User control:** looks, opacity, always-on-top, start folder and command, and hotkeys are all yours to change.
20. **Privacy by default:** hidden from capture, no notifications, and voice text is never logged.

## Permissions
- Terminal itself: none.
- Voice mode: Microphone + Speech Recognition, asked once when Ghost starts. macOS never lets an app grant these to itself.
- Start folder: macOS asks once if it's inside Desktop, Documents or Downloads.
- `make app` signs with your first Apple Development certificate, so these answers survive rebuilds. `make app SIGN_ID=-` signs ad-hoc instead, and macOS will ask again after each build.
- `ghost-capture-test` only: Screen Recording, for whichever app runs it.

## Verifying on your Mac
```bash
open -n build.noindex/Ghost.app --args --marker      # Ghost shows a magenta/cyan band + a capturable yellow/blue control window
swift run -c release ghost-capture-test --out capture-out
```
Then share your screen in each meeting app and check the band is missing while the control window is visible.

## Known limitations
- **Not every recorder is verified.** On macOS 15+ there are reports that apps using ScreenCaptureKit capture these windows anyway. On this Mac (macOS 26.6.1) a meeting share, a recording and a screenshot all left Ghost out. Check each app you use and tick it under Capture Safety.
- **Menu-bar icon and menus are visible in captures.** macOS draws them, not Ghost. The icon is off by default, and the ⋯ menu is also drawn by macOS, so use hotkeys during a full-screen share.
- **The recorder shield is a heuristic.** macOS has no public API for "capture is active". Ghost detects running recorder apps, not active sharing. Browsers, Teams and Slack are listed but never trigger auto-hide, because they're usually open all day.
- **Voice is heard by the meeting.** The meeting app hears your microphone too, so mute in the meeting before dictating.
- A phone camera or anyone looking at your screen will still see it.
- Windows port (`SetWindowDisplayAffinity(WDA_EXCLUDEFROMCAPTURE)`) is not built yet.
