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

# Now playing from any app (Chrome, Safari, YouTube…): bundle the open-source
# MediaRemote Adapter (BSD-3-Clause, github.com/ungive/mediaremote-adapter).
ADAPTER_REV="9e9dcbe4f05e322a35e818c256b3e960c3a74f28"
if command -v cmake >/dev/null 2>&1; then
  echo "⏳ Building MediaRemote Adapter…"
  mkdir -p build/mra
  (cd build/mra && git init -q && git remote add origin https://github.com/ungive/mediaremote-adapter.git)
  for try in 1 2 3 4; do
    git -C build/mra fetch -q --depth 1 origin "$ADAPTER_REV" && break
    echo "   network hiccup, retrying ($try)…"; sleep $((try * 5))
  done
  git -C build/mra checkout -q FETCH_HEAD
  cmake -S build/mra -B build/mra/out -DCMAKE_BUILD_TYPE=Release >/dev/null
  cmake --build build/mra/out --config Release >/dev/null
  FW=$(find build/mra/out -maxdepth 3 -name MediaRemoteAdapter.framework -type d | head -1)
  [ -n "$FW" ] || { echo "❌ MediaRemoteAdapter.framework not found"; exit 1; }
  cp -R "$FW" "$OUT/Contents/Resources/"
  cp build/mra/bin/mediaremote-adapter.pl "$OUT/Contents/Resources/"
  cp build/mra/LICENSE "$OUT/Contents/Resources/MediaRemoteAdapter-LICENSE.txt"
  codesign --force -s "$SIGN_ID" "$OUT/Contents/Resources/MediaRemoteAdapter.framework"
else
  echo "⚠️  cmake not found (brew install cmake): building without the adapter,"
  echo "    so only Spotify and Apple Music will show in the notch."
fi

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
