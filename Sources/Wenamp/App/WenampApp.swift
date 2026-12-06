import AppKit
import UserNotifications

@main
@MainActor
enum WenampEntryPoint {
    static func main() {
        let app = NSApplication.shared
        app.setActivationPolicy(.regular)
        let delegate = WenampAppDelegate()
        app.delegate = delegate
        withExtendedLifetime(delegate) {
            app.run()
        }
    }
}

@MainActor
final class WenampAppDelegate: NSObject, NSApplicationDelegate, UNUserNotificationCenterDelegate {
    let authService: AuthService
    let webKitManager: WebKitManager
    let playerService: PlayerService
    let youtubePlayerService: YouTubePlayerService
    let playbackArbiter: PlaybackArbiter
    let ytMusicClient: any YTMusicClientProtocol
    let youTubeClient: any YouTubeClientProtocol
    let accountService: AccountService
    let syncedLyricsService: SyncedLyricsService
    let equalizerService: EqualizerService
    let lastFMService: LastFMService
    let scrobblingCoordinator: ScrobblingCoordinator
    let playbackCoordinator: WenampPlaybackCoordinator

    private var windowCoordinator: WenampWindowCoordinator?
    private var wasPlayingBeforeSleep = false

    override init() {
        Bundle.enableAppLocalizationOverride()

        let auth = AuthService()
        let webkit = WebKitManager.shared
        let player = PlayerService()

        let client = YTMusicClient(authService: auth, webKitManager: webkit)
        player.setYTMusicClient(client)
        player.setAuthService(auth)
        SongLikeStatusManager.shared.setClient(client)
        PlayerService.shared = player

        let account = AccountService(ytMusicClient: client, authService: auth, webKitManager: webkit)
        let beginBoundary: @MainActor @Sendable () -> Void = { LibraryMutationActions.beginAccountBoundary() }
        let endBoundary: @MainActor @Sendable () -> Void = { LibraryMutationActions.endAccountBoundary() }
        let drainBoundary: @MainActor @Sendable () async -> Void = { await LibraryMutationActions.awaitAccountBoundaryDrain() }
        auth.setAccountBoundaryHandlers(willBegin: beginBoundary, didEnd: endBoundary, drain: drainBoundary)
        account.setAccountBoundaryHandlers(willBegin: beginBoundary, didEnd: endBoundary, drain: drainBoundary)

        client.brandIdProvider = { [weak account] in account?.currentBrandId }
        client.accountScopeProvider = { [weak account] in account?.currentAccountScopeID }

        let ytClient = YouTubeClient(authService: auth, webKitManager: webkit, askFeatureEnabled: false)
        ytClient.brandIdProvider = { [weak account] in account?.currentBrandId }
        ytClient.accountCacheIdentityProvider = { [weak account] in account?.currentAccount?.cacheIdentity }

        let ytPlayer = YouTubePlayerService(webKitManager: webkit)
        ytPlayer.youtubeClient = ytClient
        let arbiter = PlaybackArbiter(playerService: player, youtubePlayerService: ytPlayer)

        let mixParser = MixTracklistParser(youTubeClient: ytClient)
        let tracklistProvider = NowPlayingTracklistProvider(parser: mixParser)
        player.setNowPlayingTracklistProvider(tracklistProvider)

        let lastFM = LastFMService(credentialStore: KeychainCredentialStore())
        let scrobbling = ScrobblingCoordinator(
            playerService: player,
            services: [lastFM],
            mixTracklistParser: mixParser
        )

        let lyrics = SyncedLyricsService(providers: [
            YTMusicSyncedProvider(client: client),
            LRCLibProvider(),
        ])
        let eq = EqualizerService.shared

        self.authService = auth
        self.webKitManager = webkit
        self.playerService = player
        self.youtubePlayerService = ytPlayer
        self.playbackArbiter = arbiter
        self.ytMusicClient = client
        self.youTubeClient = ytClient
        self.accountService = account
        self.syncedLyricsService = lyrics
        self.equalizerService = eq
        self.lastFMService = lastFM
        self.scrobblingCoordinator = scrobbling
        self.playbackCoordinator = WenampPlaybackCoordinator(
            authService: auth,
            accountService: account,
            webKitManager: webkit,
            ytMusicClient: client,
            playerService: player,
            equalizerService: eq,
            syncedLyricsService: lyrics
        )

        super.init()
    }

