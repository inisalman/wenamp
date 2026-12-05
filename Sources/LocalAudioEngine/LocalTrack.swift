import AVFoundation
import Foundation

public struct LocalTrack: Identifiable, Hashable, Sendable {
    public let id: UUID
    public let url: URL
    public let title: String
    public let artist: String
    public let album: String
    public let duration: TimeInterval
    public let cueStart: TimeInterval?
    public let cueEnd: TimeInterval?
    public let bitrateKbps: Int?
    public let sampleRateKHz: Int?
    public let channelCount: Int

    public var sourceBadge: String {
        let ext = self.url.pathExtension.uppercased()
        return ext.isEmpty ? "FILE" : ext
    }

    public init(
        id: UUID = UUID(),
        url: URL,
        title: String,
        artist: String = "Local File",
        album: String = "",
        duration: TimeInterval = 0,
        cueStart: TimeInterval? = nil,
        cueEnd: TimeInterval? = nil,
        bitrateKbps: Int? = nil,
        sampleRateKHz: Int? = nil,
        channelCount: Int = 2
    ) {
        self.id = id
        self.url = url
        self.title = title
        self.artist = artist
        self.album = album
        self.duration = duration
        self.cueStart = cueStart
        self.cueEnd = cueEnd
        self.bitrateKbps = bitrateKbps
        self.sampleRateKHz = sampleRateKHz
        self.channelCount = channelCount
    }
}

public enum LocalTrackLoader {
    public static let audioExtensions: Set<String> = ["mp3", "aac", "m4a", "flac", "wav", "aiff", "aif", "alac"]
    public static let playlistExtensions: Set<String> = ["m3u", "m3u8", "pls"]

    public static func loadTracks(from urls: [URL]) async -> [LocalTrack] {
        var expandedFiles: [URL] = []
        let fm = FileManager.default

        for url in urls {
            var isDir: ObjCBool = false
            guard fm.fileExists(atPath: url.path, isDirectory: &isDir) else { continue }
            if isDir.boolValue {
                expandedFiles.append(contentsOf: Self.collectDirectoryFiles(at: url))
            } else {
                expandedFiles.append(url)
            }
        }

        // If a directory contains both a `.cue` and the referenced audio image, expand the `.cue`
        // and skip duplicating the raw referenced audio file.
        var cueClaimedAudioPaths = Set<String>()
        var tracks: [LocalTrack] = []

        for url in expandedFiles where url.pathExtension.lowercased() == "cue" {
            if let cue = try? CueSheetParser.parse(url: url) {
                let cueTracks = await Self.resolveCueTracks(cue: cue, cueDirectory: url.deletingLastPathComponent())
                for track in cueTracks {
                    cueClaimedAudioPaths.insert(track.url.standardizedFileURL.path)
                }
                tracks.append(contentsOf: cueTracks)
            }
        }

        for url in expandedFiles {
            let ext = url.pathExtension.lowercased()
            if ext == "cue" { continue }

            if Self.playlistExtensions.contains(ext) {
                if let entries = try? M3UParser.parse(url: url) {
                    for entry in entries where fm.fileExists(atPath: entry.url.path) {
                        if let track = await Self.loadSingleAudioFile(url: entry.url, fallbackTitle: entry.title) {
                            tracks.append(track)
                        }
                    }
                }
                continue
            }

            guard Self.audioExtensions.contains(ext) else { continue }
            if cueClaimedAudioPaths.contains(url.standardizedFileURL.path) {
                continue
            }

            // Check for embedded FLAC CUESHEET metadata block.
            if ext == "flac",
               let embeddedCueText = try? FlacCueExtractor.extractCueSheet(from: url),
               let cue = try? CueSheetParser.parseText(embeddedCueText)
            {
                let virtualTracks = await Self.resolveEmbeddedCueTracks(cue: cue, audioURL: url)
                if !virtualTracks.isEmpty {
                    tracks.append(contentsOf: virtualTracks)
                    continue
                }
            }

            if let track = await Self.loadSingleAudioFile(url: url, fallbackTitle: nil) {
                tracks.append(track)
            }
        }

        return tracks
    }

    private static func collectDirectoryFiles(at url: URL) -> [URL] {
        guard let enumerator = FileManager.default.enumerator(
            at: url,
            includingPropertiesForKeys: [.isRegularFileKey],
            options: [.skipsHiddenFiles]
        ) else { return [] }
        var dirFiles: [URL] = []
        for case let fileURL as URL in enumerator {
            let ext = fileURL.pathExtension.lowercased()
            if Self.audioExtensions.contains(ext) || ext == "cue" {
                dirFiles.append(fileURL)
            }
        }
        dirFiles.sort { $0.path.localizedStandardCompare($1.path) == .orderedAscending }
        return dirFiles
    }

