#!/bin/zsh
# Builds Turntable.app into build/. Usage: scripts/build-app.sh [--run]
#
# Signing: uses an "Apple Development" certificate if this Mac has one (add your
# Apple ID in Xcode > Settings > Accounts to get one for free). Otherwise it signs
# ad hoc, which works but makes macOS ask again for permission to control Kaset
# after every rebuild, because the app's signature changes each time.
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
fi
echo "Built $APP"

if [[ "${1:-}" == "--run" ]]; then
  pkill -x Turntable 2>/dev/null || true
  open "$APP"
fi
