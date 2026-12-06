import Foundation
import Testing
@testable import LocalAudioEngine

@Suite("LocalAudioEngine")
struct LocalAudioEngineTests {
    @Test("Supported audio extensions include FLAC and MP3")
    func localAudioExtensionsIncludeFlacAndMp3() {
        #expect(LocalAudioEngineVersion.supportedExtensions.contains("flac"))
        #expect(LocalAudioEngineVersion.supportedExtensions.contains("mp3"))
    }

    @Test("CueSheetParser parses multi-track CUE sheet with CRLF and quoted paths")
    func cueSheetParserMultiTrack() throws {
        let cueText = """
        PERFORMER "Nujabes"\r
        TITLE "Modal Soul"\r
        REM DATE 2005\r
        FILE "Modal Soul.flac" WAVE\r
          TRACK 01 AUDIO\r
            TITLE "Feather"\r
            INDEX 01 00:00:00\r
          TRACK 02 AUDIO\r
            TITLE "Ordinary Joe"\r
            INDEX 01 02:55:30\r
        """
        let sheet = try CueSheetParser.parseText(cueText)
        #expect(sheet.performer == "Nujabes")
        #expect(sheet.title == "Modal Soul")
        #expect(sheet.date == "2005")
        #expect(sheet.files.count == 1)
        #expect(sheet.files[0].path == "Modal Soul.flac")
        #expect(sheet.files[0].tracks.count == 2)
        #expect(sheet.files[0].tracks[0].title == "Feather")
        #expect(sheet.files[0].tracks[1].startFrames == (2 * 60 + 55) * 75 + 30)
        #expect(abs(CueSheet.framesToSeconds(sheet.files[0].tracks[1].startFrames) - 175.4) < 0.001)
    }

    @Test("CueSheetParser rejects TRACK before FILE and missing INDEX 01")
    func cueSheetParserMalformed() {
        #expect(throws: CueParseError.self) {
            _ = try CueSheetParser.parseText("TRACK 01 AUDIO\nINDEX 01 00:00:00\n")
        }
        #expect(throws: CueParseError.self) {
            _ = try CueSheetParser.parseText("FILE \"a.flac\" WAVE\nTRACK 01 AUDIO\nTITLE \"No Index\"\n")
        }
    }

    @Test("M3UParser parses #EXTM3U and .pls playlists")
    func m3uAndPlsParsing() throws {
        let base = URL(fileURLWithPath: "/Music/Album", isDirectory: true)
        let m3u = Data("""
        #EXTM3U
        #EXTINF:298,Daft Punk - Digital Love
        01-digital-love.flac
        https://example.com/ignored-stream.mp3
        /Music/Other/02.mp3
        """.utf8)
        let entries = try M3UParser.parse(data: m3u, baseURL: base, fileExtension: "m3u8")
        #expect(entries.count == 2)
        #expect(entries[0].url.path == "/Music/Album/01-digital-love.flac")
        #expect(entries[0].duration == 298)
        #expect(entries[0].title == "Daft Punk - Digital Love")
        #expect(entries[1].url.path == "/Music/Other/02.mp3")

        let pls = Data("""
        [playlist]
        File2=second.wav
        Title2=Second
        Length2=120
        File1=first.flac
        Title1=First
        Length1=240
        """.utf8)
        let plsEntries = try M3UParser.parse(data: pls, baseURL: base, fileExtension: "pls")
        #expect(plsEntries.count == 2)
        #expect(plsEntries[0].title == "First")
        #expect(plsEntries[1].title == "Second")
    }

    @Test("FlacCueExtractor extracts embedded CUESHEET Vorbis comment and rejects non-FLAC")
    func flacCueExtraction() throws {
        #expect(throws: FlacCueExtractorError.self) {
            _ = try FlacCueExtractor.extractCueSheet(from: Data("RIFF0000".utf8))
        }

        // Build minimal synthetic FLAC stream with one last VORBIS_COMMENT block containing CUESHEET.
        var vorbis = Data()
        let vendor = Data("Wenamp".utf8)
        vorbis.append(Self.u32LE(UInt32(vendor.count)))
        vorbis.append(vendor)
        vorbis.append(Self.u32LE(1))
        let comment = Data("CUESHEET=FILE \"album.flac\" WAVE\nTRACK 01 AUDIO\nINDEX 01 00:00:00".utf8)
        vorbis.append(Self.u32LE(UInt32(comment.count)))
        vorbis.append(comment)

        var flac = Data([0x66, 0x4C, 0x61, 0x43]) // "fLaC"
        flac.append(0x80 | 4) // isLast = true, type = VORBIS_COMMENT (4)
        let len = vorbis.count
        flac.append(UInt8((len >> 16) & 0xFF))
        flac.append(UInt8((len >> 8) & 0xFF))
        flac.append(UInt8(len & 0xFF))
        flac.append(vorbis)

        let extracted = try FlacCueExtractor.extractCueSheet(from: flac)
        #expect(extracted?.contains("TRACK 01 AUDIO") == true)
    }

    @Test("LocalAudioPlayer recovers safely from audio configuration change while idle")
    @MainActor
    func localAudioPlayerHandlesConfigurationChangeSafely() {
        let player = LocalAudioPlayer()
        player.setVolume(0.65)
        player.setBalance(-0.25)
        player.applyEQ(isEnabled: true, preampDB: 2.0, bandGainsDB: [3, 2, 1, 0, 0, 0, 1, 2, 3, 2])
        player.handleAudioConfigurationChange()
        #expect(!player.isPlaying)
        #expect(player.currentTime == 0)
    }

    private static func u32LE(_ value: UInt32) -> Data {
        Data([
            UInt8(value & 0xFF),
            UInt8((value >> 8) & 0xFF),
            UInt8((value >> 16) & 0xFF),
            UInt8((value >> 24) & 0xFF),
        ])
    }
}
