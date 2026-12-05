import AppKit
import CoreGraphics
import Foundation
import Testing
import ZIPFoundation
@testable import WinampSkinEngine

@Suite("WinampSkinEngine & Docking Geometry")
struct WinampSkinEngineTests {
    @Test("ZIP header check works")
    func zipHeaderCheckWorks() {
        #expect(WinampSkinEngineVersion.isValidZipHeader(Data([0x50, 0x4B, 0x03, 0x04])))
        #expect(!WinampSkinEngineVersion.isValidZipHeader(Data([0x00, 0x01, 0x02, 0x03])))
    }

    @Test("IniParser handles BOM, CRLF, comments, and quoted values")
    func iniParserHandlesRealWorldSkins() {
        let raw = "\u{FEFF}; comment\r\n[Text]\r\nNormal=#DDE3EC\r\nFont=\"SF Mono\"\r\nCurrent=34E878\r\n"
        let parsed = IniParser.parse(raw)
        #expect(parsed["text"]?["normal"] == "#DDE3EC")
        #expect(parsed["text"]?["font"] == "SF Mono")
        #expect(parsed["text"]?["current"] == "34E878")
    }

    @Test("PlaylistStyleParser parses Neo-Retro pledit.txt values")
    func playlistStyleParser() {
        let text = """
        [Text]
        Normal=#DDE3EC
        Current=#34E878
        NormalBG=#0A0D10
        SelectedBG=#263B59
        Font=SF Mono
        MbBG=#15181E
        MbFG=#DDE3EC
        """
        let style = PlaylistStyleParser.parse(text)
        #expect(style.font == "SF Mono")
        #expect(style.current.usingColorSpace(.sRGB)?.greenComponent ?? 0 > 0.85)
        #expect(style.normalBG.usingColorSpace(.sRGB)?.redComponent ?? 1 < 0.1)
    }

    @Test("ViscolorsParser skips comments, handles CRLF, and round-trips Neo-Retro palette")
    func viscolorsParserRoundTrip() {
        let serialized = ViscolorsParser.serialize(PlaylistStyle.neoRetroViscolors)
        let withComments = "// Wenamp Neo-Retro viscolor\r\n\r\n" + serialized.replacingOccurrences(of: "\n", with: "\r\n")
        let parsed = ViscolorsParser.parse(withComments)
        #expect(parsed.count == 24)
        // Index 2 is peak red (#FF4D4D)
        let topColor = parsed[2].usingColorSpace(.sRGB)!
        #expect(topColor.redComponent > 0.95)
        #expect(topColor.greenComponent < 0.35)
        // Index 8 is phosphor green (#34E878)
        let midColor = parsed[8].usingColorSpace(.sRGB)!
        #expect(midColor.greenComponent > 0.85)
    }

    @Test("RegionParser flips Y coordinates and defends against malformed/overflow counts")
    func regionParserHardening() {
        let valid = """
        [Normal]
        NumPoints=4
        PointList=0,0 275,0 275,116 0,116
        """
        let polys = RegionParser.parseMainWindowRegion(valid)
        #expect(polys?.count == 1)
        #expect(polys?[0].count == 4)
        #expect(polys?[0][0] == CGPoint(x: 0, y: 116))
        #expect(polys?[0][2] == CGPoint(x: 275, y: 0))

        let hostile = """
        [Normal]
        NumPoints=999999999999999999,2,-5
        PointList=0,0 10,10
        """
        #expect(RegionParser.parseMainWindowRegion(hostile) == nil)
    }

