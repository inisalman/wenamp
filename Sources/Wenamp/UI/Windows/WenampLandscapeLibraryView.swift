import AppKit
import Foundation
import LocalAudioEngine
import UniformTypeIdentifiers
import WinampSkinEngine

/// Active pane content rendered inside the single shared right-hand well of the Landscape layout.
enum LandscapePaneMode: Equatable {
    case catalog
    case queue
    case lyrics
    case video
}

struct OpenedPlaylistContext: Equatable {
    let id: String
    let title: String
    let canDelete: Bool
}

/// Shared column geometry translated verbatim from `docs/design/tokens.json` `windows.landscape.layout.catalogColumns`.
/// Keeps headers, catalog rows, and queue rows locked in exact vertical alignment at any window width.
struct LandscapeCatalogColumns {
    let indexRect: NSRect
    let titleRect: NSRect
    let artistRect: NSRect
    let albumRect: NSRect
    let sourceRect: NSRect
    let timeRect: NSRect
    let actionsRect: NSRect

    static func compute(originX: CGFloat = 0, width: CGFloat, y: CGFloat = 0, height: CGFloat = 27) -> LandscapeCatalogColumns {
        let inset: CGFloat = 6.5
        let gap: CGFloat = 6.0
        let indexW: CGFloat = 17.0
        let sourceW: CGFloat = 36.0
        let timeW: CGFloat = 28.0
        let actionsW: CGFloat = 37.0

        let fixedTotal = inset * 2 + indexW + sourceW + timeW + actionsW + gap * 6
        let flexPool = max(120.0, width - fixedTotal)
        let totalWeight: CGFloat = 1.5 + 0.8 + 1.0
        let titleW = (flexPool * (1.5 / totalWeight)).rounded(.down)
        let artistW = (flexPool * (0.8 / totalWeight)).rounded(.down)
        let albumW = max(40.0, flexPool - titleW - artistW)

        var x = originX + inset
        let indexRect = NSRect(x: x, y: y, width: indexW, height: height)
        x += indexW + gap
        let titleRect = NSRect(x: x, y: y, width: titleW, height: height)
        x += titleW + gap
        let artistRect = NSRect(x: x, y: y, width: artistW, height: height)
        x += artistW + gap
        let albumRect = NSRect(x: x, y: y, width: albumW, height: height)
        x += albumW + gap
        let sourceRect = NSRect(x: x, y: y, width: sourceW, height: height)
        x += sourceW + gap
        let timeRect = NSRect(x: x, y: y, width: timeW, height: height)
        x += timeW + gap
        let actionsRect = NSRect(x: x, y: y, width: actionsW, height: height)

        return LandscapeCatalogColumns(
            indexRect: indexRect,
            titleRect: titleRect,
            artistRect: artistRect,
            albumRect: albumRect,
            sourceRect: sourceRect,
            timeRect: timeRect,
            actionsRect: actionsRect
        )
    }
}

// MARK: - Landscape Workspace Controller (Media Library Rail + Shared Catalog / Queue / Lyrics Pane)

@MainActor
final class LandscapeWorkspaceController: NSObject {
    private let coordinator: WenampPlaybackCoordinator
    private var loginWindowController: WenampLoginWindowController?

    let frameView = LandscapeLibraryFrameView(frame: NSRect(x: 0, y: 0, width: 720, height: 370))

    private(set) var paneMode: LandscapePaneMode = .catalog
    private(set) var activeSection: MediaLibraryNavSection = .home
    private(set) var activeFilter: MediaLibrarySearchFilter = .songs
    private(set) var loadState: MediaLibraryContentLoadState = .idle
    private var catalogRows: [MediaLibraryCatalogRow] = []
    private var lastQueueTrackIDs: [UUID] = []
    private var openedPlaylist: OpenedPlaylistContext?
    private var fetchTask: Task<Void, Never>?
    private var suggestionTask: Task<Void, Never>?
    private var hasLoadedInitialHome = false

    private(set) var autoSyncLyrics = true
    private var lastHighlightedLyricIndex: Int?
    var isFloatingPiPActive: Bool = false {
        didSet {
            self.frameView.videoView.isFloatingPiPActive = self.isFloatingPiPActive
            self.refreshVideo()
        }
    }

    var onPaneModeChanged: ((LandscapePaneMode) -> Void)?
    var onOpenFilePicker: (() -> Void)?
    var onPromptYouTubeURL: (() -> Void)?
    var onOpenJumpToFile: (() -> Void)?
    var onToggleFloatingPiP: (() -> Void)?
    var onTriggerNativePiP: (() -> Void)?
    var onAuthStateChanged: (() -> Void)?

    init(coordinator: WenampPlaybackCoordinator) {
        self.coordinator = coordinator
        super.init()
        self.wireView()
        self.refreshAll()
    }

    func loadInitialContentIfNeeded() {
        guard !self.hasLoadedInitialHome else { return }
        self.hasLoadedInitialHome = true
        self.selectSection(.home, switchToCatalog: false)
    }

    func setPaneMode(_ mode: LandscapePaneMode) {
        guard self.paneMode != mode else { return }
        self.paneMode = mode
        self.frameView.hideSearchSuggestions()
        self.frameView.setPaneMode(mode)
        if mode == .lyrics {
            self.coordinator.fetchLyricsForCurrentTrackIfNeeded()
            self.refreshLyrics()
        } else if mode == .video {
            self.refreshVideo()
        } else if mode == .queue {
            self.refreshQueue()
        } else {
            self.refreshChromeState()
        }
        self.onPaneModeChanged?(mode)
    }

    func toggleQueuePane() {
        if self.paneMode == .queue {
            self.setPaneMode(.catalog)
        } else {
            self.setPaneMode(.queue)
        }
    }

    func toggleLyricsPane() {
        if self.paneMode == .lyrics {
            self.setPaneMode(.catalog)
        } else {
            self.setPaneMode(.lyrics)
        }
    }

    func toggleVideoPane() {
        if self.paneMode == .video {
            self.setPaneMode(.catalog)
        } else {
            self.setPaneMode(.video)
        }
    }

    func refreshVideo() {
        let c = self.coordinator
        let track = c.currentTrack
        let v = self.frameView.videoView
        v.songTitle = track?.title ?? "No Video Playing"
        v.artistName = track?.artist ?? "Play a YouTube Music track or video to watch here"
        v.hasStreamVideo = (track?.song != nil)
        v.isFloatingPiPActive = self.isFloatingPiPActive
        v.statusText = self.isFloatingPiPActive
            ? "FLOATING PIP ACTIVE"
            : (track?.song != nil ? "YOUTUBE MUSIC VIDEO" : "NO STREAM LOADED")
        v.timingText = "\(WenampTrack.formatTime(c.elapsed)) / \(WenampTrack.formatTime(c.duration))"
    }

    func setDragHighlighted(_ hovering: Bool) {
        self.frameView.emptyQueueView.isDragHighlighted = hovering
    }

