import AppKit
import AudioDSP
import Foundation
import LocalAudioEngine
import Observation

enum WenampTrackSource: Equatable, Sendable {
    case youtubeMusic(Song)
    case youtubeVideo(Song)
    case localFile(LocalTrack)
}

struct WenampTrack: Identifiable, Equatable, Sendable {
    let id: UUID
    let source: WenampTrackSource

    init(id: UUID = UUID(), source: WenampTrackSource) {
        self.id = id
        self.source = source
    }

    init(song: Song, isVideo: Bool = false) {
        self.id = UUID()
        let video = isVideo || (song.musicVideoType != nil && song.musicVideoType != .atv)
        self.source = video ? .youtubeVideo(song) : .youtubeMusic(song)
    }

    init(localTrack: LocalTrack) {
        self.id = localTrack.id
        self.source = .localFile(localTrack)
    }

    var title: String {
        switch self.source {
        case let .youtubeMusic(song), let .youtubeVideo(song): song.title
        case let .localFile(local): local.title
        }
    }

    var artist: String {
        switch self.source {
        case let .youtubeMusic(song), let .youtubeVideo(song):
            let display = song.artistsDisplay
            return display.isEmpty ? "YouTube Music" : display
        case let .localFile(local):
            return local.artist
        }
    }

    var album: String {
        switch self.source {
        case let .youtubeMusic(song), let .youtubeVideo(song):
            song.album?.title ?? ""
        case let .localFile(local):
            local.album
        }
    }

    var duration: TimeInterval {
        switch self.source {
        case let .youtubeMusic(song), let .youtubeVideo(song):
            song.duration ?? 0
        case let .localFile(local):
            local.duration
        }
    }

    var sourceBadge: String {
        switch self.source {
        case .youtubeMusic: "YTM"
        case .youtubeVideo: "YT"
        case let .localFile(local): local.sourceBadge
        }
    }

    var bitrateKbps: Int? {
        switch self.source {
        case .youtubeMusic, .youtubeVideo: 256
        case let .localFile(local): local.bitrateKbps
        }
    }

    var sampleRateKHz: Int? {
        switch self.source {
        case .youtubeMusic, .youtubeVideo: 48
        case let .localFile(local): local.sampleRateKHz
        }
    }

    var isStereo: Bool {
        switch self.source {
        case .youtubeMusic, .youtubeVideo: true
        case let .localFile(local): local.channelCount >= 2
        }
    }

    var song: Song? {
        switch self.source {
        case let .youtubeMusic(song), let .youtubeVideo(song): song
        case .localFile: nil
        }
    }

    var localTrack: LocalTrack? {
        switch self.source {
        case let .localFile(local): local
        case .youtubeMusic, .youtubeVideo: nil
        }
    }

    var supportsLike: Bool {
        self.song != nil
    }

    var displayLine: String {
        if self.artist.isEmpty {
            return self.title
        }
        return "\(self.artist) - \(self.title)"
    }

    var marqueeLine: String {
        let durText = Self.formatTime(self.duration)
        if self.duration > 0 {
            return "\(self.displayLine) (\(durText))"
        }
        return self.displayLine
    }

    var deduplicationKey: String {
        switch self.source {
        case let .youtubeMusic(song), let .youtubeVideo(song):
            "yt:\(song.videoId)"
        case let .localFile(local):
            "file:\(local.url.standardizedFileURL.path):\(local.cueStart ?? 0):\(local.cueEnd ?? -1)"
        }
    }

    static func formatTime(_ seconds: TimeInterval) -> String {
        guard seconds.isFinite, seconds >= 0 else { return "00:00" }
        let total = Int(seconds)
        let mins = total / 60
        let secs = total % 60
        return String(format: "%02d:%02d", mins, secs)
    }

    static func formatCompactTime(_ seconds: TimeInterval) -> String {
        guard seconds.isFinite, seconds >= 0 else { return "0:00" }
        let total = Int(seconds)
        let mins = total / 60
        let secs = total % 60
        return String(format: "%d:%02d", mins, secs)
    }
}

