#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT"

source "$ROOT/version.env"

CONF="${1:-debug}"
APP_NAME="Wenamp"
BUILD_DIR="$ROOT/.build/app"
APP_BUNDLE="$BUILD_DIR/$APP_NAME.app"
BUNDLE_ID="com.inisalman.wenamp"

if [[ "$(printf '%s' "$CONF" | tr '[:upper:]' '[:lower:]')" == "debug" ]]; then
  BUNDLE_ID="${BUNDLE_ID}.debug"
fi

EXTRA_FLAGS=()
if [[ -n "${SWIFT_PM_FLAGS:-}" ]]; then
  read -r -a EXTRA_FLAGS <<< "$SWIFT_PM_FLAGS"
fi

echo "==> Building $APP_NAME ($CONF) via SwiftPM..."
swift build ${EXTRA_FLAGS[@]+"${EXTRA_FLAGS[@]}"} -c "$CONF" --product "$APP_NAME"

BIN_DIR="$(swift build ${EXTRA_FLAGS[@]+"${EXTRA_FLAGS[@]}"} -c "$CONF" --show-bin-path)"
BINARY_PATH="$BIN_DIR/$APP_NAME"
RESOURCE_BUNDLE="$BIN_DIR/${APP_NAME}_${APP_NAME}.bundle"

if [[ ! -f "$BINARY_PATH" ]]; then
  echo "ERROR: Built binary not found at $BINARY_PATH" >&2
  exit 1
fi

echo "==> Assembling $APP_BUNDLE..."
rm -rf "$APP_BUNDLE"
mkdir -p "$APP_BUNDLE/Contents/MacOS" "$APP_BUNDLE/Contents/Resources"

cp "$BINARY_PATH" "$APP_BUNDLE/Contents/MacOS/$APP_NAME"
chmod +x "$APP_BUNDLE/Contents/MacOS/$APP_NAME"

cp "$ROOT/Info.plist" "$APP_BUNDLE/Contents/Info.plist"
plutil -replace CFBundleIdentifier -string "$BUNDLE_ID" "$APP_BUNDLE/Contents/Info.plist"
plutil -replace CFBundleShortVersionString -string "$MARKETING_VERSION" "$APP_BUNDLE/Contents/Info.plist"
plutil -replace CFBundleVersion -string "$BUILD_NUMBER" "$APP_BUNDLE/Contents/Info.plist"

if [[ -d "$RESOURCE_BUNDLE" ]]; then
  cp -R "$RESOURCE_BUNDLE" "$APP_BUNDLE/Contents/Resources/"
fi

if [[ -f "$ROOT/Sources/Wenamp/Resources/Wenamp.sdef" ]]; then
  cp "$ROOT/Sources/Wenamp/Resources/Wenamp.sdef" "$APP_BUNDLE/Contents/Resources/"
fi

if [[ -f "$ROOT/Sources/Wenamp/Resources/AppIcon.icns" ]]; then
  cp "$ROOT/Sources/Wenamp/Resources/AppIcon.icns" "$APP_BUNDLE/Contents/Resources/AppIcon.icns"
fi

echo "==> Ad-hoc signing $APP_BUNDLE..."
codesign --force --deep --sign - --entitlements "$ROOT/Wenamp.entitlements" "$APP_BUNDLE"

echo "✅ Packaged: $APP_BUNDLE"
echo "   Run with: open \"$APP_BUNDLE\""
