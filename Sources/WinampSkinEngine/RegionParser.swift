import CoreGraphics
import Foundation

public enum RegionParser {
    /// Parses a named section (`normal`, `windowshade`, `equalizer`) of `region.txt`
    /// into Y-flipped polygons (macOS bottom-left origin). Hardened against malformed
    /// counts, negative/huge coordinates, and integer overflow from hostile skins.
    public static func parseRegion(
        _ text: String,
        section sectionName: String = "normal",
        windowWidth: CGFloat = 275,
        windowHeight: CGFloat = 116
    ) -> [[CGPoint]]? {
        let ini = IniParser.parse(text)
        guard let section = ini[sectionName.lowercased()],
              let numpointsStr = section["numpoints"],
              let pointlistStr = section["pointlist"]
        else { return nil }

        let counts = numpointsStr
            .split(separator: ",")
            .compactMap { Int($0.trimmingCharacters(in: .whitespaces)) }
        guard !counts.isEmpty else { return nil }

        // Some classic skins separate coordinate pairs with commas AND/OR whitespace:
        // e.g. "0,0 275,0 275,116 0,116" or "0,0,275,0,275,116,0,116".
        let rawNumbers = pointlistStr
            .split { $0 == "," || $0.isWhitespace }
            .compactMap { Double($0) }
        guard rawNumbers.count >= 6 else { return nil }

        var coords: [CGPoint] = []
        coords.reserveCapacity(rawNumbers.count / 2)
        var i = 0
        while i + 1 < rawNumbers.count {
            let rx = rawNumbers[i]
            let ry = rawNumbers[i + 1]
            i += 2
            guard rx.isFinite, ry.isFinite else { continue }
            let clampedX = min(max(rx, 0), Double(windowWidth))
            let clampedY = min(max(ry, 0), Double(windowHeight))
            coords.append(CGPoint(x: clampedX, y: Double(windowHeight) - clampedY))
        }

        var polygons: [[CGPoint]] = []
        var cursor = 0
        for count in counts {
            guard count >= 3, count <= coords.count - cursor else { break }
            polygons.append(Array(coords[cursor ..< (cursor + count)]))
            cursor += count
        }

        return polygons.isEmpty ? nil : polygons
    }

    public static func parseMainWindowRegion(_ text: String, windowHeight: CGFloat = 116) -> [[CGPoint]]? {
        self.parseRegion(text, section: "normal", windowWidth: 275, windowHeight: windowHeight)
    }
}