enum VisualizerMode: Int, CaseIterable, Sendable {
    case spectrum = 0
    case oscilloscope = 1
    case off = 2

    var next: VisualizerMode {
        switch self {
        case .spectrum: .oscilloscope
        case .oscilloscope: .off
        case .off: .spectrum
        }
    }

    var label: String {
        switch self {
        case .spectrum: "Spectrum Analyzer"
        case .oscilloscope: "Oscilloscope"
        case .off: "Visualizer Off"
        }
    }
}

enum ActivePlaybackBackend: Equatable, Sendable {
    case none
    case youtube
    case local
}

extension Notification.Name {
    static let wenampPlaybackStateDidUpdate = Notification.Name("com.inisalman.wenamp.playbackStateDidUpdate")
    static let wenampVisualizerFrameDidUpdate = Notification.Name("com.inisalman.wenamp.visualizerFrameDidUpdate")
    static let wenampQueueDidUpdate = Notification.Name("com.inisalman.wenamp.queueDidUpdate")
}

/// Unified single source of truth coordinating YouTube Music (`PlayerService`),
/// Local Audio (`LocalAudioPlayer`), 10-band EQ (`EqualizerService`), Synced Lyrics
/// (`SyncedLyricsService`), and the live 19-band/8-band FFT visualizer (`SpectrumAnalyzerEngine`).
@MainActor
@Observable
final class WenampPlaybackCoordinator {
    static weak var shared: WenampPlaybackCoordinator?

    let authService: AuthService
    let accountService: AccountService
    let webKitManager: WebKitManager
    let ytMusicClient: any YTMusicClientProtocol
    let playerService: PlayerService
    let equalizerService: EqualizerService
    let syncedLyricsService: SyncedLyricsService
    let localAudioPlayer = LocalAudioPlayer()
    let spectrumAnalyzer = SpectrumAnalyzerEngine()

    private(set) var tracks: [WenampTrack] = []
    private(set) var currentTrackIndex: Int?
    private(set) var activeBackend: ActivePlaybackBackend = .none
    private(set) var localLibraryTracks: [LocalTrack] = []

    var showRemainingTime = false {
        didSet { self.notifyStateUpdated() }
    }

    var visualizerMode: VisualizerMode = .spectrum {
        didSet {
            if self.visualizerMode == .off {
                self.spectrumAnalyzer.reset()
                self.visualizerFrame = .idle
            }
            self.notifyStateUpdated()
            self.notifyVisualizerUpdated()
        }
    }

    private(set) var visualizerFrame: VisualizerFrame = .idle

    var isVisualizerVisible: Bool = true

    @ObservationIgnored var ensureWebViewHostAttached: (() -> Void)?

    private var stateTimer: Timer?
    private var visualizerTimer: Timer?
    private var lastSyncedLyricsTrackKey: String?
    private var lastObservedYouTubeVideoId: String?
    private var lastObservedYouTubeEnded = false

    init(
        authService: AuthService,
        accountService: AccountService,
        webKitManager: WebKitManager,
        ytMusicClient: any YTMusicClientProtocol,
        playerService: PlayerService,
        equalizerService: EqualizerService,
        syncedLyricsService: SyncedLyricsService
    ) {
        self.authService = authService
        self.accountService = accountService
        self.webKitManager = webKitManager
        self.ytMusicClient = ytMusicClient
        self.playerService = playerService
        self.equalizerService = equalizerService
        self.syncedLyricsService = syncedLyricsService

        self.localAudioPlayer.setVolume(Float(playerService.volume))
        self.localAudioPlayer.setBalance(equalizerService.settings.stereoBalance)
        self.syncLocalEQ()

        self.equalizerService.onSettingsChanged = { [weak self] _ in
            self?.syncLocalEQ()
            self?.notifyStateUpdated()
        }

        self.localAudioPlayer.onTrackFinished = { [weak self] in
            self?.handleLocalTrackFinished()
        }

        Self.shared = self
        self.startTimers()
    }

    isolated deinit {
        self.stateTimer?.invalidate()
        self.visualizerTimer?.invalidate()
    }