    func applicationDidFinishLaunching(_: Notification) {
        DiagnosticsLogger.app.info("WenampAppDelegate: applicationDidFinishLaunching")
        if let appIcon = WenampBrandAssets.appMarkImage() {
            NSApplication.shared.applicationIconImage = appIcon
        }
        self.buildMainMenu()

        if Bundle.main.bundleIdentifier != nil {
            UNUserNotificationCenter.current().delegate = self
        }

        NowPlayingManager.shared.configureYouTubeRouting(
            youtubePlayerService: self.youtubePlayerService,
            arbiter: self.playbackArbiter
        )

        self.scrobblingCoordinator.restoreAuthState()
        self.scrobblingCoordinator.startMonitoring()
        self.registerSleepWakeNotifications()

        let coordinator = WenampWindowCoordinator(
            playbackCoordinator: self.playbackCoordinator,
            lastFMService: self.lastFMService
        )
        self.windowCoordinator = coordinator
        coordinator.showInitialWindows()

        Task { @MainActor in
            await self.authService.checkLoginStatus()
            if self.authService.state.isLoggedIn {
                self.accountService.authenticationIdentityDidChange()
                await self.accountService.fetchAccounts()
            }
            _ = self.playerService.restoreQueueFromPersistence()
            self.playbackCoordinator.syncInitialRestoredQueue()
            self.windowCoordinator?.syncSingletonWebViewHost()
            self.windowCoordinator?.workspaceController.refreshAll()
            self.windowCoordinator?.workspaceController.loadInitialContentIfNeeded()
            self.windowCoordinator?.refreshPreferences()
        }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_: NSApplication) -> Bool {
        false
    }

    func applicationShouldHandleReopen(_: NSApplication, hasVisibleWindows _: Bool) -> Bool {
        self.windowCoordinator?.showAllCoreWindows()
        return true
    }

    func applicationWillTerminate(_: Notification) {
        self.playerService.saveQueueForPersistence()
    }

    func applicationDidResignActive(_: Notification) {
        SingletonPlayerWebView.shared.beginBackgroundMediaControlReassertion()
    }

    func applicationDidBecomeActive(_: Notification) {
        SingletonPlayerWebView.shared.endBackgroundMediaControlReassertion()
        SingletonPlayerWebView.shared.reassertMediaControlOverride()
        self.equalizerService.refreshPermissionStatus()
        self.windowCoordinator?.refreshPreferences()
    }

    func application(_: NSApplication, open urls: [URL]) {
        var fileURLs: [URL] = []
        for url in urls {
            if url.isFileURL {
                fileURLs.append(url)
            } else if let parsed = URLHandler.parse(url) {
                switch parsed {
                case let .song(videoId):
                    self.playbackCoordinator.playVideoId(videoId, isVideo: false)
                    self.windowCoordinator?.showAllCoreWindows()
                case let .youtubeVideo(videoId):
                    self.playbackCoordinator.playVideoId(videoId, isVideo: true)
                    self.windowCoordinator?.showAllCoreWindows()
                case let .playlist(id):
                    self.windowCoordinator?.openExternalPlaylistOrAlbum(id: id, title: "Playlist")
                case let .album(id):
                    self.windowCoordinator?.openExternalPlaylistOrAlbum(id: id, title: "Album")
                case let .artist(id):
                    self.windowCoordinator?.openExternalArtist(id: id)
                }
            } else {
                self.playbackCoordinator.openURLString(url.absoluteString)
            }
        }
        if !fileURLs.isEmpty {
            self.windowCoordinator?.handleIncomingURLs(fileURLs)
        }
    }

