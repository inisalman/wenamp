import Foundation

struct EQSettings: Codable, Equatable, Sendable {
    static let minGainDB: Float = -12
    static let maxGainDB: Float = 12

    var isEnabled: Bool
    var autoEnabled: Bool
    var preampDB: Float
    var bandGainsDB: [Float]
    var stereoBalance: Float
    var preset: EQPreset

    static let flat = EQSettings(
        isEnabled: false,
        autoEnabled: false,
        preampDB: 0,
        bandGainsDB: Array(repeating: 0, count: EQBand.defaultBands.count),
        stereoBalance: 0,
        preset: .flat
    )

    init(
        isEnabled: Bool,
        autoEnabled: Bool = false,
        preampDB: Float,
        bandGainsDB: [Float],
        stereoBalance: Float = 0,
        preset: EQPreset
    ) {
        self.isEnabled = isEnabled
        self.autoEnabled = autoEnabled
        self.preampDB = preampDB
        self.bandGainsDB = bandGainsDB
        self.stereoBalance = stereoBalance
        self.preset = preset
    }

    init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.isEnabled = try container.decodeIfPresent(Bool.self, forKey: .isEnabled) ?? false
        self.autoEnabled = try container.decodeIfPresent(Bool.self, forKey: .autoEnabled) ?? false
        self.preampDB = try container.decodeIfPresent(Float.self, forKey: .preampDB) ?? 0
        self.bandGainsDB = try container.decodeIfPresent([Float].self, forKey: .bandGainsDB)
            ?? Array(repeating: 0, count: EQBand.defaultBands.count)
        self.stereoBalance = try container.decodeIfPresent(Float.self, forKey: .stereoBalance) ?? 0
        self.preset = try container.decodeIfPresent(EQPreset.self, forKey: .preset) ?? .flat
        self.clampGains()
    }

    mutating func clampGains() {
        self.preampDB = Self.clamp(self.preampDB)
        self.stereoBalance = min(1, max(-1, self.stereoBalance))
        let expected = EQBand.defaultBands.count
        if self.bandGainsDB.count == 6, expected == 10 {
            // Migrate legacy 6-band settings smoothly by interpolating across 10 bands.
            let old = self.bandGainsDB
            self.bandGainsDB = [
                old[0],
                old[1],
                (old[1] + old[2]) * 0.5,
                old[2],
                old[3],
                old[4],
                (old[4] + old[5]) * 0.5,
                old[5],
                old[5],
                old[5],
            ]
        } else if self.bandGainsDB.count < expected {
            self.bandGainsDB.append(contentsOf: Array(repeating: 0, count: expected - self.bandGainsDB.count))
        } else if self.bandGainsDB.count > expected {
            self.bandGainsDB = Array(self.bandGainsDB.prefix(expected))
        }
        self.bandGainsDB = self.bandGainsDB.map(Self.clamp)
    }

    var autoTrimDB: Float {
        let peakBandGain = self.bandGainsDB.max() ?? 0
        let peak = self.preampDB + peakBandGain
        return -max(0, peak) * 0.2
    }

    private static func clamp(_ value: Float) -> Float {
        min(max(value, self.minGainDB), self.maxGainDB)
    }
}