    // MARK: - Computed Unified State

    var currentTrack: WenampTrack? {
        if let idx = self.currentTrackIndex, self.tracks.indices.contains(idx) {
            return self.tracks[idx]
        }
        if self.activeBackend == .youtube, let song = self.playerService.currentTrack {
            return WenampTrack(song: song)
        }
        return nil
    }

    var isPlaying: Bool {
        switch self.activeBackend {
        case .local: self.localAudioPlayer.isPlaying
        case .youtube: self.playerService.isPlaying
        case .none: self.playerService.isPlaying
        }
    }

    var isPaused: Bool {
        switch self.activeBackend {
        case .local: self.localAudioPlayer.isPaused
        case .youtube: self.playerService.state == .paused
        case .none: false
        }
    }

    var isStopped: Bool {
        !self.isPlaying && !self.isPaused
    }

    var elapsed: TimeInterval {
        switch self.activeBackend {
        case .local: self.localAudioPlayer.currentTime
        case .youtube: max(0, self.playerService.progress)
        case .none: 0
        }
    }

    var duration: TimeInterval {
        switch self.activeBackend {
        case .local:
            let d = self.localAudioPlayer.duration
            return d > 0 ? d : (self.currentTrack?.duration ?? 0)
        case .youtube:
            let d = self.playerService.duration
            return d > 0 ? d : (self.currentTrack?.duration ?? 0)
        case .none:
            return self.currentTrack?.duration ?? 0
        }
    }

    var totalQueueDuration: TimeInterval {
        self.tracks.reduce(0) { $0 + max(0, $1.duration) }
    }

    var volume: Double {
        self.playerService.volume
    }

    var balance: Float {
        self.equalizerService.settings.stereoBalance
    }

    var shuffleMode: PlayerService.ShuffleMode {
        self.playerService.shuffleMode
    }

    var repeatMode: PlayerService.RepeatMode {
        self.playerService.repeatMode
    }

    var isCurrentTrackLiked: Bool {
        guard let song = self.currentTrack?.song else { return false }
        if SongLikeStatusManager.shared.isLiked(song) {
            return true
        }
        return self.playerService.currentTrack?.videoId == song.videoId
            && self.playerService.currentTrackLikeStatus == .like
    }

    var queueSourceSummary: String {
        let hasStream = self.tracks.contains { $0.song != nil }
        let hasLocal = self.tracks.contains { $0.localTrack != nil }
        switch (hasStream, hasLocal) {
        case (true, true): return "MIXED SOURCES"
        case (true, false): return "YOUTUBE MUSIC"
        case (false, true): return "LOCAL AUDIO"
        case (false, false): return "EMPTY"
        }
    }

    var hasLiveFFTInput: Bool {
        switch self.activeBackend {
        case .local:
            return self.localAudioPlayer.isPlaying
        case .youtube:
            return self.playerService.isPlaying && self.equalizerService.isTapRunning
        case .none:
            return false
        }
    }

    // MARK: - Startup Sync

    func syncInitialRestoredQueue() {
        let existing = self.playerService.queue
        if self.tracks.isEmpty, !existing.isEmpty {
            self.tracks = existing.map { WenampTrack(song: $0) }
            if self.playerService.currentIndex >= 0, self.playerService.currentIndex < self.tracks.count {
                self.currentTrackIndex = self.playerService.currentIndex
            }
            if self.playerService.currentTrack != nil {
                self.activeBackend = .youtube
            }
            self.notifyQueueUpdated()
            self.notifyStateUpdated()
        }
    }

    // MARK: - Playback Actions

    func playTrack(at index: Int) {
        guard self.tracks.indices.contains(index) else { return }
        self.currentTrackIndex = index
        let track = self.tracks[index]
        self.startTrack(track)
    }

    func playSong(_ song: Song, isVideo: Bool = false) {
        self.ensureWebViewHostAttached?()
        if let existingIdx = self.tracks.firstIndex(where: { $0.song?.videoId == song.videoId }) {
            self.playTrack(at: existingIdx)
            return
        }
        let track = WenampTrack(song: song, isVideo: isVideo)
        self.tracks.append(track)
        let idx = self.tracks.count - 1
        self.currentTrackIndex = idx
        self.notifyQueueUpdated()
        self.startTrack(track)
    }

