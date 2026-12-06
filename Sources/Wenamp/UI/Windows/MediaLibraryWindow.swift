import AppKit
import Foundation
import LocalAudioEngine
import WinampSkinEngine

/// 480×290 Media Library window (`Alt+L`) matching `docs/design/previews/02-media-library.png`
/// and `docs/design/tokens.json`. Connects live to YouTube Music (`YTMusicClient`),
/// Google Auth (`AuthService` + `AccountService`), and Local Music (`LocalAudioEngine`).
@MainActor
final class MediaLibraryPanelController: NSObject {
    typealias NavSection = MediaLibraryNavSection
    typealias SearchFilter = MediaLibrarySearchFilter
    typealias QuickPickItem = MediaLibraryQuickPickItem
    typealias CatalogRow = MediaLibraryCatalogRow
    typealias ContentLoadState = MediaLibraryContentLoadState

    private let coordinator: WenampPlaybackCoordinator
    private var loginWindowController: WenampLoginWindowController?

    let fullContentView = MediaLibraryFullView(frame: NSRect(origin: .zero, size: WenampTokens.mediaLibraryDefaultSize))

    private(set) var activeSection: NavSection = .home
    private(set) var activeFilter: SearchFilter = .songs
    private(set) var loadState: ContentLoadState = .idle
    private var quickPicks: [QuickPickItem] = []
    private var catalogRows: [CatalogRow] = []
    private var fetchTask: Task<Void, Never>?
    private var hasLoadedInitialHome = false

    var onToggleLyrics: (() -> Void)?
    var onMinimizeRequested: (() -> Void)?
    var onCloseRequested: (() -> Void)?
    var onOpenLocalFiles: (() -> Void)?
    var onDragBegan: ((_ screenPoint: NSPoint) -> Void)?
    var onDragMoved: ((_ screenPoint: NSPoint) -> Void)?
    var onDragEnded: (() -> Void)?

    init(coordinator: WenampPlaybackCoordinator) {
        self.coordinator = coordinator
        super.init()
        self.wireViews()
        self.refreshChromeState()
    }

    func setWindowActive(_ active: Bool) {
        self.fullContentView.titleBar.isWindowActive = active
    }

    func loadInitialContentIfNeeded() {
        guard !self.hasLoadedInitialHome else { return }
        self.hasLoadedInitialHome = true
        self.selectSection(.home)
    }