    private func registerSleepWakeNotifications() {
        let nc = NSWorkspace.shared.notificationCenter
        nc.addObserver(self, selector: #selector(self.systemWillSleep), name: NSWorkspace.willSleepNotification, object: nil)
    }

    @objc private func systemWillSleep(_: Notification) {
        self.wasPlayingBeforeSleep = self.playbackCoordinator.isPlaying
        if self.wasPlayingBeforeSleep {
            self.playbackCoordinator.pause()
        }
    }

    private func buildMainMenu() {
        let mainMenu = NSMenu()

        // App menu
        let appMenuItem = NSMenuItem()
        mainMenu.addItem(appMenuItem)
        let appMenu = NSMenu()
        appMenu.addItem(self.menuItem("About Wenamp", #selector(self.menuAbout), key: ""))
        appMenu.addItem(.separator())
        appMenu.addItem(self.menuItem("Preferences...", #selector(self.menuPreferences), key: ","))
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: "Hide Wenamp", action: #selector(NSApplication.hide(_:)), keyEquivalent: "h")
        appMenu.addItem(withTitle: "Quit Wenamp", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        appMenuItem.submenu = appMenu

        // File menu
        let fileMenuItem = NSMenuItem()
        mainMenu.addItem(fileMenuItem)
        let fileMenu = NSMenu(title: "File")
        fileMenu.addItem(self.menuItem("Open Audio / Playlist / Skin...", #selector(self.menuOpenFiles), key: "o"))
        fileMenu.addItem(self.menuItem("Open YouTube URL...", #selector(self.menuOpenURL), key: "u"))
        fileMenu.addItem(.separator())
        fileMenu.addItem(self.menuItem("Track Info", #selector(self.menuTrackInfo), key: "i"))
        fileMenuItem.submenu = fileMenu

        // Edit menu
        let editMenuItem = NSMenuItem()
        mainMenu.addItem(editMenuItem)
        let editMenu = NSMenu(title: "Edit")
        editMenu.addItem(withTitle: "Cut", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        editMenu.addItem(withTitle: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        editMenu.addItem(withTitle: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        editMenu.addItem(withTitle: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        editMenuItem.submenu = editMenu

        // Playback menu
        let playbackMenuItem = NSMenuItem()
        mainMenu.addItem(playbackMenuItem)
        let playbackMenu = NSMenu(title: "Playback")
        playbackMenu.addItem(self.menuItem("Play / Pause", #selector(self.menuPlayPause), key: ""))
        playbackMenu.addItem(self.menuItem("Stop", #selector(self.menuStop), key: ""))
        playbackMenu.addItem(self.menuItem("Previous Track", #selector(self.menuPrev), key: ""))
        playbackMenu.addItem(self.menuItem("Next Track", #selector(self.menuNext), key: ""))
        playbackMenu.addItem(.separator())
        playbackMenu.addItem(self.menuItem("Jump to File...", #selector(self.menuJump), key: "j"))
        playbackMenuItem.submenu = playbackMenu

        // Window menu
        let windowMenuItem = NSMenuItem()
        mainMenu.addItem(windowMenuItem)
        let windowMenu = NSMenu(title: "Window")
        windowMenu.addItem(self.menuItem("Show Wenamp", #selector(self.menuShowAll), key: "0"))
        windowMenu.addItem(.separator())
        windowMenu.addItem(self.menuItem("Toggle Equalizer Drawer", #selector(self.menuToggleEQ), key: ""))
        windowMenu.addItem(self.menuItem("Show Queue", #selector(self.menuTogglePL), key: ""))
        windowMenu.addItem(self.menuItem("Show Media Library", #selector(self.menuToggleML), key: ""))
        windowMenu.addItem(self.menuItem("Show Synced Lyrics", #selector(self.menuToggleLyrics), key: ""))
        windowMenu.addItem(self.menuItem("Show Video / MV", #selector(self.menuToggleVideo), key: ""))
        windowMenu.addItem(.separator())
        let doubleItem = self.menuItem("Toggle Large Scale", #selector(self.menuToggleDouble), key: "D")
        windowMenu.addItem(doubleItem)
        windowMenu.addItem(self.menuItem("Toggle Compact Deck Mode", #selector(self.menuToggleCompactDeck), key: ""))
        let themeToggleItem = self.menuItem("Switch Light / Dark Theme", #selector(self.menuToggleTheme), key: "L")
        windowMenu.addItem(themeToggleItem)
        let themeSubItem = NSMenuItem(title: "Appearance", action: nil, keyEquivalent: "")
        let themeSubmenu = NSMenu(title: "Appearance")
        for mode in WenampThemeMode.allCases {
            let item = NSMenuItem(title: mode.displayName, action: #selector(self.menuSelectTheme(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = mode.rawValue
            themeSubmenu.addItem(item)
        }
        themeSubItem.submenu = themeSubmenu
        windowMenu.addItem(themeSubItem)
        windowMenu.addItem(self.menuItem("Always on Top", #selector(self.menuToggleTop), key: "t"))
        windowMenu.addItem(.separator())
        windowMenu.addItem(self.menuItem("Skin Switcher...", #selector(self.menuSkins), key: ""))
        windowMenuItem.submenu = windowMenu

        NSApplication.shared.mainMenu = mainMenu
    }

    private func menuItem(_ title: String, _ sel: Selector, key: String) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: sel, keyEquivalent: key)
        item.target = self
        return item
    }

    @objc private func menuAbout() { self.windowCoordinator?.showAboutPanel() }
    @objc private func menuPreferences() { self.windowCoordinator?.openPreferences() }
    @objc private func menuOpenFiles() { self.windowCoordinator?.presentOpenFilePicker() }
    @objc private func menuOpenURL() { self.windowCoordinator?.presentAddYouTubeURLPrompt() }
    @objc private func menuTrackInfo() { self.windowCoordinator?.showTrackInfoAlert() }
    @objc private func menuPlayPause() { self.playbackCoordinator.playPause() }
    @objc private func menuStop() { self.playbackCoordinator.stop() }
    @objc private func menuPrev() { self.playbackCoordinator.previous() }
    @objc private func menuNext() { self.playbackCoordinator.next() }
    @objc private func menuJump() { self.windowCoordinator?.openJumpToFile() }
    @objc private func menuShowAll() { self.windowCoordinator?.showAllCoreWindows() }
    @objc private func menuToggleEQ() { self.windowCoordinator?.toggleEqualizer() }
    @objc private func menuTogglePL() { self.windowCoordinator?.togglePlaylist() }
    @objc private func menuToggleML() { self.windowCoordinator?.toggleMediaLibrary() }
    @objc private func menuToggleLyrics() { self.windowCoordinator?.toggleLyrics() }
    @objc private func menuToggleVideo() { self.windowCoordinator?.toggleVideo() }
    @objc private func menuToggleDouble() { self.windowCoordinator?.toggleDoubleSize() }
    @objc private func menuToggleCompactDeck() { self.windowCoordinator?.toggleCompactDeck() }
    @objc private func menuToggleTheme() { self.windowCoordinator?.toggleTheme() }
    @objc private func menuSelectTheme(_ sender: NSMenuItem) {
        if let raw = sender.representedObject as? String, let mode = WenampThemeMode(rawValue: raw) {
            self.windowCoordinator?.setThemeMode(mode)
        }
    }
    @objc private func menuToggleTop() { self.windowCoordinator?.toggleAlwaysOnTop() }
    @objc private func menuSkins() { self.windowCoordinator?.openSkinSwitcher() }

    nonisolated func userNotificationCenter(
        _: UNUserNotificationCenter,
        willPresent _: UNNotification,
        withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
    ) {
        completionHandler([.banner])
    }
}
