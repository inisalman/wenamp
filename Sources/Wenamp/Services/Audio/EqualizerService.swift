import AppKit
import AudioDSP
import CoreAudio
import CoreGraphics
import Foundation
import Observation

struct CustomEQPreset: Codable, Equatable, Identifiable, Sendable {
    let id: UUID
    var name: String
    var preampDB: Float
    var bandGainsDB: [Float]

    init(id: UUID = UUID(), name: String, preampDB: Float, bandGainsDB: [Float]) {
        self.id = id
        self.name = name
        self.preampDB = preampDB
        self.bandGainsDB = bandGainsDB
    }
}

@MainActor
@Observable
final class EqualizerService {
    static let shared = EqualizerService()

    enum Status: Equatable {
        case off
        case active
        case standby
        case permissionNeeded(message: String)
        case error(message: String)
    }

    private enum Keys {
        static let settings = "settings.equalizer"
        static let customPresets = "settings.equalizer.customPresets"
    }

    private(set) var customPresets: [CustomEQPreset] = []

    var settings: EQSettings {
        didSet {
            guard self.settings != oldValue else { return }
            self.schedulePersist()
            self.syncEngine()
            self.onSettingsChanged?(self.settings)
        }
    }

    @ObservationIgnored var onSettingsChanged: ((EQSettings) -> Void)?

    private(set) var lastFailure: EqualizerAudioEngine.StartFailure?
    private var inferredPermissionDenial: Bool = false

    private let engine: any EqualizerAudioEngineProtocol

    var ringBuffer: AudioRingBuffer {
        self.engine.ringBuffer
    }

    var isTapRunning: Bool {
        self.engine.isRunning
    }

    var hasAudioCapturePermission: Bool {
        self.hasCapturePermission() && !self.inferredPermissionDenial
    }

    @ObservationIgnored private var retryTask: Task<Void, Never>?
    @ObservationIgnored private var verificationTask: Task<Void, Never>?
    @ObservationIgnored private var persistTask: Task<Void, Never>?
    @ObservationIgnored private var deviceChangeTask: Task<Void, Never>?
    @ObservationIgnored private var scanRetryTask: Task<Void, Never>?

    private var scanRetryCount: Int = 0
    private let scanRetryInterval: Duration

    private let isPlaybackActive: @MainActor () -> Bool
    private let playbackProgress: @MainActor () -> TimeInterval
    private let isFeatureAvailable: @MainActor () -> Bool
    private let hasCapturePermission: @MainActor () -> Bool
    private let requestCapturePermission: @MainActor () -> Bool

    private let logger = DiagnosticsLogger.equalizer

    private static let encoder = JSONEncoder()
    private static let decoder = JSONDecoder()
    private static let persistDebounceInterval: Duration = .milliseconds(250)
    private static let tapVerificationPollInterval: Duration = .seconds(2)
    private static let tapVerificationProgressThreshold: TimeInterval = 8
    private static let maxScanRetries = 5

    private var shouldRequestCapturePermissionOnNextStart: Bool = false
    private let defaults: UserDefaults

    init(
        engine: any EqualizerAudioEngineProtocol = EqualizerAudioEngine(),
        isPlaybackActive: @escaping @MainActor () -> Bool = { PlayerService.shared?.isPlaying ?? false },
        playbackProgress: @escaping @MainActor () -> TimeInterval = { PlayerService.shared?.progress ?? 0 },
        isFeatureAvailable: @escaping @MainActor () -> Bool = { SettingsManager.shared.appExperience.includesMusic },
        hasCapturePermission: @escaping @MainActor () -> Bool = { CGPreflightScreenCaptureAccess() },
        requestCapturePermission: @escaping @MainActor () -> Bool = { CGRequestScreenCaptureAccess() },
        scanRetryInterval: Duration = .seconds(2),
        defaults: UserDefaults = .standard
    ) {
        self.engine = engine
        self.isPlaybackActive = isPlaybackActive
        self.playbackProgress = playbackProgress
        self.isFeatureAvailable = isFeatureAvailable
        self.hasCapturePermission = hasCapturePermission
        self.requestCapturePermission = requestCapturePermission
        self.scanRetryInterval = scanRetryInterval
        self.defaults = defaults
        self.settings = Self.loadPersistedSettings(from: defaults)
        self.customPresets = Self.loadCustomPresets(from: defaults)
        self.syncEngine()
        self.installDefaultOutputDeviceListener()
    }

