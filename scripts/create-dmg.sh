#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT"

source "$ROOT/version.env"

CONF="release"
SKIP_BUILD="false"

for arg in "$@"; do
  case "$arg" in
    --skip-build)
      SKIP_BUILD="true"
      ;;
    debug|release)
      CONF="$arg"
      ;;
    *)
      echo "Usage: $0 [release|debug] [--skip-build]" >&2
      exit 1
      ;;
  esac
done

APP_NAME="Wenamp"
APP_BUNDLE="$ROOT/.build/app/$APP_NAME.app"
DIST_DIR="$ROOT/dist"
DMG_NAME="${APP_NAME}-${MARKETING_VERSION}.dmg"
DMG_PATH="$DIST_DIR/$DMG_NAME"
RW_DMG="$DIST_DIR/.${APP_NAME}-rw.dmg"
STAGING_DIR="$DIST_DIR/.dmg-staging"
VOL_NAME="$APP_NAME $MARKETING_VERSION"

if [[ "$SKIP_BUILD" != "true" ]]; then
  "$ROOT/scripts/bundle-app.sh" "$CONF"
fi

if [[ ! -d "$APP_BUNDLE" ]]; then
  echo "ERROR: $APP_BUNDLE not found. Run ./scripts/bundle-app.sh $CONF first." >&2
  exit 1
fi

echo "==> Preparing DMG staging directory..."
rm -rf "$STAGING_DIR" "$RW_DMG" "$DMG_PATH"
mkdir -p "$STAGING_DIR/.background" "$DIST_DIR"

cp -R "$APP_BUNDLE" "$STAGING_DIR/$APP_NAME.app"
ln -s /Applications "$STAGING_DIR/Applications"

if [[ -f "$ROOT/Sources/Wenamp/Resources/AppIcon.icns" ]]; then
  cp "$ROOT/Sources/Wenamp/Resources/AppIcon.icns" "$STAGING_DIR/.VolumeIcon.icns"
fi

# Generate clean Neo-Retro Retina DMG installer background (580x360 @2x = 1160x720)
BG_PNG="$STAGING_DIR/.background/dmg-bg.png"
swift - "$BG_PNG" "$MARKETING_VERSION" <<'SWIFT' 2>/dev/null || true
import AppKit
import CoreGraphics
import Foundation

guard CommandLine.arguments.count >= 3 else { exit(0) }
let outPath = CommandLine.arguments[1]
let version = CommandLine.arguments[2]
let w = 1160
let h = 720
let cs = CGColorSpace(name: CGColorSpace.sRGB)!
guard let ctx = CGContext(
    data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
    space: cs, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
) else { exit(0) }

func hex(_ v: UInt32, _ a: CGFloat = 1.0) -> CGColor {
    CGColor(colorSpace: cs, components: [
        CGFloat((v >> 16) & 0xFF) / 255.0,
        CGFloat((v >> 8) & 0xFF) / 255.0,
        CGFloat(v & 0xFF) / 255.0,
        a,
    ])!
}

// Top-left origin
ctx.translateBy(x: 0, y: CGFloat(h))
ctx.scaleBy(x: 1, y: -1)

// Matte anodized dark chassis background
ctx.setFillColor(hex(0x1E222A))
ctx.fill(CGRect(x: 0, y: 0, width: w, height: h))

// Recessed inner deck well
let well = CGRect(x: 36, y: 36, width: w - 72, height: h - 72)
ctx.setFillColor(hex(0x15181E))
ctx.addPath(CGPath(roundedRect: well, cornerWidth: 16, cornerHeight: 16, transform: nil))
ctx.fillPath()
ctx.setStrokeColor(hex(0x272E38))
ctx.setLineWidth(2)
ctx.addPath(CGPath(roundedRect: well, cornerWidth: 16, cornerHeight: 16, transform: nil))
ctx.strokePath()

// Subtle phosphor arrow between Wenamp.app (x=310) and Applications (x=850) at y=360
ctx.setStrokeColor(hex(0x34E878, 0.85))
ctx.setLineWidth(6)
ctx.setLineCap(.round)
ctx.setLineJoin(.round)
ctx.move(to: CGPoint(x: 505, y: 360))
ctx.addLine(to: CGPoint(x: 645, y: 360))
ctx.move(to: CGPoint(x: 615, y: 332))
ctx.addLine(to: CGPoint(x: 648, y: 360))
ctx.addLine(to: CGPoint(x: 615, y: 388))
ctx.strokePath()

