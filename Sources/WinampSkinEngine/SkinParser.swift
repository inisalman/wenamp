import AppKit
import Foundation

public struct SkinParser: Sendable {
    public init() {}

    public func parseSync(contentsOf url: URL) throws -> SkinModel {
        let data = try Data(contentsOf: url)
        let skinName = url.deletingPathExtension().lastPathComponent
        return try self.parse(data: data, name: skinName)
    }

    public func parse(contentsOf url: URL) async throws -> SkinModel {
        let skinName = url.deletingPathExtension().lastPathComponent
        return try await Task.detached(priority: .userInitiated) {
            let data = try Data(contentsOf: url)
            return try self.parse(data: data, name: skinName)
        }.value
    }

    public func parse(data: Data, name: String = "Custom Skin") throws -> SkinModel {
        let entries = try SkinParserUtils.extractZip(data)

        guard SkinParserUtils.loadImage(named: "main", from: entries) != nil else {
            throw SkinParserError.missingRequiredFile("main.bmp")
        }

        let images = SkinParserUtils.loadAllSheets(from: entries)

        let viscolors: [NSColor]
        if let viscolorData = entries["viscolor.txt"],
           let text = Self.decodeText(viscolorData)
        {
            viscolors = ViscolorsParser.parse(text)
        } else {
            viscolors = PlaylistStyle.classicDefaultViscolors
        }

        let playlistStyle: PlaylistStyle
        if let pleditData = entries["pledit.txt"],
           let text = Self.decodeText(pleditData)
        {
            playlistStyle = PlaylistStyleParser.parse(text)
        } else {
            playlistStyle = .classicDefault
        }

        let mainRegion: [[CGPoint]]?
        let shadeRegion: [[CGPoint]]?
        let eqRegion: [[CGPoint]]?
        if let regionData = entries["region.txt"],
           let text = Self.decodeText(regionData)
        {
            mainRegion = RegionParser.parseRegion(text, section: "normal", windowWidth: 275, windowHeight: 116)
            shadeRegion = RegionParser.parseRegion(text, section: "windowshade", windowWidth: 275, windowHeight: 14)
            eqRegion = RegionParser.parseRegion(text, section: "equalizer", windowWidth: 275, windowHeight: 116)
        } else {
            mainRegion = nil
            shadeRegion = nil
            eqRegion = nil
        }

        let eqGraphLines: [NSColor]
        let eqPreampLine: NSColor
        if let eqmain = images["eqmain"] {
            let parsed = EqGraphColorsParser.parse(from: eqmain)
            eqGraphLines = parsed.lines
            eqPreampLine = parsed.preamp
        } else {
            eqGraphLines = []
            eqPreampLine = NSColor.wenampHex(0x34E878)
        }

        return SkinModel(
            name: name,
            images: images,
            viscolors: viscolors,
            playlistStyle: playlistStyle,
            mainWindowRegion: mainRegion,
            windowShadeRegion: shadeRegion,
            equalizerRegion: eqRegion,
            eqGraphLineColors: eqGraphLines,
            eqPreampLineColor: eqPreampLine
        )
    }

    private static func decodeText(_ data: Data) -> String? {
        String(data: data, encoding: .utf8)
            ?? String(data: data, encoding: .windowsCP1252)
            ?? String(data: data, encoding: .isoLatin1)
    }
}