    func playSongs(_ songs: [Song], startingAt index: Int = 0) {
        guard !songs.isEmpty else { return }
        self.ensureWebViewHostAttached?()
        self.localAudioPlayer.stop(clearTrack: true)
        self.tracks = songs.map { WenampTrack(song: $0) }
        let safeIdx = max(0, min(index, self.tracks.count - 1))
        self.currentTrackIndex = safeIdx
        self.activeBackend = .youtube
        self.notifyQueueUpdated()
        self.notifyStateUpdated()
        Task { @MainActor in
            await self.playerService.playQueue(songs, startingAt: safeIdx)
            self.equalizerService.retryStartIfEnabled()
            self.fetchLyricsForCurrentTrackIfNeeded()
            self.notifyStateUpdated()
        }
    }

    func appendSongs(_ songs: [Song]) {
        guard !songs.isEmpty else { return }
        let newTracks = songs.map { WenampTrack(song: $0) }
        self.tracks.append(contentsOf: newTracks)
        self.playerService.appendToQueue(songs)
        self.notifyQueueUpdated()
    }

    func playNext(_ song: Song) {
        let track = WenampTrack(song: song)
        let insertIndex = (self.currentTrackIndex ?? -1) + 1
        let clamped = min(max(0, insertIndex), self.tracks.count)
        self.tracks.insert(track, at: clamped)
        self.playerService.insertNextInQueue([song])
        self.notifyQueueUpdated()
    }

    func enqueueLocalURLs(_ urls: [URL], autoPlay: Bool) {
        Task { @MainActor in
            let loaded = await LocalTrackLoader.loadTracks(from: urls)
            guard !loaded.isEmpty else { return }
            let existingPaths = Set(self.localLibraryTracks.map { "\($0.url.path):\($0.cueStart ?? 0)" })
            for item in loaded {
                let key = "\(item.url.path):\(item.cueStart ?? 0)"
                if !existingPaths.contains(key) {
                    self.localLibraryTracks.append(item)
                }
            }
            let firstNewIndex = self.tracks.count
            self.tracks.append(contentsOf: loaded.map { WenampTrack(localTrack: $0) })
            self.notifyQueueUpdated()
            if autoPlay || self.currentTrackIndex == nil {
                self.playTrack(at: firstNewIndex)
            }
        }
    }

    func playLocalTrack(_ localTrack: LocalTrack) {
        if let existingIdx = self.tracks.firstIndex(where: {
            $0.localTrack?.url == localTrack.url && $0.localTrack?.cueStart == localTrack.cueStart
        }) {
            self.playTrack(at: existingIdx)
            return
        }
        let track = WenampTrack(localTrack: localTrack)
        self.tracks.append(track)
        let idx = self.tracks.count - 1
        self.notifyQueueUpdated()
        self.playTrack(at: idx)
    }

    func playVideoId(_ videoId: String, isVideo: Bool = false) {
        let trimmed = videoId.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        self.ensureWebViewHostAttached?()
        Task { @MainActor in
            if let song = try? await self.ytMusicClient.getSong(videoId: trimmed) {
                self.playSong(song, isVideo: isVideo)
            } else {
                let placeholder = Song.placeholder(videoId: trimmed)
                self.playSong(placeholder, isVideo: isVideo)
            }
        }
    }

    func openURLString(_ raw: String) {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        if let videoId = Self.extractYouTubeVideoId(from: trimmed) {
            let isVideo = trimmed.lowercased().contains("youtube.com") && !trimmed.lowercased().contains("music.youtube.com")
                || trimmed.lowercased().contains("youtu.be")
            self.playVideoId(videoId, isVideo: isVideo)
        } else if let url = URL(string: trimmed), url.isFileURL {
            self.enqueueLocalURLs([url], autoPlay: true)
        }
    }

