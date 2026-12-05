import AppKit
import CoreGraphics
import Foundation

public enum EqGraphColorsParser {
    /// Samples the 19 EQ response-curve colors (x=115, y=294..312) and the preamp line color
    /// (x=0, y=314) from `eqmain.bmp`. Returns empty lines if missing or magenta key `#FF00FF`.
    public static func parse(from cg: CGImage) -> (lines: [NSColor], preamp: NSColor) {
        let fallbackPreamp = NSColor.wenampHex(0x34E878)
        guard cg.height > 312, cg.width > 115 else { return ([], fallbackPreamp) }

        guard let context = CGContext(
            data: nil,
            width: cg.width,
            height: cg.height,
            bitsPerComponent: 8,
            bytesPerRow: cg.width * 4,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return ([], fallbackPreamp) }

        context.draw(cg, in: CGRect(x: 0, y: 0, width: cg.width, height: cg.height))
        guard let data = context.data else { return ([], fallbackPreamp) }
        let bpr = context.bytesPerRow
        let buffer = data.bindMemory(to: UInt8.self, capacity: bpr * cg.height)

        func rgb(x: Int, y: Int) -> (r: UInt8, g: UInt8, b: UInt8) {
            let offset = y * bpr + x * 4
            return (buffer[offset], buffer[offset + 1], buffer[offset + 2])
        }

        func toColor(_ px: (r: UInt8, g: UInt8, b: UInt8)) -> NSColor {
            NSColor(
                srgbRed: CGFloat(px.r) / 255.0,
                green: CGFloat(px.g) / 255.0,
                blue: CGFloat(px.b) / 255.0,
                alpha: 1
            )
        }

        func isMagentaKey(_ px: (r: UInt8, g: UInt8, b: UInt8)) -> Bool {
            px.r == 255 && px.g == 0 && px.b == 255
        }

        let rawLines = (0..<19).map { rgb(x: 115, y: 294 + $0) }
        let lines: [NSColor] = rawLines.allSatisfy(isMagentaKey) ? [] : rawLines.map(toColor)

        let preamp: NSColor
        if cg.height > 314 {
            let raw = rgb(x: 0, y: 314)
            preamp = isMagentaKey(raw) ? fallbackPreamp : toColor(raw)
        } else {
            preamp = fallbackPreamp
        }

        return (lines, preamp)
    }
}
