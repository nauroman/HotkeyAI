#!/bin/bash
# Builds build/HotkeyAI.app with only the Command Line Tools (no Xcode needed).
# Usage: scripts/build-app.sh [debug|release]
#
#   UNIVERSAL=1                  arm64 + x86_64 (needs Xcode: SwiftPM builds several architectures with it)
#   VERSION=1.1 BUILD=5          instead of CFBundleShortVersionString and CFBundleVersion of Resources/Info.plist
#   FEED_URL=… UPDATE_KEY=…      a build that updates itself (scripts/build-installer.sh sets them)
#   NOTARY_PROFILE=…             also notarize and staple (Developer ID only)
#   BUNDLE_ID=…                  another bundle ID, for a test copy that mustn't pass for the installed app
#
# Signing: SIGN_IDENTITY if set; otherwise the local "HotkeyAI Local Signing" certificate
# (create it once with scripts/make-signing-cert.sh); otherwise an ad-hoc signature.
#
# Sparkle, which updates the app downloaded from the website (Sources/HotkeyAI/Updater.swift), goes into every build
# of this script, but only a build with FEED_URL reads the list of versions: a build for this Mac never updates
# itself, so a build of a branch is never replaced by the published version. The Mac App Store build is made by
# Xcode from HotkeyAI.xcodeproj (scripts/appstore-upload.sh) and has no Sparkle.
set -euo pipefail
cd "$(dirname "$0")/.."

CONFIG="${1:-release}"
APP="build/HotkeyAI.app"
COMMIT="$(git rev-parse HEAD 2>/dev/null || echo unknown)"

if [[ -n "${FEED_URL:-}" && -z "${UPDATE_KEY:-}" ]]; then
  echo "FEED_URL needs UPDATE_KEY, the public key of the updates." >&2
  exit 1
fi

SWIFT=(swift build -c "$CONFIG")
if [[ "${UNIVERSAL:-0}" == "1" ]]; then SWIFT+=(--arch arm64 --arch x86_64); fi
"${SWIFT[@]}"
BIN_DIR="$("${SWIFT[@]}" --show-bin-path)"

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources/licenses" "$APP/Contents/Frameworks"
cp "$BIN_DIR/HotkeyAI" "$APP/Contents/MacOS/HotkeyAI"
install_name_tool -add_rpath @executable_path/../Frameworks "$APP/Contents/MacOS/HotkeyAI"
if [[ "$CONFIG" == release ]]; then
  # The debug map (source folders, object files under the build folder) lives in the symbol table, not in the code.
  strip -S "$APP/Contents/MacOS/HotkeyAI"
fi

# Sparkle goes into Frameworks, where the app looks for it. HotkeyAI is sandboxed, so Sparkle's installer runs as
# its XPC service (Installer.xpc). The downloader service is for sandboxed apps without network access: HotkeyAI has
# it (network.client), so Sparkle downloads in the app and that service is left out.
SPARKLE="$APP/Contents/Frameworks/Sparkle.framework"
ditto "$BIN_DIR/Sparkle.framework" "$SPARKLE"
rm -rf "$SPARKLE/Versions/B/XPCServices/Downloader.xpc"

PLIST=(/usr/libexec/PlistBuddy "$APP/Contents/Info.plist")
cp Resources/Info.plist "$APP/Contents/Info.plist"
if [[ -n "${VERSION:-}" ]]; then "${PLIST[@]}" -c "Set :CFBundleShortVersionString $VERSION"; fi
if [[ -n "${BUILD:-}" ]]; then "${PLIST[@]}" -c "Set :CFBundleVersion $BUILD"; fi
if [[ -n "${BUNDLE_ID:-}" ]]; then "${PLIST[@]}" -c "Set :CFBundleIdentifier $BUNDLE_ID"; fi
"${PLIST[@]}" -c "Add :HotkeyAICommit string $COMMIT"
BUNDLE_ID="$("${PLIST[@]}" -c 'Print :CFBundleIdentifier')"

# Updates: only the download's build reads the list of versions, once a day without asking first, and installs
# them by itself. An update must carry the update key's signature, checked before the zip is even unpacked
# (SUVerifyUpdateBeforeExtraction), and so must the list of versions (SURequireSignedFeed; build-installer.sh signs
# it): without them Sparkle takes an update signed by the key OR by any certificate of the team, and an unsigned
# list (Ambitype's audit F37).
ENTITLEMENTS="$(mktemp -d)/HotkeyAI.entitlements"
cp Resources/HotkeyAI.entitlements "$ENTITLEMENTS"
if [[ -n "${FEED_URL:-}" ]]; then
  "${PLIST[@]}" -c "Add :SUFeedURL string $FEED_URL" -c "Add :SUPublicEDKey string $UPDATE_KEY" \
    -c "Add :SUEnableAutomaticChecks bool true" -c "Add :SUAutomaticallyUpdate bool true" \
    -c "Add :SUScheduledCheckInterval integer 86400" \
    -c "Add :SUVerifyUpdateBeforeExtraction bool true" -c "Add :SURequireSignedFeed bool true" \
    -c "Add :SUEnableInstallerLauncherService bool true"
  # The sandboxed app talks to Sparkle's installer through these two services (Sparkle's "Sandboxing" guide).
  E=(/usr/libexec/PlistBuddy "$ENTITLEMENTS")
  "${E[@]}" -c "Add :com.apple.security.temporary-exception.mach-lookup.global-name array" \
    -c "Add :com.apple.security.temporary-exception.mach-lookup.global-name:0 string $BUNDLE_ID-spks" \
    -c "Add :com.apple.security.temporary-exception.mach-lookup.global-name:1 string $BUNDLE_ID-spki"
