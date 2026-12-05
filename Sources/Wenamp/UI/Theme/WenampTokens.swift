import AppKit
import Foundation
import WinampSkinEngine

/// Machine-readable tokens translated directly from `docs/design/tokens.json`
/// and `docs/design/DESIGN_SPEC.md` ("Wenamp Neo-Retro").
@MainActor
enum WenampTokens {
    // MARK: - Colors (sRGB)

    static let edgeDivider = NSColor.wenampHex(0x272E38)
    static let edgeFocus = NSColor.wenampHex(0xDDE3EC)
    static let edgeHighlight = NSColor.wenampHex(0x3D4657)
    static let edgeShadow = NSColor.wenampHex(0x0C0E13)
    static let edgeThumb = NSColor.wenampHex(0x596575)

    static let signalAmber = NSColor.wenampHex(0xF5A623)
    static let signalPhosphor = NSColor.wenampHex(0x34E878)
    static let signalRed = NSColor.wenampHex(0xFF4D4D)
    static let signalStandby = NSColor.wenampHex(0x344137)

    static let surfaceChassis = NSColor.wenampHex(0x1E222A)
    static let surfaceControlWell = NSColor.wenampHex(0x15181E)
    static let surfaceHover = NSColor.wenampHex(0x303846)
    static let surfaceLCD = NSColor.wenampHex(0x0A0D10)
    static let surfaceRaised = NSColor.wenampHex(0x2A303B)
    static let surfaceSelected = NSColor.wenampHex(0x263B59)
    static let surfaceWorkbench = NSColor.wenampHex(0x11151A)

    static let textPrimary = NSColor.wenampHex(0xDDE3EC)
    static let textSecondary = NSColor.wenampHex(0x8B96A8)

    // MARK: - Geometry Constants (1x Logical pt)

    static let classicWidth: CGFloat = 275
    static let mainHeight: CGFloat = 116
    static let eqHeight: CGFloat = 116
    static let shadeHeight: CGFloat = 14
    static let playlistDefaultHeight: CGFloat = 232
    static let playlistMinHeight: CGFloat = 116
    static let playlistResizeStepX: CGFloat = 25
    static let playlistResizeStepY: CGFloat = 29

    static let mediaLibraryDefaultSize = NSSize(width: 480, height: 290)
    static let jumpToFileSize = NSSize(width: 240, height: 180)
    static let syncedLyricsSize = NSSize(width: 220, height: 260)
    static let skinSwitcherSize = NSSize(width: 163, height: 111)

    // Landscape Layout constants (docs/design/tokens.json `windows.landscape`)
    static let landscapeDefaultSize = NSSize(width: 720, height: 450)
    static let landscapeMinSize = NSSize(width: 600, height: 340)
    static let landscapePlayerHeight: CGFloat = 80
    static let landscapeEQDrawerHeight: CGFloat = 112
    static let landscapeNavRailWidth: CGFloat = 112.5
    static let landscapeCatalogRowHeight: CGFloat = 27.0

    static let cornerRadius: CGFloat = 1.0
    static let bevelStroke: CGFloat = 0.5
    static let focusWidth: CGFloat = 1.0
    static let focusOffset: CGFloat = 0.5
    static let ledPipSize: CGFloat = 2.5

    // MARK: - Typography (1x Logical Sizes matching tokens.json)

    static func monoFont(size: CGFloat, weight: NSFont.Weight = .regular) -> NSFont {
        NSFont.monospacedSystemFont(ofSize: size, weight: weight)
    }

    static func uiFont(size: CGFloat, weight: NSFont.Weight = .regular) -> NSFont {
        NSFont.systemFont(ofSize: size, weight: weight)
    }

    static func tabularUIFont(size: CGFloat, weight: NSFont.Weight = .regular) -> NSFont {
        NSFont.monospacedDigitSystemFont(ofSize: size, weight: weight)
    }