// Top title & bottom install hint via NSGraphicsContext
let nsCtx = NSGraphicsContext(cgContext: ctx, flipped: true)
NSGraphicsContext.saveGraphicsState()
NSGraphicsContext.current = nsCtx

let titlePara = NSMutableParagraphStyle()
titlePara.alignment = .center

NSAttributedString(
    string: "WENAMP  \(version)",
    attributes: [
        .font: NSFont.monospacedSystemFont(ofSize: 28, weight: .bold),
        .foregroundColor: NSColor(cgColor: hex(0xDDE3EC))!,
        .kern: 4.5,
        .paragraphStyle: titlePara,
    ]
).draw(in: NSRect(x: 80, y: 78, width: w - 160, height: 42))

NSAttributedString(
    string: "Drag Wenamp into Applications to install",
    attributes: [
        .font: NSFont.systemFont(ofSize: 22, weight: .medium),
        .foregroundColor: NSColor(cgColor: hex(0x8B96A8))!,
        .paragraphStyle: titlePara,
    ]
).draw(in: NSRect(x: 80, y: h - 118, width: w - 160, height: 36))

NSGraphicsContext.restoreGraphicsState()

if let img = ctx.makeImage(),
   let png = NSBitmapImageRep(cgImage: img).representation(using: .png, properties: [:])
{
    try? png.write(to: URL(fileURLWithPath: outPath))
}
SWIFT

echo "==> Building writable disk image..."
if hdiutil create -volname "$VOL_NAME" -srcfolder "$STAGING_DIR" -fs HFS+ -format UDRW -ov "$RW_DMG" >/dev/null 2>&1; then
  MOUNT_POINT=""
  ATTACH_OUT="$(hdiutil attach -readwrite -noverify -noautoopen "$RW_DMG" 2>/dev/null || true)"
  MOUNT_POINT="$(printf '%s\n' "$ATTACH_OUT" | awk -F '\t' '/\/Volumes\// {print $NF; exit}')"

  if [[ -n "$MOUNT_POINT" && -d "$MOUNT_POINT" ]]; then
    # Mark custom volume icon bit if SetFile is available
    if command -v SetFile >/dev/null 2>&1 && [[ -f "$MOUNT_POINT/.VolumeIcon.icns" ]]; then
      SetFile -a C "$MOUNT_POINT" 2>/dev/null || true
    fi

    # Best-effort Finder window layout (icon size, positions, background)
    osascript <<APPLESCRIPT 2>/dev/null || true
tell application "Finder"
    tell disk "$VOL_NAME"
        open
        set current view of container window to icon view
        set toolbar visible of container window to false
        set statusbar visible of container window to false
        set the bounds of container window to {200, 140, 780, 500}
        set viewOptions to the icon view options of container window
        set arrangement of viewOptions to not arranged
        set icon size of viewOptions to 96
        try
            set background picture of viewOptions to file ".background:dmg-bg.png"
        end try
        set position of item "$APP_NAME.app" of container window to {155, 180}
        set position of item "Applications" of container window to {425, 180}
        close
        open
        update without registering applications
        delay 1
        close
    end tell
end tell
APPLESCRIPT

    sync
    hdiutil detach "$MOUNT_POINT" -quiet 2>/dev/null || hdiutil detach "$MOUNT_POINT" -force -quiet 2>/dev/null || true
  fi

  echo "==> Compressing to read-only UDZO DMG..."
  hdiutil convert "$RW_DMG" -format UDZO -imagekey zlib-level=9 -ov -o "$DMG_PATH"
  rm -f "$RW_DMG"
else
  echo "==> Fallback: creating compressed UDZO DMG directly..."
  hdiutil create -volname "$VOL_NAME" -srcfolder "$STAGING_DIR" -ov -format UDZO -imagekey zlib-level=9 "$DMG_PATH"
fi

rm -rf "$STAGING_DIR"

echo "==> Verifying $DMG_PATH..."
hdiutil verify "$DMG_PATH" >/dev/null

DMG_SIZE="$(du -h "$DMG_PATH" | awk '{print $1}')"
echo "✅ DMG ready: $DMG_PATH ($DMG_SIZE)"
echo "   Open with: open \"$DMG_PATH\""
