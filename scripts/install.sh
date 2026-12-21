#!/bin/bash
# One-line installer for NotchAll
#   curl -fsSL https://raw.githubusercontent.com/mehedi-design/mac-notch/main/scripts/install.sh | bash
set -euo pipefail
URL="https://github.com/mehedi-design/mac-notch/releases/latest/download/NotchAll.zip"
# Release signing certificate (SHA-1 of the cert in the SIGNING_P12 secret). Update if it changes.
REQ='identifier "com.nirobislam.notchall" and certificate leaf = H"417ea9a7580db07d6c9794d4e3f3f6f3444865f6"'
TMP="$(mktemp -d)"
echo "⬇️  Downloading NotchAll…"
curl -fsSL "$URL" -o "$TMP/NotchAll.zip"
ditto -x -k "$TMP/NotchAll.zip" "$TMP"
codesign --verify --deep --strict -R="$REQ" "$TMP/NotchAll.app" \
  || { echo "❌ Signature check failed, not installing."; rm -rf "$TMP"; exit 1; }
pkill -x NotchAll 2>/dev/null || true
rm -rf "/Applications/NotchAll.app"
ditto "$TMP/NotchAll.app" "/Applications/NotchAll.app"
xattr -dr com.apple.quarantine "/Applications/NotchAll.app" 2>/dev/null || true
rm -rf "$TMP"
open "/Applications/NotchAll.app"
echo "✅ NotchAll installed — move your mouse to the notch!"
