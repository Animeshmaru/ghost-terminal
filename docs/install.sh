#!/bin/bash
# Ghost installer: downloads the latest release from GitHub, checks its SHA-256, and puts
# Ghost.app in ~/Applications. Usage:
#   curl -fsSL https://Animeshmaru.github.io/ghost-terminal/install.sh | bash
# Read it first if you like. It never asks for your password and installs nothing else.
set -euo pipefail

REPO="${GHOST_REPO:-Animeshmaru/ghost-terminal}"
BASE="${GHOST_BASE_URL:-https://github.com/$REPO/releases/latest/download}"
DEST="${GHOST_INSTALL_DIR:-$HOME/Applications}"
APP="$DEST/Ghost.app"

say()  { printf '\033[38;5;183m▸\033[0m %s\n' "$*"; }
fail() { printf '\033[31m✗ %s\033[0m\n' "$*" >&2; exit 1; }

[ "$(uname -s)" = "Darwin" ] || fail "Ghost runs on macOS only."
major="$(sw_vers -productVersion | cut -d. -f1)"
[ "$major" -ge 14 ] || fail "Ghost needs macOS 14 (Sonoma) or later. This Mac has $(sw_vers -productVersion)."

if [ -d "$APP" ] && pgrep -x GhostTerminal >/dev/null 2>&1; then
    printf 'Ghost is running. Quit it to update? Sessions inside it will end. [y/N] '
    answer=""
    read -r answer </dev/tty || true
    case "$answer" in
        y|Y|yes|YES) pkill -x GhostTerminal || true; sleep 1 ;;
        *) fail "Quit Ghost (⌘Q in its window) and run the installer again." ;;
    esac
fi

tmp="$(mktemp -d -t ghost-install)"
trap 'rm -rf "$tmp"' EXIT

say "Downloading Ghost…"
curl -fsSL "$BASE/Ghost.zip" -o "$tmp/Ghost.zip" || fail "Download failed. Check your connection, or download from the website."
curl -fsSL "$BASE/Ghost.zip.sha256" -o "$tmp/Ghost.zip.sha256" || fail "Couldn't download the checksum."

say "Checking the download…"
expected="$(awk '{print $1}' "$tmp/Ghost.zip.sha256")"
actual="$(shasum -a 256 "$tmp/Ghost.zip" | awk '{print $1}')"
[ -n "$expected" ] && [ "$expected" = "$actual" ] || fail "Checksum mismatch: the file may be damaged or altered. Nothing was installed."

ditto -x -k "$tmp/Ghost.zip" "$tmp/unzipped"
[ -d "$tmp/unzipped/Ghost.app" ] || fail "The download didn't contain Ghost.app."

say "Installing to $APP…"
mkdir -p "$DEST"
if [ -d "$APP" ]; then mv "$APP" "$tmp/old-Ghost.app"; fi
ditto "$tmp/unzipped/Ghost.app" "$APP"
xattr -dr com.apple.quarantine "$APP" 2>/dev/null || true

say "Done. Ghost is in $DEST (find it in Spotlight as \"Ghost\")."
if [ -z "${GHOST_NO_OPEN:-}" ]; then
    open "$APP"
    say "Opening Ghost. Press ⌃⌥⌘O any time to show or hide it."
fi
