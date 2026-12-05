import AppKit
import Foundation

public enum ViscolorsParser {
    /// Parses classic `viscolor.txt` into 24 NSColors (background, dots, 16 spectrum top-to-bottom,
    /// 5 oscilloscope, 1 peak dot). Invalid or missing lines fall back to `classicDefaultViscolors`.
    public static func parse(_ text: String) -> [NSColor] {
        var colors = PlaylistStyle.classicDefaultViscolors
        let normalized = text
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
            .replacingOccurrences(of: "\u{FEFF}", with: "")

        var colorIndex = 0
        for rawLine in normalized.split(separator: "\n", omittingEmptySubsequences: false) {
            guard colorIndex < 24 else { break }
            let line = String(rawLine)
            if let rgb = Self.extractRGB(from: line) {
                colors[colorIndex] = NSColor(
                    srgbRed: CGFloat(min(255, max(0, rgb.0))) / 255.0,
                    green: CGFloat(min(255, max(0, rgb.1))) / 255.0,
                    blue: CGFloat(min(255, max(0, rgb.2))) / 255.0,
                    alpha: 1
                )
                colorIndex += 1
            }
        }

        return colors
    }

    private static func extractRGB(from line: String) -> (Int, Int, Int)? {
        let trimmed = line.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty,
              let first = trimmed.unicodeScalars.first,
              CharacterSet.decimalDigits.contains(first)
        else { return nil }

        // Strip trailing `// comment` or `; comment` if present.
        var body = trimmed
        if let commentRange = body.range(of: "//") {
            body = String(body[..<commentRange.lowerBound])
        }
        if let semiIndex = body.firstIndex(of: ";") {
            body = String(body[..<semiIndex])
        }

        let tokens = body.split { $0 == "," || $0 == " " || $0 == "\t" }
        guard tokens.count >= 3,
              let r = Int(tokens[0]),
              let g = Int(tokens[1]),
              let b = Int(tokens[2])
        else { return nil }

        return (r, g, b)
    }

    /// Exports 24 colors into standard Winamp `viscolor.txt` format (`r,g,b` per line).
    public static func serialize(_ colors: [NSColor]) -> String {
        let padded = (0..<24).map { idx -> NSColor in
            idx < colors.count ? colors[idx] : PlaylistStyle.neoRetroViscolors[idx]
        }
        return padded.map { color in
            let srgb = color.usingColorSpace(.sRGB) ?? color
            let r = Int((srgb.redComponent * 255.0).rounded())
            let g = Int((srgb.greenComponent * 255.0).rounded())
            let b = Int((srgb.blueComponent * 255.0).rounded())
            return "\(r),\(g),\(b)"
        }.joined(separator: "\n")
    }
}
