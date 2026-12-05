import Foundation
import Testing
@testable import AudioDSP

@Suite("AudioDSP")
struct AudioDSPTests {
    @Test("AudioRingBuffer writes stereo mixdown and reads latest samples")
    func ringBufferRoundTrip() {
        let buffer = AudioRingBuffer(capacity: 1024)
        let left = (0..<128).map { Float($0) / 128.0 }
        let right = (0..<128).map { Float($0) / 128.0 }
        left.withUnsafeBufferPointer { lPtr in
            right.withUnsafeBufferPointer { rPtr in
                buffer.writeStereo(
                    left: lPtr.baseAddress!,
                    right: rPtr.baseAddress!,
                    frameCount: 128,
                    sampleRate: 48_000
                )
            }
        }
        var out: [Float] = []
        let seq = buffer.readLatest(into: &out, count: 128)
        #expect(seq == 128)
        #expect(buffer.sampleRate == 48_000)
        #expect(abs(out[0] - 0) < 0.001)
        #expect(abs(out[127] - 127.0 / 128.0) < 0.001)
    }

    @Test("SpectrumAnalyzerEngine detects 1kHz sine wave in mid-frequency bin")
    func spectrumDetectsSineWave() {
        let analyzer = SpectrumAnalyzerEngine()
        let sampleRate: Float = 48_000
        let freq: Float = 1_000
        let samples = (0..<SpectrumAnalyzerEngine.fftSize).map { i -> Float in
            0.8 * sinf(2 * .pi * freq * Float(i) / sampleRate)
        }
        let frame = analyzer.analyze(samples: samples, sampleRate: sampleRate)
        #expect(frame.isActive)
        #expect(frame.fullBars.count == 19)
        #expect(frame.shadeBars.count == 8)
        #expect(frame.oscilloscope.count == 76)

        // Peak bar for 1kHz on log scale (40Hz..16kHz, 19 bars) should land around bar 9..11.
        let maxIdx = frame.fullBars.enumerated().max(by: { $0.element < $1.element })?.offset ?? -1
        #expect((8...12).contains(maxIdx))
        #expect(frame.fullBars[maxIdx] > 0.5)
    }

    @Test("EQFParser round-trips Winamp v1.1 binary preset")
    func eqfRoundTrip() throws {
        let preset = EQFPreset(
            name: "Wenamp Rock",
            preampDB: 2.0,
            bandGainsDB: [4, 3, 1, -1, -2, 0, 2, 4, 3, 2]
        )
        let data = EQFParser.serialize([preset])
        #expect(data.count == 31 + 268)

        let parsed = try EQFParser.parse(data)
        #expect(parsed.count == 1)
        #expect(parsed[0].name == "Wenamp Rock")
        #expect(abs(parsed[0].preampDB - 2.0) < 0.5)
        for i in 0..<10 {
            #expect(abs(parsed[0].bandGainsDB[i] - preset.bandGainsDB[i]) < 0.5)
        }
    }

    @Test("EQFParser rejects invalid header")
    func eqfRejectsInvalidHeader() {
        let bad = Data("Not an eqf file".utf8)
        #expect(throws: EQFParserError.self) {
            _ = try EQFParser.parse(bad)
        }
    }
}