fi

cp Resources/AppIcon.icns Resources/PrivacyInfo.xcprivacy "$APP/Contents/Resources/"

# Sparkle's license, with the BSD notices of the code it bundles: its MIT license asks for it in every copy. The copy
# in Resources/licenses is of the pinned version; a new Sparkle with another license must replace it.
SPARKLE_LICENSE=.build/artifacts/sparkle/Sparkle/LICENSE
if ! cmp -s "$SPARKLE_LICENSE" Resources/licenses/Sparkle-LICENSE.txt; then
  echo "Sparkle's license ($SPARKLE_LICENSE) differs from Resources/licenses/Sparkle-LICENSE.txt: copy the new one there." >&2
  exit 1
fi
cp Resources/licenses/Sparkle-LICENSE.txt "$APP/Contents/Resources/licenses/"

# macOS ties permissions (Accessibility, Keychain) to the signature. A certificate keeps
# them across rebuilds; an ad-hoc signature must be re-approved after every rebuild.
if [ -z "${SIGN_IDENTITY:-}" ]; then
  # `|| true`: without the certificate grep finds nothing, and with pipefail that would end the script silently.
  SIGN_IDENTITY="$(security find-identity -p codesigning 2>/dev/null \
    | grep '"HotkeyAI Local Signing"' | head -1 | awk '{print $2}' || true)"
fi
if [ -z "$SIGN_IDENTITY" ]; then
  echo "warning: no signing certificate; using ad-hoc (run scripts/make-signing-cert.sh)" >&2
  SIGN_IDENTITY="-"
fi
if [[ -n "${NOTARY_PROFILE:-}" && "$SIGN_IDENTITY" != "Developer ID Application"* ]]; then
  echo "Notarization needs SIGN_IDENTITY=\"Developer ID Application: …\"." >&2
  exit 1
fi
# Notarization requires a secure timestamp. Without it, none: asking Apple's timestamp server fails offline.
SIGN=(codesign --force --sign "$SIGN_IDENTITY" --options runtime)
if [[ -n "${NOTARY_PROFILE:-}" ]]; then SIGN+=(--timestamp); else SIGN+=(--timestamp=none); fi
# A Developer ID build takes the designated requirement Xcode gives its builds: the Mac App Store's signature or the
# team's Developer ID. macOS keeps Accessibility and the keychain items' access with the requirement of the copy that
# got them, so the first releases' disk images (Xcode, Developer ID), the package and the App Store version all pass
# for one another.
REQUIREMENT=()
if [[ "$SIGN_IDENTITY" == "Developer ID Application"* ]]; then
  TEAM="$(security find-certificate -c "$SIGN_IDENTITY" -p 2>/dev/null | openssl x509 -noout -subject 2>/dev/null \
    | grep -oE 'OU ?= ?[A-Z0-9]{10}' | grep -oE '[A-Z0-9]{10}$' | head -1 || true)"
  if [[ -z "$TEAM" ]]; then echo "Could not read the team ID of \"$SIGN_IDENTITY\"." >&2; exit 1; fi
  REQUIREMENT=(-r="designated => anchor apple generic and identifier \"$BUNDLE_ID\" and (certificate leaf[field.1.2.840.113635.100.6.1.9] or certificate 1[field.1.2.840.113635.100.6.2.6] and certificate leaf[field.1.2.840.113635.100.6.1.13] and certificate leaf[subject.OU] = \"$TEAM\")")
fi
# Sparkle's parts first, from the inside out: the app's signature seals them as they are.
"${SIGN[@]}" "$SPARKLE/Versions/B/XPCServices/Installer.xpc"
"${SIGN[@]}" "$SPARKLE/Versions/B/Autoupdate" "$SPARKLE/Versions/B/Updater.app"
"${SIGN[@]}" "$SPARKLE"
"${SIGN[@]}" --entitlements "$ENTITLEMENTS" ${REQUIREMENT[@]+"${REQUIREMENT[@]}"} "$APP"
rm -rf "$(dirname "$ENTITLEMENTS")"
codesign --verify --strict --deep "$APP"

if [[ -n "${NOTARY_PROFILE:-}" ]]; then
  WORK="$(mktemp -d)"
  trap 'rm -rf "$WORK"' EXIT
  ditto -c -k --keepParent "$APP" "$WORK/HotkeyAI.zip"
  echo "Notarizing the app (usually a few minutes)…"
  xcrun notarytool submit "$WORK/HotkeyAI.zip" --keychain-profile "$NOTARY_PROFILE" --wait | tee "$WORK/notary.log"
  if ! grep -q "status: Accepted" "$WORK/notary.log"; then
    echo "Notarization was not accepted. Details: xcrun notarytool log <id above> --keychain-profile $NOTARY_PROFILE" >&2
    exit 1
  fi
  xcrun stapler staple "$APP"
  # Gatekeeper's verdict, as another Mac will see the app.
  spctl --assess --type execute --verbose=2 "$APP"
fi

echo "Built $APP"
