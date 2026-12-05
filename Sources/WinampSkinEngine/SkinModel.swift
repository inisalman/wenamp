import AppKit
import Foundation

public struct PlaylistStyle: @unchecked Sendable, Equatable {
    public let normal: NSColor
    public let current: NSColor
    public let normalBG: NSColor
    public let selectedBG: NSColor
    public let font: String
    public let mbBG: NSColor
    public let mbFG: NSColor

    public init(
        normal: NSColor,
        current: NSColor,
        normalBG: NSColor,
        selectedBG: NSColor,
        font: String,
        mbBG: NSColor = NSColor(srgbRed: 0x15 / 255.0, green: 0x18 / 255.0, blue: 0x1E / 255.0, alpha: 1),
        mbFG: NSColor = NSColor(srgbRed: 0xDD / 255.0, green: 0xE3 / 255.0, blue: 0xEC / 255.0, alpha: 1)
    ) {
        self.normal = normal
        self.current = current
        self.normalBG = normalBG
        self.selectedBG = selectedBG
        self.font = font
        self.mbBG = mbBG
        self.mbFG = mbFG
    }

    /// Wenamp Neo-Retro default playlist palette from docs/design/tokens.json.
    public static let neoRetro = PlaylistStyle(
        normal: NSColor.wenampHex(0xDDE3EC),
        current: NSColor.wenampHex(0x34E878),
        normalBG: NSColor.wenampHex(0x0A0D10),
        selectedBG: NSColor.wenampHex(0x263B59),
        font: "SF Mono",
        mbBG: NSColor.wenampHex(0x15181E),
        mbFG: NSColor.wenampHex(0xDDE3EC)
    )

    /// Classic fallback when a .wsz omits pledit.txt.
    public static let classicDefault = PlaylistStyle(
        normal: NSColor(srgbRed: 0, green: 1, blue: 0, alpha: 1),
        current: .white,
        normalBG: .black,
        selectedBG: NSColor(srgbRed: 0, green: 0, blue: 1, alpha: 1),
        font: "Arial",
        mbBG: .black,
        mbFG: NSColor(srgbRed: 0, green: 1, blue: 0, alpha: 1)
    )

    /// Wenamp Neo-Retro 24-entry viscolor.txt palette from docs/design/tokens.json.
    public static let neoRetroViscolors: [NSColor] = [
        NSColor.wenampHex(0x0A0D10), // 0: background
        NSColor.wenampHex(0x272E38), // 1: dots
        NSColor.wenampHex(0xFF4D4D), // 2: spectrum top (red)
        NSColor.wenampHex(0xFF4D4D), // 3
        NSColor.wenampHex(0xF5A623), // 4: upper amber
        NSColor.wenampHex(0xF5A623), // 5
        NSColor.wenampHex(0xF5A623), // 6
        NSColor.wenampHex(0xF5A623), // 7
        NSColor.wenampHex(0x34E878), // 8..17: phosphor green
        NSColor.wenampHex(0x34E878),
        NSColor.wenampHex(0x34E878),
        NSColor.wenampHex(0x34E878),
        NSColor.wenampHex(0x34E878),
        NSColor.wenampHex(0x34E878),
        NSColor.wenampHex(0x34E878),
        NSColor.wenampHex(0x34E878),
        NSColor.wenampHex(0x34E878),
        NSColor.wenampHex(0x34E878),
        NSColor.wenampHex(0x34E878), // 18..22: oscilloscope
        NSColor.wenampHex(0x34E878),
        NSColor.wenampHex(0x34E878),
        NSColor.wenampHex(0x34E878),
        NSColor.wenampHex(0x34E878),
        NSColor.wenampHex(0x34E878), // 23: peak dot
    ]

