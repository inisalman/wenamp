import Foundation

struct EQBand: Identifiable, Hashable, Sendable {
    enum FilterType: Hashable, Sendable {
        case peaking
        case lowShelf
        case highShelf
    }

    var id: Int {
        Int(self.frequencyHz)
    }

    let frequencyHz: Float
    let q: Float
    let type: FilterType

    var displayLabel: String {
        if self.frequencyHz >= 1000 {
            let kilo = self.frequencyHz / 1000
            return kilo.truncatingRemainder(dividingBy: 1) == 0
                ? "\(Int(kilo))K"
                : String(format: "%.1fK", kilo)
        }
        return "\(Int(self.frequencyHz))"
    }

    /// Classic Winamp 10-band graphic equalizer frequencies matching docs/design/tokens.json.
    static let defaultBands: [EQBand] = [
        EQBand(frequencyHz: 60, q: 0.78, type: .lowShelf),
        EQBand(frequencyHz: 170, q: 1.41, type: .peaking),
        EQBand(frequencyHz: 310, q: 1.41, type: .peaking),
        EQBand(frequencyHz: 600, q: 1.41, type: .peaking),
        EQBand(frequencyHz: 1000, q: 1.41, type: .peaking),
        EQBand(frequencyHz: 3000, q: 1.41, type: .peaking),
        EQBand(frequencyHz: 6000, q: 1.41, type: .peaking),
        EQBand(frequencyHz: 12000, q: 1.41, type: .peaking),
        EQBand(frequencyHz: 14000, q: 1.41, type: .peaking),
        EQBand(frequencyHz: 16000, q: 0.78, type: .highShelf),
    ]
}
