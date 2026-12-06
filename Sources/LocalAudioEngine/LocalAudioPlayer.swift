import AudioDSP
import AVFoundation
import Foundation
import Observation

@MainActor
@Observable
public final class LocalAudioPlayer {
    public static let classicEQFrequencies: [Float] = [
        60, 170, 310, 600, 1000, 3000, 6000, 12000, 14000, 16000,
    ]

    public let ringBuffer = AudioRingBuffer(capacity: 4096)

    public private(set) var isPlaying = false
    public private(set) var isPaused = false
    public private(set) var currentTime: TimeInterval = 0
    public private(set) var duration: TimeInterval = 0
    public private(set) var currentTrack: LocalTrack?

    @ObservationIgnored public var onTrackFinished: (@MainActor () -> Void)?

    private let engine = AVAudioEngine()
    private let playerNode = AVAudioPlayerNode()
    private let eqNode = AVAudioUnitEQ(numberOfBands: 10)

    private var audioFile: AVAudioFile?
    private var sampleRate: Double = 44_100
    private var fileLengthFrames: AVAudioFramePosition = 0
    private var segmentStartFrame: AVAudioFramePosition = 0
    private var segmentEndFrame: AVAudioFramePosition = 0
    private var seekFrameOffset: AVAudioFramePosition = 0
    private var playbackGeneration: UInt64 = 0
    private var tapInstalled = false
    private var progressTimer: Timer?
    private var configChangeObserver: NSObjectProtocol?
    private var lastEQEnabled = false
    private var lastEQPreampDB: Float = 0
    private var lastEQBandGains: [Float] = Array(repeating: 0, count: 10)

    private var volume: Float = 0.8
    private var balance: Float = 0

    public init() {
        self.engine.attach(self.playerNode)
        self.engine.attach(self.eqNode)
        self.engine.connect(self.playerNode, to: self.eqNode, format: nil)
        self.engine.connect(self.eqNode, to: self.engine.mainMixerNode, format: nil)
        self.engine.mainMixerNode.outputVolume = self.volume

        for (index, freq) in Self.classicEQFrequencies.enumerated() {
            let band = self.eqNode.bands[index]
            switch index {
            case 0: band.filterType = .lowShelf
            case Self.classicEQFrequencies.count - 1: band.filterType = .highShelf
            default: band.filterType = .parametric
            }
            band.frequency = freq
            band.bandwidth = 1.0
            band.gain = 0
            band.bypass = false
        }
        self.eqNode.bypass = true
        self.installConfigurationChangeObserver()
    }

    isolated deinit {
        if let observer = self.configChangeObserver {
            NotificationCenter.default.removeObserver(observer)
        }
        self.progressTimer?.invalidate()
        if self.tapInstalled {
            self.engine.mainMixerNode.removeTap(onBus: 0)
        }
        self.engine.stop()
    }