    func play(preferring selectedIndex: Int? = nil) {
        if self.activeBackend == .local, self.localAudioPlayer.isPaused {
            self.localAudioPlayer.resume()
            self.notifyStateUpdated()
            return
        }
        if self.activeBackend == .youtube, self.playerService.state == .paused {
            Task { @MainActor in
                await self.playerService.resume()
                self.equalizerService.retryStartIfEnabled()
                self.notifyStateUpdated()
            }
            return
        }
        if let idx = selectedIndex, self.tracks.indices.contains(idx) {
            self.playTrack(at: idx)
            return
        }
        if let idx = self.currentTrackIndex, self.tracks.indices.contains(idx) {
            self.playTrack(at: idx)
            return
        }
        if !self.tracks.isEmpty {
            self.playTrack(at: 0)
        }
    }

    func playPause() {
        if self.isPlaying {
            self.pause()
        } else {
            self.play()
        }
    }

    func pause() {
        switch self.activeBackend {
        case .local:
            self.localAudioPlayer.pause()
            self.notifyStateUpdated()
        case .youtube:
            Task { @MainActor in
                await self.playerService.pause()
                self.notifyStateUpdated()
            }
        case .none:
            break
        }
    }

    func stop() {
        self.localAudioPlayer.stop(clearTrack: false)
        Task { @MainActor in
            await self.playerService.stop()
            self.spectrumAnalyzer.reset()
            self.visualizerFrame = .idle
            self.notifyStateUpdated()
            self.notifyVisualizerUpdated()
        }
    }

    func next() {
        guard !self.tracks.isEmpty else {
            Task { @MainActor in await self.playerService.next() }
            return
        }
        if self.repeatMode == .one, let idx = self.currentTrackIndex {
            self.playTrack(at: idx)
            return
        }
        if self.shuffleMode != .off, self.tracks.count > 1 {
            let current = self.currentTrackIndex ?? -1
            var candidates = Array(self.tracks.indices)
            candidates.removeAll { $0 == current }
            if let randomIdx = candidates.randomElement() {
                self.playTrack(at: randomIdx)
                return
            }
        }
        let nextIndex = (self.currentTrackIndex ?? -1) + 1
        if nextIndex < self.tracks.count {
            self.playTrack(at: nextIndex)
        } else if self.repeatMode == .all {
            self.playTrack(at: 0)
        } else if self.activeBackend == .youtube {
            Task { @MainActor in await self.playerService.next() }
        } else {
            self.stop()
        }
    }

    func previous() {
        if self.elapsed > 3 {
            self.seek(to: 0)
            return
        }
        guard !self.tracks.isEmpty else {
            Task { @MainActor in await self.playerService.previous() }
            return
        }
        let prevIndex = (self.currentTrackIndex ?? 1) - 1
        if prevIndex >= 0 {
            self.playTrack(at: prevIndex)
        } else if self.repeatMode == .all {
            self.playTrack(at: self.tracks.count - 1)
        } else {
            self.seek(to: 0)
        }
    }

    func seek(to time: TimeInterval) {
        let clamped = min(max(0, time), max(self.duration, 0))
        switch self.activeBackend {
        case .local:
            self.localAudioPlayer.seek(to: clamped)
            self.notifyStateUpdated()
        case .youtube:
            Task { @MainActor in
                await self.playerService.seek(to: clamped)
                self.notifyStateUpdated()
            }
        case .none:
            break
        }
    }

    func seekBy(delta: TimeInterval) {
        self.seek(to: self.elapsed + delta)
    }

    func setVolume(_ value: Double) {
        let clamped = min(1, max(0, value))
        self.localAudioPlayer.setVolume(Float(clamped))
        Task { @MainActor in
            await self.playerService.setVolume(clamped)
            self.notifyStateUpdated()
        }
    }

    func setBalance(_ value: Float) {
        let clamped = min(1, max(-1, value))
        // Snap gently near center detent.
        let snapped: Float = abs(clamped) < 0.04 ? 0 : clamped
        self.localAudioPlayer.setBalance(snapped)
        self.equalizerService.setStereoBalance(snapped)
        self.notifyStateUpdated()
    }

