#!/bin/bash
# Builds build/release/HotkeyAI.pkg: the Mac installer people download from the website, as Ambitype's. It installs
# HotkeyAI.app (arm64 + x86_64, signed with Developer ID) into Applications and opens it for the user at the screen.
#
#   NOTARY_PROFILE=<profile> scripts/build-installer.sh   # a release: notarized and stapled, plus the update
#   scripts/build-installer.sh                            # for this Mac only (not notarized)
#
# The version and build number are those of Resources/Info.plist, the same as the Mac App Store build's: bump
# CFBundleVersion before each release (Sparkle offers an update only for a higher one). A release is built only from a
# commit as it is in git, after the unit tests pass on it, and only with a build number above the published one.
# NOTARY_PROFILE is a notarytool keychain profile of the team (xcrun notarytool store-credentials); Ambitype's works.
#
# The app is built by scripts/build-app.sh (UNIVERSAL=1, Developer ID, FEED_URL); with NOTARY_PROFILE it is notarized
# and stapled there, then the package is notarized and stapled too. Gatekeeper on another Mac refuses a package that
# isn't. The package is signed with the "Developer ID Installer" certificate of the same team.
#
# A release also builds the update for the apps already installed (Sources/HotkeyAI/Updater.swift):
# build/release/HotkeyAI-<version>-build<build>.zip (the notarized app, signed with the update key) and
# build/release/appcast.xml, the list of versions the apps read once a day from the website. The update key's private
# half is in the login keychain of this Mac (Sparkle's generate_keys, account "hotkeyai"); without it no update can
# be signed, so keep a copy:
#   .build/artifacts/sparkle/Sparkle/bin/generate_keys --account hotkeyai -x <file>
#
# Publishing, in this order (the end of the script prints the commands):
#   1. the GitHub release, with the package AND the zip, which the list of versions points at;
#   2. the list of versions, as it is (it is signed: any change breaks it), as docs/appcast.xml, through a pull
#      request: GitHub Pages serves it once it is on main.
# The website links to releases/latest/download/HotkeyAI.pkg, so the installer keeps that name in every release.
#
# Installer texts, the background and the script that opens the app are in installer/.
set -euo pipefail
cd "$(dirname "$0")/.."
export DEVELOPER_DIR="${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}"

# Where the apps look for updates, and the public half of the update key (the private half signs the zip).
FEED_URL="https://nauroman.github.io/HotkeyAI/appcast.xml"
# Made on 2026-12-09 in the login keychain of the release Mac (generate_keys --account hotkeyai). Never change it:
# installed copies accept only updates signed with its private half.
UPDATE_KEY="FvYv5pjrIdA0j8mHfuEUGZ+fPu4SpKRwHvclRmqvq0Q="
RELEASES="https://github.com/nauroman/HotkeyAI/releases"
SPARKLE_BIN=.build/artifacts/sparkle/Sparkle/bin

OUT=build/release
PKG="$OUT/HotkeyAI.pkg"
plist() { /usr/libexec/PlistBuddy -c "Print :$1" "$2"; }
VERSION="$(plist CFBundleShortVersionString Resources/Info.plist)"
BUILD="$(plist CFBundleVersion Resources/Info.plist)"
TAG="v$VERSION-build$BUILD"
ZIP="$OUT/HotkeyAI-$VERSION-build$BUILD.zip"
COMMIT="$(git rev-parse HEAD)"

if [[ -z "$UPDATE_KEY" ]]; then
  if [[ -n "${NOTARY_PROFILE:-}" ]]; then
    echo "No update key yet: make it once (generate_keys --account hotkeyai) and put its public half in UPDATE_KEY." >&2
    exit 1
  fi
  echo "No update key yet: this package's app won't update itself." >&2
  FEED_URL=""
fi