    private func installConfigurationChangeObserver() {
        self.configChangeObserver = NotificationCenter.default.addObserver(
            forName: .AVAudioEngineConfigurationChange,
            object: self.engine,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.handleAudioConfigurationChange()
            }
        }
    }

    /// Safely recovers local playback when macOS switches audio output devices
    /// (e.g. AirPods connect/disconnect, Bluetooth, HDMI, USB DAC).
    public func handleAudioConfigurationChange() {
        let wasPlaying = self.isPlaying
        let wasPaused = self.isPaused
        if wasPlaying {
            self.captureCurrentPosition()
        }
        let savedTime = self.currentTime

        self.playbackGeneration &+= 1
        self.stopProgressTimer()
        if self.tapInstalled {
            self.engine.mainMixerNode.removeTap(onBus: 0)
            self.tapInstalled = false
        }
        self.playerNode.stop()
        self.engine.stop()

        self.engine.connect(self.playerNode, to: self.eqNode, format: nil)
        self.engine.connect(self.eqNode, to: self.engine.mainMixerNode, format: nil)
        self.engine.mainMixerNode.outputVolume = self.volume
        self.playerNode.pan = self.balance
        self.applyEQ(isEnabled: self.lastEQEnabled, preampDB: self.lastEQPreampDB, bandGainsDB: self.lastEQBandGains)

        guard self.audioFile != nil, (wasPlaying || wasPaused) else {
            self.isPlaying = false
            return
        }

        let targetFrame = self.segmentStartFrame + AVAudioFramePosition(min(max(0, savedTime), self.duration) * self.sampleRate)
        self.seekFrameOffset = min(max(self.segmentStartFrame, targetFrame), self.segmentEndFrame)
        self.currentTime = min(max(0, savedTime), self.duration)

        if wasPlaying {
            do {
                try self.engine.start()
                self.installVisualizerTapIfNeeded()
                self.scheduleFromCurrentSeekAndPlay()
            } catch {
                self.isPlaying = false
                self.isPaused = true
            }
        } else {
            self.isPlaying = false
            self.isPaused = true
        }
    }

    public func play(_ track: LocalTrack) throws {
        self.stop(clearTrack: false)
        self.playbackGeneration &+= 1

        let file = try AVAudioFile(forReading: track.url)
        self.audioFile = file
        self.currentTrack = track
        self.sampleRate = max(1, file.processingFormat.sampleRate)
        self.fileLengthFrames = file.length

        let startFrame = track.cueStart.map { AVAudioFramePosition($0 * self.sampleRate) } ?? 0
        let endFrame = track.cueEnd.map { min(self.fileLengthFrames, AVAudioFramePosition($0 * self.sampleRate)) }
            ?? self.fileLengthFrames
        self.segmentStartFrame = max(0, min(startFrame, self.fileLengthFrames))
        self.segmentEndFrame = max(self.segmentStartFrame, endFrame)
        self.seekFrameOffset = self.segmentStartFrame
        self.duration = Double(self.segmentEndFrame - self.segmentStartFrame) / self.sampleRate
        self.currentTime = 0

        if !self.engine.isRunning {
            try self.engine.start()
        }
        self.installVisualizerTapIfNeeded()
        self.scheduleFromCurrentSeekAndPlay()
    }

    public func pause() {
        guard self.isPlaying else { return }
        self.captureCurrentPosition()
        self.playerNode.pause()
        self.isPlaying = false
        self.isPaused = true
        self.stopProgressTimer()
    }

    public func resume() {
        guard self.isPaused, self.audioFile != nil else { return }
        do {
            if !self.engine.isRunning {
                try self.engine.start()
            }
            self.installVisualizerTapIfNeeded()
            self.playerNode.play()
            self.isPlaying = true
            self.isPaused = false
            self.startProgressTimer()
        } catch {
            self.isPlaying = false
        }
    }

    public func stop(clearTrack: Bool = false) {
        self.playbackGeneration &+= 1
        self.stopProgressTimer()
        self.playerNode.stop()
        self.isPlaying = false
        self.isPaused = false
        self.currentTime = 0
        self.seekFrameOffset = self.segmentStartFrame
        self.ringBuffer.clear()
        if clearTrack {
            self.audioFile = nil
            self.currentTrack = nil
            self.duration = 0
        }
    }

    public func seek(to seconds: TimeInterval) {
        guard self.audioFile != nil else { return }
        let clamped = min(max(0, seconds), self.duration)
        let targetFrame = self.segmentStartFrame + AVAudioFramePosition(clamped * self.sampleRate)
        let wasPlaying = self.isPlaying

        self.playbackGeneration &+= 1
        self.playerNode.stop()
        self.seekFrameOffset = min(max(self.segmentStartFrame, targetFrame), self.segmentEndFrame)
        self.currentTime = clamped

        if wasPlaying {
            self.scheduleFromCurrentSeekAndPlay()
        } else {
            self.isPaused = true
        }
    }

    public func setVolume(_ value: Float) {
        self.volume = min(1, max(0, value))
        self.engine.mainMixerNode.outputVolume = self.volume
    }

    public func setBalance(_ value: Float) {
        self.balance = min(1, max(-1, value))
        self.playerNode.pan = self.balance
    }

    public func applyEQ(isEnabled: Bool, preampDB: Float, bandGainsDB: [Float]) {
        self.lastEQEnabled = isEnabled
        self.lastEQPreampDB = preampDB
        self.lastEQBandGains = bandGainsDB
        self.eqNode.bypass = !isEnabled
        self.eqNode.globalGain = min(12, max(-12, preampDB))
        for i in 0 ..< min(10, bandGainsDB.count) {
            self.eqNode.bands[i].gain = min(12, max(-12, bandGainsDB[i]))
        }
    }

    private func scheduleFromCurrentSeekAndPlay() {
        guard let file = self.audioFile else { return }
        let remaining = self.segmentEndFrame - self.seekFrameOffset
        guard remaining > 0 else {
            self.handleSegmentFinished(generation: self.playbackGeneration)
            return
        }

        let generation = self.playbackGeneration
        self.playerNode.scheduleSegment(
            file,
            startingFrame: self.seekFrameOffset,
            frameCount: AVAudioFrameCount(remaining),
            at: nil
        ) { [weak self] in
            Task { @MainActor [weak self] in
                self?.handleSegmentFinished(generation: generation)
            }
        }
        self.playerNode.play()
        self.isPlaying = true
        self.isPaused = false
        self.startProgressTimer()
    }

    private func handleSegmentFinished(generation: UInt64) {
        guard generation == self.playbackGeneration else { return }
        self.isPlaying = false
        self.isPaused = false
        self.stopProgressTimer()
        self.currentTime = self.duration
        self.onTrackFinished?()
    }

    private func installVisualizerTapIfNeeded() {
        guard !self.tapInstalled else { return }
        let mixer = self.engine.mainMixerNode
        let format = mixer.outputFormat(forBus: 0)
        guard format.sampleRate > 0, format.channelCount > 0 else { return }
        let ring = self.ringBuffer
        mixer.installTap(onBus: 0, bufferSize: 1024, format: format) { buffer, _ in
            guard let channelData = buffer.floatChannelData else { return }
            let frames = Int(buffer.frameLength)
            let sr = Float(buffer.format.sampleRate)
            if buffer.format.channelCount >= 2 {
                ring.writeStereo(left: channelData[0], right: channelData[1], frameCount: frames, sampleRate: sr)
            } else {
                ring.writeMono(samples: channelData[0], frameCount: frames, sampleRate: sr)
            }
        }
        self.tapInstalled = true
    }

    private func startProgressTimer() {
        self.progressTimer?.invalidate()
        self.progressTimer = Timer.scheduledTimer(withTimeInterval: 0.1, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.captureCurrentPosition()
            }
        }
    }

    private func stopProgressTimer() {
        self.progressTimer?.invalidate()
        self.progressTimer = nil
    }

    private func captureCurrentPosition() {
        guard let nodeTime = self.playerNode.lastRenderTime,
              let playerTime = self.playerNode.playerTime(forNodeTime: nodeTime)
        else { return }
        let absoluteFrame = self.seekFrameOffset + playerTime.sampleTime
        let elapsedFrames = max(0, absoluteFrame - self.segmentStartFrame)
        self.currentTime = min(self.duration, Double(elapsedFrames) / self.sampleRate)
    }
}
