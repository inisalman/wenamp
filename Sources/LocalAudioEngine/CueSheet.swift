import Foundation

public struct CueSheet: Equatable, Sendable {
    public let title: String?
    public let performer: String?
    public let genre: String?
    public let date: String?
    public let files: [CueFile]

    public init(title: String?, performer: String?, genre: String?, date: String?, files: [CueFile]) {
        self.title = title
        self.performer = performer
        self.genre = genre
        self.date = date
        self.files = files
    }

    public static func framesToSeconds(_ frames: Int) -> Double {
        Double(frames) / 75.0
    }
}

public struct CueFile: Equatable, Sendable {
    public let path: String
    public let format: String
    public let tracks: [CueTrack]

    public init(path: String, format: String, tracks: [CueTrack]) {
        self.path = path
        self.format = format
        self.tracks = tracks
    }
}

public struct CueTrack: Equatable, Sendable {
    public let number: Int
    public let title: String?
    public let performer: String?
    public let startFrames: Int

    public init(number: Int, title: String?, performer: String?, startFrames: Int) {
        self.number = number
        self.title = title
        self.performer = performer
        self.startFrames = startFrames
    }
}

public enum CueParseError: Error, Equatable, Sendable {
    case encoding
    case malformed(line: Int, reason: String)
    case noTracks
}

public enum CueDecoder {
    public struct Result: Sendable {
        public let text: String
        public let encoding: String.Encoding
    }

    public static func decode(_ data: Data) throws -> Result {
        if data.starts(with: [0xEF, 0xBB, 0xBF]) {
            let body = data.dropFirst(3)
            guard let s = String(data: body, encoding: .utf8) else { throw CueParseError.encoding }
            return Result(text: s, encoding: .utf8)
        }
        if data.starts(with: [0xFF, 0xFE]) {
            let body = data.dropFirst(2)
            guard let s = String(data: body, encoding: .utf16LittleEndian) else { throw CueParseError.encoding }
            return Result(text: s, encoding: .utf16LittleEndian)
        }
        if data.starts(with: [0xFE, 0xFF]) {
            let body = data.dropFirst(2)
            guard let s = String(data: body, encoding: .utf16BigEndian) else { throw CueParseError.encoding }
            return Result(text: s, encoding: .utf16BigEndian)
        }

        if let s = String(data: data, encoding: .utf8), s.utf8.count == data.count {
            return Result(text: s, encoding: .utf8)
        }

        let candidates: [NSNumber] = [
            NSNumber(value: String.Encoding.shiftJIS.rawValue),
            NSNumber(value: String.Encoding.windowsCP1251.rawValue),
            NSNumber(value: String.Encoding.windowsCP1252.rawValue),
            NSNumber(value: String.Encoding.isoLatin1.rawValue),
        ]
        var converted: NSString?
        var lossy: ObjCBool = false
        let recognized = NSString.stringEncoding(
            for: data,
            encodingOptions: [
                .suggestedEncodingsKey: candidates,
                .useOnlySuggestedEncodingsKey: true,
            ],
            convertedString: &converted,
            usedLossyConversion: &lossy
        )
        if recognized != 0, let s = converted as String? {
            return Result(text: s, encoding: String.Encoding(rawValue: recognized))
        }

        if let s = String(data: data, encoding: .windowsCP1252) {
            return Result(text: s, encoding: .windowsCP1252)
        }
        if let s = String(data: data, encoding: .isoLatin1) {
            return Result(text: s, encoding: .isoLatin1)
        }
        throw CueParseError.encoding
    }
}
