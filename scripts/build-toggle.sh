#!/bin/zsh
# Builds "Turntable Toggle.app" into build/. Usage: scripts/build-toggle.sh
# build-app.sh runs this too.
set -euo pipefail
cd "${0:A:h}/.."

APP="build/Turntable Toggle.app"
ID=local.vinylformac.TurntableToggle
rm -rf "$APP"
mkdir -p build
# AppleScript can only compile this if it can find both apps. Without them (say, music in the
# browser and no Kaset) skip the toggle rather than fail the whole build.
if ! osacompile -o "$APP" App/Toggle.applescript 2>/dev/null; then
  rm -rf "$APP"
  echo "Skipped Turntable Toggle: it needs Kaset and a built Turntable.app"
  exit 0
fi

PLIST="$APP/Contents/Info.plist"
plutil -replace CFBundleIdentifier -string "$ID" "$PLIST"
plutil -replace LSUIElement -bool true "$PLIST"   # no Dock icon
plutil -replace NSAppleEventsUsageDescription -string "Turntable Toggle quits Turntable and Kaset." "$PLIST"

# Signed the same way as Turntable.app (see build-app.sh).
IDENTITY="$(security find-identity -v -p codesigning 2>/dev/null | awk -F'"' '/Apple Development/ {print $2; exit}')"
codesign --force --sign "${IDENTITY:--}" "$APP"
if [[ -z "$IDENTITY" ]]; then
  tccutil reset AppleEvents "$ID" >/dev/null 2>&1 || true
fi
echo "Built $APP"
