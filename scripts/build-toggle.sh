#!/bin/zsh
# Builds "Spindle Toggle.app" into build/. Usage: scripts/build-toggle.sh
# build-app.sh runs this too.
set -euo pipefail
cd "${0:A:h}/.."

APP="build/Spindle Toggle.app"
ID=io.github.aarav360.SpindleToggle
mkdir -p build/.toggle
# AppleScript can only compile this if it can find both apps. Without them (say, music in the
# browser and no Kaset) skip the toggle rather than fail the whole build. macOS can also miss a
# Spindle.app built a moment ago, so a toggle from an earlier build stays until a new one compiles:
# it finds the apps by their IDs, so it still works.
if ! osacompile -o "build/.toggle/Spindle Toggle.app" App/Toggle.applescript 2>/dev/null; then
  rm -rf build/.toggle
  if [[ -d "$APP" ]]; then
    echo "Kept the Spindle Toggle from an earlier build"
  else
    echo "Skipped Spindle Toggle: it needs Kaset and a built Spindle.app. If you have both, run scripts/build-toggle.sh"
  fi
  exit 0
fi
rm -rf "$APP"
mv "build/.toggle/Spindle Toggle.app" "$APP"
rmdir build/.toggle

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
