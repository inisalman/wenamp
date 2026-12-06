import AppKit
import Foundation
import WinampSkinEngine

extension Notification.Name {
    static let wenampThemeDidChange = Notification.Name("com.inisalman.wenamp.themeDidChange")
}

enum WenampThemeMode: String, CaseIterable {
    case dark
    case light
    case system

    var displayName: String {
        switch self {
        case .dark: "Dark"
        case .light: "Light"
        case .system: "System"
        }
    }
}

enum WenampResolvedTheme: Equatable {
    case dark
    case light
}

@MainActor
final class WenampThemeManager {
    static let shared = WenampThemeManager()

    private static let prefKey = "wenamp.ui.themeMode"

    private(set) var mode: WenampThemeMode {
        didSet {
            UserDefaults.standard.set(self.mode.rawValue, forKey: Self.prefKey)
        }
    }

    private var appearanceObservation: NSKeyValueObservation?

    private init() {
        if let raw = UserDefaults.standard.string(forKey: Self.prefKey),
           let stored = WenampThemeMode(rawValue: raw)
        {
            self.mode = stored
        } else {
            self.mode = .dark
        }
        self.observeSystemAppearance()
    }

    var resolvedTheme: WenampResolvedTheme {
        switch self.mode {
        case .dark:
            return .dark
        case .light:
            return .light
        case .system:
            let match = NSApp.effectiveAppearance.bestMatch(from: [.darkAqua, .aqua])
            return (match == .aqua) ? .light : .dark
        }
    }

    var isLight: Bool {
        self.resolvedTheme == .light
    }

    var nsAppearance: NSAppearance? {
        NSAppearance(named: self.isLight ? .aqua : .darkAqua)
    }

    func setMode(_ newMode: WenampThemeMode) {
        guard self.mode != newMode else { return }
        self.mode = newMode
        NotificationCenter.default.post(name: .wenampThemeDidChange, object: self)
    }

    func toggleDarkLight() {
        self.setMode(self.isLight ? .dark : .light)
    }

    private func observeSystemAppearance() {
        self.appearanceObservation = NSApp.observe(\.effectiveAppearance, options: [.new]) { [weak self] _, _ in
            Task { @MainActor [weak self] in
                guard let self, self.mode == .system else { return }
                NotificationCenter.default.post(name: .wenampThemeDidChange, object: self)
            }
        }
    }
}

/// Machine-readable tokens translated directly from `docs/design/tokens.json`
/// and `docs/design/DESIGN_SPEC.md` ("Wenamp Neo-Retro"), plus Brushed Silver Light theme.
@MainActor
enum WenampTokens {
    // MARK: - Dynamic Theme Palette (Obsidian Dark & Brushed Silver Light)

    private static let darkEdgeDivider = NSColor.wenampHex(0x272E38)
    private static let darkEdgeFocus = NSColor.wenampHex(0xDDE3EC)
    private static let darkEdgeHighlight = NSColor.wenampHex(0x3D4657)
    private static let darkEdgeShadow = NSColor.wenampHex(0x0C0E13)
    private static let darkEdgeThumb = NSColor.wenampHex(0x596575)
    private static let darkSignalAmber = NSColor.wenampHex(0xF5A623)
    private static let darkSignalPhosphor = NSColor.wenampHex(0x34E878)
    private static let darkSignalRed = NSColor.wenampHex(0xFF4D4D)
    private static let darkSignalStandby = NSColor.wenampHex(0x344137)
    private static let darkSurfaceChassis = NSColor.wenampHex(0x1E222A)
    private static let darkSurfaceControlWell = NSColor.wenampHex(0x15181E)
    private static let darkSurfaceHover = NSColor.wenampHex(0x303846)
    private static let darkSurfaceLCD = NSColor.wenampHex(0x0A0D10)
    private static let darkSurfaceRaised = NSColor.wenampHex(0x2A303B)
    private static let darkSurfaceSelected = NSColor.wenampHex(0x263B59)
    private static let darkSurfaceWorkbench = NSColor.wenampHex(0x11151A)
    private static let darkTextPrimary = NSColor.wenampHex(0xDDE3EC)
    private static let darkTextSecondary = NSColor.wenampHex(0x8B96A8)

    private static let lightEdgeDivider = NSColor.wenampHex(0xB8C2CF)
    private static let lightEdgeFocus = NSColor.wenampHex(0x1E4F9A)
    private static let lightEdgeHighlight = NSColor.wenampHex(0xFFFFFF)
    private static let lightEdgeShadow = NSColor.wenampHex(0x96A2B3)
    private static let lightEdgeThumb = NSColor.wenampHex(0x8B97A8)
    private static let lightSignalAmber = NSColor.wenampHex(0xC97A00)
    private static let lightSignalPhosphor = NSColor.wenampHex(0x0B8A3E)
    private static let lightSignalRed = NSColor.wenampHex(0xD93025)
    private static let lightSignalStandby = NSColor.wenampHex(0x9AA6B6)
    private static let lightSurfaceChassis = NSColor.wenampHex(0xDCE1E8)
    private static let lightSurfaceControlWell = NSColor.wenampHex(0xCDD4DF)
    private static let lightSurfaceHover = NSColor.wenampHex(0xF6F8FB)
    private static let lightSurfaceLCD = NSColor.wenampHex(0xF7F9FC)
    private static let lightSurfaceRaised = NSColor.wenampHex(0xECF0F5)
    private static let lightSurfaceSelected = NSColor.wenampHex(0xC8DCF7)
    private static let lightSurfaceWorkbench = NSColor.wenampHex(0xC2CAD6)
    private static let lightTextPrimary = NSColor.wenampHex(0x161B24)
    private static let lightTextSecondary = NSColor.wenampHex(0x4E5A6E)