    private static func resolveCueTracks(cue: CueSheet, cueDirectory: URL) async -> [LocalTrack] {
        var resolved: [LocalTrack] = []
        for fileEntry in cue.files {
            var audioURL = cueDirectory.appendingPathComponent(fileEntry.path)
            if !FileManager.default.fileExists(atPath: audioURL.path) {
                let basename = fileEntry.path
                    .split { $0 == "/" || $0 == "\\" }
                    .last
                    .map(String.init)
                if let basename, !basename.isEmpty {
                    audioURL = cueDirectory.appendingPathComponent(basename)
                }
                guard FileManager.default.fileExists(atPath: audioURL.path) else { continue }
            }
            let audioMeta = await Self.inspectAudioProperties(url: audioURL)
            for (i, t) in fileEntry.tracks.enumerated() {
                let start = CueSheet.framesToSeconds(t.startFrames)
                let end: TimeInterval? = (i + 1 < fileEntry.tracks.count)
                    ? CueSheet.framesToSeconds(fileEntry.tracks[i + 1].startFrames)
                    : nil
                let duration = max(0, (end ?? audioMeta.duration) - start)
                resolved.append(LocalTrack(
                    url: audioURL,
                    title: t.title ?? "Track \(t.number)",
                    artist: t.performer ?? cue.performer ?? "Unknown Artist",
                    album: cue.title ?? "",
                    duration: duration,
                    cueStart: start,
                    cueEnd: end,
                    bitrateKbps: audioMeta.bitrateKbps,
                    sampleRateKHz: audioMeta.sampleRateKHz,
                    channelCount: audioMeta.channelCount
                ))
            }
        }
        return resolved
    }

    private static func resolveEmbeddedCueTracks(cue: CueSheet, audioURL: URL) async -> [LocalTrack] {
        let audioMeta = await Self.inspectAudioProperties(url: audioURL)
        var resolved: [LocalTrack] = []
        for fileEntry in cue.files {
            for (i, t) in fileEntry.tracks.enumerated() {
                let start = CueSheet.framesToSeconds(t.startFrames)
                let end: TimeInterval? = (i + 1 < fileEntry.tracks.count)
                    ? CueSheet.framesToSeconds(fileEntry.tracks[i + 1].startFrames)
                    : nil
                let duration = max(0, (end ?? audioMeta.duration) - start)
                resolved.append(LocalTrack(
                    url: audioURL,
                    title: t.title ?? "Track \(t.number)",
                    artist: t.performer ?? cue.performer ?? "Unknown Artist",
                    album: cue.title ?? "",
                    duration: duration,
                    cueStart: start,
                    cueEnd: end,
                    bitrateKbps: audioMeta.bitrateKbps,
                    sampleRateKHz: audioMeta.sampleRateKHz,
                    channelCount: audioMeta.channelCount
                ))
            }
        }
        return resolved
    }

    private static func loadSingleAudioFile(url: URL, fallbackTitle: String?) async -> LocalTrack? {
        let asset = AVURLAsset(url: url)
        let audioMeta = await Self.inspectAudioProperties(url: url)
        var title = fallbackTitle ?? url.deletingPathExtension().lastPathComponent
        var artist = "Local Library"
        var album = ""

        if let metadata = try? await asset.load(.commonMetadata) {
            for item in metadata {
                guard let key = item.commonKey else { continue }
                if let value = try? await item.load(.stringValue), !value.isEmpty {
                    switch key {
                    case .commonKeyTitle: title = value
                    case .commonKeyArtist: artist = value
                    case .commonKeyAlbumName: album = value
                    default: break
                    }
                }
            }
        }

        return LocalTrack(
            url: url,
            title: title,
            artist: artist,
            album: album,
            duration: audioMeta.duration,
            bitrateKbps: audioMeta.bitrateKbps,
            sampleRateKHz: audioMeta.sampleRateKHz,
            channelCount: audioMeta.channelCount
        )
    }

    private struct AudioFileProperties {
        let duration: TimeInterval
        let bitrateKbps: Int?
        let sampleRateKHz: Int?
        let channelCount: Int
    }

    private static func inspectAudioProperties(url: URL) async -> AudioFileProperties {
        var duration: TimeInterval = 0
        var sampleRateKHz: Int?
        var channelCount = 2
        var bitrateKbps: Int?

        if let file = try? AVAudioFile(forReading: url) {
            let format = file.fileFormat
            if format.sampleRate > 0 {
                duration = Double(file.length) / format.sampleRate
                sampleRateKHz = Int((format.sampleRate / 1000.0).rounded())
            }
            channelCount = Int(format.channelCount)
            if duration > 0,
               let attrs = try? FileManager.default.attributesOfItem(atPath: url.path),
               let fileSize = attrs[.size] as? NSNumber
            {
                let kbps = Int((Double(fileSize.int64Value) * 8.0 / duration / 1000.0).rounded())
                if kbps > 0 {
                    bitrateKbps = kbps
                }
            }
        } else {
            let asset = AVURLAsset(url: url)
            if let dur = try? await asset.load(.duration), dur.seconds.isFinite {
                duration = dur.seconds
            }
        }

        return AudioFileProperties(
            duration: duration,
            bitrateKbps: bitrateKbps,
            sampleRateKHz: sampleRateKHz,
            channelCount: channelCount
        )
    }
}