if [[ -n "${NOTARY_PROFILE:-}" ]]; then
  if [[ -n "$(git status --porcelain)" ]]; then
    echo "The tree has uncommitted changes (git status): a release is built only from a commit." >&2
    exit 1
  fi
  # Sparkle's tools (generate_keys, sign_update) come with the package: a fresh clone has them only after this.
  swift package resolve >/dev/null
  # The private half in this keychain must be the one whose public half the apps carry.
  KEYCHAIN_KEY="$("$SPARKLE_BIN/generate_keys" --account hotkeyai -p 2>/dev/null || true)"
  if [[ "$KEYCHAIN_KEY" != "$UPDATE_KEY" ]]; then
    echo "The update key in this keychain (account hotkeyai) is not UPDATE_KEY (${KEYCHAIN_KEY:-none found})." >&2
    exit 1
  fi
  scripts/test.sh >/dev/null
  echo "Unit tests passed on $COMMIT."

  # A release comes after the published one: Sparkle offers an update only for a higher build number, so a lower one
  # would never reach anybody, and nothing would say so.
  LIVE_FILE="$(mktemp)"
  STATUS="$(curl -sSL -o "$LIVE_FILE" -w '%{http_code}' "$FEED_URL")" || { echo "Could not read $FEED_URL." >&2; exit 1; }
  if [[ "$STATUS" == 404 ]]; then
    echo "No list of versions published yet ($FEED_URL): this is the first release that updates itself."
  elif [[ "$STATUS" == 200 ]]; then
    LIVE_BUILD="$(sed -nE 's|.*<sparkle:version>([0-9]+)</sparkle:version>.*|\1|p' "$LIVE_FILE" | sort -n | tail -1)"
    if [[ -z "$LIVE_BUILD" ]]; then echo "No build number found in $FEED_URL." >&2; exit 1; fi
    if (( BUILD <= LIVE_BUILD )); then
      echo "Build $BUILD is not above the published $LIVE_BUILD: bump CFBundleVersion in Resources/Info.plist." >&2
      exit 1
    fi
    echo "Published: build $LIVE_BUILD. This release: $VERSION (build $BUILD)."
  else
    echo "$FEED_URL answered $STATUS." >&2
    exit 1
  fi
  rm -f "$LIVE_FILE"
fi

# Developer ID Installer certificate (`-p basic`: installer certificates are not code signing ones).
INSTALLER_ID="$(security find-identity -p basic -v 2>/dev/null | sed -nE 's/^ *[0-9]+\) ([0-9A-F]{40}) "Developer ID Installer:.*"$/\1/p' | head -1)"
if [[ -z "$INSTALLER_ID" ]]; then
  echo "No Developer ID Installer certificate found (is the keychain reachable?)." >&2
  exit 1
fi
if [[ -z "${NOTARY_PROFILE:-}" ]]; then
  echo "No NOTARY_PROFILE: the package will open on this Mac only, Gatekeeper on others refuses it." >&2
fi

UNIVERSAL=1 SIGN_IDENTITY="Developer ID Application" FEED_URL="$FEED_URL" UPDATE_KEY="$UPDATE_KEY" scripts/build-app.sh release
INFO=build/HotkeyAI.app/Contents/Info.plist
if [[ "$(plist CFBundleShortVersionString "$INFO")" != "$VERSION" || "$(plist CFBundleVersion "$INFO")" != "$BUILD" ]]; then
  echo "The built app says $(plist CFBundleShortVersionString "$INFO") ($(plist CFBundleVersion "$INFO")), not $VERSION ($BUILD)." >&2
  exit 1
fi
if [[ "$(lipo -archs build/HotkeyAI.app/Contents/MacOS/HotkeyAI)" != *arm64* ||
      "$(lipo -archs build/HotkeyAI.app/Contents/MacOS/HotkeyAI)" != *x86_64* ]]; then
  echo "The app is not universal: $(lipo -archs build/HotkeyAI.app/Contents/MacOS/HotkeyAI)." >&2
  exit 1
fi
MIN_OS="$(plist LSMinimumSystemVersion "$INFO")"

mkdir -p "$OUT"
STAGE="$(mktemp -d)"
trap 'rm -rf "$STAGE"' EXIT
mkdir -p "$STAGE/payload" "$STAGE/scripts" "$STAGE/resources"
ditto build/HotkeyAI.app "$STAGE/payload/HotkeyAI.app"
install -m 755 installer/postinstall "$STAGE/scripts/postinstall"