    nonisolated private static let defaultOutputDeviceListener:
        @Sendable (UInt32, UnsafePointer<AudioObjectPropertyAddress>) -> Void = { _, _ in
            Task { @MainActor in
                EqualizerService.shared.handleDefaultOutputDeviceChange()
            }
        }

    private func installDefaultOutputDeviceListener() {
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDefaultOutputDevice,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        let status = AudioObjectAddPropertyListenerBlock(
            AudioObjectID(kAudioObjectSystemObject),
            &address,
            nil,
            Self.defaultOutputDeviceListener
        )
        if status != noErr {
            self.logger.warning("failed to listen for default-output changes: \(status)")
        }
    }

    private func handleDefaultOutputDeviceChange() {
        guard self.shouldRunProcessTap, self.isFeatureAvailable() else { return }
        self.deviceChangeTask?.cancel()
        self.deviceChangeTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(50))
            guard let self, !Task.isCancelled, self.shouldRunProcessTap, self.isFeatureAvailable() else { return }
            self.logger.info("default output device changed, rebinding equalizer engine")
            self.engine.stop()
            self.attemptStart(playbackKnownActive: self.isPlaybackActive())
        }
    }

    private var shouldRunProcessTap: Bool {
        self.settings.isEnabled || abs(self.settings.stereoBalance) > 0.01 || self.hasCapturePermission()
    }

    func apply(preset: EQPreset) {
        var next = self.settings
        next.preset = preset
        next.bandGainsDB = preset.bandGainsDB
        next.clampGains()
        self.settings = next
    }

    func applyEQFPreset(_ eqf: EQFPreset) {
        var next = self.settings
        next.preampDB = eqf.preampDB
        next.bandGainsDB = eqf.bandGainsDB
        next.preset = .custom
        next.clampGains()
        self.settings = next
    }

    func saveCustomPreset(name: String) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        if let existingIdx = self.customPresets.firstIndex(where: { $0.name.caseInsensitiveCompare(trimmed) == .orderedSame }) {
            self.customPresets[existingIdx].preampDB = self.settings.preampDB
            self.customPresets[existingIdx].bandGainsDB = self.settings.bandGainsDB
        } else {
            self.customPresets.append(CustomEQPreset(
                name: trimmed,
                preampDB: self.settings.preampDB,
                bandGainsDB: self.settings.bandGainsDB
            ))
        }
        self.persistCustomPresets()
    }

    func applyCustomPreset(_ preset: CustomEQPreset) {
        var next = self.settings
        next.preampDB = preset.preampDB
        next.bandGainsDB = preset.bandGainsDB
        next.preset = .custom
        next.clampGains()
        self.settings = next
    }

    func deleteCustomPreset(id: UUID) {
        self.customPresets.removeAll { $0.id == id }
        self.persistCustomPresets()
    }

    private func persistCustomPresets() {
        if let data = try? Self.encoder.encode(self.customPresets) {
            self.defaults.set(data, forKey: Keys.customPresets)
        }
    }

    private static func loadCustomPresets(from defaults: UserDefaults) -> [CustomEQPreset] {
        guard let data = defaults.data(forKey: Keys.customPresets),
              let decoded = try? Self.decoder.decode([CustomEQPreset].self, from: data)
        else { return [] }
        return decoded
    }

    func currentEQFPreset(name: String = "Wenamp Preset") -> EQFPreset {
        EQFPreset(
            name: name,
            preampDB: self.settings.preampDB,
            bandGainsDB: self.settings.bandGainsDB
        )
    }

    func setGain(forBandAt index: Int, to gainDB: Float) {
        guard self.settings.bandGainsDB.indices.contains(index) else { return }
        var next = self.settings
        next.bandGainsDB[index] = gainDB
        next.preset = .custom
        next.clampGains()
        self.settings = next
    }

    func setPreamp(_ gainDB: Float) {
        var next = self.settings
        next.preampDB = gainDB
        next.clampGains()
        self.settings = next
    }

    func setStereoBalance(_ balance: Float) {
        var next = self.settings
        next.stereoBalance = min(1, max(-1, balance))
        self.settings = next
    }

    func setAutoEnabled(_ enabled: Bool) {
        var next = self.settings
        next.autoEnabled = enabled
        self.settings = next
    }

    func setEnabled(_ enabled: Bool) {
        self.inferredPermissionDenial = false
        self.scanRetryCount = 0
        self.shouldRequestCapturePermissionOnNextStart = enabled
        var next = self.settings
        next.isEnabled = enabled
        self.settings = next
        if enabled, self.isPlaybackActive() {
            self.retryStartIfEnabled()
        }
    }

    func requestAudioCaptureAccess() {
        self.inferredPermissionDenial = false
        self.shouldRequestCapturePermissionOnNextStart = true
        let granted = self.requestCapturePermission()
        if !granted, !self.hasCapturePermission() {
            self.openAudioPrivacySettings()
        }
        self.attemptStart(playbackKnownActive: self.isPlaybackActive())
    }

    func refreshPermissionStatus() {
        if self.hasCapturePermission() {
            self.inferredPermissionDenial = false
            self.lastFailure = nil
            if self.isPlaybackActive() {
                self.attemptStart(playbackKnownActive: true)
            }
        }
    }

    func openAudioPrivacySettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture") {
            NSWorkspace.shared.open(url)
        }
    }

    func reset() {
        var next = EQSettings.flat
        next.isEnabled = self.settings.isEnabled
        next.autoEnabled = self.settings.autoEnabled
        next.stereoBalance = self.settings.stereoBalance
        self.settings = next
    }

    func syncForAppExperience() {
        self.syncEngine()
    }

    func retryStartIfEnabled() {
        guard self.shouldRunProcessTap, self.isFeatureAvailable() else { return }
        if self.engine.isRunning {
            self.engine.apply(settings: self.settings)
            return
        }
        guard self.settings.isEnabled || self.hasCapturePermission() else { return }
        self.scanRetryCount = 0
        self.scanRetryTask?.cancel()
        self.retryTask?.cancel()
        self.retryTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(500))
            guard let self, !Task.isCancelled,
                  self.shouldRunProcessTap, self.isFeatureAvailable(), !self.engine.isRunning
            else { return }
            self.attemptStart(playbackKnownActive: true)
        }
    }

    var status: Status {
        if self.inferredPermissionDenial {
            return .permissionNeeded(
                message: "Allow access in macOS to enable live 10-band EQ and the spectrum analyzer."
            )
        }
        if self.settings.isEnabled, !self.hasCapturePermission() {
            return .permissionNeeded(
                message: "Allow access in macOS to enable live 10-band EQ and the spectrum analyzer."
            )
        }
        guard self.settings.isEnabled else { return .off }
        if self.engine.isRunning {
            return .active
        }
        if let failure = self.lastFailure {
            if failure.isPermissionLikely {
                return .permissionNeeded(message: failure.userFacingMessage)
            }
            return .error(message: failure.userFacingMessage)
        }
        return .standby
    }

    private func schedulePersist() {
        self.persistTask?.cancel()
        self.persistTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: Self.persistDebounceInterval)
            guard let self, !Task.isCancelled else { return }
            self.persist()
        }
    }

    func awaitPendingPersistence() async {
        let task = self.persistTask
        await task?.value
    }

    private func persist() {
        do {
            let data = try Self.encoder.encode(self.settings)
            self.defaults.set(data, forKey: Keys.settings)
        } catch {
            self.logger.error("persist failed: \(error.localizedDescription)")
        }
    }

    private static func loadPersistedSettings(from defaults: UserDefaults) -> EQSettings {
        guard let data = defaults.data(forKey: Keys.settings) else {
            return .flat
        }
        do {
            var decoded = try Self.decoder.decode(EQSettings.self, from: data)
            decoded.clampGains()
            return decoded
        } catch {
            DiagnosticsLogger.equalizer.warning("failed to decode stored settings, falling back to flat: \(error.localizedDescription)")
            return .flat
        }
    }

    private func syncEngine() {
        if self.engine.isRunning {
            self.engine.apply(settings: self.settings)
        }
        if self.settings.isEnabled, self.isFeatureAvailable() {
            self.attemptStart(playbackKnownActive: self.isPlaybackActive())
        } else if !self.hasCapturePermission() {
            self.retryTask?.cancel()
            self.verificationTask?.cancel()
            self.deviceChangeTask?.cancel()
            self.scanRetryTask?.cancel()
            self.engine.stop()
            self.lastFailure = nil
        }
    }

    private func attemptStart(playbackKnownActive: Bool) {
        if !self.hasCapturePermission() {
            if self.shouldRequestCapturePermissionOnNextStart {
                self.shouldRequestCapturePermissionOnNextStart = false
                _ = self.requestCapturePermission()
                guard self.hasCapturePermission() else {
                    self.logger.warning("capture permission request did not grant access yet")
                    self.flagPermissionDenial()
                    return
                }
            } else {
                if self.settings.isEnabled {
                    self.flagPermissionDenial()
                }
                return
            }
        }
        self.shouldRequestCapturePermissionOnNextStart = false

        if self.engine.isRunning {
            self.engine.apply(settings: self.settings)
            return
        }

        switch self.engine.start() {
        case .success:
            self.lastFailure = nil
            self.inferredPermissionDenial = false
            self.scanRetryCount = 0
            self.engine.apply(settings: self.settings)
            self.scheduleTapVerification()
        case let .failure(failure):
            if failure.isWaitingForPlayback {
                self.lastFailure = nil
                self.inferredPermissionDenial = false
                if playbackKnownActive {
                    self.scheduleScanRetry()
                }
            } else if failure.isPermissionLikely {
                self.logger.warning("permission failure: \(String(describing: failure))")
                self.flagPermissionDenial()
            } else {
                self.logger.warning("start failed: \(String(describing: failure))")
                self.lastFailure = failure
            }
        }
    }

    private func scheduleScanRetry() {
        guard self.scanRetryCount < Self.maxScanRetries else { return }
        self.scanRetryCount += 1
        self.scanRetryTask?.cancel()
        let interval = self.scanRetryInterval
        self.scanRetryTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: interval)
            guard let self, !Task.isCancelled,
                  self.shouldRunProcessTap, !self.engine.isRunning,
                  self.isPlaybackActive()
            else { return }
            self.attemptStart(playbackKnownActive: true)
        }
    }

    private func flagPermissionDenial() {
        self.verificationTask?.cancel()
        self.inferredPermissionDenial = true
        self.lastFailure = nil
        self.engine.stop()
    }

    private func scheduleTapVerification() {
        self.verificationTask?.cancel()
        let initialProgress = self.playbackProgress()
        self.verificationTask = Task { @MainActor [weak self, initialProgress] in
            while true {
                try? await Task.sleep(for: Self.tapVerificationPollInterval)
                guard let self, !Task.isCancelled,
                      self.engine.isRunning, self.shouldRunProcessTap
                else { return }
                if self.engine.hasObservedAudio {
                    return
                }
                guard self.isPlaybackActive() else { continue }

                let progressedPlayback = max(0, self.playbackProgress() - initialProgress)
                guard progressedPlayback >= Self.tapVerificationProgressThreshold else { continue }
                self.logger.warning("tap stayed silent during active playback, inferring permission denial")
                self.flagPermissionDenial()
                return
            }
        }
    }
}
