import Foundation

enum EQPreset: String, CaseIterable, Identifiable, Codable, Sendable {
    case flat
    case rock
    case electronic
    case acoustic
    case bassBooster
    case bassReducer
    case classical
    case dance
    case deep
    case hipHop
    case jazz
    case latin
    case loudness
    case lounge
    case piano
    case pop
    case rnb
    case smallSpeakers
    case spokenWord
    case trebleBooster
    case trebleReducer
    case vocalBooster
    case custom

    var id: String {
        self.rawValue
    }

    var displayName: String {
        switch self {
        case .flat: "Flat"
        case .rock: "Rock"
        case .electronic: "Electronic"
        case .acoustic: "Acoustic"
        case .bassBooster: "Bass Booster"
        case .bassReducer: "Bass Reducer"
        case .classical: "Classical"
        case .dance: "Dance"
        case .deep: "Deep"
        case .hipHop: "Hip-Hop"
        case .jazz: "Jazz"
        case .latin: "Latin"
        case .loudness: "Loudness"
        case .lounge: "Lounge"
        case .piano: "Piano"
        case .pop: "Pop"
        case .rnb: "R&B"
        case .smallSpeakers: "Small Speakers"
        case .spokenWord: "Spoken Word"
        case .trebleBooster: "Treble Booster"
        case .trebleReducer: "Treble Reducer"
        case .vocalBooster: "Vocal Booster"
        case .custom: "Custom"
        }
    }

    /// 10-band gain values in dB: [60, 170, 310, 600, 1K, 3K, 6K, 12K, 14K, 16K].
    var bandGainsDB: [Float] {
        switch self {
        case .flat, .custom:
            [0, 0, 0, 0, 0, 0, 0, 0, 0, 0]
        case .rock:
            [4, 3, 1, -1, -2, 0, 2, 4, 3, 2]
        case .electronic:
            [5, 4, 1, -1, -2, 1, 3, 5, 4, 3]
        case .acoustic:
            [4, 3, 2, 1, 1, 1, 2, 3, 3, 2]
        case .bassBooster:
            [6, 5, 4, 2, 0, 0, 0, 0, 0, 0]
        case .bassReducer:
            [-6, -5, -4, -2, -1, 0, 0, 0, 0, 0]
        case .classical:
            [0, 0, 0, 0, 0, 0, -2, -2, -2, -4]
        case .dance:
            [5, 4, 2, 0, 0, -2, -1, 2, 4, 3]
        case .deep:
            [5, 4, 2, 1, 0, -1, -2, -3, -3, -4]
        case .hipHop:
            [5, 4, 1, 2, -1, -1, 1, 2, 3, 3]
        case .jazz:
            [3, 2, 1, 1, -1, -1, 0, 2, 3, 3]
        case .latin:
            [4, 2, 0, -1, -1, 0, 1, 3, 4, 4]
        case .loudness:
            [6, 4, 1, 0, -1, 0, 2, 4, 5, 4]
        case .lounge:
            [-2, -1, 1, 3, 2, 1, 0, -1, -1, -2]
        case .piano:
            [2, 1, 0, 1, 2, 2, 3, 2, 1, 1]
        case .pop:
            [-1, 2, 4, 4, 2, 0, -1, -1, -1, -1]
        case .rnb:
            [4, 5, 2, -1, -1, 1, 2, 3, 3, 2]
        case .smallSpeakers:
            [5, 4, 2, 1, 0, -1, -2, -3, -3, -4]
        case .spokenWord:
            [-3, -2, 0, 2, 4, 4, 2, 0, -1, -2]
        case .trebleBooster:
            [0, 0, 0, 0, 0, 1, 3, 5, 5, 6]
        case .trebleReducer:
            [0, 0, 0, 0, 0, -1, -3, -5, -5, -6]
        case .vocalBooster:
            [-2, -1, 1, 3, 5, 4, 2, 0, -1, -2]
        }
    }

    static var primaryMenuOrder: [EQPreset] {
        [.flat, .rock, .electronic]
    }

    static var pickerOrder: [EQPreset] {
        allCases.filter { $0 != .custom }
    }
}