    func cycleShuffleMode() {
        self.playerService.toggleShuffle()
        self.notifyStateUpdated()
    }

    func cycleRepeatMode() {
        self.playerService.cycleRepeatMode()
        self.notifyStateUpdated()
    }

    func toggleLikeCurrentTrack() {
        guard let song = self.currentTrack?.song else { return }
        self.toggleLike(song: song)
    }

    func toggleLike(song: Song) {
        Task { @MainActor in
            if SongLikeStatusManager.shared.isLiked(song) {
                _ = await SongLikeStatusManager.shared.unlike(song)
            } else {
                _ = await SongLikeStatusManager.shared.like(song)
            }
            self.notifyStateUpdated()
        }
    }

    func toggleDislike(song: Song) {
        Task { @MainActor in
            if SongLikeStatusManager.shared.status(for: song.videoId) == .dislike {
                _ = await SongLikeStatusManager.shared.undislike(song)
            } else {
                _ = await SongLikeStatusManager.shared.dislike(song)
            }
            self.notifyStateUpdated()
        }
    }

    func insertPlayNext(song: Song, isVideo: Bool = false) {
        let track = WenampTrack(song: song, isVideo: isVideo)
        if let currentIdx = self.currentTrackIndex, self.tracks.indices.contains(currentIdx) {
            self.tracks.insert(track, at: currentIdx + 1)
        } else {
            self.tracks.append(track)
        }
        self.notifyQueueUpdated()
    }

    func insertPlayNext(localTrack: LocalTrack) {
        let track = WenampTrack(localTrack: localTrack)
        if let currentIdx = self.currentTrackIndex, self.tracks.indices.contains(currentIdx) {
            self.tracks.insert(track, at: currentIdx + 1)
        } else {
            self.tracks.append(track)
        }
        self.notifyQueueUpdated()
    }

    func copyTrackLink(for song: Song) {
        let urlString = "https://music.youtube.com/watch?v=\(song.videoId)"
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.setString(urlString, forType: .string)
    }

    func copyLocalPath(for local: LocalTrack) {
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.setString(local.url.path, forType: .string)
    }

    func startRadio(for song: Song) {
        self.ensureWebViewHostAttached?()
        Task { @MainActor in
            let radioSongs = (try? await self.ytMusicClient.getRadioQueue(videoId: song.videoId)) ?? []
            if radioSongs.isEmpty {
                self.playSong(song)
            } else {
                var list = radioSongs
                if list.first?.videoId != song.videoId {
                    list.insert(song, at: 0)
                }
                self.playSongs(list, startingAt: 0)
            }
        }
    }

    // MARK: - Queue Editing

    func removeTracks(at indices: IndexSet) {
        guard !indices.isEmpty else { return }
        let currentID = self.currentTrack?.id
        for idx in indices.sorted(by: >) where self.tracks.indices.contains(idx) {
            self.tracks.remove(at: idx)
        }
        if let currentID {
            self.currentTrackIndex = self.tracks.firstIndex(where: { $0.id == currentID })
        }
        if self.tracks.isEmpty {
            self.currentTrackIndex = nil
            self.stop()
        }
        self.notifyQueueUpdated()
        self.notifyStateUpdated()
    }

    func cropTracks(keeping indices: IndexSet) {
        guard !indices.isEmpty else { return }
        let toRemove = IndexSet(self.tracks.indices.filter { !indices.contains($0) })
        self.removeTracks(at: toRemove)
    }

    func removeAllTracks() {
        self.tracks.removeAll()
        self.currentTrackIndex = nil
        self.playerService.clearQueue()
        self.stop()
        self.notifyQueueUpdated()
        self.notifyStateUpdated()
    }

    func removeDuplicates() {
        let currentID = self.currentTrack?.id
        var seen = Set<String>()
        self.tracks = self.tracks.filter { seen.insert($0.deduplicationKey).inserted }
        if let currentID {
            self.currentTrackIndex = self.tracks.firstIndex(where: { $0.id == currentID })
        }
        self.notifyQueueUpdated()
    }