    @Test("SkinParser loads a case-insensitive nested .wsz archive and rejects missing main.bmp")
    func skinParserEndToEnd() throws {
        // Create a valid 275x116 PNG image for MAIN.BMP (tests tolerant CGImageSource decoding too).
        let pngData = try Self.makeSolidPNG(width: 275, height: 116)
        let archive = try Archive(accessMode: .create)
        try archive.addEntry(with: "MySkin/MAIN.BMP", type: .file, uncompressedSize: Int64(pngData.count), provider: { pos, size in
            pngData.subdata(in: Int(pos) ..< Int(pos) + size)
        })
        let pledit = Data("[Text]\nNormal=#FFFFFF\nCurrent=#34E878\n".utf8)
        try archive.addEntry(with: "MySkin/PLEDIT.TXT", type: .file, uncompressedSize: Int64(pledit.count), provider: { pos, size in
            pledit.subdata(in: Int(pos) ..< Int(pos) + size)
        })
        let wszData = archive.data!

        let model = try SkinParser().parse(data: wszData, name: "TestSkin")
        #expect(model.name == "TestSkin")
        #expect(model.images["main"]?.width == 275)
        #expect(model.images["main"]?.height == 116)

        // Archive missing main.bmp must fail with missingRequiredFile
        let badArchive = try Archive(accessMode: .create)
        try badArchive.addEntry(with: "pledit.txt", type: .file, uncompressedSize: Int64(pledit.count), provider: { pos, size in
            pledit.subdata(in: Int(pos) ..< Int(pos) + size)
        })
        #expect(throws: SkinParserError.self) {
            _ = try SkinParser().parse(data: badArchive.data!)
        }

        // Invalid ZIP data must fail with invalidArchive
        #expect(throws: SkinParserError.self) {
            _ = try SkinParser().parse(data: Data("not a zip".utf8))
        }
    }

    @Test("TextSpriteRenderer resolves ASCII, uppercase, and accented Latin glyphs")
    func textSpriteGlyphLookup() {
        #expect(TextSpriteRenderer.glyphRect(for: "A") == TextSpriteRenderer.glyphRect(for: "a"))
        #expect(TextSpriteRenderer.glyphRect(for: "é") == TextSpriteRenderer.glyphRect(for: "e"))
        #expect(TextSpriteRenderer.width(of: "WENAMP") == 30)
    }

    @Test("WindowDockingGeometry snaps to 0pt gap, tracks connected cluster, and reflows Shade")
    func dockingAndShadeReflowMath() {
        let mainRect = CGRect(x: 100, y: 500, width: 275, height: 116)
        let eqRect = CGRect(x: 100, y: 384, width: 275, height: 116)
        let plRect = CGRect(x: 100, y: 152, width: 275, height: 232)
        let detachedML = CGRect(x: 420, y: 326, width: 480, height: 290)

        // Snap EQ dragged 6pt below Main back to exact 0pt dock
        let snapped = WindowDockingGeometry.snappedOrigin(
            proposedOrigin: CGPoint(x: 105, y: 378),
            size: CGSize(width: 275, height: 116),
            peers: [mainRect],
            screenVisibleFrame: CGRect(x: 0, y: 0, width: 1440, height: 900),
            threshold: 10
        )
        #expect(snapped == CGPoint(x: 100, y: 384))

        // Connected cluster from Main includes EQ and Playlist, excludes detached Media Library
        let allRects = [
            "main": mainRect,
            "eq": eqRect,
            "pl": plRect,
            "ml": detachedML,
        ]
        let cluster = WindowDockingGeometry.connectedCluster(from: "main", rects: allRects)
        #expect(cluster == Set(["main", "eq", "pl"]))

        // Shading Main (116 -> 14) moves EQ and Playlist UP by 102pt
        let reflow = WindowDockingGeometry.reflowOriginsAfterHeightChange(
            changedID: "main",
            oldRect: mainRect,
            newHeight: 14,
            allRects: allRects
        )
        #expect(reflow["eq"] == CGPoint(x: 100, y: 486))
        #expect(reflow["pl"] == CGPoint(x: 100, y: 254))
        #expect(reflow["ml"] == nil)

        // Playlist tiled resize snaps to 275 + 25k x 116 + 29m
        let tiled = WindowDockingGeometry.snapPlaylistSize(CGSize(width: 310, height: 245))
        #expect(tiled == CGSize(width: 300, height: 232))
    }

    private static func makeSolidPNG(width: Int, height: Int) throws -> Data {
        let rep = NSBitmapImageRep(
            bitmapDataPlanes: nil,
            pixelsWide: width,
            pixelsHigh: height,
            bitsPerSample: 8,
            samplesPerPixel: 4,
            hasAlpha: true,
            isPlanar: false,
            colorSpaceName: .deviceRGB,
            bytesPerRow: 0,
            bitsPerPixel: 0
        )!
        return rep.representation(using: .png, properties: [:])!
    }
}
