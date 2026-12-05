import Accelerate
import Foundation

public struct VisualizerFrame: Sendable, Equatable {
    /// Normalized 0...1 magnitudes for the 19-bar full-size analyzer.
    public let fullBars: [Float]
    /// Normalized 0...1 peak hold positions for the 19-bar full-size analyzer.
    public let fullPeaks: [Float]
    /// Normalized 0...1 magnitudes for the 8-bar shade analyzer.
    public let shadeBars: [Float]
    /// Normalized -1...1 oscilloscope waveform samples (76 points).
    public let oscilloscope: [Float]
    /// Whether live audio has been observed recently.
    public let isActive: Bool

    public static let idle = VisualizerFrame(
        fullBars: Array(repeating: 0, count: 19),
        fullPeaks: Array(repeating: 0, count: 19),
        shadeBars: Array(repeating: 0, count: 8),
        oscilloscope: Array(repeating: 0, count: 76),
        isActive: false
    )
}

/// Computes real-time 19-band (full) and 8-band (shade) log-spaced FFT spectrum bars,
/// Winamp-style peak hold gravity decay, and oscilloscope waveform off the audio thread.
public final class SpectrumAnalyzerEngine {
    public static let fftSize = 1024
    public static let fullBandCount = 19
    public static let shadeBandCount = 8
    public static let oscilloscopeSamples = 76

    private let log2n: vDSP_Length
    private let fftSetup: FFTSetup?
    private let hannWindow: [Float]

    private var rawSamples: [Float]
    private var windowed: [Float]
    private var realBuffer: [Float]
    private var imagBuffer: [Float]
    private var magnitudes: [Float]

    private var smoothedFull: [Float] = Array(repeating: 0, count: fullBandCount)
    private var peakFull: [Float] = Array(repeating: 0, count: fullBandCount)
    private var peakHoldTicks: [Int] = Array(repeating: 0, count: fullBandCount)
    private var smoothedShade: [Float] = Array(repeating: 0, count: shadeBandCount)

    private var cachedSampleRate: Float = 0
    private var fullBinRanges: [Range<Int>] = []
    private var shadeBinRanges: [Range<Int>] = []

    private var lastWriteSequence: Int = -1
    private var staleFrameCounter: Int = 0

    public init() {
        let n = Self.fftSize
        self.log2n = vDSP_Length(log2(Double(n)))
        self.fftSetup = vDSP_create_fftsetup(self.log2n, FFTRadix(kFFTRadix2))
        var window = Array(repeating: Float(0), count: n)
        vDSP_hann_window(&window, vDSP_Length(n), Int32(vDSP_HANN_NORM))
        self.hannWindow = window
        self.rawSamples = Array(repeating: 0, count: n)
        self.windowed = Array(repeating: 0, count: n)
        self.realBuffer = Array(repeating: 0, count: n / 2)
        self.imagBuffer = Array(repeating: 0, count: n / 2)
        self.magnitudes = Array(repeating: 0, count: n / 2)
    }

    deinit {
        if let setup = self.fftSetup {
            vDSP_destroy_fftsetup(setup)
        }
    }

    /// Reads the latest PCM window from `ringBuffer` and produces the next display frame.
    public func analyze(from ringBuffer: AudioRingBuffer, isPlaying: Bool) -> VisualizerFrame {
        let seq = ringBuffer.readLatest(into: &self.rawSamples, count: Self.fftSize)
        let sampleRate = max(8_000, ringBuffer.sampleRate)

        let hasNewAudio: Bool
        if seq != self.lastWriteSequence, seq > 0 {
            self.lastWriteSequence = seq
            self.staleFrameCounter = 0
            hasNewAudio = true
        } else {
            self.staleFrameCounter += 1
            hasNewAudio = false
        }

        if !hasNewAudio, self.staleFrameCounter > 12 || !isPlaying {
            return self.decayToIdle()
        }

        return self.analyze(samples: self.rawSamples, sampleRate: sampleRate)
    }