# Always into /Applications. pkgbuild marks app bundles relocatable by default, and Installer then updates
# whatever copy with the same bundle ID Spotlight finds (an old build in Downloads, say) instead.
pkgbuild --analyze --root "$STAGE/payload" "$STAGE/component.plist" >/dev/null
plutil -replace 0.BundleIsRelocatable -bool NO "$STAGE/component.plist"
pkgbuild --quiet --root "$STAGE/payload" --component-plist "$STAGE/component.plist" --scripts "$STAGE/scripts" \
  --install-location /Applications --identifier com.nauroman.HotkeyAI.pkg --version "$VERSION" "$STAGE/HotkeyAIApp.pkg"

# pkgbuild stores extended attributes as AppleDouble "._" files next to each file, and on this Mac every file a
# build writes has one (com.apple.provenance, which can't be removed). Unpacking makes them real files
# (pkgutil --expand does), and inside the bundle they would break its seal. So the payload and its bill of
# materials are written again without them (as in Ambitype's build-installer.sh).
pkgutil --expand "$STAGE/HotkeyAIApp.pkg" "$STAGE/component"
(cd "$STAGE/payload" && find . | COPYFILE_DISABLE=1 cpio -o --quiet --format odc -R 0:0 | gzip -9) > "$STAGE/component/Payload"
lsbom "$STAGE/component/Bom" | grep -v '/\._' > "$STAGE/bom.txt"
mkbom -i "$STAGE/bom.txt" "$STAGE/component/Bom"
rm -f "$STAGE/component/Scripts/._"*
FILES="$(wc -l < "$STAGE/bom.txt" | tr -d ' ')"
sed -i '' -E "s/numberOfFiles=\"[0-9]+\"/numberOfFiles=\"$FILES\"/" "$STAGE/component/PackageInfo"
rm "$STAGE/HotkeyAIApp.pkg"
pkgutil --flatten "$STAGE/component" "$STAGE/HotkeyAIApp.pkg"
rm -rf "$STAGE/component"

# Installer reads these RTFs as cp1252: anything past ASCII must be an RTF escape (backslash, u, the decimal code
# point, ?), or the page shows garbage.
for rtf in installer/welcome.rtf installer/conclusion.rtf; do
  if perl -ne '$b=1 if /[^\x00-\x7f]/; END { exit($b ? 0 : 1) }' "$rtf"; then
    echo "$rtf has non-ASCII bytes: write them as RTF escapes." >&2; exit 1
  fi
done
cp installer/welcome.rtf installer/conclusion.rtf "$STAGE/resources/"
sips -s format png Resources/AppIcon.icns --out "$STAGE/icon.png" >/dev/null
sips -j installer/background.js "$STAGE/icon.png" --out "$STAGE/resources/background.png" >/dev/null
sed -e "s/__VERSION__/$VERSION/g" -e "s/__MIN_OS__/$MIN_OS/g" installer/distribution.xml > "$STAGE/distribution.xml"
if grep -q '__[A-Z_]*__' "$STAGE/distribution.xml"; then echo "distribution.xml has a placeholder left." >&2; exit 1; fi

SIGN=(--sign "$INSTALLER_ID")
if [[ -n "${NOTARY_PROFILE:-}" ]]; then SIGN+=(--timestamp); else SIGN+=(--timestamp=none); fi
rm -f "$PKG"
productbuild --quiet --distribution "$STAGE/distribution.xml" --resources "$STAGE/resources" \
  --package-path "$STAGE" "${SIGN[@]}" "$PKG"
pkgutil --check-signature "$PKG" | sed -n '1,4p'
# What Installer will lay down: the app alone, without "._" files, and with its signature intact.
if pkgutil --payload-files "$PKG" | grep -q '/\._'; then echo "The package holds AppleDouble ._ files." >&2; exit 1; fi
mkdir "$STAGE/check"
pkgutil --expand-full "$PKG" "$STAGE/check/pkg"
codesign --verify --strict --deep "$STAGE/check/pkg/HotkeyAIApp.pkg/Payload/HotkeyAI.app"

