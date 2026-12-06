import AppKit
import CoreGraphics
import Foundation

/// All 24 Wonder Design geometric micro-icons (16×16 viewBox, Y-down coordinates)
/// ported directly from `docs/design/assets/icons/*.svg`.
enum WenampIcon: String, CaseIterable, Sendable {
    case brandMark = "brand-mark"
    case chevronDown = "chevron-down"
    case close
    case deckMark = "deck-mark"
    case eject
    case equalizer
    case heart
    case heartFilled = "heart-filled"
    case library
    case lock
    case minimize
    case moon
    case next
    case pause
    case play
    case playlist
    case plus
    case prev
    case repeatIcon = "repeat"
    case repeatOne = "repeat-one"
    case search
    case shade
    case shuffle
    case smartShuffle = "smart-shuffle"
    case stop
    case sun
    case volume

    func makePath() -> (path: CGPath, usesEvenOdd: Bool) {
        let p = CGMutablePath()
        var evenOdd = false

        func rect(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat) {
            p.addRect(CGRect(x: x, y: y, width: w, height: h))
        }

        func poly(_ pts: [(CGFloat, CGFloat)]) {
            guard let first = pts.first else { return }
            p.move(to: CGPoint(x: first.0, y: first.1))
            for pt in pts.dropFirst() {
                p.addLine(to: CGPoint(x: pt.0, y: pt.1))
            }
            p.closeSubpath()
        }

        switch self {
        case .brandMark:
            // Official Wenamp phosphor W mark (docs/design/assets/brand/wenamp-app-mark.svg, 64x42 scaled into 16x16 centered)
            let sx: CGFloat = 16.0 / 64.0
            let sy: CGFloat = 10.5 / 42.0
            let oy: CGFloat = 2.75
            let raw: [(CGFloat, CGFloat)] = [
                (1, 2), (12, 2), (21, 27), (28, 13), (36, 13), (43, 27),
                (52, 2), (63, 2), (49, 40), (40, 40), (32, 25), (24, 40), (15, 40),
            ]
            poly(raw.map { ($0.0 * sx, $0.1 * sy + oy) })

        case .chevronDown:
            poly([(4, 6), (12, 6), (8, 10)])

        case .close:
            poly([(3, 2), (8, 7), (13, 2), (14, 3), (9, 8), (14, 13), (13, 14), (8, 9), (3, 14), (2, 13), (7, 8), (2, 3)])

        case .deckMark:
            rect(2, 10, 2, 4)
            rect(6, 7, 2, 7)
            rect(10, 4, 2, 10)

        case .eject:
            poly([(8, 2), (14, 9), (2, 9)])
            rect(2, 11, 12, 2)

        case .equalizer:
            rect(2, 2, 2, 12)
            rect(0, 7, 6, 3)
            rect(7, 2, 2, 12)
            rect(5, 4, 6, 3)
            rect(12, 2, 2, 12)
            rect(10, 9, 6, 3)

        case .heartFilled:
            p.move(to: CGPoint(x: 8, y: 14))
            p.addLine(to: CGPoint(x: 2, y: 8))
            p.addCurve(to: CGPoint(x: 8, y: 4), control1: CGPoint(x: -2, y: 4), control2: CGPoint(x: 4, y: 0))
            p.addCurve(to: CGPoint(x: 14, y: 8), control1: CGPoint(x: 12, y: 0), control2: CGPoint(x: 18, y: 4))
            p.closeSubpath()

        case .heart:
            evenOdd = true
            // Outer heart
            p.move(to: CGPoint(x: 8, y: 14.2))
            p.addLine(to: CGPoint(x: 2, y: 8.2))
            p.addCurve(to: CGPoint(x: 8, y: 3.1), control1: CGPoint(x: -1.6, y: 4.6), control2: CGPoint(x: 3.4, y: -0.2))
            p.addCurve(to: CGPoint(x: 14, y: 8.2), control1: CGPoint(x: 12.6, y: -0.2), control2: CGPoint(x: 17.6, y: 4.6))
            p.closeSubpath()
            // Inner cutout
            p.move(to: CGPoint(x: 8, y: 12.2))
            p.addLine(to: CGPoint(x: 3.2, y: 7.3))
            p.addCurve(to: CGPoint(x: 8, y: 5.3), control1: CGPoint(x: 0.6, y: 4.6), control2: CGPoint(x: 4.4, y: 1.5))
            p.addCurve(to: CGPoint(x: 12.8, y: 7.3), control1: CGPoint(x: 11.6, y: 1.5), control2: CGPoint(x: 15.4, y: 4.6))
            p.closeSubpath()

        case .library:
            rect(2, 3, 2, 10)
            rect(6, 3, 2, 10)
            poly([(10, 3.5), (12, 2.8), (15, 12.3), (13, 13.0)])

        case .lock:
            evenOdd = true
            // Body + shackle
            rect(2, 7, 12, 7)
            p.addPath(CGPath(
                roundedRect: CGRect(x: 4, y: 1, width: 8, height: 8),
                cornerWidth: 4,
                cornerHeight: 4,
                transform: nil
            ))
            // Shackle inner hole
            p.addPath(CGPath(
                roundedRect: CGRect(x: 6, y: 3, width: 4, height: 6),
                cornerWidth: 2,
                cornerHeight: 2,
                transform: nil
            ))

        case .minimize:
            rect(3, 11, 10, 2)

        case .moon:
            // Clean closed crescent moon (16x16 viewBox, Y-down)
            p.move(to: CGPoint(x: 11.5, y: 2.2))
            p.addCurve(to: CGPoint(x: 3.0, y: 8.5), control1: CGPoint(x: 6.0, y: 1.6), control2: CGPoint(x: 2.6, y: 4.5))
            p.addCurve(to: CGPoint(x: 13.4, y: 11.8), control1: CGPoint(x: 3.5, y: 13.0), control2: CGPoint(x: 9.2, y: 15.2))
            p.addCurve(to: CGPoint(x: 7.4, y: 7.8), control1: CGPoint(x: 10.0, y: 11.8), control2: CGPoint(x: 7.4, y: 10.3))
            p.addCurve(to: CGPoint(x: 11.5, y: 2.2), control1: CGPoint(x: 7.4, y: 5.1), control2: CGPoint(x: 9.0, y: 3.1))
            p.closeSubpath()

        case .next:
            rect(12, 3, 2, 10)
            poly([(2, 3), (11, 8), (2, 13)])

        case .pause:
            rect(3, 2, 4, 12)
            rect(9, 2, 4, 12)

        case .play:
            poly([(4, 2), (14, 8), (4, 14)])

        case .playlist:
            rect(2, 3, 2, 2); rect(6, 3, 8, 2)
            rect(2, 7, 2, 2); rect(6, 7, 8, 2)
            rect(2, 11, 2, 2); rect(6, 11, 8, 2)

        case .plus:
            rect(7, 2, 2, 12)
            rect(2, 7, 12, 2)

        case .prev:
            rect(2, 3, 2, 10)
            poly([(14, 3), (5, 8), (14, 13)])

        case .repeatIcon:
            // Top loop arrow
            poly([(4, 3), (12, 3), (12, 1), (16, 4), (12, 7), (12, 5), (4, 5), (3, 6), (3, 8), (1, 8), (1, 5)])
            // Bottom loop arrow
            poly([(12, 13), (4, 13), (4, 15), (0, 12), (4, 9), (4, 11), (12, 11), (13, 10), (13, 8), (15, 8), (15, 11)])

        case .repeatOne:
            poly([(4, 3), (12, 3), (12, 1), (16, 4), (12, 7), (12, 5), (4, 5), (3, 6), (3, 8), (1, 8), (1, 5)])
            poly([(12, 13), (4, 13), (4, 15), (0, 12), (4, 9), (4, 11), (12, 11), (13, 10), (13, 8), (15, 8), (15, 11)])
            // Central numeral "1"
            poly([(8, 6), (9, 6), (9, 10), (8, 10), (8, 7), (7, 7)])

        case .search:
            evenOdd = true
            p.addEllipse(in: CGRect(x: 1, y: 1, width: 12, height: 12))
            p.addEllipse(in: CGRect(x: 3, y: 3, width: 8, height: 8))
            poly([(10.2, 11.4), (11.4, 10.0), (15.2, 13.4), (14.0, 15.0)])

        case .shade:
            rect(2, 4, 12, 2)
            poly([(4, 11), (8, 7), (12, 11)])

        case .shuffle:
            poly([(1, 4), (5, 4), (7, 6), (6, 8), (4, 6), (1, 6)])
            poly([(1, 11), (4, 11), (9, 4), (12, 4), (12, 2), (16, 5), (12, 8), (12, 6), (10, 6), (5, 13), (1, 13)])
            poly([(9, 9), (11, 11), (12, 11), (12, 9), (16, 12), (12, 15), (12, 13), (9, 13), (8, 11)])

        case .smartShuffle:
            poly([(1, 4), (5, 4), (7, 6), (6, 8), (4, 6), (1, 6)])
            poly([(1, 11), (4, 11), (9, 4), (12, 4), (12, 2), (16, 5), (12, 8), (12, 6), (10, 6), (5, 13), (1, 13)])
            // Smart 4-point diamond accent at bottom-right
            poly([(12, 8), (13, 10), (15, 11), (13, 12), (12, 14), (11, 12), (9, 11), (11, 10)])

        case .stop:
            rect(3, 3, 10, 10)

        case .sun:
            p.addEllipse(in: CGRect(x: 5, y: 5, width: 6, height: 6))
            rect(7.25, 1, 1.5, 2.5)
            rect(7.25, 12.5, 1.5, 2.5)
            rect(1, 7.25, 2.5, 1.5)
            rect(12.5, 7.25, 2.5, 1.5)
            poly([(2.5, 3.6), (3.6, 2.5), (5.2, 4.1), (4.1, 5.2)])
            poly([(10.8, 11.9), (11.9, 10.8), (13.5, 12.4), (12.4, 13.5)])
            poly([(12.4, 2.5), (13.5, 3.6), (11.9, 5.2), (10.8, 4.1)])
            poly([(4.1, 10.8), (5.2, 11.9), (3.6, 13.5), (2.5, 12.4)])

        case .volume:
            poly([(2, 6), (5, 6), (9, 2), (9, 14), (5, 10), (2, 10)])
            // Inner sound wave arc
            p.move(to: CGPoint(x: 11, y: 4))
            p.addCurve(to: CGPoint(x: 11, y: 12), control1: CGPoint(x: 13, y: 6), control2: CGPoint(x: 13, y: 10))
            p.addLine(to: CGPoint(x: 10, y: 11))
            p.addCurve(to: CGPoint(x: 10, y: 5), control1: CGPoint(x: 11.4, y: 9.5), control2: CGPoint(x: 11.4, y: 6.5))
            p.closeSubpath()
            // Outer sound wave arc
            p.move(to: CGPoint(x: 13, y: 2))
            p.addCurve(to: CGPoint(x: 13, y: 14), control1: CGPoint(x: 16.5, y: 5), control2: CGPoint(x: 16.5, y: 11))
            p.addLine(to: CGPoint(x: 12, y: 13))
            p.addCurve(to: CGPoint(x: 12, y: 3), control1: CGPoint(x: 14.8, y: 10.5), control2: CGPoint(x: 14.8, y: 5.5))
            p.closeSubpath()
        }

        return (p, evenOdd)
    }