    func focusSearch(withQuery query: String? = nil) {
        if let query, !query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            self.fullContentView.searchField.stringValue = query
            self.activeSection = .search
            self.fullContentView.activeSection = .search
            self.performSearch(query: query)
        }
        self.fullContentView.window?.makeKeyAndOrderFront(nil)
        self.fullContentView.window?.makeFirstResponder(self.fullContentView.searchField)
    }

    func refreshChromeState() {
        let auth = self.coordinator.authService.state
        let accountName = self.coordinator.accountService.currentAccount?.name
        switch auth {
        case .loggedIn:
            self.fullContentView.accountSubtitle = accountName ?? "Account: Connected"
            self.fullContentView.isAccountConnected = true
        case .loggingIn:
            self.fullContentView.accountSubtitle = "Signing in..."
            self.fullContentView.isAccountConnected = false
        case .initializing:
            self.fullContentView.accountSubtitle = "Checking session..."
            self.fullContentView.isAccountConnected = false
        case .loggedOut:
            self.fullContentView.accountSubtitle = "Sign in to connect"
            self.fullContentView.isAccountConnected = false
        }
        self.fullContentView.activeVideoId = self.coordinator.currentTrack?.song?.videoId
        self.fullContentView.activeLocalPath = self.coordinator.currentTrack?.localTrack?.url.path
        self.fullContentView.tableView.reloadData()
        self.fullContentView.needsDisplay = true
    }

    func selectSection(_ section: NavSection) {
        self.activeSection = section
        self.fullContentView.activeSection = section
        self.fetchTask?.cancel()

        switch section {
        case .home:
            self.loadHome()
        case .explore:
            self.loadExplore()
        case .search:
            let q = self.fullContentView.searchField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
            if !q.isEmpty {
                self.performSearch(query: q)
            } else {
                self.loadState = .loaded
                self.fullContentView.update(
                    quickPicks: self.quickPicks,
                    rows: self.catalogRows,
                    sectionHeading: "Search YouTube Music",
                    state: .loaded,
                    emptyHint: "Type a song, artist, or album above and press Return."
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

    // MARK: - Live Data Fetchers

    private func loadHome() {
        self.setLoading("Loading Quick Picks & Home...")
        self.fetchTask = Task { @MainActor [weak self] in
            guard let self else { return }
            do {
                let home = try await self.coordinator.ytMusicClient.getHome(forceRefresh: false)
                guard !Task.isCancelled else { return }
                self.applyHomeResponse(home, heading: "Quick Picks")
            } catch {
                guard !Task.isCancelled else { return }
                self.setError("Could not load YouTube Music Home: \(error.localizedDescription)")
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
                self.applyHomeResponse(explore, heading: "Explore")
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
                self.applyHomeResponse(history, heading: "Recently Played")
            } catch {
                guard !Task.isCancelled else { return }
                self.setError("Sign in to Google to view listening history.")
            }
        }
    }

    private func loadLikedSongs() {
        guard self.coordinator.authService.state.isLoggedIn else {
            self.quickPicks = []
            self.catalogRows = []
            self.fullContentView.update(
                quickPicks: [],
                rows: [],
                sectionHeading: "Liked Songs",
                state: .loaded,
                emptyHint: "Sign in to Google Account (bottom-left) to load your Liked Songs."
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
                    CatalogRow(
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
                self.fullContentView.update(
                    quickPicks: self.quickPicks,
                    rows: rows,
                    sectionHeading: "Liked Songs",
                    state: .loaded,
                    emptyHint: "No liked songs found."
                )
            } catch {
                guard !Task.isCancelled else { return }
                self.setError("Failed to load Liked Songs: \(error.localizedDescription)")
            }
        }
    }

    private func loadLibraryPlaylists() {
        guard self.coordinator.authService.state.isLoggedIn else {
            self.fullContentView.update(
                quickPicks: [],
                rows: [],
                sectionHeading: "Your Playlists",
                state: .loaded,
                emptyHint: "Sign in to Google Account to view your saved playlists."
            )
            return
        }
        self.setLoading("Loading Playlists...")
        self.fetchTask = Task { @MainActor [weak self] in
            guard let self else { return }
            do {
                let playlists = try await self.coordinator.ytMusicClient.getLibraryPlaylists()
                guard !Task.isCancelled else { return }
                let picks = playlists.prefix(6).map { pl in
                    QuickPickItem(
                        id: pl.id,
                        title: pl.title,
                        subtitle: pl.author?.name ?? "Playlist",
                        thumbnailURL: pl.thumbnailURL,
                        song: nil,
                        playlistId: pl.id,
                        albumId: nil
                    )
                }
                let rows = playlists.map { pl in
                    CatalogRow(
                        title: pl.title,
                        artist: pl.author?.name ?? "YouTube Music",
                        album: pl.trackCount.map { "\($0) tracks" } ?? "Playlist",
                        sourceBadge: "YTM",
                        duration: 0,
                        song: nil,
                        localTrack: nil,
                        isVideo: false,
                        playlistId: pl.id,
                        albumId: nil
                    )
                }
                self.quickPicks = picks
                self.catalogRows = rows
                self.loadState = .loaded
                self.fullContentView.update(
                    quickPicks: picks,
                    rows: rows,
                    sectionHeading: "Your Playlists",
                    state: .loaded,
                    emptyHint: "No saved playlists yet."
                )
            } catch {
                guard !Task.isCancelled else { return }
                self.setError("Failed to load playlists: \(error.localizedDescription)")
            }
        }
    }

    private func loadLibraryAlbums() {
        guard self.coordinator.authService.state.isLoggedIn else {
            self.fullContentView.update(
                quickPicks: [],
                rows: [],
                sectionHeading: "Saved Albums",
                state: .loaded,
                emptyHint: "Sign in to Google Account to view your saved albums."
            )
            return
        }
        self.setLoading("Loading Library Albums...")
        self.fetchTask = Task { @MainActor [weak self] in
            guard let self else { return }
            do {
                let content = try await self.coordinator.ytMusicClient.getLibraryContent()
                guard !Task.isCancelled else { return }
                let picks = content.playlists.prefix(6).map { pl in
                    QuickPickItem(
                        id: pl.id,
                        title: pl.title,
                        subtitle: pl.author?.name ?? "Album",
                        thumbnailURL: pl.thumbnailURL,
                        song: nil,
                        playlistId: pl.id,
                        albumId: nil
                    )
                }
                let rows = content.playlists.map { pl in
                    CatalogRow(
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
                self.quickPicks = picks
                self.catalogRows = rows
                self.loadState = .loaded
                self.fullContentView.update(
                    quickPicks: picks,
                    rows: rows,
                    sectionHeading: "Saved Albums & Collections",
                    state: .loaded,
                    emptyHint: "No saved albums found."
                )
            } catch {
                guard !Task.isCancelled else { return }
                self.setError("Failed to load library: \(error.localizedDescription)")
            }
        }
    }

    private func loadLibraryArtists() {
        guard self.coordinator.authService.state.isLoggedIn else {
            self.fullContentView.update(
                quickPicks: [],
                rows: [],
                sectionHeading: "Subscribed Artists",
                state: .loaded,
                emptyHint: "Sign in to Google Account to view subscribed artists."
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
                    CatalogRow(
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
                self.fullContentView.update(
                    quickPicks: self.quickPicks,
                    rows: rows,
                    sectionHeading: "Subscribed Artists",
                    state: .loaded,
                    emptyHint: "No subscribed artists yet."
                )
            } catch {
                guard !Task.isCancelled else { return }
                self.setError("Failed to load artists: \(error.localizedDescription)")
            }
        }
    }

    private func loadLocalMusic() {
        let localTracks = self.coordinator.localLibraryTracks
        let rows = localTracks.map { local in
            CatalogRow(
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
        self.catalogRows = rows
        self.loadState = .loaded
        self.fullContentView.update(
            quickPicks: [],
            rows: rows,
            sectionHeading: "Local Music",
            state: .loaded,
            emptyHint: "Drop MP3, FLAC, WAV, or .cue files onto any Wenamp window or press Eject to import."
        )
    }

    func performSearch(query: String) {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }

        if self.activeSection == .localMusic {
            let filtered = self.coordinator.localLibraryTracks.filter {
                $0.title.localizedCaseInsensitiveContains(trimmed)
                    || $0.artist.localizedCaseInsensitiveContains(trimmed)
                    || $0.album.localizedCaseInsensitiveContains(trimmed)
            }
            let rows = filtered.map { local in
                CatalogRow(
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
            self.catalogRows = rows
            self.fullContentView.update(
                quickPicks: [],
                rows: rows,
                sectionHeading: "Local Search: \"\(trimmed)\"",
                state: .loaded,
                emptyHint: "No matching local audio files."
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

                var rows: [CatalogRow] = []
                var picks: [QuickPickItem] = []

                for item in response.items {
                    switch item {
                    case let .song(song):
                        rows.append(CatalogRow(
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
                        if picks.count < 6 {
                            picks.append(QuickPickItem(
                                id: song.id,
                                title: song.title,
                                subtitle: song.artistsDisplay,
                                thumbnailURL: song.thumbnailURL,
                                song: song,
                                playlistId: nil,
                                albumId: nil
                            ))
                        }
                    case let .video(video):
                        rows.append(CatalogRow(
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
                        if picks.count < 6 {
                            picks.append(QuickPickItem(
                                id: video.id,
                                title: video.title,
                                subtitle: video.artistsDisplay,
                                thumbnailURL: video.thumbnailURL,
                                song: video,
                                playlistId: nil,
                                albumId: nil
                            ))
                        }
                    case let .album(album), let .audiobook(album):
                        rows.append(CatalogRow(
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
                        if picks.count < 6 {
                            picks.append(QuickPickItem(
                                id: album.id,
                                title: album.title,
                                subtitle: album.artistsDisplay,
                                thumbnailURL: album.thumbnailURL,
                                song: nil,
                                playlistId: album.id,
                                albumId: album.id
                            ))
                        }
                    case let .playlist(pl):
                        rows.append(CatalogRow(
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
                        if picks.count < 6 {
                            picks.append(QuickPickItem(
                                id: pl.id,
                                title: pl.title,
                                subtitle: pl.author?.name ?? "Playlist",
                                thumbnailURL: pl.thumbnailURL,
                                song: nil,
                                playlistId: pl.id,
                                albumId: nil
                            ))
                        }
                    case let .artist(artist), let .profile(artist):
                        rows.append(CatalogRow(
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
                    default:
                        break
                    }
                }

                // Append matching local tracks when filtering Songs for unified mixed discovery.
                if filter == .songs {
                    let matchingLocal = self.coordinator.localLibraryTracks.filter {
                        $0.title.localizedCaseInsensitiveContains(trimmed)
                            || $0.artist.localizedCaseInsensitiveContains(trimmed)
                    }
                    for local in matchingLocal {
                        rows.append(CatalogRow(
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
                        ))
                    }
                }

                self.quickPicks = picks
                self.catalogRows = rows
                self.loadState = .loaded
                self.fullContentView.update(
                    quickPicks: picks,
                    rows: rows,
                    sectionHeading: "Results for \"\(trimmed)\"",
                    state: .loaded,
                    emptyHint: "No results found for \"\(trimmed)\"."
                )
            } catch {
                guard !Task.isCancelled else { return }
                self.setError("Search failed: \(error.localizedDescription)")
            }
        }
    }

    private func applyHomeResponse(_ response: HomeResponse, heading: String) {
        var picks: [QuickPickItem] = []
        var rows: [CatalogRow] = []

        for section in response.sections {
            for item in section.items {
                switch item {
                case let .song(song):
                    rows.append(CatalogRow(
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
                    if picks.count < 6 {
                        picks.append(QuickPickItem(
                            id: item.id,
                            title: song.title,
                            subtitle: song.artistsDisplay,
                            thumbnailURL: song.thumbnailURL,
                            song: song,
                            playlistId: nil,
                            albumId: nil
                        ))
                    }
                case let .album(album):
                    if picks.count < 6 {
                        picks.append(QuickPickItem(
                            id: item.id,
                            title: album.title,
                            subtitle: album.artistsDisplay,
                            thumbnailURL: album.thumbnailURL,
                            song: nil,
                            playlistId: album.id,
                            albumId: album.id
                        ))
                    }
                case let .playlist(pl):
                    if picks.count < 6 {
                        picks.append(QuickPickItem(
                            id: item.id,
                            title: pl.title,
                            subtitle: pl.author?.name ?? "Playlist",
                            thumbnailURL: pl.thumbnailURL,
                            song: nil,
                            playlistId: pl.id,
                            albumId: nil
                        ))
                    }
                case .artist:
                    break
                }
            }
        }

        // Mix local library tracks after streaming tracks if available.
        for local in self.coordinator.localLibraryTracks.prefix(6) {
            rows.append(CatalogRow(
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
            ))
        }

        self.quickPicks = picks
        self.catalogRows = rows
        self.loadState = .loaded
        self.fullContentView.update(
            quickPicks: picks,
            rows: rows,
            sectionHeading: heading,
            state: .loaded,
            emptyHint: "No items returned from YouTube Music."
        )
    }

    private func openPlaylistOrAlbum(id: String, title: String) {
        self.setLoading("Loading \"\(title)\"...")
        self.fetchTask = Task { @MainActor [weak self] in
            guard let self else { return }
            do {
                let tracks = try await self.coordinator.ytMusicClient.getPlaylistAllTracks(playlistId: id)
                guard !Task.isCancelled else { return }
                let rows = tracks.map { song in
                    CatalogRow(
                        title: song.title,
                        artist: song.artistsDisplay,
                        album: song.album?.title ?? title,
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
                self.fullContentView.update(
                    quickPicks: self.quickPicks,
                    rows: rows,
                    sectionHeading: title,
                    state: .loaded,
                    emptyHint: "This playlist has no playable tracks."
                )
            } catch {
                guard !Task.isCancelled else { return }
                self.setError("Could not open \"\(title)\": \(error.localizedDescription)")
            }
        }
    }

    private func setLoading(_ message: String) {
        self.loadState = .loading(message)
        self.fullContentView.update(
            quickPicks: self.quickPicks,
            rows: self.catalogRows,
            sectionHeading: message,
            state: .loading(message),
            emptyHint: ""
        )
    }

    private func setError(_ message: String) {
        self.loadState = .error(message)
        self.fullContentView.update(
            quickPicks: self.quickPicks,
            rows: [],
            sectionHeading: self.activeSection.rawValue,
            state: .error(message),
            emptyHint: message
        )
    }

    // MARK: - Wiring

    private func wireViews() {
        let v = self.fullContentView
        v.titleBar.onMinimize = { [weak self] in self?.onMinimizeRequested?() }
        v.titleBar.onToggleShade = { [weak self] in self?.onCloseRequested?() }
        v.titleBar.onClose = { [weak self] in self?.onCloseRequested?() }
        v.titleBar.onDragBegan = { [weak self] pt in self?.onDragBegan?(pt) }
        v.titleBar.onDragMoved = { [weak self] pt in self?.onDragMoved?(pt) }
        v.titleBar.onDragEnded = { [weak self] in self?.onDragEnded?() }
        v.onToggleLyrics = { [weak self] in self?.onToggleLyrics?() }

        v.onSelectSection = { [weak self] section in
            self?.selectSection(section)
        }
        v.onSelectFilter = { [weak self] filter in
            guard let self else { return }
            self.activeFilter = filter
            let q = self.fullContentView.searchField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
            if !q.isEmpty {
                self.performSearch(query: q)
            }
        }
        v.onSubmitSearch = { [weak self] query in
            self?.activeSection = .search
            self?.fullContentView.activeSection = .search
            self?.performSearch(query: query)
        }
        v.onRetry = { [weak self] in
            guard let self else { return }
            if self.activeSection == .search {
                self.performSearch(query: self.fullContentView.searchField.stringValue)
            } else {
                self.selectSection(self.activeSection)
            }
        }
        v.onClickQuickPick = { [weak self] pick in
            guard let self else { return }
            if let song = pick.song {
                self.coordinator.playSong(song)
            } else if let plId = pick.playlistId {
                self.openPlaylistOrAlbum(id: plId, title: pick.title)
            }
        }
        v.onActivateRow = { [weak self] rowIndex in
            guard let self, self.catalogRows.indices.contains(rowIndex) else { return }
            let row = self.catalogRows[rowIndex]
            if let song = row.song {
                // Play selected song and queue visible songs around it so Next/Prev work seamlessly.
                let allSongs = self.catalogRows.compactMap(\.song)
                if let songPos = allSongs.firstIndex(where: { $0.videoId == song.videoId }) {
                    self.coordinator.playSongs(allSongs, startingAt: songPos)
                } else {
                    self.coordinator.playSong(song, isVideo: row.isVideo)
                }
            } else if let local = row.localTrack {
                self.coordinator.playLocalTrack(local)
            } else if let plId = row.playlistId {
                self.openPlaylistOrAlbum(id: plId, title: row.title)
            }
        }
        v.onQueueRow = { [weak self] rowIndex in
            guard let self, self.catalogRows.indices.contains(rowIndex) else { return }
            let row = self.catalogRows[rowIndex]
            if let song = row.song {
                self.coordinator.appendSongs([song])
            } else if let local = row.localTrack {
                self.coordinator.enqueueLocalURLs([local.url], autoPlay: false)
            }
        }
        v.onLikeRow = { [weak self] rowIndex in
            guard let self, self.catalogRows.indices.contains(rowIndex),
                  let song = self.catalogRows[rowIndex].song
            else { return }
            self.coordinator.toggleLike(song: song)
            self.refreshChromeState()
        }
        v.onAccountFooterClicked = { [weak self] in
            self?.handleAccountAction()
        }
    }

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
            let anchor = self.fullContentView.accountFooterButton
            menu.popUp(positioning: nil, at: NSPoint(x: 0, y: 0), in: anchor)
            return
        }

        let controller = WenampLoginWindowController(
            authService: self.coordinator.authService,
            accountService: self.coordinator.accountService,
            webKitManager: self.coordinator.webKitManager
        ) { [weak self] in
            self?.coordinator.ensureWebViewHostAttached?()
            self?.refreshChromeState()
            self?.selectSection(self?.activeSection ?? .home)
        }
        self.loginWindowController = controller
        controller.present()
    }

    @objc private func signOutAction() {
        Task { @MainActor in
            _ = await self.coordinator.authService.signOut()
            self.coordinator.playerService.clearPlaybackForSignOut()
            self.coordinator.ensureWebViewHostAttached?()
            self.refreshChromeState()
        }
    }
}

// MARK: - Media Library Full Surface (480×290)

enum MediaLibraryNavSection: String, CaseIterable {
    case home = "Home"
    case explore = "Explore"
    case search = "Search"
    case likedSongs = "Liked Songs"
    case playlists = "Playlists"
    case albums = "Albums"
    case artists = "Artists"
    case history = "History"
    case localMusic = "Local Music"

    static var browseItems: [MediaLibraryNavSection] { [.home, .explore, .search] }
    static var libraryItems: [MediaLibraryNavSection] { [.likedSongs, .playlists, .albums, .artists, .history, .localMusic] }
}

enum MediaLibrarySearchFilter: String, CaseIterable {
    case songs = "Songs"
    case albums = "Albums"
    case artists = "Artists"
    case playlists = "Playlists"
    case videos = "Videos"
    case podcasts = "Podcasts"
}

struct MediaLibraryQuickPickItem {
    let id: String
    let title: String
    let subtitle: String
    let thumbnailURL: URL?
    let song: Song?
    let playlistId: String?
    let albumId: String?
}

struct MediaLibraryCatalogRow {
    let title: String
    let artist: String
    let album: String
    let sourceBadge: String
    let duration: TimeInterval
    let song: Song?
    let localTrack: LocalTrack?
    let isVideo: Bool
    let playlistId: String?
    let albumId: String?
    var podcastShowId: String? = nil
    var canDeletePlaylist: Bool = false

    var playbackVideoId: String? { self.song?.videoId }
}

enum MediaLibraryContentLoadState {
    case idle
    case loading(String)
    case loaded
    case error(String)
}

@MainActor
final class MediaLibraryFullView: NSView, NSTableViewDataSource, NSTableViewDelegate, NSTextFieldDelegate {
    var activeSection: MediaLibraryNavSection = .home {
        didSet { self.updateNavSelection() }
    }

    var activeFilter: MediaLibrarySearchFilter = .songs {
        didSet { self.updateFilterButtons() }
    }

    var accountSubtitle: String = "Sign in to connect"
    var isAccountConnected: Bool = false
    var activeVideoId: String?
    var activeLocalPath: String?

    private var quickPicks: [MediaLibraryQuickPickItem] = []
    private var rows: [MediaLibraryCatalogRow] = []
    private var sectionHeading: String = "Quick Picks"
    private var loadState: MediaLibraryContentLoadState = .idle
    private var emptyHint: String = ""
    private var hoveredRowIndex: Int = -1

    var onSelectSection: ((MediaLibraryNavSection) -> Void)?
    var onSelectFilter: ((MediaLibrarySearchFilter) -> Void)?
    var onSubmitSearch: ((String) -> Void)?
    var onRetry: (() -> Void)?
    var onClickQuickPick: ((MediaLibraryQuickPickItem) -> Void)?
    var onActivateRow: ((Int) -> Void)?
    var onQueueRow: ((Int) -> Void)?
    var onLikeRow: ((Int) -> Void)?
    var onAccountFooterClicked: (() -> Void)?
    var onToggleLyrics: (() -> Void)?

    let titleBar = WenampTitleBarView(
        frame: NSRect(x: 0.5, y: 0.5, width: 479, height: 16),
        title: "MEDIA LIBRARY",
        leftDecoration: .legend("ALT+L")
    )

    let searchField = NSTextField()
    let accountFooterButton = WenampHardwareButton(
        frame: NSRect(x: 5, y: 257, width: 85.5, height: 27.5),
        style: .text("", fontSize: 5.5),
        accessibilityLabel: "Google Account"
    )
    let retryButton = WenampHardwareButton(
        frame: NSRect(x: 245, y: 215, width: 84, height: 15),
        style: .text("Retry", fontSize: 6.0),
        accessibilityLabel: "Retry loading"
    )

    private var navButtons: [MediaLibraryNavSection: LibraryNavButton] = [:]
    private var filterButtons: [MediaLibrarySearchFilter: WenampHardwareButton] = [:]
    private let lyricsQuickToggle = WenampHardwareButton(
        frame: NSRect(x: 5, y: 235, width: 85.5, height: 15),
        style: .ledText("SYNCED LYRICS", fontSize: 5.0, ledOnRight: false),
        accessibilityLabel: "Toggle Synced Lyrics panel (Alt+Y)"
    )
    private var quickPickTiles: [QuickPickTileView] = []

    let scrollView = NSScrollView()
    let tableView = NSTableView()

    override var isFlipped: Bool { true }

    override init(frame: NSRect) {
        super.init(frame: frame)
        self.addSubview(self.titleBar)

        // Left navigation rail buttons (exact rects from tokens.json)
        let browseYs: [CGFloat] = [40.5, 56, 71.5]
        for (i, sec) in MediaLibraryNavSection.browseItems.enumerated() {
            let btn = LibraryNavButton(frame: NSRect(x: 5, y: browseYs[i], width: 85.5, height: 15.5), title: sec.rawValue)
            btn.onClick = { [weak self] in self?.onSelectSection?(sec) }
            self.navButtons[sec] = btn
            self.addSubview(btn)
        }

        let libraryYs: [CGFloat] = [111.5, 127, 142.5, 158, 173.5, 189]
        for (i, sec) in MediaLibraryNavSection.libraryItems.enumerated() {
            let btn = LibraryNavButton(frame: NSRect(x: 5, y: libraryYs[i], width: 85.5, height: 15.5), title: sec.rawValue)
            btn.onClick = { [weak self] in self?.onSelectSection?(sec) }
            self.navButtons[sec] = btn
            self.addSubview(btn)
        }

        self.lyricsQuickToggle.actionHandler = { [weak self] in self?.onToggleLyrics?() }
        self.addSubview(self.lyricsQuickToggle)

        // Google Account footer overlay trigger
        self.accountFooterButton.alphaValue = 0.01
        self.accountFooterButton.actionHandler = { [weak self] in self?.onAccountFooterClicked?() }
        self.addSubview(self.accountFooterButton)

        // Search input field inside search well (101.5, 22.5, 372, 17)
        self.searchField.frame = NSRect(x: 114, y: 25.0, width: 332, height: 12.5)
        self.searchField.isBordered = false
        self.searchField.drawsBackground = false
        self.searchField.focusRingType = .none
        self.searchField.font = WenampTokens.uiFont(size: 7.0, weight: .regular)
        self.searchField.textColor = WenampTokens.textPrimary
        self.searchField.placeholderAttributedString = WenampTokens.attributed(
            "Search YouTube Music or local library...",
            font: WenampTokens.uiFont(size: 7.0, weight: .regular),
            color: WenampTokens.textSecondary
        )
        self.searchField.delegate = self
        self.searchField.target = self
        self.searchField.action = #selector(self.handleSearchSubmit)
        self.addSubview(self.searchField)

        // Filter tab buttons (exact x/widths from tokens.json)
        let filterSpecs: [(MediaLibrarySearchFilter, CGFloat, CGFloat)] = [
            (.songs, 101.5, 36),
            (.albums, 137.5, 39),
            (.artists, 176.5, 37),
            (.playlists, 213.5, 42.5),
            (.videos, 256, 37.5),
        ]
        for (filter, x, w) in filterSpecs {
            let btn = WenampHardwareButton(
                frame: NSRect(x: x, y: 43, width: w, height: 13),
                style: .text(filter.rawValue, fontSize: 6.2, tracking: 0),
                accessibilityLabel: "Filter by \(filter.rawValue)"
            )
            btn.actionHandler = { [weak self] in
                self?.activeFilter = filter
                self?.onSelectFilter?(filter)
            }
            self.filterButtons[filter] = btn
            self.addSubview(btn)
        }

        // 6 Quick Pick cover tiles (exact x positions from tokens.json)
        let tileXs: [CGFloat] = [101.5, 164, 227, 289.5, 352, 415]
        for i in 0 ..< 6 {
            let tile = QuickPickTileView(frame: NSRect(x: tileXs[i], y: 73, width: 58, height: 63), seedIndex: i)
            tile.isHidden = true
            self.quickPickTiles.append(tile)
            self.addSubview(tile)
        }

        // Catalog table inside (101.5, 140, 372, 143.5)
        let col = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("catalog"))
        col.width = 371
        self.tableView.addTableColumn(col)
        self.tableView.headerView = nil
        self.tableView.rowHeight = 15.5
        self.tableView.intercellSpacing = .zero
        self.tableView.backgroundColor = .clear
        self.tableView.selectionHighlightStyle = .none
        self.tableView.dataSource = self
        self.tableView.delegate = self
        self.tableView.target = self
        self.tableView.doubleAction = #selector(self.handleRowDoubleClick)

        self.scrollView.frame = NSRect(x: 102, y: 153, width: 371, height: 118.5)
        self.scrollView.documentView = self.tableView
        self.scrollView.drawsBackground = false
        self.scrollView.borderType = .noBorder
        self.scrollView.hasVerticalScroller = true
        self.scrollView.autohidesScrollers = true
        self.scrollView.scrollerStyle = .overlay
        self.addSubview(self.scrollView)

        self.retryButton.isHidden = true
        self.retryButton.actionHandler = { [weak self] in self?.onRetry?() }
        self.addSubview(self.retryButton)

        self.updateNavSelection()
        self.updateFilterButtons()
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func setLyricsOpen(_ open: Bool) {
        self.lyricsQuickToggle.isLit = open
    }

    func update(
        quickPicks: [MediaLibraryQuickPickItem],
        rows: [MediaLibraryCatalogRow],
        sectionHeading: String,
        state: MediaLibraryContentLoadState,
        emptyHint: String
    ) {
        self.quickPicks = quickPicks
        self.rows = rows
        self.sectionHeading = sectionHeading
        self.loadState = state
        self.emptyHint = emptyHint

        for (i, tile) in self.quickPickTiles.enumerated() {
            if i < quickPicks.count {
                let item = quickPicks[i]
                tile.configure(title: item.title, subtitle: item.subtitle, thumbnailURL: item.thumbnailURL)
                tile.onClick = { [weak self] in self?.onClickQuickPick?(item) }
                tile.isHidden = false
            } else {
                tile.isHidden = true
            }
        }

        let hasRows = !rows.isEmpty
        self.scrollView.isHidden = !hasRows
        if case .error = state {
            self.retryButton.isHidden = false
        } else {
            self.retryButton.isHidden = true
        }
        self.tableView.reloadData()
        self.needsDisplay = true
    }

    private func updateNavSelection() {
        for (sec, btn) in self.navButtons {
            btn.isSelectedItem = (sec == self.activeSection)
        }
    }

    private func updateFilterButtons() {
        for (f, btn) in self.filterButtons {
            btn.isLit = (f == self.activeFilter)
            btn.isChecked = (f == self.activeFilter)
        }
    }

    @objc private func handleSearchSubmit() {
        self.onSubmitSearch?(self.searchField.stringValue)
    }

    @objc private func handleRowDoubleClick() {
        let row = self.tableView.clickedRow
        guard self.rows.indices.contains(row) else { return }
        self.onActivateRow?(row)
    }

    override func layout() {
        super.layout()
        let w = self.bounds.width
        let h = self.bounds.height
        self.titleBar.frame = NSRect(x: 0.5, y: 0.5, width: w - 1, height: 16)
        self.lyricsQuickToggle.frame = NSRect(x: 5, y: h - 52, width: 85.5, height: 14.5)
        self.accountFooterButton.frame = NSRect(x: 5, y: h - 33, width: 85.5, height: 27.5)

        let rightX: CGFloat = 101.5
        let rightW = max(200, w - rightX - 6.5)
        self.searchField.frame = NSRect(x: rightX + 12.5, y: 25.0, width: max(80, rightW - 40), height: 12.5)

        let tableWellH = max(90, h - 146.5)
        self.scrollView.frame = NSRect(x: rightX + 0.5, y: 153, width: rightW - 1, height: max(40, tableWellH - 25))
        if let col = self.tableView.tableColumns.first {
            col.width = self.scrollView.frame.width
        }
        self.retryButton.frame = NSRect(x: rightX + (rightW - 84) / 2, y: 153 + (self.scrollView.frame.height / 2) + 12, width: 84, height: 15)
    }

    override func draw(_: NSRect) {
        let b = self.bounds
        let w = b.width
        let h = b.height
        let rightX: CGFloat = 101.5
        let rightW = max(200, w - rightX - 6.5)

        WenampChrome.drawChassisBackground(in: b, view: self)

        // Left navigation rail (0.5, 16.5, 95, h - 17)
        let railRect = NSRect(x: 0.5, y: 16.5, width: 95, height: h - 17)
        WenampTokens.surfaceWorkbench.setFill()
        railRect.fill()

        let px = WenampChrome.hairlineWidth(in: self)
        WenampTokens.edgeDivider.setFill()
        NSRect(x: railRect.maxX, y: railRect.minY, width: px, height: railRect.height).fill()

        // Rail section labels
        WenampTokens.attributed("BROWSE", font: WenampTokens.monoFont(size: 5.5, weight: .semibold), color: WenampTokens.textSecondary, tracking: 0.45)
            .draw(in: NSRect(x: 8, y: 28, width: 80, height: 8))
        WenampTokens.attributed("YOUR LIBRARY", font: WenampTokens.monoFont(size: 5.5, weight: .semibold), color: WenampTokens.textSecondary, tracking: 0.45)
            .draw(in: NSRect(x: 8, y: 98, width: 82, height: 8))

        // Google Account footer card pinned to bottom of navigation rail
        let footerRect = NSRect(x: 5, y: h - 33, width: 85.5, height: 27.5)
        WenampChrome.drawRecessedBox(in: footerRect, view: self, fill: WenampTokens.surfaceLCD)
        WenampIcon.lock.draw(
            in: NSRect(x: footerRect.minX + 5.5, y: footerRect.minY + 6.5, width: 7.5, height: 7.5),
            color: self.isAccountConnected ? WenampTokens.signalPhosphor : WenampTokens.textSecondary
        )
        WenampTokens.attributed("Google Account", font: WenampTokens.uiFont(size: 6.5, weight: .semibold), color: WenampTokens.textPrimary)
            .draw(in: NSRect(x: footerRect.minX + 16, y: footerRect.minY + 5.5, width: 66, height: 9))
        WenampTokens.attributed(self.accountSubtitle, font: WenampTokens.uiFont(size: 5.5, weight: .regular), color: WenampTokens.textSecondary)
            .draw(in: NSRect(x: footerRect.minX + 16, y: footerRect.minY + 15, width: 66, height: 8.5))

        // Search field recessed LCD well
        let searchWell = NSRect(x: rightX, y: 22.5, width: rightW, height: 17)
        WenampChrome.drawLCDWell(in: searchWell, view: self)
        WenampIcon.search.draw(in: NSRect(x: rightX + 4, y: 28, width: 6.5, height: 6.5), color: WenampTokens.textSecondary)

        // ⌘F badge
        let badgeRect = NSRect(x: searchWell.maxX - 23.5, y: 26, width: 18, height: 10.5)
        WenampChrome.drawRaisedBox(in: badgeRect, view: self, fill: WenampTokens.surfaceRaised)
        WenampTokens.attributed("⌘ F", font: WenampTokens.monoFont(size: 5.0, weight: .semibold), color: WenampTokens.textSecondary, alignment: .center)
            .draw(in: NSRect(x: badgeRect.minX, y: badgeRect.minY + 2.2, width: badgeRect.width, height: 7))

        // Quick Picks heading
        WenampTokens.attributed(
            self.sectionHeading,
            font: WenampTokens.uiFont(size: 7.5, weight: .semibold),
            color: WenampTokens.textPrimary
        ).draw(in: NSRect(x: rightX, y: 61, width: rightW, height: 10))

        // Catalog table recessed well (fills all remaining vertical height!)
        let tableWellH = max(90, h - 146.5)
        let tableWell = NSRect(x: rightX, y: 140, width: rightW, height: tableWellH)
        let wellBG = WenampTokens.isClassicSpriteSkin ? WenampTokens.activePlaylistStyle.normalBG : WenampTokens.surfaceLCD
        WenampChrome.drawRecessedBox(in: tableWell, view: self, fill: wellBG)

        // Column headers
        let colHeader = NSRect(x: rightX + 0.5, y: 140.5, width: rightW - 1, height: 12.5)
        WenampTokens.surfaceWorkbench.setFill()
        colHeader.fill()
        WenampTokens.edgeDivider.setFill()
        NSRect(x: colHeader.minX, y: colHeader.maxY - px, width: colHeader.width, height: px).fill()

        let hFont = WenampTokens.monoFont(size: 5.0, weight: .semibold)
        let hCol = WenampTokens.textSecondary
        WenampTokens.attributed("#", font: hFont, color: hCol).draw(in: NSRect(x: rightX + 4.5, y: 144, width: 13, height: 7))
        WenampTokens.attributed("TITLE", font: hFont, color: hCol, tracking: 0.35).draw(in: NSRect(x: rightX + 21, y: 144, width: 78, height: 7))
        WenampTokens.attributed("ARTIST", font: hFont, color: hCol, tracking: 0.35).draw(in: NSRect(x: rightX + 102.5, y: 144, width: 68, height: 7))
        WenampTokens.attributed("ALBUM", font: hFont, color: hCol, tracking: 0.35).draw(in: NSRect(x: rightX + 174.5, y: 144, width: 97, height: 7))
        WenampTokens.attributed("SOURCE", font: hFont, color: hCol, tracking: 0.35).draw(in: NSRect(x: rightX + 275, y: 144, width: 30, height: 7))
        WenampTokens.attributed("TIME", font: hFont, color: hCol, tracking: 0.35, alignment: .right).draw(in: NSRect(x: rightX + 308.5, y: 144, width: 22.5, height: 7))
        WenampTokens.attributed("ACTIONS", font: hFont, color: hCol, tracking: 0.35, alignment: .right).draw(in: NSRect(x: rightX + 334.5, y: 144, width: 33, height: 7))

        // Loading / Empty / Error message when catalog has no rows
        if self.rows.isEmpty {
            let statusText: String
            let detailText: String
            switch self.loadState {
            case let .loading(msg):
                statusText = msg
                detailText = "Fetching from YouTube Music..."
            case let .error(err):
                statusText = "Could not load catalog"
                detailText = err
            case .idle, .loaded:
                statusText = "No items to show"
                detailText = self.emptyHint
            }
            let midY = tableWell.minY + (tableWell.height / 2.0) - 10
            WenampTokens.attributed(statusText, font: WenampTokens.uiFont(size: 7.5, weight: .semibold), color: WenampTokens.textPrimary, alignment: .center)
                .draw(in: NSRect(x: rightX + 10, y: midY, width: rightW - 20, height: 11))
            WenampTokens.attributed(detailText, font: WenampTokens.uiFont(size: 6.2, weight: .regular), color: WenampTokens.textSecondary, alignment: .center, lineBreakMode: .byWordWrapping)
                .draw(in: NSRect(x: rightX + 18, y: midY + 14, width: rightW - 36, height: 24))
        }

        // Results footer pinned to bottom of table well
        let resFooterY = tableWell.maxY - 11.5
        WenampTokens.edgeDivider.setFill()
        NSRect(x: rightX + 0.5, y: resFooterY, width: rightW - 1, height: px).fill()
        let countStr = self.rows.count == 1 ? "1 ITEM" : "\(self.rows.count) ITEMS"
        WenampTokens.attributed(countStr, font: WenampTokens.monoFont(size: 5.0, weight: .semibold), color: WenampTokens.textSecondary, tracking: 0.35)
            .draw(in: NSRect(x: rightX + 4.5, y: resFooterY + 2.5, width: 120, height: 7))
        WenampTokens.attributed("YOUTUBE MUSIC + LOCAL", font: WenampTokens.monoFont(size: 5.0, weight: .semibold), color: WenampTokens.textSecondary, tracking: 0.35, alignment: .right)
            .draw(in: NSRect(x: tableWell.maxX - 134, y: resFooterY + 2.5, width: 129, height: 7))
    }

    // MARK: - Catalog Table DataSource & Delegate

    func numberOfRows(in _: NSTableView) -> Int {
        self.rows.count
    }

    func tableView(_: NSTableView, viewFor _: NSTableColumn?, row: Int) -> NSView? {
        guard self.rows.indices.contains(row) else { return nil }
        let item = self.rows[row]
        let isPlaying = (item.playbackVideoId != nil && item.playbackVideoId == self.activeVideoId)
            || (item.localTrack != nil && item.localTrack?.url.path == self.activeLocalPath)
        let isLiked = item.song.map { SongLikeStatusManager.shared.isLiked($0) } ?? false

        let cell = MediaCatalogRowView(frame: NSRect(x: 0, y: 0, width: 371, height: 15.5))
        cell.indexNumber = row + 1
        cell.rowData = item
        cell.isPlayingTrack = isPlaying
        cell.isRowSelected = (self.tableView.selectedRow == row)
        cell.isLiked = isLiked
        cell.onLike = { [weak self] in self?.onLikeRow?(row) }
        cell.onAddQueue = { [weak self] in self?.onQueueRow?(row) }
        return cell
    }

    func tableViewSelectionDidChange(_: Notification) {
        self.tableView.reloadData()
    }
}

// MARK: - Media Library Subviews

@MainActor
private final class LibraryNavButton: NSView {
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
    override func mouseUp(with event: NSEvent) {
        if self.bounds.contains(self.convert(event.locationInWindow, from: nil)) {
            self.onClick?()
        }
    }

    override func draw(_: NSRect) {
        let b = self.bounds
        if self.isSelectedItem {
            WenampTokens.surfaceSelected.setFill()
            NSBezierPath(roundedRect: b, xRadius: 1.0, yRadius: 1.0).fill()
        } else if self.isHovered {
            WenampTokens.surfaceHover.withAlphaComponent(0.55).setFill()
            NSBezierPath(roundedRect: b, xRadius: 1.0, yRadius: 1.0).fill()
        }

        // Tiny bullet dot on left
        let dotColor = self.isSelectedItem ? WenampTokens.textPrimary : WenampTokens.textSecondary.withAlphaComponent(0.5)
        dotColor.setFill()
        NSRect(x: 4.5, y: b.midY - 0.75, width: 1.5, height: 1.5).fill()

        WenampTokens.attributed(
            self.title,
            font: WenampTokens.uiFont(size: 7.0, weight: self.isSelectedItem ? .semibold : .regular),
            color: self.isSelectedItem ? WenampTokens.textPrimary : WenampTokens.textSecondary
        ).draw(in: NSRect(x: 10, y: b.midY - 4.5, width: b.width - 12, height: 10))
    }
}

@MainActor
private final class QuickPickTileView: NSView {
    private let seedIndex: Int
    private var titleText: String = ""
    private var subtitleText: String = ""
    private var artworkImage: NSImage?
    private var loadedURL: URL?
    private var isHovered = false
    private var tracking: NSTrackingArea?

    var onClick: (() -> Void)?

    override var isFlipped: Bool { true }

    init(frame: NSRect, seedIndex: Int) {
        self.seedIndex = seedIndex
        super.init(frame: frame)
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func configure(title: String, subtitle: String, thumbnailURL: URL?) {
        self.titleText = title
        self.subtitleText = subtitle
        self.toolTip = "\(title) - \(subtitle)"
        if self.loadedURL != thumbnailURL {
            self.loadedURL = thumbnailURL
            self.artworkImage = nil
            if let thumbnailURL {
                Task { @MainActor [weak self] in
                    let image = await ImageCache.shared.image(for: thumbnailURL)
                    guard let self, self.loadedURL == thumbnailURL else { return }
                    self.artworkImage = image
                    self.needsDisplay = true
                }
            }
        }
        self.needsDisplay = true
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
    override func mouseUp(with event: NSEvent) {
        if self.bounds.contains(self.convert(event.locationInWindow, from: nil)) {
            self.onClick?()
        }
    }

    override func draw(_: NSRect) {
        let coverRect = NSRect(x: 0, y: 0, width: 46, height: 46)
        WenampChrome.drawRecessedBox(in: coverRect, view: self, fill: WenampTokens.surfaceWorkbench)

        if let artworkImage {
            NSGraphicsContext.saveGraphicsState()
            NSBezierPath(roundedRect: coverRect.insetBy(dx: 0.5, dy: 0.5), xRadius: 1, yRadius: 1).addClip()
            artworkImage.draw(in: coverRect.insetBy(dx: 0.5, dy: 0.5), from: .zero, operation: .sourceOver, fraction: 1.0, respectFlipped: true, hints: nil)
            NSGraphicsContext.restoreGraphicsState()
        } else {
            // Minimal geometric vinyl fallback matching 02-media-library.png
            let inner = coverRect.insetBy(dx: 6, dy: 6)
            WenampTokens.edgeHighlight.setStroke()
            let ring = NSBezierPath(ovalIn: inner)
            ring.lineWidth = 1.0
            ring.stroke()
            let hub = NSBezierPath(ovalIn: coverRect.insetBy(dx: 19, dy: 19))
            WenampTokens.textSecondary.setFill()
            hub.fill()
        }

        if self.isHovered {
            WenampChrome.drawFocusRing(around: coverRect)
        }

        WenampTokens.attributed(
            self.titleText,
            font: WenampTokens.uiFont(size: 6.5, weight: .semibold),
            color: WenampTokens.textPrimary
        ).draw(in: NSRect(x: 0, y: 48, width: 56, height: 8.5))

        WenampTokens.attributed(
            self.subtitleText,
            font: WenampTokens.uiFont(size: 5.5, weight: .regular),
            color: WenampTokens.textSecondary
        ).draw(in: NSRect(x: 0, y: 56, width: 56, height: 7.5))
    }
}

@MainActor
private final class MediaCatalogRowView: NSView {
    var indexNumber: Int = 1
    var rowData: MediaLibraryCatalogRow?
    var isPlayingTrack: Bool = false
    var isRowSelected: Bool = false { didSet { self.updateActionVisibility() } }
    var isLiked: Bool = false { didSet { self.updateLikeIcon() } }

    var onLike: (() -> Void)?
    var onAddQueue: (() -> Void)?

    private let likeBtn = WenampHardwareButton(frame: NSRect(x: 340, y: 2.5, width: 12.5, height: 10.5), style: .icon(.heart, size: 5.8), accessibilityLabel: "Like track")
    private let addBtn = WenampHardwareButton(frame: NSRect(x: 354.5, y: 2.5, width: 12.5, height: 10.5), style: .icon(.plus, size: 5.8), accessibilityLabel: "Add to queue")

    private var isHovered = false
    private var tracking: NSTrackingArea?

    override var isFlipped: Bool { true }

    override init(frame: NSRect) {
        super.init(frame: frame)
        self.likeBtn.actionHandler = { [weak self] in self?.onLike?() }
        self.addBtn.actionHandler = { [weak self] in self?.onAddQueue?() }
        self.likeBtn.isHidden = true
        self.addBtn.isHidden = true
        self.addSubview(self.likeBtn)
        self.addSubview(self.addBtn)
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

    override func mouseEntered(with _: NSEvent) {
        self.isHovered = true
        self.updateActionVisibility()
        self.needsDisplay = true
    }

    override func mouseExited(with _: NSEvent) {
        self.isHovered = false
        self.updateActionVisibility()
        self.needsDisplay = true
    }

    private func updateActionVisibility() {
        let show = (self.isHovered || self.isRowSelected) && (self.rowData?.song != nil || self.rowData?.localTrack != nil)
        self.likeBtn.isHidden = !(show && self.rowData?.song != nil)
        self.addBtn.isHidden = !show
        self.updateLikeIcon()
    }

    private func updateLikeIcon() {
        self.likeBtn.contentStyle = .icon(self.isLiked ? .heartFilled : .heart, size: 5.8)
        self.likeBtn.iconTintOverride = self.isLiked ? WenampTokens.textPrimary : WenampTokens.textSecondary
    }

    override func draw(_: NSRect) {
        guard let row = self.rowData else { return }
        let b = self.bounds
        let highlighted = self.isRowSelected || self.isHovered

        if highlighted {
            WenampTokens.surfaceSelected.setFill()
            b.fill()
        }

        let px = WenampChrome.hairlineWidth(in: self)
        WenampTokens.edgeDivider.withAlphaComponent(0.6).setFill()
        NSRect(x: b.minX, y: b.maxY - px, width: b.width, height: px).fill()

        let metaColor = highlighted ? WenampTokens.textPrimary : WenampTokens.textSecondary
        let titleColor = self.isPlayingTrack ? WenampTokens.signalPhosphor : WenampTokens.textPrimary

        // Column X positions aligned directly to MediaLibraryFullView header (offset -102)
        WenampTokens.attributed(String(format: "%02d", self.indexNumber), font: WenampTokens.monoFont(size: 5.5, weight: .regular), color: metaColor)
            .draw(in: NSRect(x: 4, y: 4.0, width: 13, height: 8.5))

        WenampTokens.attributed(row.title, font: WenampTokens.uiFont(size: 6.5, weight: .semibold), color: titleColor)
            .draw(in: NSRect(x: 20.5, y: 3.2, width: 78, height: 10))

        WenampTokens.attributed(row.artist, font: WenampTokens.uiFont(size: 6.5, weight: .regular), color: metaColor)
            .draw(in: NSRect(x: 102, y: 3.2, width: 68, height: 10))

        WenampTokens.attributed(row.album, font: WenampTokens.uiFont(size: 6.5, weight: .regular), color: metaColor)
            .draw(in: NSRect(x: 174, y: 3.2, width: 97, height: 10))

        WenampTokens.attributed(row.sourceBadge, font: WenampTokens.monoFont(size: 5.2, weight: .semibold), color: metaColor)
            .draw(in: NSRect(x: 274.5, y: 4.0, width: 30, height: 8.5))

        let timeStr = row.duration > 0 ? WenampTrack.formatCompactTime(row.duration) : "--:--"
        WenampTokens.attributed(timeStr, font: WenampTokens.monoFont(size: 6.0, weight: .regular), color: metaColor, alignment: .right)
            .draw(in: NSRect(x: 308, y: 3.5, width: 22.5, height: 9))
    }
}

/// Reusable 14pt Shade bar for companion windows (Media Library, Synced Lyrics, Jump to File).
@MainActor
final class GenericShadeBarView: NSView {
    let title: String
    var isWindowActive: Bool = true { didSet { self.needsDisplay = true } }
    var onToggleShade: (() -> Void)?
    var onClose: (() -> Void)?
    var onDragBegan: ((_ screenPoint: NSPoint) -> Void)?
    var onDragMoved: ((_ screenPoint: NSPoint) -> Void)?
    var onDragEnded: (() -> Void)?

    private let expandButton = WenampHardwareButton(frame: .zero, style: .icon(.shade, size: 4.8), accessibilityLabel: "Expand window")
    private let closeButton = WenampHardwareButton(frame: .zero, style: .icon(.close, size: 4.8), accessibilityLabel: "Close window")
    private var dragStart: NSPoint?

    override var isFlipped: Bool { true }

    init(frame: NSRect, title: String) {
        self.title = title
        super.init(frame: frame)
        self.expandButton.actionHandler = { [weak self] in self?.onToggleShade?() }
        self.closeButton.actionHandler = { [weak self] in self?.onClose?() }
        self.addSubview(self.expandButton)
        self.addSubview(self.closeButton)
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func layout() {
        super.layout()
        let w = self.bounds.width
        self.closeButton.frame = NSRect(x: w - 13, y: 2.75, width: 10, height: 8.5)
        self.expandButton.frame = NSRect(x: w - 24, y: 2.75, width: 10, height: 8.5)
    }

    override func mouseDown(with event: NSEvent) {
        if event.clickCount == 2 { self.onToggleShade?(); return }
        let pt = NSEvent.mouseLocation
        self.dragStart = pt
        self.onDragBegan?(pt)
    }

    override func mouseDragged(with _: NSEvent) {
        guard self.dragStart != nil else { return }
        self.onDragMoved?(NSEvent.mouseLocation)
    }

    override func mouseUp(with _: NSEvent) {
        if self.dragStart != nil {
            self.dragStart = nil
            self.onDragEnded?()
        }
    }

    override func draw(_: NSRect) {
        let b = self.bounds
        WenampChrome.drawChassisBackground(in: b, view: self, fill: WenampTokens.surfaceControlWell)
        WenampTokens.attributed(
            self.title,
            font: WenampTokens.monoFont(size: 5.5, weight: .bold),
            color: self.isWindowActive ? WenampTokens.textPrimary : WenampTokens.textSecondary,
            tracking: 0.9
        ).draw(in: NSRect(x: 6, y: 3.5, width: b.width - 40, height: 8))
    }
}
