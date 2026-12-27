#!/bin/zsh
# Builds Turntable.app into build/. Usage: scripts/build-app.sh [--run]
#
# Signing: uses an "Apple Development" certificate if this Mac has one (add your
# Apple ID in Xcode > Settings > Accounts to get one for free). Otherwise it signs
# ad hoc. The app still works, but its signature changes with every build, so the
# permission to control your music app no longer counts. Left alone, macOS sometimes
# asks again and sometimes refuses without asking. So after an ad hoc build this
# script clears that permission, and macOS asks again the next time Turntable reads a
# music app. A script can clear the permission but can't grant it: click Allow.
set -euo pipefail
cd "${0:A:h}/.."

swift build -c release --arch arm64
BIN="$(swift build -c release --arch arm64 --show-bin-path)/Turntable"

APP=build/Turntable.app
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/Turntable"
cp App/Info.plist "$APP/Contents/Info.plist"
cp App/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"   # drawn by art/icon/make_icon.swift
# Rendered scenes (from art/scene/build_scene.py --export). Without them the app falls
# back to the drawn placeholder turntable.
if [[ -d App/Scenes ]]; then
  cp -R App/Scenes "$APP/Contents/Resources/Scenes"
fi
# The browser extension; the app copies it to Application Support for Chrome to load.
cp -R Extension "$APP/Contents/Resources/Extension"

IDENTITY="$(security find-identity -v -p codesigning 2>/dev/null | awk -F'"' '/Apple Development/ {print $2; exit}')"
if [[ -n "$IDENTITY" ]]; then
  codesign --force --sign "$IDENTITY" "$APP"
  echo "Signed with: $IDENTITY"
else
  codesign --force --sign - "$APP"
  echo "Signed ad hoc (no Apple Development certificate found)"
  # Clear the permission the last build was given (for every music app), so macOS asks
  # again instead of refusing without asking. It fails harmlessly on a Mac that has
  # never run Turntable.
  BUNDLE_ID="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' App/Info.plist)"
  if tccutil reset AppleEvents "$BUNDLE_ID" >/dev/null 2>&1; then
    echo "Cleared the permission to control music apps: click Allow when macOS asks"
  fi
fi
echo "Built $APP"

scripts/build-toggle.sh

if [[ "${1:-}" == "--run" ]]; then
  pkill -x Turntable 2>/dev/null || true
  open "$APP"
fi