    /// Draws the icon inside `rect` in a flipped (`isFlipped == true`) graphics context.
    @MainActor
    func draw(in rect: NSRect, color: NSColor) {
        guard let ctx = NSGraphicsContext.current?.cgContext else { return }
        let (path, evenOdd) = self.makePath()
        ctx.saveGState()
        ctx.translateBy(x: rect.minX, y: rect.minY)
        ctx.scaleBy(x: rect.width / 16.0, y: rect.height / 16.0)
        ctx.addPath(path)
        ctx.setFillColor(color.cgColor)
        if evenOdd {
            ctx.fillPath(using: .evenOdd)
        } else {
            ctx.fillPath()
        }
        ctx.restoreGState()
    }

    /// Produces a template `NSImage` (useful for NSMenu / NSStatusItem).
    @MainActor
    func templateImage(size: NSSize = NSSize(width: 14, height: 14)) -> NSImage {
        let img = NSImage(size: size, flipped: true) { rect in
            self.draw(in: rect, color: .labelColor)
            return true
        }
        img.isTemplate = true
        return img
    }
}

/// Loads official Wonder Design Wenamp brand images from bundled resources.
@MainActor
enum WenampBrandAssets {
    static func appMarkImage() -> NSImage? {
        self.loadResourceImage(named: "wenamp-app-mark", ext: "png")
            ?? self.loadRootIcon()
    }

    static func logoLockupImage() -> NSImage? {
        self.loadResourceImage(named: "wenamp-logo", ext: "png")
    }

    private static func loadResourceImage(named name: String, ext: String) -> NSImage? {
        if let bundle = PackageResourceLookup.bundle,
           let url = bundle.url(forResource: name, withExtension: ext, subdirectory: "Brand"),
           let img = NSImage(contentsOf: url)
        {
            return img
        }
        if let url = Bundle.main.url(forResource: name, withExtension: ext, subdirectory: "Brand"),
           let img = NSImage(contentsOf: url)
        {
            return img
        }
        return nil
    }

    private static func loadRootIcon() -> NSImage? {
        if let url = Bundle.main.url(forResource: "AppIcon", withExtension: "icns"),
           let img = NSImage(contentsOf: url)
        {
            return img
        }
        if let bundle = PackageResourceLookup.bundle,
           let url = bundle.url(forResource: "AppIcon", withExtension: "icns"),
           let img = NSImage(contentsOf: url)
        {
            return img
        }
        return nil
    }
}