    static func attributed(
        _ text: String,
        font: NSFont,
        color: NSColor,
        tracking: CGFloat = 0,
        alignment: NSTextAlignment = .left,
        lineBreakMode: NSLineBreakMode = .byTruncatingTail
    ) -> NSAttributedString {
        let paragraph = NSMutableParagraphStyle()
        paragraph.alignment = alignment
        paragraph.lineBreakMode = lineBreakMode
        var attrs: [NSAttributedString.Key: Any] = [
            .font: font,
            .foregroundColor: color,
            .paragraphStyle: paragraph,
        ]
        if tracking != 0 {
            attrs[.kern] = tracking
        }
        return NSAttributedString(string: text, attributes: attrs)
    }

    // Active skin dynamic playlist palette (adapts Media Library, Lyrics, Playlist to loaded .wsz).
    static var activePlaylistStyle: PlaylistStyle {
        SkinManager.shared.currentSkin.playlistStyle
    }

    static var isClassicSpriteSkin: Bool {
        SkinManager.shared.currentSkin.isClassicSpriteSkin
    }
}

/// Backing-aligned bevel, LCD well, chassis, and LED pip drawing helpers for flipped (`isFlipped == true`) views.
@MainActor
enum WenampChrome {
    /// Aligns a stroke width to one backing pixel (0.5 pt on Retina, 1.0 pt on 1x displays).
    static func hairlineWidth(in view: NSView) -> CGFloat {
        let scale = max(1, view.window?.backingScaleFactor ?? NSScreen.main?.backingScaleFactor ?? 2)
        return 1.0 / scale
    }

    static func drawChassisBackground(in rect: NSRect, view: NSView, fill: NSColor = WenampTokens.surfaceChassis) {
        let px = self.hairlineWidth(in: view)
        let path = NSBezierPath(roundedRect: rect, xRadius: WenampTokens.cornerRadius, yRadius: WenampTokens.cornerRadius)
        fill.setFill()
        path.fill()

        // Outer raised 1px hardware bevel (top/left highlight, bottom/right shadow).
        WenampTokens.edgeHighlight.setFill()
        NSRect(x: rect.minX, y: rect.minY, width: rect.width, height: px).fill()
        NSRect(x: rect.minX, y: rect.minY, width: px, height: rect.height).fill()

        WenampTokens.edgeShadow.setFill()
        NSRect(x: rect.minX, y: rect.maxY - px, width: rect.width, height: px).fill()
        NSRect(x: rect.maxX - px, y: rect.minY, width: px, height: rect.height).fill()
    }

    static func drawRaisedBox(
        in rect: NSRect,
        view: NSView,
        fill: NSColor = WenampTokens.surfaceRaised,
        radius: CGFloat = WenampTokens.cornerRadius
    ) {
        let px = self.hairlineWidth(in: view)
        let path = NSBezierPath(roundedRect: rect, xRadius: radius, yRadius: radius)
        fill.setFill()
        path.fill()

        // Top + left highlight
        WenampTokens.edgeHighlight.setFill()
        NSRect(x: rect.minX, y: rect.minY, width: rect.width - px, height: px).fill()
        NSRect(x: rect.minX, y: rect.minY, width: px, height: rect.height - px).fill()

        // Bottom + right shadow
        WenampTokens.edgeShadow.setFill()
        NSRect(x: rect.minX, y: rect.maxY - px, width: rect.width, height: px).fill()
        NSRect(x: rect.maxX - px, y: rect.minY, width: px, height: rect.height).fill()
    }

    static func drawRecessedBox(
        in rect: NSRect,
        view: NSView,
        fill: NSColor = WenampTokens.surfaceControlWell,
        radius: CGFloat = WenampTokens.cornerRadius
    ) {
        let px = self.hairlineWidth(in: view)
        let path = NSBezierPath(roundedRect: rect, xRadius: radius, yRadius: radius)
        fill.setFill()
        path.fill()

        // Top + left shadow
        WenampTokens.edgeShadow.setFill()
        NSRect(x: rect.minX, y: rect.minY, width: rect.width, height: px).fill()
        NSRect(x: rect.minX, y: rect.minY, width: px, height: rect.height).fill()

        // Bottom + right highlight
        WenampTokens.edgeHighlight.setFill()
        NSRect(x: rect.minX + px, y: rect.maxY - px, width: rect.width - px, height: px).fill()
        NSRect(x: rect.maxX - px, y: rect.minY + px, width: px, height: rect.height - px).fill()
    }