    func focusSearch(withQuery query: String? = nil) {
        self.setPaneMode(.catalog)
        if let query, !query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            self.frameView.searchField.stringValue = query
            self.activeSection = .search
            self.frameView.activeSection = .search
            self.performSearch(query: query)
        }
        self.frameView.window?.makeKeyAndOrderFront(nil)
        self.frameView.window?.makeFirstResponder(self.frameView.searchField)
    }

    func refreshAll() {
        self.refreshChromeState()
        self.refreshQueue()
        if self.paneMode == .lyrics {
            self.refreshLyrics()
        } else if self.paneMode == .video {
            self.refreshVideo()
        }
    }

    func refreshChromeState() {
        let auth = self.coordinator.authService.state
        let accountName = self.coordinator.accountService.currentAccount?.name
        let newSubtitle: String
        let newConnected: Bool
        switch auth {
        case .loggedIn:
            newSubtitle = accountName ?? "Account: Connected"
            newConnected = true
        case .loggingIn:
            newSubtitle = "Signing in..."
            newConnected = false
        case .initializing:
            newSubtitle = "Checking session..."
            newConnected = false
        case .loggedOut:
            newSubtitle = "Sign in to connect"
            newConnected = false
        }
        if self.frameView.accountSubtitle != newSubtitle {
            self.frameView.accountSubtitle = newSubtitle
        }
        if self.frameView.isAccountConnected != newConnected {
            self.frameView.isAccountConnected = newConnected
        }

        let countStr = "\(self.coordinator.tracks.count)"
        if self.frameView.queueSwitchButton.countText != countStr {
            self.frameView.queueSwitchButton.countText = countStr
        }

        self.frameView.activeVideoId = self.coordinator.currentTrack?.song?.videoId
        self.frameView.activeLocalPath = self.coordinator.currentTrack?.localTrack?.url.path
        self.frameView.syncVisibleCatalogRowStates()
    }

    func refreshQueue() {
        let c = self.coordinator
        let countStr = "\(c.tracks.count)"
        if self.frameView.queueSwitchButton.countText != countStr {
            self.frameView.queueSwitchButton.countText = countStr
        }

        let newIDs = c.tracks.map(\.id)
        let listChanged = (newIDs != self.lastQueueTrackIDs)
        self.lastQueueTrackIDs = newIDs

        self.frameView.queueTracks = c.tracks
        self.frameView.queueCurrentIndex = c.currentTrackIndex

        let trackDur = WenampTrack.formatTime(c.duration)
        let totalDur = WenampTrack.formatTime(c.totalQueueDuration)
        let newTiming = "\(c.tracks.count) \(c.tracks.count == 1 ? "TRACK" : "TRACKS")  |  \(trackDur) / \(totalDur)"
        let newSummary = c.queueSourceSummary
        let footerChanged = (self.frameView.queueTimingText != newTiming) || (self.frameView.queueSourceSummary != newSummary)
        self.frameView.queueTimingText = newTiming
        self.frameView.queueSourceSummary = newSummary

        if listChanged {
            self.frameView.reloadQueueTable()
        } else {
            self.frameView.syncVisibleQueueRowStates()
            if footerChanged, self.paneMode == .queue {
                self.frameView.needsDisplay = true
            }
        }
    }

    func refreshLyrics() {
        let c = self.coordinator
        let track = c.currentTrack
        let lv = self.frameView.lyricsView
        lv.songTitle = track?.title ?? "No Track Playing"
        lv.artistName = track?.artist ?? "Play a track to load synced lyrics"
        lv.syncToggle.isLit = self.autoSyncLyrics
        lv.timingText = "\(WenampTrack.formatTime(c.elapsed)) / \(WenampTrack.formatTime(c.duration))"

        let svc = c.syncedLyricsService
        if svc.isLoading {
            lv.modeLabel = "LOADING LYRICS..."
            lv.updateLines([], activeIndex: nil, emptyMessage: "Searching synced lyrics providers...")
        } else {
            switch svc.currentLyrics {
            case let .synced(synced):
                lv.modeLabel = "TIME-SYNCED"
                let timeMs = Int(c.elapsed * 1000.0)
                let activeIdx = synced.currentLineIndex(at: timeMs)
                let rows = synced.lines.map { line in
                    LandscapeLyricsPaneView.LyricLine(
                        timestamp: Self.formatMs(line.timeInMs),
                        seconds: TimeInterval(line.timeInMs) / 1000.0,
                        text: line.text
                    )
                }
                let changed = (activeIdx != self.lastHighlightedLyricIndex)
                self.lastHighlightedLyricIndex = activeIdx
                lv.updateLines(rows, activeIndex: activeIdx, emptyMessage: "")
                if changed, self.autoSyncLyrics, let activeIdx {
                    lv.scrollLineToCenter(activeIdx)
                }

            case let .plain(plain):
                lv.modeLabel = "PLAIN LYRICS"
                let rows = plain.text
                    .components(separatedBy: .newlines)
                    .map { $0.trimmingCharacters(in: .whitespaces) }
                    .filter { !$0.isEmpty }
                    .map { LandscapeLyricsPaneView.LyricLine(timestamp: nil, seconds: nil, text: $0) }
                lv.updateLines(rows, activeIndex: nil, emptyMessage: "No lyrics available for this track.")

            case .unavailable:
                lv.modeLabel = "UNAVAILABLE"
                lv.updateLines([], activeIndex: nil, emptyMessage: "No synced or plain lyrics found for this track.")
            }
        }
        lv.needsDisplay = true
    }

    // MARK: - Section & Filter Navigation

    func selectSection(_ section: MediaLibraryNavSection, switchToCatalog: Bool = true) {
        self.activeSection = section
        self.openedPlaylist = nil
        self.frameView.openedPlaylist = nil
        self.frameView.activeSection = section
        self.frameView.hideSearchSuggestions()
        if switchToCatalog {
            self.setPaneMode(.catalog)
        }
        self.fetchTask?.cancel()

        switch section {
        case .home:
            self.loadHome()
        case .explore:
            self.loadExplore()
        case .search:
            let q = self.frameView.searchField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
            if !q.isEmpty {
                self.performSearch(query: q)
            } else {
                self.loadState = .loaded
                self.frameView.updateCatalog(
                    rows: self.catalogRows,
                    state: .loaded,
                    emptyHint: "Type a song, artist, album, or playlist above and press Return.",
                    footerSource: "YOUTUBE MUSIC + LOCAL"
                )
            }
        case .likedSongs:
            self.loadLikedSongs()
        case .playlists:
            self.loadLibraryPlaylists()
        case .albums:
            self.loadLibraryAlbums()
        case .artists:
            self.loadLibraryArtists()
        case .history:
            self.loadHistory()
        case .localMusic:
            self.loadLocalMusic()
        }
    }

    func selectFilter(_ filter: MediaLibrarySearchFilter) {
        self.activeFilter = filter
        self.frameView.activeFilter = filter
        self.setPaneMode(.catalog)

        let query = self.frameView.searchField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        if !query.isEmpty {
            self.performSearch(query: query)
            return
        }

        // When no search query is entered, map filter tabs cleanly to library discovery views
        switch filter {
        case .songs:
            if self.activeSection == .playlists || self.activeSection == .albums || self.activeSection == .artists {
                self.selectSection(.home)
            }
        case .albums:
            self.selectSection(.albums)
        case .artists:
            self.selectSection(.artists)
        case .playlists:
            self.selectSection(.playlists)
        case .videos:
            if self.activeSection != .home && self.activeSection != .explore {
                self.selectSection(.explore)
            }
        case .podcasts:
            self.loadPodcastsDiscovery()
        }
    }

    private func loadPodcastsDiscovery() {
        self.openedPlaylist = nil
        self.frameView.openedPlaylist = nil
        self.setLoading("Loading Podcasts...")
        self.fetchTask = Task { @MainActor [weak self] in
            guard let self else { return }
            do {
                let sections = try await self.coordinator.ytMusicClient.getPodcasts()
                guard !Task.isCancelled else { return }
                var rows: [MediaLibraryCatalogRow] = []
                for section in sections {
                    for item in section.items {
                        switch item {
                        case let .show(show):
                            rows.append(MediaLibraryCatalogRow(
                                title: show.title,
                                artist: show.author ?? "Podcast",
                                album: show.episodeCount.map { "\($0) episodes" } ?? section.title,
                                sourceBadge: "POD",
                                duration: 0,
                                song: nil,
                                localTrack: nil,
                                isVideo: false,
                                playlistId: nil,
                                albumId: nil,
                                podcastShowId: show.id
                            ))
                        case let .episode(ep):
                            let song = ep.playbackSong
                            rows.append(MediaLibraryCatalogRow(
                                title: ep.title,
                                artist: ep.showTitle ?? "Podcast",
                                album: ep.publishedDate ?? section.title,
                                sourceBadge: "POD",
                                duration: TimeInterval(ep.durationSeconds ?? 0),
                                song: song,
                                localTrack: nil,
                                isVideo: false,
                                playlistId: nil,
                                albumId: nil
                            ))
                        }
                    }
                }
                self.catalogRows = rows
                self.loadState = .loaded
                self.frameView.updateCatalog(
                    rows: rows,
                    state: .loaded,
                    emptyHint: "No podcasts returned. Try searching for a show above.",
                    footerSource: "YOUTUBE MUSIC PODCASTS"
                )
            } catch {
                guard !Task.isCancelled else { return }
                self.setError("Could not load Podcasts: \(error.localizedDescription)")
            }
        }
    }

    private func openPodcastShow(browseId: String, title: String) {
        self.openedPlaylist = nil
        self.frameView.openedPlaylist = nil
        self.setLoading("Loading \"\(title)\"...")
        self.fetchTask = Task { @MainActor [weak self] in
            guard let self else { return }
            do {
                let detail = try await self.coordinator.ytMusicClient.getPodcastShow(browseId: browseId)
                guard !Task.isCancelled else { return }
                let rows = detail.episodes.map { ep in
                    MediaLibraryCatalogRow(
                        title: ep.title,
                        artist: ep.showTitle ?? detail.show.author ?? title,
                        album: ep.publishedDate ?? title,
                        sourceBadge: "POD",
                        duration: TimeInterval(ep.durationSeconds ?? 0),
                        song: ep.playbackSong,
                        localTrack: nil,
                        isVideo: false,
                        playlistId: nil,
                        albumId: nil
                    )
                }
                self.catalogRows = rows
                self.loadState = .loaded
                self.frameView.updateCatalog(
                    rows: rows,
                    state: .loaded,
                    emptyHint: "No episodes available for \"\(title)\".",
                    footerSource: "YOUTUBE MUSIC PODCASTS"
                )
            } catch {
                guard !Task.isCancelled else { return }
                self.setError("Could not open podcast \"\(title)\": \(error.localizedDescription)")
            }
        }
    }

    // MARK: - Live Data Fetchers

    private func loadHome() {
        self.setLoading("Loading Home & Quick Picks...")
        self.fetchTask = Task { @MainActor [weak self] in
            guard let self else { return }
            do {
                let home = try await self.coordinator.ytMusicClient.getHome(forceRefresh: false)
                guard !Task.isCancelled else { return }
                self.applyHomeResponse(home)
            } catch {
                guard !Task.isCancelled else { return }
                // Fall back gracefully to local tracks if offline/unauthenticated
                let localRows = self.makeLocalRows(self.coordinator.localLibraryTracks)
                if !localRows.isEmpty {
                    self.catalogRows = localRows
                    self.loadState = .loaded
                    self.frameView.updateCatalog(
                        rows: localRows,
                        state: .loaded,
                        emptyHint: "",
                        footerSource: "LOCAL LIBRARY"
                    )
                } else {
                    self.setError("Could not load YouTube Music Home: \(error.localizedDescription)")
                }
            }
        }
    }

    private func loadExplore() {
        self.setLoading("Loading Explore...")
        self.fetchTask = Task { @MainActor [weak self] in
            guard let self else { return }
            do {
                let explore = try await self.coordinator.ytMusicClient.getExplore()
                guard !Task.isCancelled else { return }
                self.applyHomeResponse(explore)
            } catch {
                guard !Task.isCancelled else { return }
                self.setError("Could not load Explore: \(error.localizedDescription)")
            }
        }
    }

    private func loadHistory() {
        self.setLoading("Loading Listening History...")
        self.fetchTask = Task { @MainActor [weak self] in
            guard let self else { return }
            do {
                let history = try await self.coordinator.ytMusicClient.getHistory()
                guard !Task.isCancelled else { return }
                self.applyHomeResponse(history)
            } catch {
                guard !Task.isCancelled else { return }
                self.setError("Sign in to Google Account to view listening history.")
            }
        }
    }

    private func loadLikedSongs() {
        guard self.coordinator.authService.state.isLoggedIn else {
            self.catalogRows = []
            self.frameView.updateCatalog(
                rows: [],
                state: .loaded,
                emptyHint: "Sign in to Google Account (bottom-left) to load your Liked Songs.",
                footerSource: "YOUTUBE MUSIC"
            )
            return
        }
        self.setLoading("Loading Liked Songs...")
        self.fetchTask = Task { @MainActor [weak self] in
            guard let self else { return }
            do {
                let liked = try await self.coordinator.ytMusicClient.getLikedSongs()
                guard !Task.isCancelled else { return }
                let rows = liked.songs.map { song in
                    MediaLibraryCatalogRow(
                        title: song.title,
                        artist: song.artistsDisplay,
                        album: song.album?.title ?? "",
                        sourceBadge: "YTM",
                        duration: song.duration ?? 0,
                        song: song,
                        localTrack: nil,
                        isVideo: false,
                        playlistId: nil,
                        albumId: nil
                    )
                }
                self.catalogRows = rows
                self.loadState = .loaded
                self.frameView.updateCatalog(rows: rows, state: .loaded, emptyHint: "No liked songs found.", footerSource: "YOUTUBE MUSIC")
            } catch {
                guard !Task.isCancelled else { return }
                self.setError("Failed to load Liked Songs: \(error.localizedDescription)")
            }
        }
    }

    private func loadLibraryPlaylists() {
        guard self.coordinator.authService.state.isLoggedIn else {
            self.catalogRows = []
            self.frameView.updateCatalog(
                rows: [],
                state: .loaded,
                emptyHint: "Sign in to Google Account (bottom-left) to view your saved playlists.",
                footerSource: "YOUTUBE MUSIC"
            )
            return
        }
        self.setLoading("Loading Playlists...")
        self.fetchTask = Task { @MainActor [weak self] in
            guard let self else { return }
            do {
                let playlists = try await self.coordinator.ytMusicClient.getLibraryPlaylists()
                guard !Task.isCancelled else { return }
                let rows = playlists.map { pl in
                    MediaLibraryCatalogRow(
                        title: pl.title,
                        artist: pl.author?.name ?? "YouTube Music",
                        album: pl.trackCount.map { "\($0) tracks" } ?? "Playlist",
                        sourceBadge: "YTM",
                        duration: 0,
                        song: nil,
                        localTrack: nil,
                        isVideo: false,
                        playlistId: pl.id,
                        albumId: nil,
                        canDeletePlaylist: pl.canDelete
                    )
                }
                self.catalogRows = rows
                self.loadState = .loaded
                self.frameView.updateCatalog(rows: rows, state: .loaded, emptyHint: "No saved playlists found.", footerSource: "YOUTUBE MUSIC")
            } catch {
                guard !Task.isCancelled else { return }
                self.setError("Failed to load playlists: \(error.localizedDescription)")
            }
        }
    }

    private func loadLibraryAlbums() {
        guard self.coordinator.authService.state.isLoggedIn else {
            self.catalogRows = []
            self.frameView.updateCatalog(
                rows: [],
                state: .loaded,
                emptyHint: "Sign in to Google Account (bottom-left) to view your saved albums.",
                footerSource: "YOUTUBE MUSIC"
            )
            return
        }
        self.setLoading("Loading Albums...")
        self.fetchTask = Task { @MainActor [weak self] in
            guard let self else { return }
            do {
                let content = try await self.coordinator.ytMusicClient.getLibraryContent()
                guard !Task.isCancelled else { return }
                let rows = content.playlists.map { pl in
                    MediaLibraryCatalogRow(
                        title: pl.title,
                        artist: pl.author?.name ?? "Library",
                        album: pl.isAlbum ? "Album" : "Playlist",
                        sourceBadge: "YTM",
                        duration: 0,
                        song: nil,
                        localTrack: nil,
                        isVideo: false,
                        playlistId: pl.id,
                        albumId: nil
                    )
                }
                self.catalogRows = rows
                self.loadState = .loaded
                self.frameView.updateCatalog(rows: rows, state: .loaded, emptyHint: "No saved albums found.", footerSource: "YOUTUBE MUSIC")
            } catch {
                guard !Task.isCancelled else { return }
                self.setError("Failed to load albums: \(error.localizedDescription)")
            }
        }
    }

    private func loadLibraryArtists() {
        guard self.coordinator.authService.state.isLoggedIn else {
            self.catalogRows = []
            self.frameView.updateCatalog(
                rows: [],
                state: .loaded,
                emptyHint: "Sign in to Google Account (bottom-left) to view subscribed artists.",
                footerSource: "YOUTUBE MUSIC"
            )
            return
        }
        self.setLoading("Loading Artists...")
        self.fetchTask = Task { @MainActor [weak self] in
            guard let self else { return }
            do {
                let content = try await self.coordinator.ytMusicClient.getLibraryContent()
                guard !Task.isCancelled else { return }
                let rows = content.artists.map { artist in
                    MediaLibraryCatalogRow(
                        title: artist.name,
                        artist: "Artist",
                        album: artist.subtitle ?? "",
                        sourceBadge: "YTM",
                        duration: 0,
                        song: nil,
                        localTrack: nil,
                        isVideo: false,
                        playlistId: nil,
                        albumId: nil
                    )
                }
                self.catalogRows = rows
                self.loadState = .loaded
                self.frameView.updateCatalog(rows: rows, state: .loaded, emptyHint: "No subscribed artists yet.", footerSource: "YOUTUBE MUSIC")
            } catch {
                guard !Task.isCancelled else { return }
                self.setError("Failed to load artists: \(error.localizedDescription)")
            }
        }
    }

    private func loadLocalMusic() {
        let rows = self.makeLocalRows(self.coordinator.localLibraryTracks)
        self.catalogRows = rows
        self.loadState = .loaded
        self.frameView.updateCatalog(
            rows: rows,
            state: .loaded,
            emptyHint: "Drop MP3, FLAC, WAV, or .cue files onto Wenamp, or click Eject (Cmd+O) to import local music.",
            footerSource: "LOCAL LIBRARY"
        )
    }

    func performSearch(query: String) {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        self.suggestionTask?.cancel()
        self.frameView.hideSearchSuggestions()
        self.openedPlaylist = nil
        self.frameView.openedPlaylist = nil
        self.setPaneMode(.catalog)

        if self.activeSection == .localMusic {
            let filtered = self.coordinator.localLibraryTracks.filter {
                $0.title.localizedCaseInsensitiveContains(trimmed)
                    || $0.artist.localizedCaseInsensitiveContains(trimmed)
                    || $0.album.localizedCaseInsensitiveContains(trimmed)
            }
            let rows = self.makeLocalRows(filtered)
            self.catalogRows = rows
            self.loadState = .loaded
            self.frameView.updateCatalog(
                rows: rows,
                state: .loaded,
                emptyHint: "No matching local audio tracks for \"\(trimmed)\".",
                footerSource: "LOCAL LIBRARY"
            )
            return
        }

        self.setLoading("Searching \"\(trimmed)\"...")
        let filter = self.activeFilter
        self.fetchTask = Task { @MainActor [weak self] in
            guard let self else { return }
            do {
                let response: SearchResponse = switch filter {
                case .songs:
                    try await self.coordinator.ytMusicClient.searchSongsWithPagination(query: trimmed)
                case .albums:
                    try await self.coordinator.ytMusicClient.searchAlbums(query: trimmed)
                case .artists:
                    try await self.coordinator.ytMusicClient.searchArtists(query: trimmed)
                case .playlists:
                    try await self.coordinator.ytMusicClient.searchPlaylists(query: trimmed)
                case .videos:
                    try await self.coordinator.ytMusicClient.searchVideos(query: trimmed)
                case .podcasts:
                    try await self.coordinator.ytMusicClient.searchPodcasts(query: trimmed)
                }
                guard !Task.isCancelled else { return }

                var rows: [MediaLibraryCatalogRow] = []
                for item in response.items {
                    switch item {
                    case let .song(song):
                        rows.append(MediaLibraryCatalogRow(
                            title: song.title,
                            artist: song.artistsDisplay,
                            album: song.album?.title ?? "",
                            sourceBadge: "YTM",
                            duration: song.duration ?? 0,
                            song: song,
                            localTrack: nil,
                            isVideo: false,
                            playlistId: nil,
                            albumId: nil
                        ))
                    case let .video(video):
                        rows.append(MediaLibraryCatalogRow(
                            title: video.title,
                            artist: video.artistsDisplay,
                            album: "Video",
                            sourceBadge: "YT",
                            duration: video.duration ?? 0,
                            song: video,
                            localTrack: nil,
                            isVideo: true,
                            playlistId: nil,
                            albumId: nil
                        ))
                    case let .album(album), let .audiobook(album):
                        rows.append(MediaLibraryCatalogRow(
                            title: album.title,
                            artist: album.artistsDisplay,
                            album: album.year ?? "Album",
                            sourceBadge: "YTM",
                            duration: 0,
                            song: nil,
                            localTrack: nil,
                            isVideo: false,
                            playlistId: album.id,
                            albumId: album.id
                        ))
                    case let .playlist(pl):
                        rows.append(MediaLibraryCatalogRow(
                            title: pl.title,
                            artist: pl.author?.name ?? "Playlist",
                            album: pl.trackCount.map { "\($0) tracks" } ?? "Playlist",
                            sourceBadge: "YTM",
                            duration: 0,
                            song: nil,
                            localTrack: nil,
                            isVideo: false,
                            playlistId: pl.id,
                            albumId: nil
                        ))
                    case let .artist(artist), let .profile(artist):
                        rows.append(MediaLibraryCatalogRow(
                            title: artist.name,
                            artist: "Artist",
                            album: artist.subtitle ?? "",
                            sourceBadge: "YTM",
                            duration: 0,
                            song: nil,
                            localTrack: nil,
                            isVideo: false,
                            playlistId: nil,
                            albumId: nil
                        ))
                    case let .podcastShow(show):
                        rows.append(MediaLibraryCatalogRow(
                            title: show.title,
                            artist: show.author ?? "Podcast",
                            album: show.episodeCount.map { "\($0) episodes" } ?? "Podcast Show",
                            sourceBadge: "POD",
                            duration: 0,
                            song: nil,
                            localTrack: nil,
                            isVideo: false,
                            playlistId: nil,
                            albumId: nil,
                            podcastShowId: show.id
                        ))
                    case let .podcastEpisode(ep):
                        rows.append(MediaLibraryCatalogRow(
                            title: ep.title,
                            artist: ep.showTitle ?? "Podcast",
                            album: ep.publishedDate ?? "Episode",
                            sourceBadge: "POD",
                            duration: TimeInterval(ep.durationSeconds ?? 0),
                            song: ep.playbackSong,
                            localTrack: nil,
                            isVideo: false,
                            playlistId: nil,
                            albumId: nil
                        ))
                    }
                }

                if filter == .songs {
                    let matchingLocal = self.coordinator.localLibraryTracks.filter {
                        $0.title.localizedCaseInsensitiveContains(trimmed)
                            || $0.artist.localizedCaseInsensitiveContains(trimmed)
                    }
                    rows.append(contentsOf: self.makeLocalRows(matchingLocal))
                }

                self.catalogRows = rows
                self.loadState = .loaded
                self.frameView.updateCatalog(
                    rows: rows,
                    state: .loaded,
                    emptyHint: "No results found for \"\(trimmed)\".",
                    footerSource: "YOUTUBE MUSIC + LOCAL"
                )
            } catch {
                guard !Task.isCancelled else { return }
                self.setError("Search failed: \(error.localizedDescription)")
            }
        }
    }

    private func applyHomeResponse(_ response: HomeResponse) {
        var rows: [MediaLibraryCatalogRow] = []
        for section in response.sections {
            for item in section.items {
                switch item {
                case let .song(song):
                    rows.append(MediaLibraryCatalogRow(
                        title: song.title,
                        artist: song.artistsDisplay,
                        album: song.album?.title ?? section.title,
                        sourceBadge: item.isVideoSong ? "YT" : "YTM",
                        duration: song.duration ?? 0,
                        song: song,
                        localTrack: nil,
                        isVideo: item.isVideoSong,
                        playlistId: nil,
                        albumId: nil
                    ))
                case let .album(album):
                    rows.append(MediaLibraryCatalogRow(
                        title: album.title,
                        artist: album.artistsDisplay,
                        album: album.year ?? "Album",
                        sourceBadge: "YTM",
                        duration: 0,
                        song: nil,
                        localTrack: nil,
                        isVideo: false,
                        playlistId: album.id,
                        albumId: album.id
                    ))
                case let .playlist(pl):
                    rows.append(MediaLibraryCatalogRow(
                        title: pl.title,
                        artist: pl.author?.name ?? "Playlist",
                        album: pl.trackCount.map { "\($0) tracks" } ?? "Playlist",
                        sourceBadge: "YTM",
                        duration: 0,
                        song: nil,
                        localTrack: nil,
                        isVideo: false,
                        playlistId: pl.id,
                        albumId: nil
                    ))
                case .artist:
                    break
                }
            }
        }

        // Append local audio tracks so mixed discovery works cleanly out of the box
        rows.append(contentsOf: self.makeLocalRows(Array(self.coordinator.localLibraryTracks.prefix(12))))

        self.catalogRows = rows
        self.loadState = .loaded
        self.frameView.updateCatalog(
            rows: rows,
            state: .loaded,
            emptyHint: "No items returned from YouTube Music.",
            footerSource: "YOUTUBE MUSIC + LOCAL"
        )
    }

    func openExternalPlaylistOrAlbum(id: String, title: String) {
        self.setPaneMode(.catalog)
        self.openPlaylistOrAlbum(id: id, title: title)
    }

    func openExternalArtist(id: String) {
        self.setPaneMode(.catalog)
        self.openedPlaylist = nil
        self.frameView.openedPlaylist = nil
        self.fetchTask?.cancel()
        self.setLoading("Loading artist...")
        self.fetchTask = Task { @MainActor [weak self] in
            guard let self else { return }
            do {
                let detail = try await self.coordinator.ytMusicClient.getArtist(id: id)
                guard !Task.isCancelled else { return }
                var rows: [MediaLibraryCatalogRow] = detail.songs.map { song in
                    MediaLibraryCatalogRow(
                        title: song.title,
                        artist: song.artistsDisplay.isEmpty ? detail.artist.name : song.artistsDisplay,
                        album: song.album?.title ?? "Top Songs",
                        sourceBadge: "YTM",
                        duration: song.duration ?? 0,
                        song: song,
                        localTrack: nil,
                        isVideo: false,
                        playlistId: nil,
                        albumId: nil
                    )
                }
                for album in detail.albums + detail.singles {
                    rows.append(MediaLibraryCatalogRow(
                        title: album.title,
                        artist: detail.artist.name,
                        album: album.year ?? "Album",
                        sourceBadge: "YTM",
                        duration: 0,
                        song: nil,
                        localTrack: nil,
                        isVideo: false,
                        playlistId: album.id,
                        albumId: album.id
                    ))
                }
                self.catalogRows = rows
                self.loadState = .loaded
                self.frameView.updateCatalog(
                    rows: rows,
                    state: .loaded,
                    emptyHint: "No tracks found for \(detail.artist.name).",
                    footerSource: "ARTIST: \(detail.artist.name.uppercased())"
                )
            } catch {
                guard !Task.isCancelled else { return }
                self.setError("Could not open artist: \(error.localizedDescription)")
            }
        }
    }

    func openGoogleSignInFlow() {
        let controller = WenampLoginWindowController(
            authService: self.coordinator.authService,
            accountService: self.coordinator.accountService,
            webKitManager: self.coordinator.webKitManager
        ) { [weak self] in
            self?.coordinator.ensureWebViewHostAttached?()
            self?.refreshChromeState()
            self?.onAuthStateChanged?()
            self?.selectSection(self?.activeSection ?? .home, switchToCatalog: false)
        }
        self.loginWindowController = controller
        controller.present()
    }

    private func openPlaylistOrAlbum(id: String, title: String, canDeleteHint: Bool = false) {
        self.setLoading("Loading \"\(title)\"...")
        self.fetchTask = Task { @MainActor [weak self] in
            guard let self else { return }
            do {
                let response = try await self.coordinator.ytMusicClient.getPlaylist(id: id)
                guard !Task.isCancelled else { return }
                let detail = response.detail
                let opened = OpenedPlaylistContext(
                    id: detail.id,
                    title: detail.title.isEmpty ? title : detail.title,
                    canDelete: detail.canDelete || canDeleteHint
                )
                self.openedPlaylist = opened
                self.frameView.openedPlaylist = opened
                let rows = detail.tracks.map { song in
                    MediaLibraryCatalogRow(
                        title: song.title,
                        artist: song.artistsDisplay,
                        album: song.album?.title ?? opened.title,
                        sourceBadge: "YTM",
                        duration: song.duration ?? 0,
                        song: song,
                        localTrack: nil,
                        isVideo: false,
                        playlistId: nil,
                        albumId: nil
                    )
                }
                self.catalogRows = rows
                self.loadState = .loaded
                self.frameView.updateCatalog(
                    rows: rows,
                    state: .loaded,
                    emptyHint: "This playlist has no playable tracks.",
                    footerSource: "YOUTUBE MUSIC"
                )
            } catch {
                guard !Task.isCancelled else { return }
                self.setError("Could not open \"\(title)\": \(error.localizedDescription)")
            }
        }
    }

    // MARK: - Live Search Suggestions

    private func scheduleSearchSuggestions(for rawText: String) {
        self.suggestionTask?.cancel()
        let query = rawText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard query.count >= 2, self.activeSection != .localMusic else {
            self.frameView.hideSearchSuggestions()
            return
        }
        self.suggestionTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(220))
            guard let self, !Task.isCancelled else { return }
            do {
                let suggestions = try await self.coordinator.ytMusicClient.getSearchSuggestions(query: query)
                guard !Task.isCancelled else { return }
                let queries = suggestions.map(\.query).filter { !$0.isEmpty }
                if queries.isEmpty {
                    self.frameView.hideSearchSuggestions()
                } else {
                    self.frameView.showSearchSuggestions(Array(queries.prefix(6)))
                }
            } catch {
                guard !Task.isCancelled else { return }
                self.frameView.hideSearchSuggestions()
            }
        }
    }

    // MARK: - YouTube Music Playlist CRUD & Add-to-Playlist

    private func presentCreatePlaylistPrompt(initialVideoIds: [String] = []) {
        guard self.coordinator.authService.state.isLoggedIn else {
            self.presentSignInRequiredAlert(actionName: "create a YouTube Music playlist")
            return
        }
        let alert = NSAlert()
        alert.messageText = "New YouTube Music Playlist"
        alert.informativeText = "Enter a title, optional description, and privacy visibility."
        alert.addButton(withTitle: "Create")
        alert.addButton(withTitle: "Cancel")

        let stack = NSView(frame: NSRect(x: 0, y: 0, width: 290, height: 86))
        let titleField = NSTextField(frame: NSRect(x: 0, y: 60, width: 290, height: 24))
        titleField.placeholderString = "Playlist title"
        let descField = NSTextField(frame: NSRect(x: 0, y: 30, width: 290, height: 24))
        descField.placeholderString = "Description (optional)"
        let privacyPopup = NSPopUpButton(frame: NSRect(x: 0, y: 0, width: 160, height: 24), pullsDown: false)
        privacyPopup.addItems(withTitles: ["Private", "Unlisted", "Public"])
        stack.addSubview(titleField)
        stack.addSubview(descField)
        stack.addSubview(privacyPopup)

        alert.accessoryView = stack
        alert.window.initialFirstResponder = titleField

        guard alert.runModal() == .alertFirstButtonReturn else { return }
        let title = titleField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty else { return }
        let desc = descField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        let privacy: PlaylistPrivacyStatus = switch privacyPopup.indexOfSelectedItem {
        case 1: .unlisted
        case 2: .public
        default: .private
        }

        Task { @MainActor [weak self] in
            guard let self else { return }
            do {
                _ = try await self.coordinator.ytMusicClient.createPlaylist(
                    title: title,
                    description: desc.isEmpty ? nil : desc,
                    privacyStatus: privacy,
                    videoIds: initialVideoIds
                )
                if self.activeSection == .playlists {
                    self.loadLibraryPlaylists()
                }
            } catch {
                NSAlert(error: error).runModal()
            }
        }
    }

    private func presentRenamePlaylistPrompt(playlistId: String, currentTitle: String) {
        guard self.coordinator.authService.state.isLoggedIn else {
            self.presentSignInRequiredAlert(actionName: "rename a playlist")
            return
        }
        let alert = NSAlert()
        alert.messageText = "Rename Playlist"
        alert.informativeText = "Enter a new title for \"\(currentTitle)\"."
        alert.addButton(withTitle: "Rename")
        alert.addButton(withTitle: "Cancel")

        let input = NSTextField(frame: NSRect(x: 0, y: 0, width: 260, height: 24))
        input.stringValue = currentTitle
        alert.accessoryView = input
        alert.window.initialFirstResponder = input

        guard alert.runModal() == .alertFirstButtonReturn else { return }
        let newTitle = input.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !newTitle.isEmpty, newTitle != currentTitle else { return }

        Task { @MainActor [weak self] in
            guard let self else { return }
            do {
                try await self.coordinator.ytMusicClient.renamePlaylist(playlistId: playlistId, title: newTitle)
                if let opened = self.openedPlaylist, opened.id == playlistId {
                    let updated = OpenedPlaylistContext(id: opened.id, title: newTitle, canDelete: opened.canDelete)
                    self.openedPlaylist = updated
                    self.frameView.openedPlaylist = updated
                    self.frameView.needsDisplay = true
                } else if self.activeSection == .playlists {
                    self.loadLibraryPlaylists()
                }
            } catch {
                NSAlert(error: error).runModal()
            }
        }
    }

    private func confirmDeletePlaylist(playlistId: String, title: String) {
        guard self.coordinator.authService.state.isLoggedIn else {
            self.presentSignInRequiredAlert(actionName: "delete a playlist")
            return
        }
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = "Delete \"\(title)\"?"
        alert.informativeText = "This permanently deletes the playlist from your YouTube Music account."
        alert.addButton(withTitle: "Delete")
        alert.addButton(withTitle: "Cancel")

        guard alert.runModal() == .alertFirstButtonReturn else { return }
        Task { @MainActor [weak self] in
            guard let self else { return }
            do {
                try await self.coordinator.ytMusicClient.deletePlaylist(playlistId: playlistId)
                self.openedPlaylist = nil
                self.frameView.openedPlaylist = nil
                self.selectSection(.playlists)
            } catch {
                NSAlert(error: error).runModal()
            }
        }
    }

    private func presentAddToPlaylistPicker(for song: Song) {
        guard self.coordinator.authService.state.isLoggedIn else {
            self.presentSignInRequiredAlert(actionName: "add songs to a YouTube Music playlist")
            return
        }
        Task { @MainActor [weak self] in
            guard let self else { return }
            do {
                let options: [(id: String, title: String)]
                if let menu = try? await self.coordinator.ytMusicClient.getAddToPlaylistOptions(videoId: song.videoId),
                   !menu.options.isEmpty
                {
                    options = menu.options.map { ($0.playlistId, $0.title) }
                } else {
                    let playlists = try await self.coordinator.ytMusicClient.getLibraryPlaylists()
                    options = playlists.map { ($0.id, $0.title) }
                }

                let alert = NSAlert()
                alert.messageText = "Add \"\(song.title)\" to Playlist"
                alert.informativeText = options.isEmpty
                    ? "No existing playlists found. Create a new playlist for this track."
                    : "Choose a YouTube Music playlist or create a new one."
                alert.addButton(withTitle: options.isEmpty ? "New Playlist..." : "Add")
                if !options.isEmpty {
                    alert.addButton(withTitle: "New Playlist...")
                }
                alert.addButton(withTitle: "Cancel")

                let popup = NSPopUpButton(frame: NSRect(x: 0, y: 0, width: 260, height: 24), pullsDown: false)
                if !options.isEmpty {
                    popup.addItems(withTitles: options.map(\.title))
                    alert.accessoryView = popup
                }

                let response = alert.runModal()
                if options.isEmpty {
                    if response == .alertFirstButtonReturn {
                        self.presentCreatePlaylistPrompt(initialVideoIds: [song.videoId])
                    }
                    return
                }
                if response == .alertFirstButtonReturn {
                    let idx = popup.indexOfSelectedItem
                    guard options.indices.contains(idx) else { return }
                    let target = options[idx]
                    try await self.coordinator.ytMusicClient.addSongToPlaylist(videoId: song.videoId, playlistId: target.id)
                } else if response == .alertSecondButtonReturn {
                    self.presentCreatePlaylistPrompt(initialVideoIds: [song.videoId])
                }
            } catch {
                NSAlert(error: error).runModal()
            }
        }
    }

    private func removeSongFromOpenedPlaylist(song: Song) {
        guard let opened = self.openedPlaylist,
              let setVideoId = song.playlistSetVideoId
        else { return }
        Task { @MainActor [weak self] in
            guard let self else { return }
            do {
                try await self.coordinator.ytMusicClient.removeSongFromPlaylist(
                    videoId: song.videoId,
                    setVideoId: setVideoId,
                    playlistId: opened.id
                )
                self.openPlaylistOrAlbum(id: opened.id, title: opened.title, canDeleteHint: opened.canDelete)
            } catch {
                NSAlert(error: error).runModal()
            }
        }
    }

    private func presentSignInRequiredAlert(actionName: String) {
        let alert = NSAlert()
        alert.messageText = "Google Account Required"
        alert.informativeText = "Sign in to your Google Account (bottom-left) to \(actionName)."
        alert.addButton(withTitle: "OK")
        alert.runModal()
    }

    private func makeLocalRows(_ tracks: [LocalTrack]) -> [MediaLibraryCatalogRow] {
        tracks.map { local in
            MediaLibraryCatalogRow(
                title: local.title,
                artist: local.artist,
                album: local.album,
                sourceBadge: local.sourceBadge,
                duration: local.duration,
                song: nil,
                localTrack: local,
                isVideo: false,
                playlistId: nil,
                albumId: nil
            )
        }
    }

    private func setLoading(_ message: String) {
        self.loadState = .loading(message)
        self.frameView.updateCatalog(
            rows: self.catalogRows,
            state: .loading(message),
            emptyHint: "",
            footerSource: "YOUTUBE MUSIC + LOCAL"
        )
    }

    private func setError(_ message: String) {
        self.loadState = .error(message)
        self.frameView.updateCatalog(
            rows: [],
            state: .error(message),
            emptyHint: message,
            footerSource: "YOUTUBE MUSIC + LOCAL"
        )
    }

    // MARK: - Wiring

    private func wireView() {
        let v = self.frameView

        v.onSelectSection = { [weak self] section in
            self?.selectSection(section)
        }
        v.onToggleLyricsNav = { [weak self] in
            self?.toggleLyricsPane()
        }
        v.onToggleVideoNav = { [weak self] in
            self?.toggleVideoPane()
        }
        v.onSelectFilter = { [weak self] filter in
            self?.selectFilter(filter)
        }
        v.onToggleQueue = { [weak self] in
            self?.toggleQueuePane()
        }
        v.onSearchTextChanged = { [weak self] text in
            self?.scheduleSearchSuggestions(for: text)
        }
        v.onSubmitSearch = { [weak self] query in
            self?.activeSection = .search
            self?.frameView.activeSection = .search
            self?.performSearch(query: query)
        }
        v.onRetry = { [weak self] in
            guard let self else { return }
            if self.activeSection == .search {
                self.performSearch(query: self.frameView.searchField.stringValue)
            } else {
                self.selectSection(self.activeSection)
            }
        }
        v.onActivateCatalogRow = { [weak self] rowIndex in
            guard let self, self.catalogRows.indices.contains(rowIndex) else { return }
            let row = self.catalogRows[rowIndex]
            if let song = row.song {
                let allSongs = self.catalogRows.compactMap(\.song)
                if let songPos = allSongs.firstIndex(where: { $0.videoId == song.videoId }) {
                    self.coordinator.playSongs(allSongs, startingAt: songPos)
                } else {
                    self.coordinator.playSong(song, isVideo: row.isVideo)
                }
            } else if let local = row.localTrack {
                self.coordinator.playLocalTrack(local)
            } else if let showId = row.podcastShowId {
                self.openPodcastShow(browseId: showId, title: row.title)
            } else if let plId = row.playlistId {
                self.openPlaylistOrAlbum(id: plId, title: row.title, canDeleteHint: row.canDeletePlaylist)
            }
        }
        v.onPlayNextCatalogRow = { [weak self] rowIndex in
            guard let self, self.catalogRows.indices.contains(rowIndex) else { return }
            let row = self.catalogRows[rowIndex]
            if let song = row.song {
                self.coordinator.insertPlayNext(song: song, isVideo: row.isVideo)
            } else if let local = row.localTrack {
                self.coordinator.insertPlayNext(localTrack: local)
            }
        }
        v.onQueueCatalogRow = { [weak self] rowIndex in
            guard let self, self.catalogRows.indices.contains(rowIndex) else { return }
            let row = self.catalogRows[rowIndex]
            if let song = row.song {
                self.coordinator.appendSongs([song])
            } else if let local = row.localTrack {
                self.coordinator.enqueueLocalURLs([local.url], autoPlay: false)
            }
        }
        v.onLikeCatalogRow = { [weak self] rowIndex in
            guard let self, self.catalogRows.indices.contains(rowIndex),
                  let song = self.catalogRows[rowIndex].song
            else { return }
            self.coordinator.toggleLike(song: song)
            self.refreshChromeState()
        }
        v.onDislikeCatalogRow = { [weak self] rowIndex in
            guard let self, self.catalogRows.indices.contains(rowIndex),
                  let song = self.catalogRows[rowIndex].song
            else { return }
            self.coordinator.toggleDislike(song: song)
            self.refreshChromeState()
        }
        v.onAddToYTMPlaylistCatalogRow = { [weak self] rowIndex in
            guard let self, self.catalogRows.indices.contains(rowIndex),
                  let song = self.catalogRows[rowIndex].song
            else { return }
            self.presentAddToPlaylistPicker(for: song)
        }
        v.onRemoveFromOpenedPlaylistRow = { [weak self] rowIndex in
            guard let self, self.catalogRows.indices.contains(rowIndex),
                  let song = self.catalogRows[rowIndex].song
            else { return }
            self.removeSongFromOpenedPlaylist(song: song)
        }
        v.onCopyLinkCatalogRow = { [weak self] rowIndex in
            guard let self, self.catalogRows.indices.contains(rowIndex) else { return }
            let row = self.catalogRows[rowIndex]
            if let song = row.song {
                self.coordinator.copyTrackLink(for: song)
            } else if let local = row.localTrack {
                self.coordinator.copyLocalPath(for: local)
            }
        }
        v.onRenamePlaylistRow = { [weak self] rowIndex in
            guard let self, self.catalogRows.indices.contains(rowIndex),
                  let plId = self.catalogRows[rowIndex].playlistId
            else { return }
            self.presentRenamePlaylistPrompt(playlistId: plId, currentTitle: self.catalogRows[rowIndex].title)
        }
        v.onDeletePlaylistRow = { [weak self] rowIndex in
            guard let self, self.catalogRows.indices.contains(rowIndex),
                  let plId = self.catalogRows[rowIndex].playlistId
            else { return }
            self.confirmDeletePlaylist(playlistId: plId, title: self.catalogRows[rowIndex].title)
        }
        v.onStartRadioCatalogRow = { [weak self] rowIndex in
            guard let self, self.catalogRows.indices.contains(rowIndex),
                  let song = self.catalogRows[rowIndex].song
            else { return }
            self.coordinator.startRadio(for: song)
        }
        v.onCreateNewPlaylist = { [weak self] in
            self?.presentCreatePlaylistPrompt()
        }
        v.onBackToPlaylists = { [weak self] in
            self?.selectSection(.playlists)
        }
        v.onRenameOpenedPlaylist = { [weak self] in
            guard let self, let opened = self.openedPlaylist else { return }
            self.presentRenamePlaylistPrompt(playlistId: opened.id, currentTitle: opened.title)
        }
        v.onDeleteOpenedPlaylist = { [weak self] in
            guard let self, let opened = self.openedPlaylist else { return }
            self.confirmDeletePlaylist(playlistId: opened.id, title: opened.title)
        }
        v.onAccountFooterClicked = { [weak self] in
            self?.handleAccountAction()
        }

        // Queue operations
        v.onPlayQueueIndex = { [weak self] idx in self?.coordinator.playTrack(at: idx) }
        v.onMoveQueueRow = { [weak self] from, to in self?.coordinator.moveTrack(from: from, to: to) }
        v.onRemoveQueueRows = { [weak self] rows in self?.coordinator.removeTracks(at: rows) }
        v.onCropQueueRows = { [weak self] rows in self?.coordinator.cropTracks(keeping: rows) }
        v.onLikeQueueIndex = { [weak self] idx in
            guard let self, self.coordinator.tracks.indices.contains(idx),
                  let song = self.coordinator.tracks[idx].song
            else { return }
            self.coordinator.toggleLike(song: song)
        }
        v.onDislikeQueueIndex = { [weak self] idx in
            guard let self, self.coordinator.tracks.indices.contains(idx),
                  let song = self.coordinator.tracks[idx].song
            else { return }
            self.coordinator.toggleDislike(song: song)
        }
        v.onAddToYTMPlaylistQueueIndex = { [weak self] idx in
            guard let self, self.coordinator.tracks.indices.contains(idx),
                  let song = self.coordinator.tracks[idx].song
            else { return }
            self.presentAddToPlaylistPicker(for: song)
        }
        v.onCopyLinkQueueIndex = { [weak self] idx in
            guard let self, self.coordinator.tracks.indices.contains(idx) else { return }
            let track = self.coordinator.tracks[idx]
            if let song = track.song {
                self.coordinator.copyTrackLink(for: song)
            } else if let local = track.localTrack {
                self.coordinator.copyLocalPath(for: local)
            }
        }
        v.onStartRadioQueueIndex = { [weak self] idx in
            guard let self, self.coordinator.tracks.indices.contains(idx),
                  let song = self.coordinator.tracks[idx].song
            else { return }
            self.coordinator.startRadio(for: song)
        }

        v.emptyQueueView.onSearchYouTubeMusic = { [weak self] in self?.focusSearch() }
        v.emptyQueueView.onBrowseFiles = { [weak self] in self?.onOpenFilePicker?() }

        v.queueAddBtn.actionHandler = { [weak self] in self?.presentAddMenu() }
        v.queueRemBtn.actionHandler = { [weak self] in self?.presentRemMenu() }
        v.queueSelBtn.actionHandler = { [weak self] in self?.presentSelMenu() }
        v.queueMiscBtn.actionHandler = { [weak self] in self?.presentMiscMenu() }
        v.queueListOptsBtn.actionHandler = { [weak self] in self?.presentListOptsMenu() }

        // Lyrics controls
        v.lyricsView.syncToggle.actionHandler = { [weak self] in
            guard let self else { return }
            self.autoSyncLyrics.toggle()
            self.refreshLyrics()
        }
        v.lyricsView.backButton.actionHandler = { [weak self] in
            self?.setPaneMode(.catalog)
        }
        v.lyricsView.onSeekToSeconds = { [weak self] sec in
            self?.coordinator.seek(to: sec)
        }

        // Video / MV controls
        v.videoView.onToggleFloatingPiP = { [weak self] in self?.onToggleFloatingPiP?() }
        v.videoView.onTriggerNativePiP = { [weak self] in self?.onTriggerNativePiP?() }
        v.videoView.onBackToCatalog = { [weak self] in self?.setPaneMode(.catalog) }
        v.videoView.onSearchVideos = { [weak self] in
            guard let self else { return }
            self.activeFilter = .videos
            self.frameView.activeFilter = .videos
            self.focusSearch()
        }
    }

    // MARK: - Queue Menus (ADD / REM / SEL / MISC / LIST OPTS)

    private func presentAddMenu() {
        let menu = NSMenu(title: "ADD")
        menu.addItem(self.item("Add Local Files / Folders...", #selector(self.addLocalFilesAction)))
        menu.addItem(self.item("Add YouTube / YTMusic URL...", #selector(self.addURLAction)))
        menu.addItem(self.item("Search Catalog...", #selector(self.openLibraryAction)))
        self.pop(menu, from: self.frameView.queueAddBtn)
    }

    private func presentRemMenu() {
        let menu = NSMenu(title: "REM")
        menu.addItem(self.item("Remove Selected", #selector(self.remSelectedAction)))
        menu.addItem(self.item("Crop Selected", #selector(self.cropSelectedAction)))
        menu.addItem(.separator())
        menu.addItem(self.item("Remove Duplicates", #selector(self.remDuplicatesAction)))
        menu.addItem(self.item("Clear Queue", #selector(self.remAllAction)))
        self.pop(menu, from: self.frameView.queueRemBtn)
    }

    private func presentSelMenu() {
        let menu = NSMenu(title: "SEL")
        menu.addItem(self.item("Select All", #selector(self.selectAllAction)))
        menu.addItem(self.item("Select None", #selector(self.selectNoneAction)))
        menu.addItem(self.item("Invert Selection", #selector(self.invertSelectionAction)))
        self.pop(menu, from: self.frameView.queueSelBtn)
    }

    private func presentMiscMenu() {
        let menu = NSMenu(title: "MISC")
        menu.addItem(self.item("Jump to File (J)", #selector(self.jumpAction)))
        menu.addItem(.separator())
        menu.addItem(self.item("Sort by Title", #selector(self.sortTitleAction)))
        menu.addItem(self.item("Sort by Artist", #selector(self.sortArtistAction)))
        menu.addItem(self.item("Sort by Duration", #selector(self.sortDurationAction)))
        menu.addItem(.separator())
        menu.addItem(self.item("Reverse List", #selector(self.reverseListAction)))
        menu.addItem(self.item("Randomize List", #selector(self.randomizeListAction)))
        self.pop(menu, from: self.frameView.queueMiscBtn)
    }

    private func presentListOptsMenu() {
        let menu = NSMenu(title: "LIST OPTS")
        menu.addItem(self.item("Load Playlist (.m3u / .pls / .cue)...", #selector(self.addLocalFilesAction)))
        menu.addItem(self.item("Save Queue as .m3u8...", #selector(self.saveM3UAction)))
        menu.addItem(.separator())
        menu.addItem(self.item("New Queue (Clear)", #selector(self.remAllAction)))
        self.pop(menu, from: self.frameView.queueListOptsBtn)
    }

    private func item(_ title: String, _ selector: Selector) -> NSMenuItem {
        let m = NSMenuItem(title: title, action: selector, keyEquivalent: "")
        m.target = self
        return m
    }

    private func pop(_ menu: NSMenu, from button: NSView) {
        menu.popUp(positioning: nil, at: NSPoint(x: 0, y: button.bounds.height + 2), in: button)
    }

    @objc private func addLocalFilesAction() { self.onOpenFilePicker?() }
    @objc private func addURLAction() { self.onPromptYouTubeURL?() }
    @objc private func openLibraryAction() { self.focusSearch() }
    @objc private func jumpAction() { self.onOpenJumpToFile?() }
    @objc private func remSelectedAction() { self.coordinator.removeTracks(at: self.frameView.queueTableView.selectedRowIndexes) }
    @objc private func cropSelectedAction() { self.coordinator.cropTracks(keeping: self.frameView.queueTableView.selectedRowIndexes) }
    @objc private func remDuplicatesAction() { self.coordinator.removeDuplicates() }
    @objc private func remAllAction() { self.coordinator.removeAllTracks() }
    @objc private func selectAllAction() { self.frameView.queueTableView.selectAll(nil) }
    @objc private func selectNoneAction() { self.frameView.queueTableView.deselectAll(nil) }
    @objc private func invertSelectionAction() {
        let tv = self.frameView.queueTableView
        let total = self.coordinator.tracks.count
        var inverted = IndexSet()
        for i in 0 ..< total where !tv.selectedRowIndexes.contains(i) {
            inverted.insert(i)
        }
        tv.selectRowIndexes(inverted, byExtendingSelection: false)
    }

    @objc private func sortTitleAction() { self.coordinator.sortByTitle() }
    @objc private func sortArtistAction() { self.coordinator.sortByArtist() }
    @objc private func sortDurationAction() { self.coordinator.sortByDuration() }
    @objc private func reverseListAction() { self.coordinator.reverseQueue() }
    @objc private func randomizeListAction() { self.coordinator.randomizeQueue() }

    @objc private func saveM3UAction() {
        let panel = NSSavePanel()
        panel.title = "Save Wenamp Queue as M3U8"
        panel.nameFieldStringValue = "WenampQueue.m3u8"
        panel.allowedContentTypes = [UTType(filenameExtension: "m3u8") ?? .plainText]
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            try self.coordinator.exportQueueAsM3U(to: url)
        } catch {
            NSAlert(error: error).runModal()
        }
    }

    // MARK: - Google Account Action

    private func handleAccountAction() {
        if self.coordinator.authService.state.isLoggedIn {
            let menu = NSMenu(title: "Google Account")
            let name = self.coordinator.accountService.currentAccount?.name ?? "Connected"
            let header = NSMenuItem(title: "Signed in: \(name)", action: nil, keyEquivalent: "")
            header.isEnabled = false
            menu.addItem(header)
            menu.addItem(.separator())
            let signOutItem = NSMenuItem(title: "Sign Out of Google", action: #selector(self.signOutAction), keyEquivalent: "")
            signOutItem.target = self
            menu.addItem(signOutItem)
            let anchor = self.frameView.accountFooterButton
            menu.popUp(positioning: nil, at: NSPoint(x: 0, y: 0), in: anchor)
            return
        }

        self.openGoogleSignInFlow()
    }

    @objc private func signOutAction() {
        Task { @MainActor in
            _ = await self.coordinator.authService.signOut()
            self.coordinator.playerService.clearPlaybackForSignOut()
            self.coordinator.ensureWebViewHostAttached?()
            self.refreshChromeState()
            self.onAuthStateChanged?()
        }
    }

    private static func formatMs(_ ms: Int) -> String {
        let total = max(0, ms / 1000)
        return String(format: "%02d:%02d", total / 60, total % 60)
    }
}

// MARK: - Landscape Library Frame View (Left Rail 112.5 + Right Shared Pane)

@MainActor
final class LandscapeLibraryFrameView: NSView, NSTableViewDataSource, NSTableViewDelegate, NSTextFieldDelegate, NSMenuDelegate {
    private static let queueDragType = NSPasteboard.PasteboardType("com.inisalman.wenamp.landscape-queue-row")

    private(set) var paneMode: LandscapePaneMode = .catalog

    var activeSection: MediaLibraryNavSection = .home {
        didSet {
            self.updateNavSelection()
            self.applyPaneModeVisibility()
            self.layoutFrame()
            self.needsDisplay = true
        }
    }

    var openedPlaylist: OpenedPlaylistContext? {
        didSet {
            self.applyPaneModeVisibility()
            self.layoutFrame()
            self.needsDisplay = true
        }
    }

    var activeFilter: MediaLibrarySearchFilter = .songs {
        didSet { self.updateFilterSelection() }
    }

    var accountSubtitle: String = "Sign in to connect" {
        didSet { self.accountFooterButton.subtitle = self.accountSubtitle }
    }

    var isAccountConnected: Bool = false {
        didSet { self.accountFooterButton.isConnected = self.isAccountConnected }
    }

    var activeVideoId: String?
    var activeLocalPath: String?

    var queueTracks: [WenampTrack] = []
    var queueCurrentIndex: Int?
    var queueSourceSummary: String = "MIXED SOURCES"
    var queueTimingText: String = "0 TRACKS  |  00:00 / 00:00"

    private var catalogRows: [MediaLibraryCatalogRow] = []
    private var loadState: MediaLibraryContentLoadState = .idle
    private var emptyHint: String = ""
    private var catalogFooterSource: String = "YOUTUBE MUSIC + LOCAL"

    // Callbacks
    var onSelectSection: ((MediaLibraryNavSection) -> Void)?
    var onToggleLyricsNav: (() -> Void)?
    var onToggleVideoNav: (() -> Void)?
    var onSelectFilter: ((MediaLibrarySearchFilter) -> Void)?
    var onToggleQueue: (() -> Void)?
    var onSearchTextChanged: ((String) -> Void)?
    var onSubmitSearch: ((String) -> Void)?
    var onRetry: (() -> Void)?
    var onActivateCatalogRow: ((Int) -> Void)?
    var onPlayNextCatalogRow: ((Int) -> Void)?
    var onQueueCatalogRow: ((Int) -> Void)?
    var onLikeCatalogRow: ((Int) -> Void)?
    var onDislikeCatalogRow: ((Int) -> Void)?
    var onAddToYTMPlaylistCatalogRow: ((Int) -> Void)?
    var onRemoveFromOpenedPlaylistRow: ((Int) -> Void)?
    var onCopyLinkCatalogRow: ((Int) -> Void)?
    var onRenamePlaylistRow: ((Int) -> Void)?
    var onDeletePlaylistRow: ((Int) -> Void)?
    var onStartRadioCatalogRow: ((Int) -> Void)?
    var onCreateNewPlaylist: (() -> Void)?
    var onBackToPlaylists: (() -> Void)?
    var onRenameOpenedPlaylist: (() -> Void)?
    var onDeleteOpenedPlaylist: (() -> Void)?
    var onAccountFooterClicked: (() -> Void)?

    var onPlayQueueIndex: ((Int) -> Void)?
    var onMoveQueueRow: ((Int, Int) -> Void)?
    var onRemoveQueueRows: ((IndexSet) -> Void)?
    var onCropQueueRows: ((IndexSet) -> Void)?
    var onLikeQueueIndex: ((Int) -> Void)?
    var onDislikeQueueIndex: ((Int) -> Void)?
    var onAddToYTMPlaylistQueueIndex: ((Int) -> Void)?
    var onCopyLinkQueueIndex: ((Int) -> Void)?
    var onStartRadioQueueIndex: ((Int) -> Void)?

    // Left Navigation Rail Controls
    private var navButtons: [MediaLibraryNavSection: LandscapeRailButton] = [:]
    private let lyricsNavButton = LandscapeRailButton(frame: .zero, title: "Synced Lyrics")
    private let videoNavButton = LandscapeRailButton(frame: .zero, title: "Video / MV")
    let accountFooterButton = LandscapeAccountFooterView(frame: .zero)

    // Right Shared Pane Top Controls
    let searchField = NSTextField()
    private var filterButtons: [MediaLibrarySearchFilter: WenampHardwareButton] = [:]
    let queueSwitchButton = LandscapeQueueSwitchButton(frame: .zero)

    // Playlist CRUD Toolbar (visible only in Playlists section or opened playlist)
    private let playlistNewBtn = WenampHardwareButton(frame: .zero, style: .text("+ NEW PLAYLIST", fontSize: 5.3), accessibilityLabel: "Create New YouTube Music Playlist")
    private let playlistBackBtn = WenampHardwareButton(frame: .zero, style: .text("< PLAYLISTS", fontSize: 5.3), accessibilityLabel: "Back to Playlists")
    private let playlistRenameBtn = WenampHardwareButton(frame: .zero, style: .text("RENAME", fontSize: 5.3), accessibilityLabel: "Rename Playlist")
    private let playlistDeleteBtn = WenampHardwareButton(frame: .zero, style: .text("DELETE", fontSize: 5.3), accessibilityLabel: "Delete Playlist")

    // Unified List Well Contents (swapped in place)
    let catalogScrollView = NSScrollView()
    let catalogTableView = LandscapeHoverTableView()
    private let catalogContextMenu = NSMenu(title: "Catalog")
    let retryButton = WenampHardwareButton(frame: .zero, style: .text("Retry", fontSize: 6.0), accessibilityLabel: "Retry loading")

    // Queue Sub-Controls (visible only in .queue mode)
    let queueAddBtn = WenampHardwareButton(frame: .zero, style: .text("ADD", fontSize: 5.5), accessibilityLabel: "Add to Queue")
    let queueRemBtn = WenampHardwareButton(frame: .zero, style: .text("REM", fontSize: 5.5), accessibilityLabel: "Remove from Queue")
    let queueSelBtn = WenampHardwareButton(frame: .zero, style: .text("SEL", fontSize: 5.5), accessibilityLabel: "Select Queue Items")
    let queueMiscBtn = WenampHardwareButton(frame: .zero, style: .text("MISC", fontSize: 5.5), accessibilityLabel: "Sort and Misc Queue Actions")
    let queueListOptsBtn = WenampHardwareButton(frame: .zero, style: .text("LIST OPTS", fontSize: 5.5), accessibilityLabel: "Playlist Options")
    let queueScrollView = NSScrollView()
    let queueTableView = LandscapeQueueTableView()
    private let queueContextMenu = NSMenu(title: "Queue")
    let emptyQueueView = EmptyQueueHardwareView(frame: .zero)

    // Lyrics & Video Sub-Views (swapped in place inside the same well)
    let lyricsView = LandscapeLyricsPaneView(frame: .zero)
    let videoView = LandscapeVideoPaneView(frame: .zero)

    // Live Search Suggestions floating dropdown (top-most subview)
    private let suggestionsView = LandscapeSearchSuggestionsView(frame: .zero)

    private var wellRect: NSRect = .zero
    private var searchRect: NSRect = .zero
    private var playlistToolbarRect: NSRect = .zero
    private var headerRect: NSRect = .zero
    private var footerRect: NSRect = .zero
    private var queueToolbarRect: NSRect = .zero

    private var showsPlaylistToolbar: Bool {
        self.paneMode == .catalog && (self.activeSection == .playlists || self.openedPlaylist != nil)
    }

    override var isFlipped: Bool { true }

    override init(frame: NSRect) {
        super.init(frame: frame)
        self.buildLeftRail()
        self.buildSharedPaneTopBar()
        self.buildPlaylistToolbar()
        self.buildCatalogTable()
        self.buildQueueViews()
        self.buildLyricsAndVideoViews()
        self.buildSuggestionsDropdown()
        self.updateNavSelection()
        self.updateFilterSelection()
        self.applyPaneModeVisibility()
        self.layoutFrame()
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func setPaneMode(_ mode: LandscapePaneMode) {
        self.paneMode = mode
        self.updateNavSelection()
        self.updateFilterSelection()
        self.applyPaneModeVisibility()
        self.layoutFrame()
        self.needsDisplay = true
    }

    func updateCatalog(
        rows: [MediaLibraryCatalogRow],
        state: MediaLibraryContentLoadState,
        emptyHint: String,
        footerSource: String
    ) {
        self.catalogRows = rows
        self.loadState = state
        self.emptyHint = emptyHint
        self.catalogFooterSource = footerSource
        self.catalogTableView.reloadData()
        self.catalogTableView.refreshHoverFromCurrentMouse()
        self.applyPaneModeVisibility()
        self.needsDisplay = true
    }

    func applyThemeAppearance() {
        self.applySearchFieldThemeColors()
        self.catalogTableView.reloadData()
        self.catalogTableView.refreshHoverFromCurrentMouse()
        self.queueTableView.reloadData()
        self.queueTableView.refreshHoverFromCurrentMouse()
        self.lyricsView.needsDisplay = true
        self.videoView.needsDisplay = true
        self.suggestionsView.needsDisplay = true
        self.needsDisplay = true
    }

    func showSearchSuggestions(_ items: [String]) {
        self.suggestionsView.suggestions = items
        self.suggestionsView.isHidden = items.isEmpty
        self.layoutSuggestionsDropdown()
    }

    func hideSearchSuggestions() {
        self.suggestionsView.suggestions = []
        self.suggestionsView.isHidden = true
    }

    private func applySearchFieldThemeColors() {
        self.searchField.textColor = WenampTokens.textPrimary
        self.searchField.placeholderAttributedString = WenampTokens.attributed(
            "Search YouTube Music or local library...",
            font: WenampTokens.uiFont(size: 7.2, weight: .regular),
            color: WenampTokens.textSecondary
        )
    }

    func reloadQueueTable() {
        self.queueTableView.reloadData()
        self.queueTableView.refreshHoverFromCurrentMouse()
        self.applyPaneModeVisibility()
        self.needsDisplay = true
    }

    // MARK: - Build Subviews

    private func buildLeftRail() {
        for section in MediaLibraryNavSection.allCases {
            let btn = LandscapeRailButton(frame: .zero, title: section.rawValue)
            btn.onClick = { [weak self] in self?.onSelectSection?(section) }
            self.navButtons[section] = btn
            self.addSubview(btn)
        }

        self.lyricsNavButton.onClick = { [weak self] in self?.onToggleLyricsNav?() }
        self.addSubview(self.lyricsNavButton)

        self.videoNavButton.onClick = { [weak self] in self?.onToggleVideoNav?() }
        self.addSubview(self.videoNavButton)

        self.accountFooterButton.onClick = { [weak self] in self?.onAccountFooterClicked?() }
        self.addSubview(self.accountFooterButton)
    }

    private func buildPlaylistToolbar() {
        self.playlistNewBtn.actionHandler = { [weak self] in self?.onCreateNewPlaylist?() }
        self.playlistBackBtn.actionHandler = { [weak self] in self?.onBackToPlaylists?() }
        self.playlistRenameBtn.actionHandler = { [weak self] in self?.onRenameOpenedPlaylist?() }
        self.playlistDeleteBtn.actionHandler = { [weak self] in self?.onDeleteOpenedPlaylist?() }
        for btn in [self.playlistNewBtn, self.playlistBackBtn, self.playlistRenameBtn, self.playlistDeleteBtn] {
            btn.isHidden = true
            self.addSubview(btn)
        }
    }

    private func buildSharedPaneTopBar() {
        self.searchField.isBordered = false
        self.searchField.drawsBackground = false
        self.searchField.focusRingType = .none
        self.searchField.font = WenampTokens.uiFont(size: 7.2, weight: .regular)
        self.searchField.delegate = self
        self.searchField.target = self
        self.searchField.action = #selector(self.handleSearchSubmit)
        self.applySearchFieldThemeColors()
        self.addSubview(self.searchField)

        for filter in MediaLibrarySearchFilter.allCases {
            let btn = WenampHardwareButton(
                frame: .zero,
                style: .text(filter.rawValue, fontSize: 6.2, tracking: 0.1),
                accessibilityLabel: "Filter \(filter.rawValue)"
            )
            btn.actionHandler = { [weak self] in self?.onSelectFilter?(filter) }
            self.filterButtons[filter] = btn
            self.addSubview(btn)
        }

        self.queueSwitchButton.onClick = { [weak self] in self?.onToggleQueue?() }
        self.addSubview(self.queueSwitchButton)
    }

    private func buildCatalogTable() {
        let col = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("landscapeCatalog"))
        col.width = 588
        self.catalogTableView.addTableColumn(col)
        self.catalogTableView.headerView = nil
        self.catalogTableView.rowHeight = WenampTokens.landscapeCatalogRowHeight
        self.catalogTableView.intercellSpacing = .zero
        self.catalogTableView.backgroundColor = .clear
        self.catalogTableView.selectionHighlightStyle = .none
        self.catalogTableView.dataSource = self
        self.catalogTableView.delegate = self
        self.catalogTableView.target = self
        self.catalogTableView.doubleAction = #selector(self.handleCatalogDoubleClick)
        self.catalogTableView.onHoveredRowChanged = { [weak self] oldRow, newRow in
            self?.updateCatalogHover(oldRow: oldRow, newRow: newRow)
        }

        self.catalogContextMenu.delegate = self
        self.catalogTableView.menu = self.catalogContextMenu

        self.catalogScrollView.documentView = self.catalogTableView
        self.catalogScrollView.drawsBackground = false
        self.catalogScrollView.borderType = .noBorder
        self.catalogScrollView.hasVerticalScroller = true
        self.catalogScrollView.autohidesScrollers = true
        self.catalogScrollView.scrollerStyle = .overlay
        self.addSubview(self.catalogScrollView)

        self.retryButton.isHidden = true
        self.retryButton.actionHandler = { [weak self] in self?.onRetry?() }
        self.addSubview(self.retryButton)
    }

    private func buildQueueViews() {
        for btn in [self.queueAddBtn, self.queueRemBtn, self.queueSelBtn, self.queueMiscBtn, self.queueListOptsBtn] {
            self.addSubview(btn)
        }

        let col = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("landscapeQueue"))
        col.width = 588
        self.queueTableView.addTableColumn(col)
        self.queueTableView.headerView = nil
        self.queueTableView.rowHeight = WenampTokens.landscapeCatalogRowHeight
        self.queueTableView.intercellSpacing = .zero
        self.queueTableView.backgroundColor = .clear
        self.queueTableView.allowsMultipleSelection = true
        self.queueTableView.selectionHighlightStyle = .none
        self.queueTableView.dataSource = self
        self.queueTableView.delegate = self
        self.queueTableView.target = self
        self.queueTableView.doubleAction = #selector(self.handleQueueDoubleClick)
        self.queueTableView.registerForDraggedTypes([Self.queueDragType])
        self.queueTableView.setDraggingSourceOperationMask(.move, forLocal: true)
        self.queueTableView.onHoveredRowChanged = { [weak self] oldRow, newRow in
            self?.updateQueueHover(oldRow: oldRow, newRow: newRow)
        }

        self.queueTableView.onDeletePressed = { [weak self] in
            guard let self else { return }
            let rows = self.queueTableView.selectedRowIndexes
            if !rows.isEmpty { self.onRemoveQueueRows?(rows) }
        }
        self.queueTableView.onReturnPressed = { [weak self] in
            guard let self else { return }
            let row = self.queueTableView.selectedRow
            if row >= 0 { self.onPlayQueueIndex?(row) }
        }

        self.queueContextMenu.delegate = self
        self.queueTableView.menu = self.queueContextMenu

        self.queueScrollView.documentView = self.queueTableView
        self.queueScrollView.drawsBackground = false
        self.queueScrollView.borderType = .noBorder
        self.queueScrollView.hasVerticalScroller = true
        self.queueScrollView.autohidesScrollers = true
        self.queueScrollView.scrollerStyle = .overlay
        self.addSubview(self.queueScrollView)

        self.emptyQueueView.isHidden = true
        self.addSubview(self.emptyQueueView)
    }

    private func buildLyricsAndVideoViews() {
        self.lyricsView.isHidden = true
        self.addSubview(self.lyricsView)

        self.videoView.isHidden = true
        self.addSubview(self.videoView)
    }

    private func buildSuggestionsDropdown() {
        self.suggestionsView.isHidden = true
        self.suggestionsView.onSelectSuggestion = { [weak self] text in
            guard let self else { return }
            self.searchField.stringValue = text
            self.hideSearchSuggestions()
            self.onSubmitSearch?(text)
        }
        self.addSubview(self.suggestionsView)
    }

    private func menuItem(_ title: String, _ sel: Selector) -> NSMenuItem {
        let m = NSMenuItem(title: title, action: sel, keyEquivalent: "")
        m.target = self
        return m
    }

    // MARK: - Selection & Visibility State

    private func updateNavSelection() {
        for (sec, btn) in self.navButtons {
            btn.isSelectedItem = (self.paneMode == .catalog && sec == self.activeSection)
        }
        self.lyricsNavButton.isSelectedItem = (self.paneMode == .lyrics)
        self.videoNavButton.isSelectedItem = (self.paneMode == .video)
    }

    private func updateFilterSelection() {
        for (filter, btn) in self.filterButtons {
            btn.selectedTabStyle = (self.paneMode == .catalog && filter == self.activeFilter)
        }
        self.queueSwitchButton.isSelectedMode = (self.paneMode == .queue)
    }

    private func applyPaneModeVisibility() {
        let isCatalog = (self.paneMode == .catalog)
        let isQueue = (self.paneMode == .queue)
        let isLyrics = (self.paneMode == .lyrics)
        let isVideo = (self.paneMode == .video)

        // Playlist CRUD toolbar visibility
        let showPlBar = self.showsPlaylistToolbar
        let hasOpened = (self.openedPlaylist != nil)
        let canEditOpened = self.openedPlaylist?.canDelete ?? false
        self.playlistNewBtn.isHidden = !(showPlBar && !hasOpened)
        self.playlistBackBtn.isHidden = !(showPlBar && hasOpened)
        self.playlistRenameBtn.isHidden = !(showPlBar && hasOpened && canEditOpened)
        self.playlistDeleteBtn.isHidden = !(showPlBar && hasOpened && canEditOpened)

        // Catalog visibility
        let hasCatalogRows = !self.catalogRows.isEmpty
        self.catalogScrollView.isHidden = !(isCatalog && hasCatalogRows)
        if isCatalog, case .error = self.loadState {
            self.retryButton.isHidden = false
        } else {
            self.retryButton.isHidden = true
        }

        // Queue visibility
        for btn in [self.queueAddBtn, self.queueRemBtn, self.queueSelBtn, self.queueMiscBtn, self.queueListOptsBtn] {
            btn.isHidden = !isQueue
        }
        let isQueueEmpty = self.queueTracks.isEmpty
        self.queueScrollView.isHidden = !(isQueue && !isQueueEmpty)
        self.emptyQueueView.isHidden = !(isQueue && isQueueEmpty)

        // Lyrics & Video visibility
        self.lyricsView.isHidden = !isLyrics
        self.videoView.isHidden = !isVideo
    }

    // MARK: - Responsive Layout

    override func layout() {
        super.layout()
        self.layoutFrame()
    }

    private func layoutFrame() {
        let w = self.bounds.width
        let h = self.bounds.height
        let railW = WenampTokens.landscapeNavRailWidth

        // Left navigation rail items (exact 05-wenamp-landscape-layout.png proportions)
        var navY: CGFloat = 38.0
        for sec in MediaLibraryNavSection.browseItems {
            self.navButtons[sec]?.frame = NSRect(x: 0.5, y: navY, width: railW - 1.0, height: 15.5)
            navY += 16.5
        }

        navY += 18.0 // space for divider + YOUR LIBRARY heading
        for sec in MediaLibraryNavSection.libraryItems {
            self.navButtons[sec]?.frame = NSRect(x: 0.5, y: navY, width: railW - 1.0, height: 15.5)
            navY += 16.5
        }

        // Synced Lyrics & Video/MV entries pinned neatly below YOUR LIBRARY
        navY += 10.0
        self.lyricsNavButton.frame = NSRect(x: 0.5, y: navY, width: railW - 1.0, height: 15.5)
        navY += 16.5
        self.videoNavButton.frame = NSRect(x: 0.5, y: navY, width: railW - 1.0, height: 15.5)

        // Bottom-anchored Google Account card
        self.accountFooterButton.frame = NSRect(x: 0.5, y: h - 32.0, width: railW - 1.0, height: 31.5)

        // Right shared catalog/queue pane geometry
        let paneX = railW + 8.0 // 120.5
        let paneW = max(240.0, w - paneX - 8.5) // 591 at w=720

        // Search bar (120.5, 6.5, 591, 19.5)
        self.searchRect = NSRect(x: paneX, y: 6.5, width: paneW, height: 19.5)
        self.searchField.frame = NSRect(x: paneX + 18.0, y: 10.2, width: max(60, paneW - 44.0), height: 12.5)
        self.layoutSuggestionsDropdown()

        // Filter tabs + Queue [N] switch row (120.5, 29.5, 591, 14.5)
        let filterY: CGFloat = 29.5
        let filterH: CGFloat = 14.5
        var fx = paneX
        let filterWidths: [MediaLibrarySearchFilter: CGFloat] = [
            .songs: 34.0, .albums: 36.0, .artists: 34.0, .playlists: 39.0, .videos: 34.0, .podcasts: 43.0,
        ]
        for filter in MediaLibrarySearchFilter.allCases {
            let fw = filterWidths[filter] ?? 36.0
            self.filterButtons[filter]?.frame = NSRect(x: fx, y: filterY, width: fw, height: filterH)
            fx += fw + 3.0
        }

        let queueBtnW: CGFloat = 56.0
        self.queueSwitchButton.frame = NSRect(x: paneX + paneW - queueBtnW, y: filterY, width: queueBtnW, height: filterH)

        // Unified List Well (120.5, 49, 591, h - 55.5)
        self.wellRect = NSRect(x: paneX, y: 49.0, width: paneW, height: max(120.0, h - 55.5))
        let innerX = self.wellRect.minX + 0.5
        let innerW = max(100.0, self.wellRect.width - 1.0)
        self.footerRect = NSRect(x: innerX, y: self.wellRect.maxY - 13.5, width: innerW, height: 13.0)

        // Optional Playlist CRUD toolbar right above column header
        let plBarH: CGFloat = self.showsPlaylistToolbar ? 18.0 : 0.0
        self.playlistToolbarRect = NSRect(x: innerX, y: self.wellRect.minY + 0.5, width: innerW, height: plBarH)
        if self.showsPlaylistToolbar {
            let by = self.playlistToolbarRect.minY + 3.0
            self.playlistNewBtn.frame = NSRect(x: innerX + 6.5, y: by, width: 66.0, height: 12.0)
            self.playlistBackBtn.frame = NSRect(x: innerX + 6.5, y: by, width: 52.0, height: 12.0)
            self.playlistDeleteBtn.frame = NSRect(x: innerX + innerW - 44.0, y: by, width: 38.0, height: 12.0)
            self.playlistRenameBtn.frame = NSRect(x: self.playlistDeleteBtn.frame.minX - 42.0, y: by, width: 38.0, height: 12.0)
        }

        // Catalog table layout
        self.headerRect = NSRect(x: innerX, y: self.wellRect.minY + 0.5 + plBarH, width: innerW, height: 15.0)
        let catalogListY = self.headerRect.maxY
        let catalogListH = max(40.0, self.footerRect.minY - catalogListY)
        self.catalogScrollView.frame = NSRect(x: innerX, y: catalogListY, width: innerW, height: catalogListH)
        if let col = self.catalogTableView.tableColumns.first {
            col.width = innerW
        }
        self.retryButton.frame = NSRect(x: self.wellRect.midX - 28.0, y: self.wellRect.midY + 14.0, width: 56.0, height: 15.0)

        // Queue toolbar + table layout inside the same well
        self.queueToolbarRect = NSRect(x: innerX, y: self.wellRect.minY + 0.5, width: innerW, height: 18.0)
        let qBtns: [(WenampHardwareButton, CGFloat)] = [
            (self.queueAddBtn, 26), (self.queueRemBtn, 26), (self.queueSelBtn, 25),
            (self.queueMiscBtn, 28), (self.queueListOptsBtn, 46),
        ]
        var qx = innerX + 6.5
        for (btn, bw) in qBtns {
            btn.frame = NSRect(x: qx, y: self.queueToolbarRect.minY + 3.0, width: bw, height: 12.0)
            qx += bw + 3.5
        }
        let qHeaderBottom = self.queueToolbarRect.maxY + 15.0
        let qListH = max(40.0, self.footerRect.minY - qHeaderBottom)
        self.queueScrollView.frame = NSRect(x: innerX, y: qHeaderBottom, width: innerW, height: qListH)
        if let col = self.queueTableView.tableColumns.first {
            col.width = innerW
        }
        self.emptyQueueView.frame = NSRect(x: innerX + 4.0, y: self.queueToolbarRect.maxY + 4.0, width: innerW - 8.0, height: max(80.0, self.footerRect.minY - self.queueToolbarRect.maxY - 8.0))

        // Lyrics & Video views inside the exact same well
        let subPaneRect = NSRect(x: innerX, y: self.wellRect.minY + 0.5, width: innerW, height: max(80.0, self.wellRect.height - 1.0))
        self.lyricsView.frame = subPaneRect
        self.videoView.frame = subPaneRect
    }

    private func layoutSuggestionsDropdown() {
        let count = self.suggestionsView.suggestions.count
        guard count > 0 else { return }
        let rowH: CGFloat = 17.0
        let dropH = CGFloat(count) * rowH + 4.0
        self.suggestionsView.frame = NSRect(x: self.searchRect.minX, y: self.searchRect.maxY + 1.0, width: self.searchRect.width, height: dropH)
    }

    // MARK: - Actions, Search Suggestions & Context Menus

    @objc private func handleSearchSubmit() {
        self.hideSearchSuggestions()
        self.onSubmitSearch?(self.searchField.stringValue)
    }

    func controlTextDidChange(_ obj: Notification) {
        guard (obj.object as? NSTextField) === self.searchField else { return }
        self.onSearchTextChanged?(self.searchField.stringValue)
    }

    func controlTextDidEndEditing(_ obj: Notification) {
        guard (obj.object as? NSTextField) === self.searchField else { return }
        Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(140))
            self?.hideSearchSuggestions()
        }
    }

    func control(_ control: NSControl, textView _: NSTextView, doCommandBy commandSelector: Selector) -> Bool {
        guard control === self.searchField, !self.suggestionsView.isHidden else { return false }
        if commandSelector == #selector(NSResponder.moveDown(_:)) {
            self.suggestionsView.moveSelection(delta: 1)
            return true
        }
        if commandSelector == #selector(NSResponder.moveUp(_:)) {
            self.suggestionsView.moveSelection(delta: -1)
            return true
        }
        if commandSelector == #selector(NSResponder.cancelOperation(_:)) {
            self.hideSearchSuggestions()
            return true
        }
        if commandSelector == #selector(NSResponder.insertNewline(_:)),
           let selected = self.suggestionsView.selectedSuggestion
        {
            self.searchField.stringValue = selected
            self.hideSearchSuggestions()
            self.onSubmitSearch?(selected)
            return true
        }
        return false
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        if menu === self.catalogContextMenu {
            let r = self.catalogTableView.clickedRow
            guard self.catalogRows.indices.contains(r) else { return }
            let row = self.catalogRows[r]

            if let song = row.song {
                menu.addItem(self.menuItem("Play Now", #selector(self.ctxPlayCatalog)))
                menu.addItem(self.menuItem("Play Next", #selector(self.ctxPlayNextCatalog)))
                menu.addItem(self.menuItem("Add to Queue", #selector(self.ctxQueueCatalog)))
                menu.addItem(self.menuItem("Start Song Radio", #selector(self.ctxRadioCatalog)))
                menu.addItem(.separator())
                let liked = SongLikeStatusManager.shared.status(for: song.videoId) == .like
                let disliked = SongLikeStatusManager.shared.status(for: song.videoId) == .dislike
                menu.addItem(self.menuItem(liked ? "Remove Like" : "Like", #selector(self.ctxLikeCatalog)))
                menu.addItem(self.menuItem(disliked ? "Remove Dislike" : "Dislike", #selector(self.ctxDislikeCatalog)))
                menu.addItem(self.menuItem("Add to YTMusic Playlist...", #selector(self.ctxAddToYTMPlaylistCatalog)))
                if self.openedPlaylist != nil, song.playlistSetVideoId != nil {
                    menu.addItem(self.menuItem("Remove from This Playlist", #selector(self.ctxRemoveFromOpenedPlaylist)))
                }
                menu.addItem(.separator())
                menu.addItem(self.menuItem("Copy YouTube Music Link", #selector(self.ctxCopyLinkCatalog)))
            } else if row.localTrack != nil {
                menu.addItem(self.menuItem("Play Now", #selector(self.ctxPlayCatalog)))
                menu.addItem(self.menuItem("Play Next", #selector(self.ctxPlayNextCatalog)))
                menu.addItem(self.menuItem("Add to Queue", #selector(self.ctxQueueCatalog)))
                menu.addItem(.separator())
                menu.addItem(self.menuItem("Copy File Path", #selector(self.ctxCopyLinkCatalog)))
            } else if row.podcastShowId != nil {
                menu.addItem(self.menuItem("Open Podcast Show", #selector(self.ctxPlayCatalog)))
            } else if row.playlistId != nil {
                menu.addItem(self.menuItem("Open Playlist", #selector(self.ctxPlayCatalog)))
                if row.canDeletePlaylist {
                    menu.addItem(.separator())
                    menu.addItem(self.menuItem("Rename Playlist...", #selector(self.ctxRenamePlaylistCatalog)))
                    menu.addItem(self.menuItem("Delete Playlist...", #selector(self.ctxDeletePlaylistCatalog)))
                }
            }
            return
        }

        if menu === self.queueContextMenu {
            let r = self.queueTableView.clickedRow
            guard self.queueTracks.indices.contains(r) else { return }
            let track = self.queueTracks[r]
            menu.addItem(self.menuItem("Play Track", #selector(self.ctxPlayQueue)))
            if let song = track.song {
                menu.addItem(self.menuItem("Start Song Radio", #selector(self.ctxRadioQueue)))
                menu.addItem(.separator())
                let liked = SongLikeStatusManager.shared.status(for: song.videoId) == .like
                let disliked = SongLikeStatusManager.shared.status(for: song.videoId) == .dislike
                menu.addItem(self.menuItem(liked ? "Remove Like" : "Like", #selector(self.ctxLikeQueue)))
                menu.addItem(self.menuItem(disliked ? "Remove Dislike" : "Dislike", #selector(self.ctxDislikeQueue)))
                menu.addItem(self.menuItem("Add to YTMusic Playlist...", #selector(self.ctxAddToYTMPlaylistQueue)))
                menu.addItem(self.menuItem("Copy YouTube Music Link", #selector(self.ctxCopyLinkQueue)))
            } else if track.localTrack != nil {
                menu.addItem(self.menuItem("Copy File Path", #selector(self.ctxCopyLinkQueue)))
            }
            menu.addItem(.separator())
            menu.addItem(self.menuItem("Remove Selected", #selector(self.ctxRemoveQueue)))
            menu.addItem(self.menuItem("Crop Selected", #selector(self.ctxCropQueue)))
        }
    }

    @objc private func handleCatalogDoubleClick() {
        let row = self.catalogTableView.clickedRow
        guard self.catalogRows.indices.contains(row) else { return }
        self.onActivateCatalogRow?(row)
    }

    @objc private func handleQueueDoubleClick() {
        let row = self.queueTableView.clickedRow
        guard self.queueTracks.indices.contains(row) else { return }
        self.onPlayQueueIndex?(row)
    }

    @objc private func ctxPlayCatalog() {
        let r = self.catalogTableView.clickedRow
        if self.catalogRows.indices.contains(r) { self.onActivateCatalogRow?(r) }
    }

    @objc private func ctxPlayNextCatalog() {
        let r = self.catalogTableView.clickedRow
        if self.catalogRows.indices.contains(r) { self.onPlayNextCatalogRow?(r) }
    }

    @objc private func ctxQueueCatalog() {
        let r = self.catalogTableView.clickedRow
        if self.catalogRows.indices.contains(r) { self.onQueueCatalogRow?(r) }
    }

    @objc private func ctxRadioCatalog() {
        let r = self.catalogTableView.clickedRow
        if self.catalogRows.indices.contains(r) { self.onStartRadioCatalogRow?(r) }
    }

    @objc private func ctxLikeCatalog() {
        let r = self.catalogTableView.clickedRow
        if self.catalogRows.indices.contains(r) { self.onLikeCatalogRow?(r) }
    }

    @objc private func ctxDislikeCatalog() {
        let r = self.catalogTableView.clickedRow
        if self.catalogRows.indices.contains(r) { self.onDislikeCatalogRow?(r) }
    }

    @objc private func ctxAddToYTMPlaylistCatalog() {
        let r = self.catalogTableView.clickedRow
        if self.catalogRows.indices.contains(r) { self.onAddToYTMPlaylistCatalogRow?(r) }
    }

    @objc private func ctxRemoveFromOpenedPlaylist() {
        let r = self.catalogTableView.clickedRow
        if self.catalogRows.indices.contains(r) { self.onRemoveFromOpenedPlaylistRow?(r) }
    }

    @objc private func ctxCopyLinkCatalog() {
        let r = self.catalogTableView.clickedRow
        if self.catalogRows.indices.contains(r) { self.onCopyLinkCatalogRow?(r) }
    }

    @objc private func ctxRenamePlaylistCatalog() {
        let r = self.catalogTableView.clickedRow
        if self.catalogRows.indices.contains(r) { self.onRenamePlaylistRow?(r) }
    }

    @objc private func ctxDeletePlaylistCatalog() {
        let r = self.catalogTableView.clickedRow
        if self.catalogRows.indices.contains(r) { self.onDeletePlaylistRow?(r) }
    }

    @objc private func ctxPlayQueue() {
        let r = self.queueTableView.clickedRow
        if self.queueTracks.indices.contains(r) { self.onPlayQueueIndex?(r) }
    }

    @objc private func ctxRadioQueue() {
        let r = self.queueTableView.clickedRow
        if self.queueTracks.indices.contains(r) { self.onStartRadioQueueIndex?(r) }
    }

    @objc private func ctxLikeQueue() {
        let r = self.queueTableView.clickedRow
        if self.queueTracks.indices.contains(r) { self.onLikeQueueIndex?(r) }
    }

    @objc private func ctxDislikeQueue() {
        let r = self.queueTableView.clickedRow
        if self.queueTracks.indices.contains(r) { self.onDislikeQueueIndex?(r) }
    }

    @objc private func ctxAddToYTMPlaylistQueue() {
        let r = self.queueTableView.clickedRow
        if self.queueTracks.indices.contains(r) { self.onAddToYTMPlaylistQueueIndex?(r) }
    }

    @objc private func ctxCopyLinkQueue() {
        let r = self.queueTableView.clickedRow
        if self.queueTracks.indices.contains(r) { self.onCopyLinkQueueIndex?(r) }
    }

    @objc private func ctxRemoveQueue() {
        let rows = self.effectiveQueueContextRows()
        if !rows.isEmpty { self.onRemoveQueueRows?(rows) }
    }

    @objc private func ctxCropQueue() {
        let rows = self.effectiveQueueContextRows()
        if !rows.isEmpty { self.onCropQueueRows?(rows) }
    }

    private func effectiveQueueContextRows() -> IndexSet {
        let clicked = self.queueTableView.clickedRow
        if clicked >= 0, !self.queueTableView.selectedRowIndexes.contains(clicked) {
            return IndexSet(integer: clicked)
        }
        return self.queueTableView.selectedRowIndexes
    }

    // MARK: - NSTableViewDataSource / Delegate

    func numberOfRows(in tableView: NSTableView) -> Int {
        if tableView === self.catalogTableView {
            return self.catalogRows.count
        }
        return self.queueTracks.count
    }

    func tableView(_ tableView: NSTableView, viewFor _: NSTableColumn?, row: Int) -> NSView? {
        if tableView === self.catalogTableView {
            guard self.catalogRows.indices.contains(row) else { return nil }
            let item = self.catalogRows[row]
            let width = tableView.bounds.width
            let cell = LandscapeCatalogRowView(frame: NSRect(x: 0, y: 0, width: width, height: WenampTokens.landscapeCatalogRowHeight))
            cell.indexNumber = row + 1
            cell.rowData = item
            cell.isRowSelected = tableView.selectedRowIndexes.contains(row)
            cell.isHovered = (row == self.catalogTableView.hoveredRow)
            cell.isPlayingTrack = self.isCatalogRowPlaying(item)
            cell.isLiked = item.song.map { SongLikeStatusManager.shared.status(for: $0.videoId) == .like } ?? false
            cell.onLike = { [weak self] in self?.onLikeCatalogRow?(row) }
            cell.onAddToQueue = { [weak self] in self?.onQueueCatalogRow?(row) }
            return cell
        }

        guard self.queueTracks.indices.contains(row) else { return nil }
        let track = self.queueTracks[row]
        let width = tableView.bounds.width
        let cell = LandscapeQueueRowView(frame: NSRect(x: 0, y: 0, width: width, height: WenampTokens.landscapeCatalogRowHeight))
        cell.indexNumber = row + 1
        cell.track = track
        cell.isRowSelected = tableView.selectedRowIndexes.contains(row)
        cell.isHovered = (row == self.queueTableView.hoveredRow)
        cell.isPlayingTrack = (row == self.queueCurrentIndex)
        cell.isLiked = track.song.map { SongLikeStatusManager.shared.status(for: $0.videoId) == .like } ?? false
        cell.onLike = { [weak self] in self?.onLikeQueueIndex?(row) }
        cell.onRemove = { [weak self] in self?.onRemoveQueueRows?(IndexSet(integer: row)) }
        return cell
    }

    func tableViewSelectionDidChange(_ notification: Notification) {
        if let tv = notification.object as? NSTableView {
            if tv === self.catalogTableView {
                self.syncVisibleCatalogRowStates()
            } else if tv === self.queueTableView {
                self.syncVisibleQueueRowStates()
            }
        }
    }

    func syncVisibleCatalogRowStates() {
        let range = self.catalogTableView.rows(in: self.catalogTableView.visibleRect)
        guard range.length > 0 else { return }
        for row in range.location ..< (range.location + range.length) {
            guard self.catalogRows.indices.contains(row),
                  let cell = self.catalogTableView.view(atColumn: 0, row: row, makeIfNecessary: false) as? LandscapeCatalogRowView
            else { continue }
            let item = self.catalogRows[row]
            cell.isRowSelected = self.catalogTableView.selectedRowIndexes.contains(row)
            cell.isHovered = (row == self.catalogTableView.hoveredRow)
            cell.isPlayingTrack = self.isCatalogRowPlaying(item)
            cell.isLiked = item.song.map { SongLikeStatusManager.shared.status(for: $0.videoId) == .like } ?? false
        }
    }

    func syncVisibleQueueRowStates() {
        let range = self.queueTableView.rows(in: self.queueTableView.visibleRect)
        guard range.length > 0 else { return }
        for row in range.location ..< (range.location + range.length) {
            guard self.queueTracks.indices.contains(row),
                  let cell = self.queueTableView.view(atColumn: 0, row: row, makeIfNecessary: false) as? LandscapeQueueRowView
            else { continue }
            let track = self.queueTracks[row]
            cell.isRowSelected = self.queueTableView.selectedRowIndexes.contains(row)
            cell.isHovered = (row == self.queueTableView.hoveredRow)
            cell.isPlayingTrack = (row == self.queueCurrentIndex)
            cell.isLiked = track.song.map { SongLikeStatusManager.shared.status(for: $0.videoId) == .like } ?? false
        }
    }

    private func updateCatalogHover(oldRow: Int, newRow: Int) {
        if oldRow >= 0,
           let oldCell = self.catalogTableView.view(atColumn: 0, row: oldRow, makeIfNecessary: false) as? LandscapeCatalogRowView
        {
            oldCell.isHovered = false
        }
        if newRow >= 0,
           let newCell = self.catalogTableView.view(atColumn: 0, row: newRow, makeIfNecessary: false) as? LandscapeCatalogRowView
        {
            newCell.isHovered = true
        }
    }

    private func updateQueueHover(oldRow: Int, newRow: Int) {
        if oldRow >= 0,
           let oldCell = self.queueTableView.view(atColumn: 0, row: oldRow, makeIfNecessary: false) as? LandscapeQueueRowView
        {
            oldCell.isHovered = false
        }
        if newRow >= 0,
           let newCell = self.queueTableView.view(atColumn: 0, row: newRow, makeIfNecessary: false) as? LandscapeQueueRowView
        {
            newCell.isHovered = true
        }
    }

    // Queue Drag-and-Drop Reordering
    func tableView(_ tableView: NSTableView, pasteboardWriterForRow row: Int) -> (any NSPasteboardWriting)? {
        guard tableView === self.queueTableView else { return nil }
        let pbItem = NSPasteboardItem()
        pbItem.setString(String(row), forType: Self.queueDragType)
        return pbItem
    }

    func tableView(
        _ tableView: NSTableView,
        validateDrop _: any NSDraggingInfo,
        proposedRow _: Int,
        proposedDropOperation operation: NSTableView.DropOperation
    ) -> NSDragOperation {
        guard tableView === self.queueTableView else { return [] }
        return operation == .above ? .move : []
    }

    func tableView(
        _ tableView: NSTableView,
        acceptDrop info: any NSDraggingInfo,
        row destination: Int,
        dropOperation _: NSTableView.DropOperation
    ) -> Bool {
        guard tableView === self.queueTableView,
              let str = info.draggingPasteboard.string(forType: Self.queueDragType),
              let source = Int(str)
        else { return false }
        self.onMoveQueueRow?(source, destination)
        return true
    }

    private func isCatalogRowPlaying(_ row: MediaLibraryCatalogRow) -> Bool {
        if let vid = row.song?.videoId, let active = self.activeVideoId, vid == active {
            return true
        }
        if let path = row.localTrack?.url.path, let active = self.activeLocalPath, path == active {
            return true
        }
        return false
    }

    // MARK: - Drawing

    override func draw(_: NSRect) {
        let b = self.bounds
        let px = WenampChrome.hairlineWidth(in: self)
        let railW = WenampTokens.landscapeNavRailWidth

        // Outer chassis background
        WenampChrome.drawChassisBackground(in: b, view: self, fill: WenampTokens.surfaceChassis)

        // Left Navigation Rail surface (0.5, 0, 112, h - 0.5)
        let railRect = NSRect(x: 0.5, y: 0.0, width: railW - 0.5, height: max(0, b.height - 0.5))
        WenampTokens.surfaceControlWell.setFill()
        railRect.fill()

        // Vertical rail divider
        WenampTokens.edgeDivider.setFill()
        NSRect(x: railW, y: 0, width: px, height: b.height).fill()

        // Rail Header: [library icon] MEDIA LIBRARY   ALT+L
        WenampIcon.library.draw(in: NSRect(x: 6.5, y: 8.5, width: 7.5, height: 7.5), color: WenampTokens.textSecondary)
        WenampTokens.attributed(
            "MEDIA LIBRARY",
            font: WenampTokens.monoFont(size: 5.8, weight: .bold),
            color: WenampTokens.textPrimary,
            tracking: 0.45
        ).draw(in: NSRect(x: 16.5, y: 8.5, width: 64.0, height: 8.5))
        WenampTokens.attributed(
            "ALT+L",
            font: WenampTokens.monoFont(size: 5.0, weight: .semibold),
            color: WenampTokens.textSecondary,
            alignment: .right
        ).draw(in: NSRect(x: railW - 29.0, y: 8.8, width: 23.0, height: 7.5))

        WenampTokens.edgeDivider.setFill()
        NSRect(x: 5.5, y: 23.5, width: railW - 11.0, height: px).fill()

        // BROWSE heading
        WenampTokens.attributed(
            "BROWSE",
            font: WenampTokens.monoFont(size: 5.0, weight: .semibold),
            color: WenampTokens.textSecondary,
            tracking: 0.6
        ).draw(in: NSRect(x: 7.5, y: 29.5, width: 60.0, height: 7.0))

        // Divider + YOUR LIBRARY heading
        let libSectionDivY: CGFloat = 91.5
        WenampTokens.edgeDivider.setFill()
        NSRect(x: 5.5, y: libSectionDivY, width: railW - 11.0, height: px).fill()
        WenampTokens.attributed(
            "YOUR LIBRARY",
            font: WenampTokens.monoFont(size: 5.0, weight: .semibold),
            color: WenampTokens.textSecondary,
            tracking: 0.6
        ).draw(in: NSRect(x: 7.5, y: libSectionDivY + 5.5, width: 80.0, height: 7.0))

        // Divider above Synced Lyrics
        let extrasDivY = self.lyricsNavButton.frame.minY - 5.0
        WenampTokens.edgeDivider.setFill()
        NSRect(x: 5.5, y: extrasDivY, width: railW - 11.0, height: px).fill()

        // Search bar recessed OLED well + icon + Cmd F badge
        WenampChrome.drawLCDWell(in: self.searchRect, view: self)
        WenampIcon.search.draw(
            in: NSRect(x: self.searchRect.minX + 6.0, y: self.searchRect.midY - 3.5, width: 7.0, height: 7.0),
            color: WenampTokens.textSecondary
        )
        let cmdBadge = NSRect(x: self.searchRect.maxX - 24.5, y: self.searchRect.midY - 5.5, width: 20.0, height: 11.0)
        WenampChrome.drawRaisedBox(in: cmdBadge, view: self, fill: WenampTokens.surfaceRaised)
        WenampTokens.attributed(
            "⌘ F",
            font: WenampTokens.monoFont(size: 5.2, weight: .semibold),
            color: WenampTokens.textSecondary,
            alignment: .center
        ).draw(in: NSRect(x: cmdBadge.minX, y: cmdBadge.midY - 3.5, width: cmdBadge.width, height: 7.5))

        // Unified List Well frame
        let wellBG = WenampTokens.isClassicSpriteSkin ? WenampTokens.activePlaylistStyle.normalBG : WenampTokens.surfaceLCD
        WenampChrome.drawRecessedBox(in: self.wellRect, view: self, fill: wellBG)

        switch self.paneMode {
        case .catalog:
            if self.showsPlaylistToolbar {
                WenampTokens.surfaceControlWell.setFill()
                self.playlistToolbarRect.fill()
                WenampTokens.edgeDivider.setFill()
                NSRect(x: self.playlistToolbarRect.minX, y: self.playlistToolbarRect.maxY - px, width: self.playlistToolbarRect.width, height: px).fill()
                if let opened = self.openedPlaylist {
                    let titleX = self.playlistBackBtn.frame.maxX + 8.0
                    let rightEdge = opened.canDelete ? self.playlistRenameBtn.frame.minX - 8.0 : self.playlistToolbarRect.maxX - 8.0
                    WenampTokens.attributed(
                        opened.title,
                        font: WenampTokens.uiFont(size: 6.8, weight: .semibold),
                        color: WenampTokens.textPrimary
                    ).draw(in: NSRect(x: titleX, y: self.playlistToolbarRect.minY + 4.0, width: max(40.0, rightEdge - titleX), height: 10.0))
                } else {
                    WenampTokens.attributed(
                        "YOUR YOUTUBE MUSIC PLAYLISTS",
                        font: WenampTokens.monoFont(size: 5.0, weight: .semibold),
                        color: WenampTokens.textSecondary,
                        tracking: 0.4,
                        alignment: .right
                    ).draw(in: NSRect(x: self.playlistToolbarRect.maxX - 180.0, y: self.playlistToolbarRect.minY + 5.5, width: 173.0, height: 8.0))
                }
            }
            self.drawColumnHeader(in: self.headerRect, px: px)
            self.drawCatalogOverlayIfNeeded()
            let count = self.catalogRows.count
            let unit = self.activeFilter == .songs ? (count == 1 ? "SONG" : "SONGS") : self.activeFilter.rawValue.uppercased()
            self.drawFooter(left: "\(count) \(unit)", right: self.catalogFooterSource, px: px)

        case .queue:
            // Queue toolbar backdrop
            WenampTokens.surfaceControlWell.setFill()
            self.queueToolbarRect.fill()
            WenampTokens.edgeDivider.setFill()
            NSRect(x: self.queueToolbarRect.minX, y: self.queueToolbarRect.maxY - px, width: self.queueToolbarRect.width, height: px).fill()
            WenampTokens.attributed(
                "PLAYBACK QUEUE  |  DRAG ROWS TO REORDER",
                font: WenampTokens.monoFont(size: 5.0, weight: .semibold),
                color: WenampTokens.textSecondary,
                tracking: 0.4,
                alignment: .right
            ).draw(in: NSRect(x: self.queueToolbarRect.maxX - 210.0, y: self.queueToolbarRect.minY + 5.5, width: 203.0, height: 8.0))

            if !self.queueTracks.isEmpty {
                let qHeaderRect = NSRect(x: self.headerRect.minX, y: self.queueToolbarRect.maxY, width: self.headerRect.width, height: 15.0)
                self.drawColumnHeader(in: qHeaderRect, px: px)
            }
            self.drawFooter(left: self.queueTimingText, right: self.queueSourceSummary, px: px)

        case .lyrics, .video:
            break // Lyrics & Video sub-panes draw their own surfaces and footers
        }
    }

    private func drawColumnHeader(in rect: NSRect, px: CGFloat) {
        WenampTokens.surfaceControlWell.setFill()
        rect.fill()
        WenampTokens.edgeDivider.setFill()
        NSRect(x: rect.minX, y: rect.maxY - px, width: rect.width, height: px).fill()

        let cols = LandscapeCatalogColumns.compute(originX: rect.minX, width: rect.width, y: rect.minY + 3.8, height: 8.5)
        let font = WenampTokens.monoFont(size: 5.2, weight: .semibold)
        let color = WenampTokens.textSecondary

        WenampTokens.attributed("#", font: font, color: color).draw(in: cols.indexRect)
        WenampTokens.attributed("TITLE", font: font, color: color, tracking: 0.35).draw(in: cols.titleRect)
        WenampTokens.attributed("ARTIST", font: font, color: color, tracking: 0.35).draw(in: cols.artistRect)
        WenampTokens.attributed("ALBUM", font: font, color: color, tracking: 0.35).draw(in: cols.albumRect)
        WenampTokens.attributed("SOURCE", font: font, color: color, tracking: 0.35, alignment: .center).draw(in: cols.sourceRect)
        WenampTokens.attributed("TIME", font: font, color: color, tracking: 0.35, alignment: .right).draw(in: cols.timeRect)
        WenampTokens.attributed("ACTIONS", font: font, color: color, tracking: 0.35, alignment: .right).draw(in: cols.actionsRect)
    }

    private func drawCatalogOverlayIfNeeded() {
        let centerY = self.wellRect.midY - 8.0
        switch self.loadState {
        case let .loading(msg) where self.catalogRows.isEmpty:
            WenampTokens.attributed(
                msg,
                font: WenampTokens.monoFont(size: 7.0, weight: .semibold),
                color: WenampTokens.signalPhosphor,
                alignment: .center
            ).draw(in: NSRect(x: self.wellRect.minX + 20, y: centerY, width: self.wellRect.width - 40, height: 16))

        case let .error(msg):
            WenampTokens.attributed(
                msg,
                font: WenampTokens.uiFont(size: 7.2, weight: .regular),
                color: WenampTokens.signalAmber,
                alignment: .center,
                lineBreakMode: .byWordWrapping
            ).draw(in: NSRect(x: self.wellRect.minX + 24, y: centerY - 12, width: self.wellRect.width - 48, height: 24))

        default:
            if self.catalogRows.isEmpty, !self.emptyHint.isEmpty {
                WenampTokens.attributed(
                    self.emptyHint,
                    font: WenampTokens.uiFont(size: 7.2, weight: .regular),
                    color: WenampTokens.textSecondary,
                    alignment: .center,
                    lineBreakMode: .byWordWrapping
                ).draw(in: NSRect(x: self.wellRect.minX + 24, y: centerY - 6, width: self.wellRect.width - 48, height: 28))
            }
        }
    }

    private func drawFooter(left: String, right: String, px: CGFloat) {
        WenampTokens.surfaceControlWell.setFill()
        self.footerRect.fill()
        WenampTokens.edgeDivider.setFill()
        NSRect(x: self.footerRect.minX, y: self.footerRect.minY, width: self.footerRect.width, height: px).fill()

        let font = WenampTokens.monoFont(size: 5.2, weight: .semibold)
        WenampTokens.attributed(left, font: font, color: WenampTokens.textSecondary, tracking: 0.35)
            .draw(in: NSRect(x: self.footerRect.minX + 6.5, y: self.footerRect.minY + 3.0, width: self.footerRect.width * 0.55, height: 8.0))
        WenampTokens.attributed(right, font: font, color: WenampTokens.textSecondary, tracking: 0.35, alignment: .right)
            .draw(in: NSRect(x: self.footerRect.maxX - 180.0, y: self.footerRect.minY + 3.0, width: 173.5, height: 8.0))
    }
}

// MARK: - Landscape Left Rail Navigation Row

@MainActor
private final class LandscapeRailButton: NSView {
    let title: String
    var isSelectedItem: Bool = false { didSet { self.needsDisplay = true } }
    var onClick: (() -> Void)?

    private var isHovered = false
    private var tracking: NSTrackingArea?

    override var isFlipped: Bool { true }

    init(frame: NSRect, title: String) {
        self.title = title
        super.init(frame: frame)
        self.setAccessibilityElement(true)
        self.setAccessibilityRole(.button)
        self.setAccessibilityLabel(title)
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let tracking { self.removeTrackingArea(tracking) }
        let area = NSTrackingArea(rect: self.bounds, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self)
        self.addTrackingArea(area)
        self.tracking = area
    }

    override func mouseEntered(with _: NSEvent) { self.isHovered = true; self.needsDisplay = true }
    override func mouseExited(with _: NSEvent) { self.isHovered = false; self.needsDisplay = true }
    override func mouseDown(with _: NSEvent) { self.onClick?() }

    override func draw(_: NSRect) {
        let b = self.bounds
        if self.isSelectedItem {
            WenampTokens.surfaceSelected.setFill()
            b.fill()
        } else if self.isHovered {
            WenampTokens.surfaceHover.withAlphaComponent(0.45).setFill()
            b.fill()
        }

        // Subtle indicator pip on left
        let dotColor = self.isSelectedItem ? WenampTokens.textPrimary : WenampTokens.textSecondary.withAlphaComponent(0.55)
        dotColor.setFill()
        NSBezierPath(ovalIn: NSRect(x: 9.0, y: b.midY - 1.0, width: 2.0, height: 2.0)).fill()

        let attr = WenampTokens.attributed(
            self.title,
            font: WenampTokens.uiFont(size: 7.0, weight: self.isSelectedItem ? .semibold : .regular),
            color: (self.isSelectedItem || self.isHovered) ? WenampTokens.textPrimary : WenampTokens.textSecondary
        )
        let sz = attr.size()
        attr.draw(in: NSRect(x: 15.0, y: b.midY - sz.height / 2.0, width: b.width - 19.0, height: sz.height))
    }
}

// MARK: - Landscape Bottom-Pinned Google Account Card

@MainActor
final class LandscapeAccountFooterView: NSView {
    var subtitle: String = "Sign in to connect" { didSet { self.needsDisplay = true } }
    var isConnected: Bool = false { didSet { self.needsDisplay = true } }
    var onClick: (() -> Void)?

    private var isHovered = false
    private var tracking: NSTrackingArea?

    override var isFlipped: Bool { true }

    override init(frame: NSRect) {
        super.init(frame: frame)
        self.toolTip = "Click to sign in or manage Google Account for YouTube Music"
        self.setAccessibilityElement(true)
        self.setAccessibilityRole(.button)
        self.setAccessibilityLabel("Google Account")
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let tracking { self.removeTrackingArea(tracking) }
        let area = NSTrackingArea(rect: self.bounds, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self)
        self.addTrackingArea(area)
        self.tracking = area
    }

    override func mouseEntered(with _: NSEvent) { self.isHovered = true; self.needsDisplay = true }
    override func mouseExited(with _: NSEvent) { self.isHovered = false; self.needsDisplay = true }
    override func mouseDown(with _: NSEvent) { self.onClick?() }

    override func draw(_: NSRect) {
        let b = self.bounds
        let px = WenampChrome.hairlineWidth(in: self)

        (self.isHovered ? WenampTokens.surfaceHover : WenampTokens.surfaceLCD).setFill()
        b.fill()
        WenampTokens.edgeDivider.setFill()
        NSRect(x: b.minX, y: b.minY, width: b.width, height: px).fill()

        let badgeRect = NSRect(x: 6.5, y: 7.5, width: 11.0, height: 11.0)
        WenampChrome.drawRaisedBox(in: badgeRect, view: self, fill: WenampTokens.surfaceRaised)
        WenampIcon.lock.draw(
            in: badgeRect.insetBy(dx: 2.5, dy: 2.5),
            color: self.isConnected ? WenampTokens.signalPhosphor : WenampTokens.textSecondary
        )

        WenampTokens.attributed(
            "Google Account",
            font: WenampTokens.uiFont(size: 6.5, weight: .semibold),
            color: WenampTokens.textPrimary
        ).draw(in: NSRect(x: 21.5, y: 6.0, width: b.width - 26.0, height: 9.0))

        WenampTokens.attributed(
            self.subtitle,
            font: WenampTokens.uiFont(size: 5.8, weight: .regular),
            color: WenampTokens.textSecondary
        ).draw(in: NSRect(x: 21.5, y: 16.0, width: b.width - 26.0, height: 9.0))
    }
}

// MARK: - Landscape Queue [N] Switch Button (top-right of filter row)

@MainActor
final class LandscapeQueueSwitchButton: NSView {
    var countText: String = "0" { didSet { if self.countText != oldValue { self.needsDisplay = true } } }
    var isSelectedMode: Bool = false { didSet { if self.isSelectedMode != oldValue { self.needsDisplay = true } } }
    var onClick: (() -> Void)?

    private var isHovered = false
    private var isPressed = false
    private var tracking: NSTrackingArea?

    override var isFlipped: Bool { true }

    override init(frame: NSRect) {
        super.init(frame: frame)
        self.toolTip = "Switch between Catalog and Playback Queue (Alt+E)"
        self.setAccessibilityElement(true)
        self.setAccessibilityRole(.button)
        self.setAccessibilityLabel("Playback Queue")
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let tracking { self.removeTrackingArea(tracking) }
        let area = NSTrackingArea(rect: self.bounds, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self)
        self.addTrackingArea(area)
        self.tracking = area
    }

    override func mouseEntered(with _: NSEvent) { self.isHovered = true; self.needsDisplay = true }
    override func mouseExited(with _: NSEvent) { self.isHovered = false; self.isPressed = false; self.needsDisplay = true }
    override func mouseDown(with _: NSEvent) { self.isPressed = true; self.needsDisplay = true }
    override func mouseUp(with event: NSEvent) {
        let local = self.convert(event.locationInWindow, from: nil)
        let fire = self.isPressed && self.bounds.contains(local)
        self.isPressed = false
        self.needsDisplay = true
        if fire { self.onClick?() }
    }

    override func draw(_: NSRect) {
        let b = self.bounds
        let fill: NSColor = if self.isPressed {
            WenampTokens.surfaceControlWell
        } else if self.isSelectedMode {
            WenampTokens.surfaceSelected
        } else if self.isHovered {
            WenampTokens.surfaceHover
        } else {
            WenampTokens.surfaceRaised
        }

        if self.isPressed {
            WenampChrome.drawRecessedBox(in: b, view: self, fill: fill)
        } else {
            WenampChrome.drawRaisedBox(in: b, view: self, fill: fill)
        }

        let fg = self.isSelectedMode ? WenampTokens.textPrimary : WenampTokens.textPrimary
        WenampIcon.playlist.draw(in: NSRect(x: 4.5, y: b.midY - 3.2, width: 6.5, height: 6.5), color: fg)

        WenampTokens.attributed(
            "Queue",
            font: WenampTokens.uiFont(size: 6.2, weight: .semibold),
            color: fg
        ).draw(in: NSRect(x: 13.5, y: b.midY - 4.0, width: 24.0, height: 8.5))

        let pillRect = NSRect(x: b.maxX - 16.5, y: b.midY - 4.5, width: 13.5, height: 9.0)
        WenampChrome.drawRecessedBox(in: pillRect, view: self, fill: WenampTokens.surfaceLCD)
        WenampTokens.attributed(
            self.countText,
            font: WenampTokens.monoFont(size: 5.0, weight: .bold),
            color: self.isSelectedMode ? WenampTokens.signalPhosphor : WenampTokens.textSecondary,
            alignment: .center
        ).draw(in: NSRect(x: pillRect.minX, y: pillRect.midY - 3.3, width: pillRect.width, height: 7.0))
    }
}

// MARK: - Landscape 27pt Catalog Song Row

@MainActor
private final class LandscapeCatalogRowView: NSView {
    var indexNumber: Int = 1
    var rowData: MediaLibraryCatalogRow? { didSet { self.updateActionVisibility() } }
    var isRowSelected: Bool = false {
        didSet {
            if self.isRowSelected != oldValue {
                self.updateActionVisibility()
                self.needsDisplay = true
            }
        }
    }

    var isHovered: Bool = false {
        didSet {
            if self.isHovered != oldValue {
                self.updateActionVisibility()
                self.needsDisplay = true
            }
        }
    }

    var isPlayingTrack: Bool = false {
        didSet {
            if self.isPlayingTrack != oldValue {
                self.needsDisplay = true
            }
        }
    }

    var isLiked: Bool = false {
        didSet {
            if self.isLiked != oldValue {
                self.updateLikeIcon()
            }
        }
    }

    var onLike: (() -> Void)?
    var onAddToQueue: (() -> Void)?

    private let likeBtn = WenampHardwareButton(frame: .zero, style: .icon(.heart, size: 6.0), accessibilityLabel: "Like track")
    private let addBtn = WenampHardwareButton(frame: .zero, style: .icon(.plus, size: 5.8), accessibilityLabel: "Add to Queue")

    override var isFlipped: Bool { true }

    override init(frame: NSRect) {
        super.init(frame: frame)
        self.likeBtn.actionHandler = { [weak self] in self?.onLike?() }
        self.addBtn.actionHandler = { [weak self] in self?.onAddToQueue?() }
        self.likeBtn.isHidden = true
        self.addBtn.isHidden = true
        self.addSubview(self.likeBtn)
        self.addSubview(self.addBtn)
        self.layoutActionButtons()
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func layout() {
        super.layout()
        self.layoutActionButtons()
    }

    private func layoutActionButtons() {
        let cols = LandscapeCatalogColumns.compute(width: self.bounds.width, y: 0, height: self.bounds.height)
        let btnW: CGFloat = 15.0
        let btnH: CGFloat = 12.5
        let btnY = (self.bounds.height - btnH) / 2.0
        self.addBtn.frame = NSRect(x: cols.actionsRect.maxX - btnW, y: btnY, width: btnW, height: btnH)
        self.likeBtn.frame = NSRect(x: self.addBtn.frame.minX - 3.5 - btnW, y: btnY, width: btnW, height: btnH)
    }

    private func updateActionVisibility() {
        let show = (self.isHovered || self.isRowSelected) && (self.rowData?.song != nil || self.rowData?.localTrack != nil)
        self.likeBtn.isHidden = !(show && self.rowData?.song != nil)
        self.addBtn.isHidden = !show
        self.updateLikeIcon()
    }

    private func updateLikeIcon() {
        self.likeBtn.contentStyle = .icon(self.isLiked ? .heartFilled : .heart, size: 6.0)
        self.likeBtn.iconTintOverride = self.isLiked ? WenampTokens.textPrimary : WenampTokens.textSecondary
    }

    override func draw(_: NSRect) {
        guard let row = self.rowData else { return }
        let b = self.bounds
        let highlighted = self.isRowSelected || self.isHovered
        let px = WenampChrome.hairlineWidth(in: self)

        if highlighted {
            WenampTokens.surfaceSelected.setFill()
            b.fill()
        }

        WenampTokens.edgeDivider.withAlphaComponent(0.55).setFill()
        NSRect(x: b.minX, y: b.maxY - px, width: b.width, height: px).fill()

        let cols = LandscapeCatalogColumns.compute(width: b.width, y: 0, height: b.height)
        let metaColor = highlighted ? WenampTokens.textPrimary : WenampTokens.textSecondary
        let titleColor = self.isPlayingTrack ? WenampTokens.signalPhosphor : WenampTokens.textPrimary

        func drawText(_ text: String, in col: NSRect, font: NSFont, color: NSColor, alignment: NSTextAlignment = .left) {
            let attr = WenampTokens.attributed(text, font: font, color: color, alignment: alignment)
            let sz = attr.size()
            attr.draw(in: NSRect(x: col.minX, y: b.midY - sz.height / 2.0, width: col.width, height: sz.height))
        }

        drawText(String(format: "%02d", self.indexNumber), in: cols.indexRect, font: WenampTokens.monoFont(size: 6.0, weight: .regular), color: metaColor)
        drawText(row.title, in: cols.titleRect, font: WenampTokens.uiFont(size: 7.8, weight: .semibold), color: titleColor)
        drawText(row.artist, in: cols.artistRect, font: WenampTokens.uiFont(size: 7.2, weight: .regular), color: metaColor)
        drawText(row.album, in: cols.albumRect, font: WenampTokens.uiFont(size: 7.2, weight: .regular), color: metaColor)

        let badgeW: CGFloat = 24.0
        let badgeH: CGFloat = 11.0
        let badgeRect = NSRect(x: cols.sourceRect.midX - badgeW / 2.0, y: b.midY - badgeH / 2.0, width: badgeW, height: badgeH)
        WenampChrome.drawSourceBadge(row.sourceBadge, in: badgeRect, view: self, isSelectedRow: highlighted)

        let timeStr = row.duration > 0 ? WenampTrack.formatCompactTime(row.duration) : "--:--"
        drawText(timeStr, in: cols.timeRect, font: WenampTokens.monoFont(size: 6.8, weight: .regular), color: metaColor, alignment: .right)
    }
}

// MARK: - Landscape 27pt Queue Track Row (with Like + Remove actions)

@MainActor
private final class LandscapeQueueRowView: NSView {
    var indexNumber: Int = 1
    var track: WenampTrack? { didSet { self.updateActionVisibility() } }
    var isRowSelected: Bool = false {
        didSet {
            if self.isRowSelected != oldValue {
                self.updateActionVisibility()
                self.needsDisplay = true
            }
        }
    }

    var isHovered: Bool = false {
        didSet {
            if self.isHovered != oldValue {
                self.updateActionVisibility()
                self.needsDisplay = true
            }
        }
    }

    var isPlayingTrack: Bool = false {
        didSet {
            if self.isPlayingTrack != oldValue {
                self.needsDisplay = true
            }
        }
    }

    var isLiked: Bool = false {
        didSet {
            if self.isLiked != oldValue {
                self.updateLikeIcon()
            }
        }
    }

    var onLike: (() -> Void)?
    var onRemove: (() -> Void)?

    private let likeBtn = WenampHardwareButton(frame: .zero, style: .icon(.heart, size: 6.0), accessibilityLabel: "Like track")
    private let removeBtn = WenampHardwareButton(frame: .zero, style: .icon(.close, size: 5.5), accessibilityLabel: "Remove from Queue")

    override var isFlipped: Bool { true }

    override init(frame: NSRect) {
        super.init(frame: frame)
        self.likeBtn.actionHandler = { [weak self] in self?.onLike?() }
        self.removeBtn.actionHandler = { [weak self] in self?.onRemove?() }
        self.likeBtn.isHidden = true
        self.removeBtn.isHidden = true
        self.addSubview(self.likeBtn)
        self.addSubview(self.removeBtn)
        self.layoutActionButtons()
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func layout() {
        super.layout()
        self.layoutActionButtons()
    }

    private func layoutActionButtons() {
        let cols = LandscapeCatalogColumns.compute(width: self.bounds.width, y: 0, height: self.bounds.height)
        let btnW: CGFloat = 15.0
        let btnH: CGFloat = 12.5
        let btnY = (self.bounds.height - btnH) / 2.0
        self.removeBtn.frame = NSRect(x: cols.actionsRect.maxX - btnW, y: btnY, width: btnW, height: btnH)
        self.likeBtn.frame = NSRect(x: self.removeBtn.frame.minX - 3.5 - btnW, y: btnY, width: btnW, height: btnH)
    }

    private func updateActionVisibility() {
        let show = (self.isHovered || self.isRowSelected) && (self.track != nil)
        self.likeBtn.isHidden = !(show && self.track?.supportsLike == true)
        self.removeBtn.isHidden = !show
        self.updateLikeIcon()
    }

    private func updateLikeIcon() {
        self.likeBtn.contentStyle = .icon(self.isLiked ? .heartFilled : .heart, size: 6.0)
        self.likeBtn.iconTintOverride = self.isLiked ? WenampTokens.textPrimary : WenampTokens.textSecondary
    }

    override func draw(_: NSRect) {
        guard let track = self.track else { return }
        let b = self.bounds
        let highlighted = self.isRowSelected || self.isHovered
        let px = WenampChrome.hairlineWidth(in: self)

        if highlighted {
            WenampTokens.surfaceSelected.setFill()
            b.fill()
        }

        WenampTokens.edgeDivider.withAlphaComponent(0.55).setFill()
        NSRect(x: b.minX, y: b.maxY - px, width: b.width, height: px).fill()

        let cols = LandscapeCatalogColumns.compute(width: b.width, y: 0, height: b.height)
        let metaColor = highlighted ? WenampTokens.textPrimary : WenampTokens.textSecondary
        let titleColor = self.isPlayingTrack ? WenampTokens.signalPhosphor : WenampTokens.textPrimary

        func drawText(_ text: String, in col: NSRect, font: NSFont, color: NSColor, alignment: NSTextAlignment = .left) {
            let attr = WenampTokens.attributed(text, font: font, color: color, alignment: alignment)
            let sz = attr.size()
            attr.draw(in: NSRect(x: col.minX, y: b.midY - sz.height / 2.0, width: col.width, height: sz.height))
        }

        drawText(String(format: "%02d", self.indexNumber), in: cols.indexRect, font: WenampTokens.monoFont(size: 6.0, weight: .regular), color: self.isPlayingTrack ? WenampTokens.signalPhosphor : metaColor)
        drawText(track.title, in: cols.titleRect, font: WenampTokens.uiFont(size: 7.8, weight: .semibold), color: titleColor)
        drawText(track.artist, in: cols.artistRect, font: WenampTokens.uiFont(size: 7.2, weight: .regular), color: metaColor)
        drawText(track.album, in: cols.albumRect, font: WenampTokens.uiFont(size: 7.2, weight: .regular), color: metaColor)

        let badgeW: CGFloat = 24.0
        let badgeH: CGFloat = 11.0
        let badgeRect = NSRect(x: cols.sourceRect.midX - badgeW / 2.0, y: b.midY - badgeH / 2.0, width: badgeW, height: badgeH)
        WenampChrome.drawSourceBadge(track.sourceBadge, in: badgeRect, view: self, isSelectedRow: highlighted)

        let timeStr = track.duration > 0 ? WenampTrack.formatCompactTime(track.duration) : "--:--"
        drawText(timeStr, in: cols.timeRect, font: WenampTokens.monoFont(size: 6.8, weight: .regular), color: metaColor, alignment: .right)
    }
}

/// Table view that tracks row hover cleanly at the table level (single tracking area),
/// eliminating row flicker during playback ticks, scrolling, and action-button hover.
@MainActor
class LandscapeHoverTableView: NSTableView {
    private(set) var hoveredRow: Int = -1
    var onHoveredRowChanged: ((_ oldRow: Int, _ newRow: Int) -> Void)?

    private var hoverTrackingArea: NSTrackingArea?

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let existing = self.hoverTrackingArea {
            self.removeTrackingArea(existing)
        }
        let area = NSTrackingArea(
            rect: .zero,
            options: [.mouseEnteredAndExited, .mouseMoved, .activeAlways, .inVisibleRect],
            owner: self,
            userInfo: nil
        )
        self.addTrackingArea(area)
        self.hoverTrackingArea = area
    }

    override func mouseEntered(with event: NSEvent) {
        super.mouseEntered(with: event)
        self.updateHoveredRow(from: event.locationInWindow)
    }

    override func mouseMoved(with event: NSEvent) {
        super.mouseMoved(with: event)
        self.updateHoveredRow(from: event.locationInWindow)
    }

    override func mouseExited(with event: NSEvent) {
        super.mouseExited(with: event)
        let local = self.convert(event.locationInWindow, from: nil)
        if !self.visibleRect.contains(local) {
            self.setHoveredRow(-1)
        }
    }

    override func scrollWheel(with event: NSEvent) {
        super.scrollWheel(with: event)
        self.refreshHoverFromCurrentMouse()
    }

    func refreshHoverFromCurrentMouse() {
        guard let window = self.window else {
            self.setHoveredRow(-1)
            return
        }
        self.updateHoveredRow(from: window.mouseLocationOutsideOfEventStream)
    }

    private func updateHoveredRow(from windowPoint: NSPoint) {
        let local = self.convert(windowPoint, from: nil)
        let next = self.visibleRect.contains(local) ? self.row(at: local) : -1
        self.setHoveredRow(next)
    }

    private func setHoveredRow(_ next: Int) {
        guard next != self.hoveredRow else { return }
        let old = self.hoveredRow
        self.hoveredRow = next
        self.onHoveredRowChanged?(old, next)
    }
}

@MainActor
final class LandscapeQueueTableView: LandscapeHoverTableView {
    var onDeletePressed: (() -> Void)?
    var onReturnPressed: (() -> Void)?

    override func keyDown(with event: NSEvent) {
        switch event.keyCode {
        case 51, 117:
            self.onDeletePressed?()
        case 36, 76:
            self.onReturnPressed?()
        default:
            super.keyDown(with: event)
        }
    }
}

// MARK: - Embedded Synced Lyrics View (inside Shared Catalog Well)

@MainActor
final class LandscapeLyricsPaneView: NSView, NSTableViewDataSource, NSTableViewDelegate {
    struct LyricLine: Equatable {
        let timestamp: String?
        let seconds: TimeInterval?
        let text: String
    }

    var songTitle: String = "No Track Playing"
    var artistName: String = ""
    var modeLabel: String = "TIME-SYNCED"
    var timingText: String = "00:00 / 00:00"

    private var lines: [LyricLine] = []
    private var activeIndex: Int?
    private var emptyMessage: String = ""

    var onSeekToSeconds: ((TimeInterval) -> Void)?

    let syncToggle = WenampHardwareButton(frame: .zero, style: .ledText("SYNC ON", fontSize: 5.2, ledOnRight: false), accessibilityLabel: "Auto-sync lyrics")
    let backButton = WenampHardwareButton(frame: .zero, style: .text("Back to Songs", fontSize: 5.5), accessibilityLabel: "Return to Songs")

    private let scrollView = NSScrollView()
    private let tableView = NSTableView()

    override var isFlipped: Bool { true }

    override init(frame: NSRect) {
        super.init(frame: frame)
        self.addSubview(self.syncToggle)
        self.addSubview(self.backButton)

        let col = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("landscapeLyric"))
        col.width = 560
        self.tableView.addTableColumn(col)
        self.tableView.headerView = nil
        self.tableView.rowHeight = 24.0
        self.tableView.intercellSpacing = .zero
        self.tableView.backgroundColor = .clear
        self.tableView.selectionHighlightStyle = .none
        self.tableView.dataSource = self
        self.tableView.delegate = self
        self.tableView.target = self
        self.tableView.action = #selector(self.handleRowClick)

        self.scrollView.documentView = self.tableView
        self.scrollView.drawsBackground = false
        self.scrollView.borderType = .noBorder
        self.scrollView.hasVerticalScroller = true
        self.scrollView.autohidesScrollers = true
        self.scrollView.scrollerStyle = .overlay
        self.addSubview(self.scrollView)
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func updateLines(_ newLines: [LyricLine], activeIndex: Int?, emptyMessage: String) {
        let changed = (newLines != self.lines) || (activeIndex != self.activeIndex) || (emptyMessage != self.emptyMessage)
        guard changed else { return }
        self.lines = newLines
        self.activeIndex = activeIndex
        self.emptyMessage = emptyMessage
        self.scrollView.isHidden = newLines.isEmpty
        self.tableView.reloadData()
        self.needsDisplay = true
    }

    func scrollLineToCenter(_ rowIndex: Int) {
        guard self.lines.indices.contains(rowIndex) else { return }
        let rowRect = self.tableView.rect(ofRow: rowIndex)
        let visibleH = self.scrollView.contentView.bounds.height
        let targetY = max(0, rowRect.midY - visibleH / 2.0)
        self.scrollView.contentView.scroll(to: NSPoint(x: 0, y: targetY))
        self.scrollView.reflectScrolledClipView(self.scrollView.contentView)
    }

    @objc private func handleRowClick() {
        let row = self.tableView.clickedRow
        guard self.lines.indices.contains(row), let sec = self.lines[row].seconds else { return }
        self.onSeekToSeconds?(sec)
    }

    override func layout() {
        super.layout()
        let w = self.bounds.width
        let h = self.bounds.height
        self.backButton.frame = NSRect(x: w - 62.0, y: 8.5, width: 54.0, height: 13.5)
        self.syncToggle.frame = NSRect(x: self.backButton.frame.minX - 42.0, y: 8.5, width: 38.0, height: 13.5)
        self.scrollView.frame = NSRect(x: 8.0, y: 34.0, width: max(60.0, w - 16.0), height: max(40.0, h - 50.0))
        if let col = self.tableView.tableColumns.first {
            col.width = self.scrollView.frame.width
        }
    }

    override func draw(_: NSRect) {
        let b = self.bounds
        let px = WenampChrome.hairlineWidth(in: self)

        // Header bar
        let headerRect = NSRect(x: 0, y: 0, width: b.width, height: 30.0)
        WenampTokens.surfaceControlWell.setFill()
        headerRect.fill()
        WenampTokens.edgeDivider.setFill()
        NSRect(x: 0, y: headerRect.maxY - px, width: b.width, height: px).fill()

        let titleMaxW = max(80.0, self.syncToggle.frame.minX - 16.0)
        WenampTokens.attributed(self.songTitle, font: WenampTokens.uiFont(size: 8.5, weight: .semibold), color: WenampTokens.textPrimary)
            .draw(in: NSRect(x: 10.0, y: 4.5, width: titleMaxW, height: 11.5))
        WenampTokens.attributed(self.artistName, font: WenampTokens.uiFont(size: 6.5, weight: .regular), color: WenampTokens.textSecondary)
            .draw(in: NSRect(x: 10.0, y: 16.5, width: titleMaxW, height: 9.5))

        if self.lines.isEmpty {
            WenampTokens.attributed(
                self.emptyMessage,
                font: WenampTokens.uiFont(size: 7.5, weight: .regular),
                color: WenampTokens.textSecondary,
                alignment: .center,
                lineBreakMode: .byWordWrapping
            ).draw(in: NSRect(x: 24.0, y: b.midY - 10.0, width: b.width - 48.0, height: 32.0))
        }

        // Footer bar
        let footerRect = NSRect(x: 0, y: b.height - 13.0, width: b.width, height: 13.0)
        WenampTokens.surfaceControlWell.setFill()
        footerRect.fill()
        WenampTokens.edgeDivider.setFill()
        NSRect(x: 0, y: footerRect.minY, width: b.width, height: px).fill()

        WenampTokens.attributed(self.modeLabel, font: WenampTokens.monoFont(size: 5.2, weight: .semibold), color: WenampTokens.textSecondary, tracking: 0.35)
            .draw(in: NSRect(x: 8.0, y: footerRect.minY + 3.0, width: 120.0, height: 8.0))
        WenampTokens.attributed(self.timingText, font: WenampTokens.monoFont(size: 5.8, weight: .semibold), color: WenampTokens.signalPhosphor, alignment: .right)
            .draw(in: NSRect(x: b.width - 110.0, y: footerRect.minY + 2.5, width: 102.0, height: 8.5))
    }

    func numberOfRows(in _: NSTableView) -> Int {
        self.lines.count
    }

    func tableView(_ tableView: NSTableView, viewFor _: NSTableColumn?, row: Int) -> NSView? {
        guard self.lines.indices.contains(row) else { return nil }
        let line = self.lines[row]
        let cell = LandscapeLyricRowCell(frame: NSRect(x: 0, y: 0, width: tableView.bounds.width, height: 24))
        cell.timestamp = line.timestamp
        cell.lyricText = line.text
        cell.isActiveLine = (row == self.activeIndex)
        return cell
    }
}

@MainActor
private final class LandscapeLyricRowCell: NSView {
    var timestamp: String?
    var lyricText: String = ""
    var isActiveLine: Bool = false

    override var isFlipped: Bool { true }

    override func draw(_: NSRect) {
        let b = self.bounds
        if self.isActiveLine {
            WenampTokens.surfaceControlWell.setFill()
            NSBezierPath(roundedRect: b.insetBy(dx: 0, dy: 1.5), xRadius: 1.5, yRadius: 1.5).fill()
        }

        if let ts = self.timestamp {
            WenampTokens.attributed(
                ts,
                font: WenampTokens.monoFont(size: 6.0, weight: .regular),
                color: self.isActiveLine ? WenampTokens.signalPhosphor : WenampTokens.textSecondary
            ).draw(in: NSRect(x: 6.0, y: 7.5, width: 28.0, height: 9.0))
        }

        let textX: CGFloat = (self.timestamp != nil) ? 38.0 : 8.0
        let font = WenampTokens.uiFont(size: self.isActiveLine ? 9.0 : 7.8, weight: self.isActiveLine ? .semibold : .regular)
        let color = self.isActiveLine ? WenampTokens.signalPhosphor : WenampTokens.textSecondary
        WenampTokens.attributed(self.lyricText, font: font, color: color)
            .draw(in: NSRect(x: textX, y: self.isActiveLine ? 5.5 : 6.5, width: b.width - textX - 8.0, height: 14.0))
    }
}

// MARK: - Live Search Suggestions Dropdown

@MainActor
private final class LandscapeSearchSuggestionsView: NSView {
    var suggestions: [String] = [] {
        didSet {
            self.selectedIndex = -1
            self.needsDisplay = true
        }
    }

    var onSelectSuggestion: ((String) -> Void)?

    private var selectedIndex: Int = -1
    private var tracking: NSTrackingArea?

    var selectedSuggestion: String? {
        self.suggestions.indices.contains(self.selectedIndex) ? self.suggestions[self.selectedIndex] : nil
    }

    override var isFlipped: Bool { true }

    func moveSelection(delta: Int) {
        guard !self.suggestions.isEmpty else { return }
        if self.selectedIndex < 0 {
            self.selectedIndex = delta > 0 ? 0 : (self.suggestions.count - 1)
        } else {
            self.selectedIndex = (self.selectedIndex + delta + self.suggestions.count) % self.suggestions.count
        }
        self.needsDisplay = true
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let tracking { self.removeTrackingArea(tracking) }
        let area = NSTrackingArea(rect: self.bounds, options: [.mouseEnteredAndExited, .mouseMoved, .activeAlways, .inVisibleRect], owner: self)
        self.addTrackingArea(area)
        self.tracking = area
    }

    override func mouseMoved(with event: NSEvent) {
        let local = self.convert(event.locationInWindow, from: nil)
        let idx = Int(((local.y - 2.0) / 17.0).rounded(.down))
        let next = self.suggestions.indices.contains(idx) ? idx : -1
        if next != self.selectedIndex {
            self.selectedIndex = next
            self.needsDisplay = true
        }
    }

    override func mouseExited(with _: NSEvent) {
        if self.selectedIndex != -1 {
            self.selectedIndex = -1
            self.needsDisplay = true
        }
    }

    override func mouseDown(with event: NSEvent) {
        let local = self.convert(event.locationInWindow, from: nil)
        let idx = Int(((local.y - 2.0) / 17.0).rounded(.down))
        guard self.suggestions.indices.contains(idx) else { return }
        self.onSelectSuggestion?(self.suggestions[idx])
    }

    override func draw(_: NSRect) {
        let b = self.bounds
        WenampChrome.drawRaisedBox(in: b, view: self, fill: WenampTokens.surfaceControlWell)
        let px = WenampChrome.hairlineWidth(in: self)

        for (i, text) in self.suggestions.enumerated() {
            let rowRect = NSRect(x: 1.0, y: 2.0 + CGFloat(i) * 17.0, width: b.width - 2.0, height: 17.0)
            let isSelected = (i == self.selectedIndex)
            if isSelected {
                WenampTokens.surfaceSelected.setFill()
                rowRect.fill()
            }
            if i < self.suggestions.count - 1 {
                WenampTokens.edgeDivider.withAlphaComponent(0.5).setFill()
                NSRect(x: 4.0, y: rowRect.maxY - px, width: b.width - 8.0, height: px).fill()
            }
            WenampIcon.search.draw(
                in: NSRect(x: 7.0, y: rowRect.midY - 3.0, width: 6.0, height: 6.0),
                color: isSelected ? WenampTokens.textPrimary : WenampTokens.textSecondary
            )
            WenampTokens.attributed(
                text,
                font: WenampTokens.uiFont(size: 7.0, weight: isSelected ? .semibold : .regular),
                color: isSelected ? WenampTokens.textPrimary : WenampTokens.textSecondary
            ).draw(in: NSRect(x: 18.0, y: rowRect.midY - 4.8, width: b.width - 24.0, height: 10.0))
        }
    }
}
