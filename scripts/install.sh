#!/bin/bash
# One-line installer for NotchAll
#   curl -fsSL https://raw.githubusercontent.com/niruvai/notchall/main/scripts/install.sh | bash
set -euo pipefail
URL="https://github.com/niruvai/notchall/releases/latest/download/NotchAll.zip"
TMP="$(mktemp -d)"
echo "⬇️  Downloading NotchAll…"
curl -fsSL "$URL" -o "$TMP/NotchAll.zip"
ditto -x -k "$TMP/NotchAll.zip" "$TMP"
pkill -x NotchAll 2>/dev/null || true
rm -rf "/Applications/NotchAll.app"
ditto "$TMP/NotchAll.app" "/Applications/NotchAll.app"
xattr -dr com.apple.quarantine "/Applications/NotchAll.app" 2>/dev/null || true
rm -rf "$TMP"
open "/Applications/NotchAll.app"
echo "✅ NotchAll installed — move your mouse to the notch!"
