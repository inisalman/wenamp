import AppKit
import Foundation

@MainActor
public protocol SkinProvider: AnyObject {
    var skinName: String { get }
    var isClassicSpriteSkin: Bool { get }
    func sprite(_ key: SpriteKey) -> NSImage?
    var textSheet: NSImage? { get }
    var viscolors: [NSColor] { get }
    var playlistStyle: PlaylistStyle { get }
    var eqGraphLineColors: [NSColor] { get }
    var eqPreampLineColor: NSColor { get }
    var mainWindowRegion: NSBezierPath? { get }
    var windowShadeRegion: NSBezierPath? { get }
    var equalizerRegion: NSBezierPath? { get }
    var previewImage: NSImage? { get }
}

/// Built-in Wenamp Neo-Retro default skin from docs/design/DESIGN_SPEC.md & tokens.json.
@MainActor
public final class NeoRetroSkin: SkinProvider {
    public let skinName = "Wenamp"
    public let isClassicSpriteSkin = false

    public init() {}

    public func sprite(_: SpriteKey) -> NSImage? { nil }
    public var textSheet: NSImage? { nil }
    public var viscolors: [NSColor] { PlaylistStyle.neoRetroViscolors }
    public var playlistStyle: PlaylistStyle { .neoRetro }
    public var eqGraphLineColors: [NSColor] { [] }
    public var eqPreampLineColor: NSColor { NSColor.wenampHex(0x34E878) }
    public var mainWindowRegion: NSBezierPath? { nil }
    public var windowShadeRegion: NSBezierPath? { nil }
    public var equalizerRegion: NSBezierPath? { nil }
    public var previewImage: NSImage? { nil }
}

/// Sprite-backed classic Winamp 2.x `.wsz` skin.
@MainActor
public final class WinampClassicSkin: SkinProvider {
    private let model: SkinModel
    private let cache = NSCache<NSString, NSImage>()
    private var missingKeys = Set<SpriteKey>()

    public var skinName: String { self.model.name }
    public let isClassicSpriteSkin = true

    public init(model: SkinModel) {
        self.model = model
    }

    public func sprite(_ key: SpriteKey) -> NSImage? {
        let cacheKey = "\(key)" as NSString
        if let cached = self.cache.object(forKey: cacheKey) {
            return cached
        }
        if self.missingKeys.contains(key) {
            return nil
        }

        let info = SpriteCoordinates.resolve(key)
        guard let sheet = self.model.images[info.sheet] else {
            self.missingKeys.insert(key)
            return nil
        }
        let sheetBounds = CGRect(x: 0, y: 0, width: sheet.width, height: sheet.height)
        guard sheetBounds.contains(info.rect),
              let cropped = sheet.cropping(to: info.rect),
              cropped.width == Int(info.rect.width),
              cropped.height == Int(info.rect.height)
        else {
            self.missingKeys.insert(key)
            return nil
        }

        let image = NSImage(cgImage: cropped, size: info.rect.size)
        self.cache.setObject(image, forKey: cacheKey)
        return image
    }

    public var textSheet: NSImage? {
        guard let cg = self.model.images["text"] else { return nil }
        return NSImage(cgImage: cg, size: NSSize(width: cg.width, height: cg.height))
    }

    public var viscolors: [NSColor] { self.model.viscolors }
    public var playlistStyle: PlaylistStyle { self.model.playlistStyle }
    public var eqGraphLineColors: [NSColor] { self.model.eqGraphLineColors }
    public var eqPreampLineColor: NSColor { self.model.eqPreampLineColor }

    public var mainWindowRegion: NSBezierPath? {
        Self.path(from: self.model.mainWindowRegion)
    }

    public var windowShadeRegion: NSBezierPath? {
        Self.path(from: self.model.windowShadeRegion)
    }

    public var equalizerRegion: NSBezierPath? {
        Self.path(from: self.model.equalizerRegion)
    }

    public var previewImage: NSImage? {
        self.sprite(.mainBackground)
    }

    private static func path(from polygons: [[CGPoint]]?) -> NSBezierPath? {
        guard let polygons else { return nil }
        let path = NSBezierPath()
        for poly in polygons where poly.count >= 3 {
            path.move(to: poly[0])
            for point in poly.dropFirst() {
                path.line(to: point)
            }
            path.close()
        }
        return path.isEmpty ? nil : path
    }
}