    private static var isLight: Bool { WenampThemeManager.shared.isLight }

    // MARK: - Adaptive UI Colors (sRGB)

    static var edgeDivider: NSColor { self.isLight ? self.lightEdgeDivider : self.darkEdgeDivider }
    static var edgeFocus: NSColor { self.isLight ? self.lightEdgeFocus : self.darkEdgeFocus }
    static var edgeHighlight: NSColor { self.isLight ? self.lightEdgeHighlight : self.darkEdgeHighlight }
    static var edgeShadow: NSColor { self.isLight ? self.lightEdgeShadow : self.darkEdgeShadow }
    static var edgeThumb: NSColor { self.isLight ? self.lightEdgeThumb : self.darkEdgeThumb }

    static var signalAmber: NSColor { self.isLight ? self.lightSignalAmber : self.darkSignalAmber }
    static var signalPhosphor: NSColor { self.isLight ? self.lightSignalPhosphor : self.darkSignalPhosphor }
    static var signalRed: NSColor { self.isLight ? self.lightSignalRed : self.darkSignalRed }
    static var signalStandby: NSColor { self.isLight ? self.lightSignalStandby : self.darkSignalStandby }

    static var surfaceChassis: NSColor { self.isLight ? self.lightSurfaceChassis : self.darkSurfaceChassis }
    static var surfaceControlWell: NSColor { self.isLight ? self.lightSurfaceControlWell : self.darkSurfaceControlWell }
    static var surfaceHover: NSColor { self.isLight ? self.lightSurfaceHover : self.darkSurfaceHover }
    static var surfaceLCD: NSColor { self.isLight ? self.lightSurfaceLCD : self.darkSurfaceLCD }
    static var surfaceRaised: NSColor { self.isLight ? self.lightSurfaceRaised : self.darkSurfaceRaised }
    static var surfaceSelected: NSColor { self.isLight ? self.lightSurfaceSelected : self.darkSurfaceSelected }
    static var surfaceWorkbench: NSColor { self.isLight ? self.lightSurfaceWorkbench : self.darkSurfaceWorkbench }

    static var textPrimary: NSColor { self.isLight ? self.lightTextPrimary : self.darkTextPrimary }
    static var textSecondary: NSColor { self.isLight ? self.lightTextSecondary : self.darkTextSecondary }

    // MARK: - Instrument LCD Tokens (Dark OLED in Dark theme, Crisp Reflective Silver-Glass LCD in Light theme)

    static var surfaceOLED: NSColor { self.isLight ? NSColor.wenampHex(0xEBF1F4) : self.darkSurfaceLCD }
    static var surfaceOLEDWell: NSColor { self.isLight ? NSColor.wenampHex(0xD3DCE4) : NSColor.wenampHex(0x1B212A) }
    static var edgeOLEDDivider: NSColor { self.isLight ? NSColor.wenampHex(0xC1CCD6) : self.darkEdgeDivider }
    static var edgeOLEDHighlight: NSColor { self.isLight ? self.lightEdgeHighlight : self.darkEdgeHighlight }
    static var signalOLEDPhosphor: NSColor { self.isLight ? self.lightSignalPhosphor : self.darkSignalPhosphor }
    static var signalOLEDAmber: NSColor { self.isLight ? self.lightSignalAmber : self.darkSignalAmber }
    static var signalOLEDRed: NSColor { self.isLight ? self.lightSignalRed : self.darkSignalRed }
    static var signalOLEDStandby: NSColor { self.isLight ? NSColor.wenampHex(0xCBD7D3) : self.darkSignalStandby }
    static var textOLEDSecondary: NSColor { self.isLight ? self.lightTextSecondary : self.darkTextSecondary }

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

    static func drawOLEDWell(in rect: NSRect, view: NSView) {
        self.drawRecessedBox(in: rect, view: view, fill: WenampTokens.surfaceOLED, radius: WenampTokens.cornerRadius)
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

    static func drawSourceBadge(_ text: String, in rect: NSRect, view: NSView, isSelectedRow: Bool = false, onOLED: Bool = false) {
        let px = self.hairlineWidth(in: view)
        let path = NSBezierPath(roundedRect: rect, xRadius: 1.0, yRadius: 1.0)
        if onOLED {
            WenampTokens.surfaceOLEDWell.setFill()
            path.fill()
            WenampTokens.edgeOLEDHighlight.setStroke()
            path.lineWidth = px
            path.stroke()
        } else if !isSelectedRow {
            WenampTokens.surfaceControlWell.setFill()
            path.fill()
            WenampTokens.edgeDivider.setStroke()
            path.lineWidth = px
            path.stroke()
        }
        let fg: NSColor = if onOLED {
            WenampTokens.textOLEDSecondary
        } else if isSelectedRow {
            WenampTokens.textPrimary
        } else {
            WenampTokens.textSecondary
        }
        let attr = WenampTokens.attributed(
            text,
            font: WenampTokens.monoFont(size: 5.0, weight: .semibold),
            color: fg,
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