    static func drawLCDWell(in rect: NSRect, view: NSView) {
        self.drawRecessedBox(in: rect, view: view, fill: WenampTokens.surfaceLCD, radius: WenampTokens.cornerRadius)
    }

    static func drawFocusRing(around rect: NSRect) {
        let ringRect = rect.insetBy(dx: -WenampTokens.focusOffset, dy: -WenampTokens.focusOffset)
        let path = NSBezierPath(
            roundedRect: ringRect,
            xRadius: WenampTokens.cornerRadius + 0.5,
            yRadius: WenampTokens.cornerRadius + 0.5
        )
        path.lineWidth = WenampTokens.focusWidth
        WenampTokens.edgeFocus.setStroke()
        path.stroke()
    }

    static func drawLEDPip(centeredAt point: NSPoint, isLit: Bool) {
        let s = WenampTokens.ledPipSize
        let rect = NSRect(x: point.x - s / 2, y: point.y - s / 2, width: s, height: s)
        let path = NSBezierPath(roundedRect: rect, xRadius: 0.5, yRadius: 0.5)
        (isLit ? WenampTokens.signalPhosphor : WenampTokens.signalStandby).setFill()
        path.fill()
    }

    static func drawMachinedCap(in rect: NSRect, view: NSView, isHovered: Bool, isPressed: Bool, isFocused: Bool) {
        let fill: NSColor = if isPressed {
            WenampTokens.surfaceControlWell
        } else if isHovered {
            WenampTokens.edgeThumb
        } else {
            WenampTokens.edgeThumb.blended(withFraction: 0.25, of: WenampTokens.surfaceRaised) ?? WenampTokens.edgeThumb
        }

        if isPressed {
            self.drawRecessedBox(in: rect, view: view, fill: fill, radius: 1.0)
        } else {
            self.drawRaisedBox(in: rect, view: view, fill: fill, radius: 1.0)
        }

        // Center machined detent groove on cap
        let grooveW = max(1.0, self.hairlineWidth(in: view) * 2)
        if rect.width >= rect.height {
            let cx = rect.midX - grooveW / 2
            WenampTokens.edgeShadow.setFill()
            NSRect(x: cx, y: rect.minY + 1.5, width: grooveW, height: rect.height - 3).fill()
        } else {
            let cy = rect.midY - grooveW / 2
            WenampTokens.edgeShadow.setFill()
            NSRect(x: rect.minX + 1.5, y: cy, width: rect.width - 3, height: grooveW).fill()
        }

        if isFocused {
            self.drawFocusRing(around: rect)
        }
    }

    static func drawSourceBadge(_ text: String, in rect: NSRect, view: NSView, isSelectedRow: Bool = false) {
        let px = self.hairlineWidth(in: view)
        let path = NSBezierPath(roundedRect: rect, xRadius: 1.0, yRadius: 1.0)
        if !isSelectedRow {
            WenampTokens.surfaceControlWell.setFill()
            path.fill()
            WenampTokens.edgeHighlight.setStroke()
            path.lineWidth = px
            path.stroke()
        }
        let attr = WenampTokens.attributed(
            text,
            font: WenampTokens.monoFont(size: 5.0, weight: .semibold),
            color: isSelectedRow ? WenampTokens.textPrimary : WenampTokens.textSecondary,
            tracking: 0.2,
            alignment: .center
        )
        let sz = attr.size()
        let textRect = NSRect(
            x: rect.minX,
            y: rect.midY - sz.height / 2,
            width: rect.width,
            height: sz.height
        )
        attr.draw(in: textRect)
    }

    static func drawGripGrooves(in rect: NSRect, view: NSView) {
        let px = self.hairlineWidth(in: view)
        let midY = rect.midY
        let offsets: [CGFloat] = [-1.5, 1.0]
        for offset in offsets {
            let y = (midY + offset).rounded()
            WenampTokens.edgeShadow.setFill()
            NSRect(x: rect.minX, y: y, width: rect.width, height: px).fill()
            WenampTokens.edgeHighlight.setFill()
            NSRect(x: rect.minX, y: y + px, width: rect.width, height: px).fill()
        }
    }
}
