import Foundation

public struct EQFPreset: Sendable, Equatable {
    public let name: String
    /// Preamp gain in dB (-12 ... +12).
    public let preampDB: Float
    /// 10 band gains in dB (-12 ... +12) for 60, 170, 310, 600, 1K, 3K, 6K, 12K, 14K, 16K Hz.
    public let bandGainsDB: [Float]

    public init(name: String, preampDB: Float, bandGainsDB: [Float]) {
        self.name = name
        self.preampDB = min(12, max(-12, preampDB))
        var padded = Array(bandGainsDB.prefix(10))
        while padded.count < 10 {
            padded.append(0)
        }
        self.bandGainsDB = padded.map { min(12, max(-12, $0)) }
    }
}

public enum EQFParserError: LocalizedError, Sendable {
    case invalidHeader
    case truncatedFile
    case noPresets

    public var errorDescription: String? {
        switch self {
        case .invalidHeader:
            "File is not a valid Winamp .eqf preset library (v1.1)."
        case .truncatedFile:
            "Winamp .eqf preset file is truncated."
        case .noPresets:
            "No EQ presets were found in the .eqf file."
        }
    }
}

/// Binary parser and serializer for classic Winamp `.eqf` / `winamp.q1` v1.1 EQ preset files.
/// Format: 31-byte header `"Winamp EQ library file v1.1\u{1A}!--"`, followed by one or more
/// 268-byte records (257-byte null-padded name + 10 inverted band bytes 0..63 + 1 inverted preamp byte 0..63).
public enum EQFParser {
    private static let headerBytes: [UInt8] = Array("Winamp EQ library file v1.1".utf8) + [0x1A, 0x21, 0x2D, 0x2D]
    private static let headerLength = 31
    private static let nameFieldLength = 257
    private static let recordLength = 268

    public static func parse(_ data: Data) throws -> [EQFPreset] {
        guard data.count >= self.headerLength else {
            throw EQFParserError.invalidHeader
        }
        let prefix = Array(data.prefix(27))
        let expectedPrefix = Array("Winamp EQ library file v1.1".utf8)
        guard prefix == expectedPrefix else {
            throw EQFParserError.invalidHeader
        }

        let bodyCount = data.count - self.headerLength
        guard bodyCount >= self.recordLength else {
            throw EQFParserError.truncatedFile
        }

        var presets: [EQFPreset] = []
        var offset = self.headerLength
        while offset + self.recordLength <= data.count {
            let nameSlice = data[offset ..< (offset + self.nameFieldLength)]
            let nullTerminated = nameSlice.prefix(while: { $0 != 0 })
            let rawName = String(data: Data(nullTerminated), encoding: .utf8)
                ?? String(data: Data(nullTerminated), encoding: .windowsCP1252)
                ?? "Imported Preset"
            let cleanName = rawName.trimmingCharacters(in: .whitespacesAndNewlines)

            var gains: [Float] = []
            gains.reserveCapacity(10)
            for bandIdx in 0 ..< 10 {
                let rawByte = data[offset + self.nameFieldLength + bandIdx]
                gains.append(Self.byteToGainDB(rawByte))
            }
            let preampByte = data[offset + self.nameFieldLength + 10]
            let preampDB = Self.byteToGainDB(preampByte)

            presets.append(EQFPreset(
                name: cleanName.isEmpty ? "Imported Preset" : cleanName,
                preampDB: preampDB,
                bandGainsDB: gains
            ))
            offset += self.recordLength
        }

        guard !presets.isEmpty else {
            throw EQFParserError.noPresets
        }
        return presets
    }

    public static func serialize(_ presets: [EQFPreset]) -> Data {
        var data = Data(capacity: self.headerLength + presets.count * self.recordLength)
        data.append(contentsOf: self.headerBytes)

        for preset in presets {
            var nameBytes = Array(preset.name.utf8.prefix(self.nameFieldLength - 1))
            if nameBytes.count < self.nameFieldLength {
                nameBytes.append(contentsOf: repeatElement(UInt8(0), count: self.nameFieldLength - nameBytes.count))
            }
            data.append(contentsOf: nameBytes)

            for idx in 0 ..< 10 {
                let gain = idx < preset.bandGainsDB.count ? preset.bandGainsDB[idx] : 0
                data.append(Self.gainDBToByte(gain))
            }
            data.append(Self.gainDBToByte(preset.preampDB))
        }

        return data
    }

    public static func byteToGainDB(_ rawByte: UInt8) -> Float {
        let clamped = min(rawByte, 63)
        // Winamp .eqf stores 0 as +12 dB and 63 as -12 dB (31/32 ≈ 0 dB).
        let db = 12.0 - (Float(clamped) / 63.0) * 24.0
        return (db * 10).rounded() / 10
    }

    public static func gainDBToByte(_ gainDB: Float) -> UInt8 {
        let clamped = min(12, max(-12, gainDB))
        let scaled = ((12.0 - clamped) / 24.0) * 63.0
        return UInt8(min(63, max(0, Int(scaled.rounded()))))
    }
}
