#!/usr/bin/env bash
# Builds, signs, notarizes and packages Devports, then adds it to the site. Bump VERSION in
# scripts/bundle.sh first, and run scripts/deploy.sh afterwards to publish.
#
#   scripts/release.sh
#
# Updates are signed with a Sparkle key in this Mac's keychain (account "devports"). Keep a backup:
# without it, installed copies won't accept updates.
#
# One-time setup:
#   1. Xcode > Settings > Accounts > your team > Manage Certificates > + > Developer ID Application
#   2. xcrun notarytool store-credentials devports-notary --apple-id <Apple ID> --team-id <Team ID>
#      (asks for an app-specific password from account.apple.com)
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
APP="$ROOT_DIR/build/Devports.app"
NOTARY_PROFILE="${NOTARY_PROFILE:-devports-notary}"

fail() { echo "Error: $*" >&2; exit 1; }

# Pinned, so a certificate from another team on this Mac is never picked by accident
TEAM_ID="${TEAM_ID:-T4Z9M6V842}"

IDENTITY="$(security find-identity -v -p codesigning | grep -v CSSMERR | grep "Developer ID Application: .*($TEAM_ID)" | awk '{print $2}' | head -1 || true)"
[[ -n "$IDENTITY" ]] || fail "no valid Developer ID Application certificate for team $TEAM_ID (see setup at the top of this script)"

xcrun notarytool history --keychain-profile "$NOTARY_PROFILE" >/dev/null 2>&1 \
  || fail "notary login '$NOTARY_PROFILE' is missing or not working (see setup at the top of this script)"

WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT

notarize() {
  local file="$1" id="" attempt status=""

  # Uploads to Apple can time out, so retry, alternating the upload route
  for attempt in 1 2 3; do
    # The accelerated route, notarytool's default, times out on this network
    local route="--no-s3-acceleration"
    [[ "$attempt" -eq 2 ]] && route="--s3-acceleration"
    if xcrun notarytool submit "$file" --keychain-profile "$NOTARY_PROFILE" "$route" 2>&1 | tee "$WORK/submit.log"; then
      id="$(awk '/^ *id:/ {print $2; exit}' "$WORK/submit.log")"
      break
    fi
    echo "Upload attempt $attempt failed"
  done
  [[ -n "$id" ]] || fail "could not upload $(basename "$file") to Apple"

  # Waiting is separate from uploading, so a dropped connection here doesn't cost a new upload
  for attempt in 1 2 3; do
    xcrun notarytool wait "$id" --keychain-profile "$NOTARY_PROFILE" --timeout 20m || true
    status="$(xcrun notarytool info "$id" --keychain-profile "$NOTARY_PROFILE" 2>/dev/null | awk -F': ' '/status:/ {print $2}' || true)"
    [[ -n "$status" && "$status" != "In Progress" ]] && break
  done
  if [[ "$status" != "Accepted" ]]; then
    xcrun notarytool log "$id" --keychain-profile "$NOTARY_PROFILE" || true
    fail "$(basename "$file") was not accepted by Apple (status: ${status:-unknown}, id: $id)"
  fi
}

SIGN_IDENTITY="$IDENTITY" "$ROOT_DIR/scripts/bundle.sh"
codesign --verify --strict --deep --all-architectures "$APP"
VERSION="$(/usr/libexec/PlistBuddy -c 'Print CFBundleShortVersionString' "$APP/Contents/Info.plist")"
DMG="$ROOT_DIR/build/Devports-$VERSION.dmg"

# Staple the app itself too, so it opens offline after being dragged out of the .dmg
echo "Notarizing the app..."
ditto -c -k --keepParent "$APP" "$WORK/Devports.zip"
notarize "$WORK/Devports.zip"
xcrun stapler staple "$APP"

echo "Building $(basename "$DMG")..."
mkdir "$WORK/dmg"
ditto "$APP" "$WORK/dmg/Devports.app"
ln -s /Applications "$WORK/dmg/Applications"
hdiutil create -quiet -ov -volname Devports -fs HFS+ -format UDZO -srcfolder "$WORK/dmg" "$DMG"
codesign --force --timestamp --sign "$IDENTITY" "$DMG"
notarize "$DMG"
xcrun stapler staple "$DMG"

# The same checks macOS runs on a downloaded app
spctl --assess --type execute --verbose "$APP"
spctl --assess --type open --context context:primary-signature --verbose "$DMG"

# Put it on the site: the download itself, the /download link, and the signed update feed
DOWNLOADS="$ROOT_DIR/site/downloads"
mkdir -p "$DOWNLOADS"
rm -f "$DOWNLOADS"/Devports-*.dmg
cp "$DMG" "$DOWNLOADS/"
echo "/download /downloads/$(basename "$DMG") 302" > "$ROOT_DIR/site/_redirects"
"$ROOT_DIR/.build/artifacts/sparkle/Sparkle/bin/generate_appcast" --account devports --maximum-deltas 0 \
  --download-url-prefix "https://devports.anikt.com/downloads/" \
  -o "$ROOT_DIR/site/appcast.xml" "$DOWNLOADS"
echo "Ready. Publish it with scripts/deploy.sh"