if [[ -n "${NOTARY_PROFILE:-}" ]]; then
  echo "Notarizing the package (usually a few minutes)…"
  xcrun notarytool submit "$PKG" --keychain-profile "$NOTARY_PROFILE" --wait | tee "$STAGE/notary.log"
  if ! grep -q "status: Accepted" "$STAGE/notary.log"; then
    echo "Notarization was not accepted. Details: xcrun notarytool log <id above> --keychain-profile $NOTARY_PROFILE" >&2
    exit 1
  fi
  xcrun stapler staple "$PKG"
  xcrun stapler validate "$PKG"
  # Gatekeeper's verdict, as another Mac will see the package.
  spctl --assess --type install --verbose=2 "$PKG"

  # The update: the notarized, stapled app (the ticket is a file in the bundle, so no extended attributes are
  # needed), signed with the update key, and the list of versions naming it.
  rm -f "$OUT"/HotkeyAI-*.zip
  ditto -c -k --norsrc --noextattr --keepParent build/HotkeyAI.app "$ZIP"
  mkdir "$STAGE/zip"
  ditto -x -k "$ZIP" "$STAGE/zip"
  codesign --verify --strict --deep "$STAGE/zip/HotkeyAI.app"
  xcrun stapler validate "$STAGE/zip/HotkeyAI.app"
  SIGNATURE="$("$SPARKLE_BIN/sign_update" --account hotkeyai "$ZIP")" # sparkle:edSignature="…" length="…"
  if [[ "$SIGNATURE" != *'sparkle:edSignature="'* ]]; then echo "Could not sign the update: $SIGNATURE" >&2; exit 1; fi
  cat > "$OUT/appcast.xml" <<XML
<?xml version="1.0" encoding="utf-8"?>
<!-- The newest version of HotkeyAI for Mac as downloaded from the website, read once a day by the installed apps
     (the Mac App Store version is updated by the App Store). Written and signed with the update key by
     scripts/build-installer.sh (the signature is the comment at the end): any change needs a new signature, and
     the apps refuse a list without a valid one. -->
<rss version="2.0" xmlns:sparkle="http://www.andymatuschak.org/xml-namespaces/sparkle">
  <channel>
    <title>HotkeyAI</title>
    <link>https://nauroman.github.io/HotkeyAI/</link>
    <item>
      <title>HotkeyAI $VERSION (build $BUILD)</title>
      <pubDate>$(LC_ALL=C date -u "+%a, %d %b %Y %H:%M:%S +0000")</pubDate>
      <sparkle:version>$BUILD</sparkle:version>
      <sparkle:shortVersionString>$VERSION</sparkle:shortVersionString>
      <sparkle:minimumSystemVersion>$MIN_OS</sparkle:minimumSystemVersion>
      <sparkle:fullReleaseNotesLink>$RELEASES/tag/$TAG</sparkle:fullReleaseNotesLink>
      <enclosure url="$RELEASES/download/$TAG/$(basename "$ZIP")" type="application/octet-stream" $SIGNATURE/>
    </item>
  </channel>
</rss>
XML
  xmllint --noout "$OUT/appcast.xml"
  "$SPARKLE_BIN/sign_update" --account hotkeyai --verify "$ZIP" "$(sed -nE 's/.*edSignature="([^"]+)".*/\1/p' <<<"$SIGNATURE")"
  # The list itself is signed too: the apps (SURequireSignedFeed) refuse one without the signature. Sparkle appends
  # it as a comment after the last line.
  "$SPARKLE_BIN/sign_update" --account hotkeyai --disable-signing-warning "$OUT/appcast.xml" >/dev/null
  "$SPARKLE_BIN/sign_update" --account hotkeyai --verify "$OUT/appcast.xml"
  if ! grep -q '^<!-- sparkle-signatures:$' "$OUT/appcast.xml"; then echo "$OUT/appcast.xml is not signed." >&2; exit 1; fi
  xmllint --noout "$OUT/appcast.xml"
fi

echo
echo "Built $PKG ($VERSION, build $BUILD) from $COMMIT"
shasum -a 256 "$PKG"
if [[ -n "${NOTARY_PROFILE:-}" ]]; then
  echo "Update: $ZIP and $OUT/appcast.xml. To publish, in this order:"
  echo "  gh release create $TAG $PKG $ZIP -R nauroman/HotkeyAI --target $COMMIT \\"
  echo "    --title \"HotkeyAI $VERSION (build $BUILD) for macOS\" --notes \"…\""
  echo "  cp $OUT/appcast.xml docs/appcast.xml   # then a pull request; Pages serves it once it is on main"
fi
