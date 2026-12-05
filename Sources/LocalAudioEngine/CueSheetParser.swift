import Foundation

public enum CueSheetParser {
    public static func parse(url: URL) throws -> CueSheet {
        let data = try Data(contentsOf: url)
        return try self.parse(data)
    }

    public static func parse(_ data: Data) throws -> CueSheet {
        let decoded = try CueDecoder.decode(data)
        return try self.parseText(decoded.text)
    }

    public static func parseText(_ text: String) throws -> CueSheet {
        var title: String?
        var performer: String?
        var genre: String?
        var date: String?

        struct PendingFile {
            var path: String
            var format: String
            var tracks: [CueTrack] = []
        }
        struct PendingTrack {
            var number: Int
            var title: String?
            var performer: String?
            var startFrames: Int?
        }

        var files: [PendingFile] = []
        var currentFile: PendingFile?
        var currentTrack: PendingTrack?
        var lastTrackLine = 0
        var lastFileLine = 0

        func flushTrack(at line: Int) throws {
            guard let t = currentTrack else { return }
            guard let start = t.startFrames else {
                throw CueParseError.malformed(line: line, reason: "TRACK \(t.number) missing INDEX 01")
            }
            currentFile?.tracks.append(CueTrack(
                number: t.number,
                title: t.title,
                performer: t.performer,
                startFrames: start
            ))
            currentTrack = nil
        }

        func flushFile(at line: Int) throws {
            try flushTrack(at: line)
            if let f = currentFile { files.append(f) }
            currentFile = nil
        }

        for (idx, raw) in Self.splitLines(text).enumerated() {
            let line = raw.trimmingCharacters(in: .whitespaces)
            if line.isEmpty { continue }
            let lineNo = idx + 1
            let (keyword, rest) = Self.splitKeyword(line)
            switch keyword.uppercased() {
            case "TITLE":
                if currentTrack != nil { currentTrack?.title = Self.unquote(rest) }
                else { title = Self.unquote(rest) }
            case "PERFORMER":
                if currentTrack != nil { currentTrack?.performer = Self.unquote(rest) }
                else { performer = Self.unquote(rest) }
            case "REM":
                let (subKey, subRest) = Self.splitKeyword(rest)
                switch subKey.uppercased() {
                case "GENRE": genre = Self.unquote(subRest)
                case "DATE": date = Self.unquote(subRest)
                default: break
                }
            case "FILE":
                try flushFile(at: lastTrackLine > 0 ? lastTrackLine : (lastFileLine > 0 ? lastFileLine : lineNo))
                let (pathPart, formatPart) = Self.splitFileLine(rest)
                currentFile = PendingFile(path: pathPart, format: formatPart.uppercased())
                lastFileLine = lineNo
                lastTrackLine = 0
            case "TRACK":
                guard currentFile != nil else {
                    throw CueParseError.malformed(line: lineNo, reason: "TRACK before FILE")
                }
                try flushTrack(at: lastTrackLine > 0 ? lastTrackLine : lineNo)
                let (numStr, _) = Self.splitKeyword(rest)
                guard let num = Int(numStr) else {
                    throw CueParseError.malformed(line: lineNo, reason: "invalid TRACK number '\(numStr)'")
                }
                currentTrack = PendingTrack(number: num)
                lastTrackLine = lineNo
            case "INDEX":
                guard currentTrack != nil else {
                    throw CueParseError.malformed(line: lineNo, reason: "INDEX outside TRACK")
                }
                let (idxStr, timeStr) = Self.splitKeyword(rest)
                guard let indexNo = Int(idxStr) else {
                    throw CueParseError.malformed(line: lineNo, reason: "invalid INDEX number '\(idxStr)'")
                }
                if indexNo == 1 {
                    guard let f = Self.parseTimecode(timeStr) else {
                        throw CueParseError.malformed(line: lineNo, reason: "invalid timecode '\(timeStr)'")
                    }
                    currentTrack?.startFrames = f
                }
            default:
                break
            }
        }
        try flushFile(at: lastTrackLine > 0 ? lastTrackLine : lastFileLine)

        guard !files.isEmpty, files.contains(where: { !$0.tracks.isEmpty }) else {
            throw CueParseError.noTracks
        }
        let resolvedFiles = files.map { CueFile(path: $0.path, format: $0.format, tracks: $0.tracks) }
        return CueSheet(title: title, performer: performer, genre: genre, date: date, files: resolvedFiles)
    }