    func moveTrack(from sourceIndex: Int, to destinationIndex: Int) {
        guard self.tracks.indices.contains(sourceIndex),
              destinationIndex >= 0, destinationIndex <= self.tracks.count
        else { return }
        let currentID = self.currentTrack?.id
        let item = self.tracks.remove(at: sourceIndex)
        let target = destinationIndex > sourceIndex ? destinationIndex - 1 : destinationIndex
        self.tracks.insert(item, at: min(max(0, target), self.tracks.count))
        if let currentID {
            self.currentTrackIndex = self.tracks.firstIndex(where: { $0.id == currentID })
        }
        self.notifyQueueUpdated()
    }

    func sortByTitle() {
        let currentID = self.currentTrack?.id
        self.tracks.sort { $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending }
        self.realignCurrentIndex(currentID)
    }

    func sortByArtist() {
        let currentID = self.currentTrack?.id
        self.tracks.sort { $0.artist.localizedCaseInsensitiveCompare($1.artist) == .orderedAscending }
        self.realignCurrentIndex(currentID)
    }

    func sortByDuration() {
        let currentID = self.currentTrack?.id
        self.tracks.sort { $0.duration < $1.duration }
        self.realignCurrentIndex(currentID)
    }

    func reverseQueue() {
        let currentID = self.currentTrack?.id
        self.tracks.reverse()
        self.realignCurrentIndex(currentID)
    }

    func randomizeQueue() {
        let currentID = self.currentTrack?.id
        self.tracks.shuffle()
        self.realignCurrentIndex(currentID)
    }

    func exportQueueAsM3U(to url: URL) throws {
        var lines = ["#EXTM3U"]
        for track in self.tracks {
            let secs = Int(track.duration.rounded())
            lines.append("#EXTINF:\(secs),\(track.displayLine)")
            switch track.source {
            case let .localFile(local):
                lines.append(local.url.path)
            case let .youtubeMusic(song), let .youtubeVideo(song):
                lines.append("https://music.youtube.com/watch?v=\(song.videoId)")
            }
        }
        try lines.joined(separator: "\n").write(to: url, atomically: true, encoding: .utf8)
    }

    // MARK: - Internal Engine Control

    private func startTrack(_ track: WenampTrack) {
        switch track.source {
        case let .localFile(local):
            Task { @MainActor in
                await self.playerService.pause()
            }
            self.activeBackend = .local
            self.syncLocalEQ()
            do {
                try self.localAudioPlayer.play(local)
            } catch {
                DiagnosticsLogger.player.error("LocalAudioPlayer failed: \(error.localizedDescription)")
            }
            self.fetchLyricsForCurrentTrackIfNeeded()
            self.notifyStateUpdated()

        case let .youtubeMusic(song), let .youtubeVideo(song):
            self.ensureWebViewHostAttached?()
            self.localAudioPlayer.stop(clearTrack: true)
            self.activeBackend = .youtube
            self.lastObservedYouTubeEnded = false
            Task { @MainActor in
                await self.playerService.play(song: song)
                self.equalizerService.retryStartIfEnabled()
                self.fetchLyricsForCurrentTrackIfNeeded()
                self.notifyStateUpdated()
            }
        }
    }

    private func handleLocalTrackFinished() {
        guard self.activeBackend == .local else { return }
        if self.repeatMode == .one, let idx = self.currentTrackIndex {
            self.playTrack(at: idx)
            return
        }
        self.next()
    }

    private func realignCurrentIndex(_ currentID: UUID?) {
        if let currentID {
            self.currentTrackIndex = self.tracks.firstIndex(where: { $0.id == currentID })
        }
        self.notifyQueueUpdated()
        self.notifyStateUpdated()
    }

    private func syncLocalEQ() {
        let eq = self.equalizerService.settings
        self.localAudioPlayer.applyEQ(
            isEnabled: eq.isEnabled,
            preampDB: eq.preampDB,
            bandGainsDB: eq.bandGainsDB
        )
        self.localAudioPlayer.setBalance(eq.stereoBalance)
    }

