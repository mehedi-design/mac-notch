#!/bin/bash
# Build NotchAll.app (universal: Apple Silicon + Intel)
# Usage: ./scripts/build.sh [version] [--install]
set -euo pipefail
cd "$(dirname "$0")/.."

VERSION="${1:-}"
INSTALL=false
for a in "$@"; do [ "$a" = "--install" ] && INSTALL=true; done
[ "$VERSION" = "--install" ] && VERSION=""

APP="NotchAll.app"

# Signing: releases are signed with NotchAll's own permanent certificate, so macOS
# keeps permissions (Accessibility, Automation…) across updates. Without it
# (local builds), the app is ad-hoc signed.
SIGN_ID="${SIGN_IDENTITY:--}"
echo "🔏 Signing identity: $([ "$SIGN_ID" = "-" ] && echo "ad-hoc" || echo "$SIGN_ID")"
OUT="build/$APP"
rm -rf build dist && mkdir -p "$OUT/Contents/MacOS" "$OUT/Contents/Resources" dist

echo "⏳ Compiling…"
BINS=()
for arch in arm64 x86_64; do
  if swiftc -O -target "$arch-apple-macos14.0" Sources/*.swift -o "build/NotchAll-$arch" 2> "build/err-$arch.log"; then
    BINS+=("build/NotchAll-$arch")
  else
    echo "⚠️  $arch build failed:"; cat "build/err-$arch.log"
  fi
done
[ ${#BINS[@]} -gt 0 ] || { echo "❌ Build failed"; exit 1; }
lipo -create "${BINS[@]}" -output "$OUT/Contents/MacOS/NotchAll"

cp Resources/Info.plist "$OUT/Contents/Info.plist"
cp Resources/AppIcon.icns "$OUT/Contents/Resources/AppIcon.icns"
if [ -n "$VERSION" ]; then
  /usr/libexec/PlistBuddy -c "Set :CFBundleShortVersionString $VERSION" "$OUT/Contents/Info.plist"
  /usr/libexec/PlistBuddy -c "Set :CFBundleVersion $VERSION" "$OUT/Contents/Info.plist"
fi

codesign --force --deep -s "$SIGN_ID" "$OUT"
codesign -dr - "$OUT" 2>&1 | grep designated || true
ditto -c -k --keepParent "$OUT" dist/NotchAll.zip
echo "✅ Built $(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$OUT/Contents/Info.plist") → dist/NotchAll.zip"

if $INSTALL; then
  pkill -x NotchAll || true
  sleep 1
  rm -rf "/Applications/$APP"
  ditto "$OUT" "/Applications/$APP"
  open "/Applications/$APP"
  echo "✅ Installed to /Applications"
fi
