#!/bin/bash
# Captures HotkeyAI's own windows and composes 2880x1800 App Store screenshots
# into AppStore/screenshots/. Uses a temporary unsandboxed copy of the app so the
# raw captures can be written outside the app container; the store build is unchanged.
#
# The copy gets a bundle ID of its own and is deleted when the script ends. Under
# HotkeyAI's ID macOS takes it for the installed app: "Open at Login" starts the copy
# after the next restart (unsandboxed, so without the user's settings: the welcome
# window again), and the Accessibility and Keychain entries move to its signature.
set -euo pipefail
cd "$(dirname "$0")/.."

APP_ID="com.nauroman.HotkeyAI"
RAW="$PWD/build/screenshots-raw"
COPY="$PWD/build/screenshot-app/HotkeyAI.app"
LSREGISTER=/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister

remove_copy() {
  "$LSREGISTER" -u "$COPY" >/dev/null 2>&1 || true
  rm -rf "$(dirname "$COPY")"
  # Its settings too, so every run starts from the defaults.
  defaults delete "$APP_ID.screenshots" >/dev/null 2>&1 || true
}

# The installed app is quit for the run and opened again at the end.
INSTALLED=""
finish() {
  remove_copy
  if [ -n "$INSTALLED" ]; then open "$INSTALLED" || true; fi
}

scripts/build-app.sh release >/dev/null
remove_copy
rm -rf "$RAW" && mkdir -p "$RAW" "$(dirname "$COPY")"
trap finish EXIT
cp -R build/HotkeyAI.app "$COPY"
/usr/libexec/PlistBuddy -c "Set :CFBundleIdentifier $APP_ID.screenshots" "$COPY/Contents/Info.plist"
codesign --force --sign - "$COPY" >/dev/null 2>&1

PID="$(pgrep -x HotkeyAI | head -1 || true)"
if [ -n "$PID" ]; then
  EXE="$(ps -o comm= -p "$PID")"
  INSTALLED="${EXE%/Contents/MacOS/*}"
fi
osascript -e "tell application id \"$APP_ID\" to quit" >/dev/null 2>&1 || true
sleep 1
"$COPY/Contents/MacOS/HotkeyAI" -HKScreenshots YES -HKScreenshotDir "$RAW" >/dev/null 2>&1

swiftc -O scripts/screenshots/main.swift Sources/HotkeyAI/IconArt.swift -o build/compose-screenshots
mkdir -p AppStore/screenshots
build/compose-screenshots "$RAW" AppStore/screenshots
echo "Done: AppStore/screenshots"