    func fetchLyricsForCurrentTrackIfNeeded() {
        guard let track = self.currentTrack else { return }
        let key = track.deduplicationKey
        guard key != self.lastSyncedLyricsTrackKey else { return }
        self.lastSyncedLyricsTrackKey = key

        let videoId = track.song?.videoId ?? track.id.uuidString
        let info = LyricsSearchInfo(
            title: track.title,
            artist: track.artist,
            album: track.album.isEmpty ? nil : track.album,
            duration: track.duration > 0 ? track.duration : nil,
            videoId: videoId
        )
        Task { @MainActor in
            await self.syncedLyricsService.fetchLyrics(for: info)
            self.notifyStateUpdated()
        }
    }

    private func startTimers() {
        self.stateTimer?.invalidate()
        self.stateTimer = Timer.scheduledTimer(withTimeInterval: 0.25, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.pollPlaybackState()
            }
        }

        // 30 FPS visualizer loop (pauses cleanly when hidden or .off for minimal CPU).
        self.visualizerTimer?.invalidate()
        self.visualizerTimer = Timer.scheduledTimer(withTimeInterval: 1.0 / 30.0, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.tickVisualizer()
            }
        }
    }

    private func pollPlaybackState() {
        // Detect if YouTube track changed externally (e.g., via PlayerService queue or media keys).
        if self.activeBackend == .youtube || self.activeBackend == .none {
            if let ytTrack = self.playerService.currentTrack {
                if self.lastObservedYouTubeVideoId != ytTrack.videoId {
                    self.lastObservedYouTubeVideoId = ytTrack.videoId
                    self.activeBackend = .youtube
                    if let idx = self.tracks.firstIndex(where: { $0.song?.videoId == ytTrack.videoId }) {
                        self.currentTrackIndex = idx
                    } else {
                        self.tracks.append(WenampTrack(song: ytTrack))
                        self.currentTrackIndex = self.tracks.count - 1
                        self.notifyQueueUpdated()
                    }
                    self.fetchLyricsForCurrentTrackIfNeeded()
                }
                if self.playerService.state == .ended, !self.lastObservedYouTubeEnded {
                    self.lastObservedYouTubeEnded = true
                    self.next()
                } else if self.playerService.state != .ended {
                    self.lastObservedYouTubeEnded = false
                }
            }
        }
        self.notifyStateUpdated()
    }

    private func tickVisualizer() {
        guard self.isVisualizerVisible, self.visualizerMode != .off else {
            return
        }
        let ring: AudioRingBuffer = switch self.activeBackend {
        case .local: self.localAudioPlayer.ringBuffer
        case .youtube, .none: self.equalizerService.ringBuffer
        }
        let nextFrame = self.spectrumAnalyzer.analyze(from: ring, isPlaying: self.isPlaying)
        if nextFrame != self.visualizerFrame {
            self.visualizerFrame = nextFrame
            self.notifyVisualizerUpdated()
        }
    }

    private func notifyStateUpdated() {
        NotificationCenter.default.post(name: .wenampPlaybackStateDidUpdate, object: self)
    }

    private func notifyVisualizerUpdated() {
        NotificationCenter.default.post(name: .wenampVisualizerFrameDidUpdate, object: self)
    }

    private func notifyQueueUpdated() {
        NotificationCenter.default.post(name: .wenampQueueDidUpdate, object: self)
    }

    static func extractYouTubeVideoId(from raw: String) -> String? {
        if raw.count == 11, raw.range(of: "^[A-Za-z0-9_-]{11}$", options: .regularExpression) != nil {
            return raw
        }
        guard let url = URL(string: raw),
              let components = URLComponents(url: url, resolvingAgainstBaseURL: false)
        else { return nil }
        let host = (components.host ?? "").lowercased()
        if host.contains("youtu.be") {
            let pathId = components.path.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
            return pathId.isEmpty ? nil : pathId
        }
        if host.contains("youtube.com") {
            if let v = components.queryItems?.first(where: { $0.name == "v" })?.value, !v.isEmpty {
                return v
            }
        }
        return nil
    }
}