    /// Direct sample-buffer analysis entry point (also used by unit tests with synthetic sine waves).
    public func analyze(samples: [Float], sampleRate: Float) -> VisualizerFrame {
        guard samples.count >= Self.fftSize, let fftSetup = self.fftSetup else {
            return .idle
        }
        let n = Self.fftSize
        let halfN = n / 2

        if abs(sampleRate - self.cachedSampleRate) > 1 {
            self.cachedSampleRate = sampleRate
            self.fullBinRanges = Self.buildLogRanges(
                bandCount: Self.fullBandCount,
                sampleRate: sampleRate,
                fftSize: n
            )
            self.shadeBinRanges = Self.buildLogRanges(
                bandCount: Self.shadeBandCount,
                sampleRate: sampleRate,
                fftSize: n
            )
        }

        // Apply Hann window.
        vDSP_vmul(samples, 1, self.hannWindow, 1, &self.windowed, 1, vDSP_Length(n))

        // Pack real input into split complex buffer and execute real-to-complex FFT.
        self.realBuffer.withUnsafeMutableBufferPointer { realPtr in
            self.imagBuffer.withUnsafeMutableBufferPointer { imagPtr in
                var split = DSPSplitComplex(realp: realPtr.baseAddress!, imagp: imagPtr.baseAddress!)
                self.windowed.withUnsafeBytes { rawBytes in
                    let complexPtr = rawBytes.bindMemory(to: DSPComplex.self)
                    vDSP_ctoz(complexPtr.baseAddress!, 2, &split, 1, vDSP_Length(halfN))
                }
                vDSP_fft_zrip(fftSetup, &split, 1, self.log2n, FFTDirection(kFFTDirection_Forward))
                vDSP_zvmags(&split, 1, &self.magnitudes, 1, vDSP_Length(halfN))
            }
        }

        // Normalize squared magnitudes to linear amplitude.
        let scale = 1.0 / Float(n * n)
        var peakSignal: Float = 0
        for i in 0 ..< halfN {
            let amp = sqrtf(max(0, self.magnitudes[i] * scale))
            self.magnitudes[i] = amp
            if amp > peakSignal { peakSignal = amp }
        }

        let isActive = peakSignal > 1e-5

        // Aggregate 19 full bands with Winamp-style attack/decay and peak-hold gravity.
        let targetFull = Self.aggregateBands(magnitudes: self.magnitudes, ranges: self.fullBinRanges)
        for i in 0 ..< Self.fullBandCount {
            let target = targetFull[i]
            if target >= self.smoothedFull[i] {
                self.smoothedFull[i] = self.smoothedFull[i] * 0.25 + target * 0.75
            } else {
                self.smoothedFull[i] = max(target, self.smoothedFull[i] - 0.065)
            }

            if self.smoothedFull[i] >= self.peakFull[i] {
                self.peakFull[i] = self.smoothedFull[i]
                self.peakHoldTicks[i] = 8
            } else if self.peakHoldTicks[i] > 0 {
                self.peakHoldTicks[i] -= 1
            } else {
                self.peakFull[i] = max(0, self.peakFull[i] - 0.025)
            }
        }

        // Aggregate 8 shade bands.
        let targetShade = Self.aggregateBands(magnitudes: self.magnitudes, ranges: self.shadeBinRanges)
        for i in 0 ..< Self.shadeBandCount {
            let target = targetShade[i]
            if target >= self.smoothedShade[i] {
                self.smoothedShade[i] = self.smoothedShade[i] * 0.25 + target * 0.75
            } else {
                self.smoothedShade[i] = max(target, self.smoothedShade[i] - 0.07)
            }
        }

        // Downsample recent window to 76 oscilloscope points.
        var osc = Array(repeating: Float(0), count: Self.oscilloscopeSamples)
        let strideStep = max(1, (n / 2) / Self.oscilloscopeSamples)
        let startOffset = n - Self.oscilloscopeSamples * strideStep
        for i in 0 ..< Self.oscilloscopeSamples {
            let sample = samples[max(0, min(n - 1, startOffset + i * strideStep))]
            osc[i] = min(1, max(-1, sample * 1.4))
        }

        return VisualizerFrame(
            fullBars: self.smoothedFull,
            fullPeaks: self.peakFull,
            shadeBars: self.smoothedShade,
            oscilloscope: osc,
            isActive: isActive
        )
    }

    public func reset() {
        self.smoothedFull = Array(repeating: 0, count: Self.fullBandCount)
        self.peakFull = Array(repeating: 0, count: Self.fullBandCount)
        self.peakHoldTicks = Array(repeating: 0, count: Self.fullBandCount)
        self.smoothedShade = Array(repeating: 0, count: Self.shadeBandCount)
        self.lastWriteSequence = -1
        self.staleFrameCounter = 0
    }

    private func decayToIdle() -> VisualizerFrame {
        var anyNonZero = false
        for i in 0 ..< Self.fullBandCount {
            self.smoothedFull[i] = max(0, self.smoothedFull[i] - 0.08)
            self.peakFull[i] = max(0, self.peakFull[i] - 0.04)
            if self.smoothedFull[i] > 0.001 || self.peakFull[i] > 0.001 {
                anyNonZero = true
            }
        }
        for i in 0 ..< Self.shadeBandCount {
            self.smoothedShade[i] = max(0, self.smoothedShade[i] - 0.08)
        }
        return VisualizerFrame(
            fullBars: self.smoothedFull,
            fullPeaks: self.peakFull,
            shadeBars: self.smoothedShade,
            oscilloscope: Array(repeating: 0, count: Self.oscilloscopeSamples),
            isActive: anyNonZero
        )
    }

    private static func buildLogRanges(bandCount: Int, sampleRate: Float, fftSize: Int) -> [Range<Int>] {
        let halfN = fftSize / 2
        let minFreq: Float = 40
        let maxFreq: Float = min(16_000, sampleRate * 0.45)
        let binHz = sampleRate / Float(fftSize)
        var ranges: [Range<Int>] = []
        ranges.reserveCapacity(bandCount)

        for i in 0 ..< bandCount {
            let f0 = minFreq * powf(maxFreq / minFreq, Float(i) / Float(bandCount))
            let f1 = minFreq * powf(maxFreq / minFreq, Float(i + 1) / Float(bandCount))
            let low = max(1, min(halfN - 1, Int(floor(f0 / binHz))))
            let high = max(low + 1, min(halfN, Int(ceil(f1 / binHz))))
            ranges.append(low ..< high)
        }
        return ranges
    }

    private static func aggregateBands(magnitudes: [Float], ranges: [Range<Int>]) -> [Float] {
        ranges.map { range in
            var peak: Float = 0
            for bin in range {
                if magnitudes[bin] > peak {
                    peak = magnitudes[bin]
                }
            }
            // Convert linear amplitude to perceptual dB scale (-58 dB .. -4 dB) -> [0, 1].
            guard peak > 1e-6 else { return 0 }
            let db = 20.0 * log10f(peak)
            let normalized = (db + 58.0) / 54.0
            return min(1.0, max(0.0, normalized))
        }
    }
}