    /// Classic Winamp 24-entry viscolor fallback for .wsz skins missing viscolor.txt.
    public static let classicDefaultViscolors: [NSColor] = [
        NSColor(srgbRed: 0 / 255, green: 0 / 255, blue: 0 / 255, alpha: 1),
        NSColor(srgbRed: 24 / 255, green: 33 / 255, blue: 41 / 255, alpha: 1),
        NSColor(srgbRed: 239 / 255, green: 49 / 255, blue: 16 / 255, alpha: 1),
        NSColor(srgbRed: 206 / 255, green: 41 / 255, blue: 16 / 255, alpha: 1),
        NSColor(srgbRed: 214 / 255, green: 90 / 255, blue: 0 / 255, alpha: 1),
        NSColor(srgbRed: 214 / 255, green: 102 / 255, blue: 0 / 255, alpha: 1),
        NSColor(srgbRed: 214 / 255, green: 115 / 255, blue: 0 / 255, alpha: 1),
        NSColor(srgbRed: 198 / 255, green: 123 / 255, blue: 8 / 255, alpha: 1),
        NSColor(srgbRed: 222 / 255, green: 165 / 255, blue: 24 / 255, alpha: 1),
        NSColor(srgbRed: 214 / 255, green: 181 / 255, blue: 33 / 255, alpha: 1),
        NSColor(srgbRed: 189 / 255, green: 222 / 255, blue: 41 / 255, alpha: 1),
        NSColor(srgbRed: 148 / 255, green: 222 / 255, blue: 33 / 255, alpha: 1),
        NSColor(srgbRed: 41 / 255, green: 206 / 255, blue: 16 / 255, alpha: 1),
        NSColor(srgbRed: 50 / 255, green: 190 / 255, blue: 16 / 255, alpha: 1),
        NSColor(srgbRed: 57 / 255, green: 181 / 255, blue: 16 / 255, alpha: 1),
        NSColor(srgbRed: 49 / 255, green: 156 / 255, blue: 8 / 255, alpha: 1),
        NSColor(srgbRed: 41 / 255, green: 148 / 255, blue: 0 / 255, alpha: 1),
        NSColor(srgbRed: 24 / 255, green: 132 / 255, blue: 8 / 255, alpha: 1),
        NSColor(srgbRed: 255 / 255, green: 255 / 255, blue: 255 / 255, alpha: 1),
        NSColor(srgbRed: 214 / 255, green: 214 / 255, blue: 222 / 255, alpha: 1),
        NSColor(srgbRed: 181 / 255, green: 189 / 255, blue: 189 / 255, alpha: 1),
        NSColor(srgbRed: 160 / 255, green: 170 / 255, blue: 175 / 255, alpha: 1),
        NSColor(srgbRed: 148 / 255, green: 156 / 255, blue: 165 / 255, alpha: 1),
        NSColor(srgbRed: 150 / 255, green: 150 / 255, blue: 150 / 255, alpha: 1),
    ]
}

public struct SkinModel: @unchecked Sendable {
    public let name: String
    public let images: [String: CGImage]
    public let viscolors: [NSColor]
    public let playlistStyle: PlaylistStyle
    public let mainWindowRegion: [[CGPoint]]?
    public let windowShadeRegion: [[CGPoint]]?
    public let equalizerRegion: [[CGPoint]]?
    public let eqGraphLineColors: [NSColor]
    public let eqPreampLineColor: NSColor

    public init(
        name: String,
        images: [String: CGImage],
        viscolors: [NSColor],
        playlistStyle: PlaylistStyle,
        mainWindowRegion: [[CGPoint]]?,
        windowShadeRegion: [[CGPoint]]? = nil,
        equalizerRegion: [[CGPoint]]? = nil,
        eqGraphLineColors: [NSColor],
        eqPreampLineColor: NSColor
    ) {
        self.name = name
        self.images = images
        self.viscolors = viscolors
        self.playlistStyle = playlistStyle
        self.mainWindowRegion = mainWindowRegion
        self.windowShadeRegion = windowShadeRegion
        self.equalizerRegion = equalizerRegion
        self.eqGraphLineColors = eqGraphLineColors
        self.eqPreampLineColor = eqPreampLineColor
    }
}

public enum SkinParserError: LocalizedError, Sendable {
    case invalidArchive
    case missingRequiredFile(String)
    case corruptedImage(String)

    public var errorDescription: String? {
        switch self {
        case .invalidArchive:
            "Skin file is not a valid ZIP/.wsz archive."
        case let .missingRequiredFile(name):
            "Required skin file missing: \(name)"
        case let .corruptedImage(name):
            "Could not decode skin image: \(name)"
        }
    }
}

public extension NSColor {
    static func wenampHex(_ rgb: UInt32, alpha: CGFloat = 1.0) -> NSColor {
        NSColor(
            srgbRed: CGFloat((rgb >> 16) & 0xFF) / 255.0,
            green: CGFloat((rgb >> 8) & 0xFF) / 255.0,
            blue: CGFloat(rgb & 0xFF) / 255.0,
            alpha: alpha
        )
    }
}
