#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
APP_NAME="Devports"
BUNDLE_ID="dev.aniket.devports"
VERSION="${VERSION:-1.1.0}"
BUILD_DIR="${BUILD_DIR:-$ROOT_DIR/build}"
APP_BUNDLE="$BUILD_DIR/$APP_NAME.app"
CONTENTS_DIR="$APP_BUNDLE/Contents"
MACOS_DIR="$CONTENTS_DIR/MacOS"
RESOURCES_DIR="$CONTENTS_DIR/Resources"
ICON_PATH="$ROOT_DIR/assets/AppIcon.icns"

INSTALL_TO_APPLICATIONS=false
for arg in "$@"; do
  case "$arg" in
    --install) INSTALL_TO_APPLICATIONS=true ;;
  esac
done

# Ensure AppIcon.icns exists
if [[ ! -f "$ICON_PATH" ]]; then
  echo "Generating AppIcon.icns..."
  swift "$ROOT_DIR/scripts/generate-icon.swift" "$ROOT_DIR/assets"
fi

# One app for both Apple Silicon and Intel Macs
BUILD_ARGS=(-c release --arch arm64 --arch x86_64 --package-path "$ROOT_DIR")

echo "Building $APP_NAME v$VERSION (release, universal)..."
swift build "${BUILD_ARGS[@]}"

BIN_PATH="$(swift build "${BUILD_ARGS[@]}" --show-bin-path)/$APP_NAME"
if [[ ! -f "$BIN_PATH" ]]; then
  echo "Error: compiled binary not found at $BIN_PATH" >&2
  exit 1
fi
ARCHS=" $(lipo -archs "$BIN_PATH") "
if [[ "$ARCHS" != *" arm64 "* || "$ARCHS" != *" x86_64 "* ]]; then
  echo "Error: expected a universal binary, got:$ARCHS" >&2
  exit 1
fi

rm -rf "$APP_BUNDLE"
mkdir -p "$MACOS_DIR" "$RESOURCES_DIR"

cp "$BIN_PATH" "$MACOS_DIR/$APP_NAME"
chmod +x "$MACOS_DIR/$APP_NAME"
strip -x "$MACOS_DIR/$APP_NAME" 2>/dev/null || true

# Sparkle, minus the parts only sandboxed apps and developers need
SPARKLE="$ROOT_DIR/.build/artifacts/sparkle/Sparkle"
FRAMEWORK="$CONTENTS_DIR/Frameworks/Sparkle.framework"
mkdir -p "$CONTENTS_DIR/Frameworks"
ditto "$SPARKLE/Sparkle.xcframework/macos-arm64_x86_64/Sparkle.framework" "$FRAMEWORK"
for part in XPCServices Headers PrivateHeaders Modules; do
  rm -rf "$FRAMEWORK/$part" "$FRAMEWORK/Versions/B/$part"
done
cp "$SPARKLE/LICENSE" "$RESOURCES_DIR/Sparkle-LICENSE.txt"
cp "$ROOT_DIR/LICENSE" "$RESOURCES_DIR/LICENSE.txt"

if [[ -f "$ICON_PATH" ]]; then
  cp "$ICON_PATH" "$RESOURCES_DIR/AppIcon.icns"
fi

cat > "$CONTENTS_DIR/Info.plist" << PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleDevelopmentRegion</key>
    <string>en</string>
    <key>CFBundleDisplayName</key>
    <string>$APP_NAME</string>
    <key>CFBundleExecutable</key>
    <string>$APP_NAME</string>
    <key>CFBundleIconFile</key>
    <string>AppIcon</string>
    <key>CFBundleIdentifier</key>
    <string>$BUNDLE_ID</string>
    <key>CFBundleInfoDictionaryVersion</key>
    <string>6.0</string>
    <key>CFBundleName</key>
    <string>$APP_NAME</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>CFBundleShortVersionString</key>
    <string>$VERSION</string>
    <key>CFBundleVersion</key>
    <string>$VERSION</string>
    <key>LSApplicationCategoryType</key>
    <string>public.app-category.developer-tools</string>
    <key>LSMinimumSystemVersion</key>
    <string>14.0</string>
    <key>SUFeedURL</key>
    <string>https://devports.anikt.com/appcast.xml</string>
    <key>SUPublicEDKey</key>
    <string>YJ9Qy3Fej/yjbcceeSrgHjdutLl9MNudH5JTz8CoyvE=</string>
    <key>SUEnableAutomaticChecks</key>
    <true/>
    <key>LSUIElement</key>
    <true/>
    <key>NSHighResolutionCapable</key>
    <true/>
</dict>
</plist>
PLIST

# Uses the author's Developer ID when this Mac has it, and ad-hoc signing everywhere else. Hardened Runtime is always on,
# so anything it blocks shows up in local builds instead of after notarizing.
if [[ -z "${SIGN_IDENTITY:-}" ]]; then
  SIGN_IDENTITY="$(security find-identity -v -p codesigning | grep "Developer ID Application: .*(T4Z9M6V842)" | awk '{print $2}' | head -1 || true)"
fi
SIGN_IDENTITY="${SIGN_IDENTITY:--}"
SIGN_ARGS=(--force --options runtime --sign "$SIGN_IDENTITY")
if [[ "$SIGN_IDENTITY" != "-" ]]; then
  SIGN_ARGS+=(--timestamp)
fi
# Inside out: a signature covers whatever is nested in it
for item in Autoupdate Updater.app; do
  codesign "${SIGN_ARGS[@]}" "$FRAMEWORK/Versions/B/$item"
done
codesign "${SIGN_ARGS[@]}" "$FRAMEWORK"
codesign "${SIGN_ARGS[@]}" "$APP_BUNDLE"

echo "Production bundle created: $APP_BUNDLE ($(du -sh "$APP_BUNDLE" | awk '{print $1}'))"

if [[ "$INSTALL_TO_APPLICATIONS" == true ]]; then
  DEST="/Applications/$APP_NAME.app"
  rm -rf "$DEST"
  cp -R "$APP_BUNDLE" "$DEST"
  /System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister -f "$DEST" 2>/dev/null || true
  echo "Installed to: $DEST"
fi