    private static func splitLines(_ text: String) -> [String] {
        var out: [String] = []
        var current = ""
        let scalars = Array(text.unicodeScalars)
        var i = 0
        while i < scalars.count {
            let c = scalars[i]
            if c == "\r" {
                out.append(current)
                current = ""
                i += 1
                if i < scalars.count, scalars[i] == "\n" { i += 1 }
                continue
            }
            if c == "\n" {
                out.append(current)
                current = ""
                i += 1
                continue
            }
            current.unicodeScalars.append(c)
            i += 1
        }
        if !current.isEmpty { out.append(current) }
        return out
    }

    public static func splitFileLine(_ s: String) -> (String, String) {
        let t = s.trimmingCharacters(in: .whitespaces)
        if t.first == "\"" {
            if let closing = t.dropFirst().firstIndex(of: "\"") {
                let path = String(t[t.index(after: t.startIndex) ..< closing])
                let rest = String(t[t.index(after: closing)...]).trimmingCharacters(in: .whitespaces)
                return (path, rest)
            }
            return (String(t.dropFirst()), "")
        }
        return self.splitKeyword(t)
    }

    public static func parseTimecode(_ s: String) -> Int? {
        let parts = s.split(separator: ":")
        guard parts.count == 3,
              let m = Int(parts[0]), let sec = Int(parts[1]), let f = Int(parts[2]),
              m >= 0, m < 1_000_000, sec >= 0, sec < 60, f >= 0, f < 75
        else { return nil }
        return ((m * 60) + sec) * 75 + f
    }

    public static func splitKeyword(_ s: String) -> (String, String) {
        guard let space = s.firstIndex(where: { $0 == " " || $0 == "\t" }) else {
            return (s, "")
        }
        let head = String(s[..<space])
        let tail = String(s[s.index(after: space)...]).trimmingCharacters(in: .whitespaces)
        return (head, tail)
    }

    public static func unquote(_ s: String) -> String {
        let t = s.trimmingCharacters(in: .whitespaces)
        if t.count >= 2, t.first == "\"", t.last == "\"" {
            return String(t.dropFirst().dropLast())
        }
        return t
    }
}

public enum FlacCueExtractorError: Error, Sendable {
    case notFlac
    case truncated
}

public enum FlacCueExtractor {
    public static func extractCueSheet(from url: URL) throws -> String? {
        let data = try Data(contentsOf: url, options: .mappedIfSafe)
        return try self.extractCueSheet(from: data)
    }

    public static func extractCueSheet(from data: Data) throws -> String? {
        guard data.count >= 4,
              data[0] == 0x66, data[1] == 0x4C, data[2] == 0x61, data[3] == 0x43
        else {
            throw FlacCueExtractorError.notFlac
        }
        var cursor = 4
        while cursor + 4 <= data.count {
            let header = data[cursor]
            let isLast = (header & 0x80) != 0
            let type = Int(header & 0x7F)
            let len = (Int(data[cursor + 1]) << 16)
                | (Int(data[cursor + 2]) << 8)
                | Int(data[cursor + 3])
            cursor += 4
            guard cursor + len <= data.count else { throw FlacCueExtractorError.truncated }
            let block = data.subdata(in: cursor ..< (cursor + len))
            cursor += len

            if type == 4, let cue = self.parseVorbisCueSheet(block) {
                return cue
            }
            if isLast { break }
        }
        return nil
    }

    private static func parseVorbisCueSheet(_ data: Data) -> String? {
        var p = 0
        guard p + 4 <= data.count else { return nil }
        let vendorLen = Int(Self.readUInt32LE(data, at: p)); p += 4
        guard p + vendorLen <= data.count else { return nil }
        p += vendorLen
        guard p + 4 <= data.count else { return nil }
        let count = Int(Self.readUInt32LE(data, at: p)); p += 4
        for _ in 0 ..< count {
            guard p + 4 <= data.count else { return nil }
            let len = Int(Self.readUInt32LE(data, at: p)); p += 4
            guard p + len <= data.count else { return nil }
            let raw = data.subdata(in: p ..< (p + len))
            p += len
            guard let s = String(data: raw, encoding: .utf8) else { continue }
            if let eq = s.firstIndex(of: "=") {
                if s[..<eq].uppercased() == "CUESHEET" {
                    return String(s[s.index(after: eq)...])
                }
            }
        }
        return nil
    }

    private static func readUInt32LE(_ data: Data, at offset: Int) -> UInt32 {
        UInt32(data[data.startIndex + offset])
            | (UInt32(data[data.startIndex + offset + 1]) << 8)
            | (UInt32(data[data.startIndex + offset + 2]) << 16)
            | (UInt32(data[data.startIndex + offset + 3]) << 24)
    }
}
