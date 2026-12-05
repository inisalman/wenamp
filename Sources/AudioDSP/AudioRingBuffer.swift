import Foundation
import Synchronization

/// Lock-free Single-Producer Single-Consumer (SPSC) ring buffer for mono/mixdown Float32 PCM samples.
/// Designed for real-time audio callbacks: `write` performs zero heap allocations and takes zero locks.
public final class AudioRingBuffer: @unchecked Sendable {
    public let capacity: Int
    private let mask: Int
    private let storage: UnsafeMutablePointer<Float>
    private let writeIndex = Atomic<Int>(0)
    private let sampleRateBits = Atomic<UInt32>(Float(48_000).bitPattern)

    public var sampleRate: Float {
        Float(bitPattern: self.sampleRateBits.load(ordering: .relaxed))
    }

    public init(capacity: Int = 4096) {
        let pow2 = max(1024, Self.nextPowerOfTwo(capacity))
        self.capacity = pow2
        self.mask = pow2 - 1
        self.storage = UnsafeMutablePointer<Float>.allocate(capacity: pow2)
        self.storage.initialize(repeating: 0, count: pow2)
    }

    deinit {
        self.storage.deinitialize(count: self.capacity)
        self.storage.deallocate()
    }

    /// Writes stereo non-interleaved PCM (mixed down to mono) from the real-time audio thread.
    @inline(__always)
    public func writeStereo(
        left: UnsafePointer<Float>,
        right: UnsafePointer<Float>,
        frameCount: Int,
        sampleRate: Float
    ) {
        guard frameCount > 0 else { return }
        if sampleRate > 0 {
            self.sampleRateBits.store(sampleRate.bitPattern, ordering: .relaxed)
        }
        var w = self.writeIndex.load(ordering: .relaxed)
        let mask = self.mask
        let dst = self.storage
        for i in 0 ..< frameCount {
            dst[w & mask] = 0.5 * (left[i] + right[i])
            w &+= 1
        }
        self.writeIndex.store(w, ordering: .releasing)
    }

    /// Writes mono PCM from the real-time audio thread.
    @inline(__always)
    public func writeMono(
        samples: UnsafePointer<Float>,
        frameCount: Int,
        sampleRate: Float
    ) {
        guard frameCount > 0 else { return }
        if sampleRate > 0 {
            self.sampleRateBits.store(sampleRate.bitPattern, ordering: .relaxed)
        }
        var w = self.writeIndex.load(ordering: .relaxed)
        let mask = self.mask
        let dst = self.storage
        for i in 0 ..< frameCount {
            dst[w & mask] = samples[i]
            w &+= 1
        }
        self.writeIndex.store(w, ordering: .releasing)
    }

    /// Reads the most recent `count` samples into `destination`.
    /// Returns the total write sequence counter so callers can detect new audio vs silence/idle.
    @discardableResult
    public func readLatest(into destination: inout [Float], count: Int) -> Int {
        let clampedCount = min(count, self.capacity)
        if destination.count != clampedCount {
            destination = Array(repeating: 0, count: clampedCount)
        }
        let w = self.writeIndex.load(ordering: .acquiring)
        let start = w &- clampedCount
        let mask = self.mask
        let src = self.storage
        for i in 0 ..< clampedCount {
            destination[i] = src[(start &+ i) & mask]
        }
        return w
    }

    /// Resets the buffer to silence (called on playback stop / engine stop).
    public func clear() {
        self.storage.initialize(repeating: 0, count: self.capacity)
        self.writeIndex.store(0, ordering: .releasing)
    }

    private static func nextPowerOfTwo(_ value: Int) -> Int {
        var n = 1
        while n < value {
            n <<= 1
        }
        return n
    }
}
