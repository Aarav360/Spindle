#!/bin/zsh
# Builds "Spindle Toggle.app" into build/. Usage: scripts/build-toggle.sh
# build-app.sh runs this too.
set -euo pipefail
cd "${0:A:h}/.."

APP="build/Spindle Toggle.app"
ID=io.github.aarav360.SpindleToggle
rm -rf "$APP"
mkdir -p build
# AppleScript can only compile this if it can find both apps. Without them (say, music in the
# browser and no Kaset) skip the toggle rather than fail the whole build.
if ! osacompile -o "$APP" App/Toggle.applescript 2>/dev/null; then
  rm -rf "$APP"
  echo "Skipped Spindle Toggle: it needs Kaset and a built Spindle.app"
  exit 0
fi

PLIST="$APP/Contents/Info.plist"
# Spindle's own icon, so launchers show it. Recent macOS gives an applet an icon in
# Assets.car, which would win over applet.icns, so take that out.
cp App/AppIcon.icns "$APP/Contents/Resources/applet.icns"
rm -f "$APP/Contents/Resources/Assets.car"
plutil -remove CFBundleIconName "$PLIST" 2>/dev/null || true
plutil -replace CFBundleIdentifier -string "$ID" "$PLIST"
plutil -replace LSUIElement -bool true "$PLIST"   # no Dock icon
plutil -replace NSAppleEventsUsageDescription -string "Spindle Toggle quits Spindle and Kaset." "$PLIST"

# Signed the same way as Spindle.app (see build-app.sh).
IDENTITY="$(security find-identity -v -p codesigning 2>/dev/null | awk -F'"' '/Apple Development/ {print $2; exit}')"
codesign --force --sign "${IDENTITY:--}" "$APP"
if [[ -z "$IDENTITY" ]]; then
  tccutil reset AppleEvents "$ID" >/dev/null 2>&1 || true
fi
echo "Built $APP"
