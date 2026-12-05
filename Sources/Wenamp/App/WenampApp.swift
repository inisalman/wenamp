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
    let scrobblingCoordinator: ScrobblingCoordinator

    private var mainWindowController: WenampBootstrapWindowController?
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

        self.authService = auth
        self.webKitManager = webkit
        self.playerService = player
        self.youtubePlayerService = ytPlayer
        self.playbackArbiter = arbiter
        self.ytMusicClient = client
        self.youTubeClient = ytClient
        self.accountService = account
        self.syncedLyricsService = SyncedLyricsService(providers: [
            YTMusicSyncedProvider(client: client),
            LRCLibProvider(),
        ])
        self.equalizerService = EqualizerService.shared
        self.scrobblingCoordinator = scrobbling

        super.init()
    }

    func applicationDidFinishLaunching(_: Notification) {
        DiagnosticsLogger.app.info("WenampAppDelegate: applicationDidFinishLaunching")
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

        let controller = WenampBootstrapWindowController(
            authService: self.authService,
            accountService: self.accountService,
            webKitManager: self.webKitManager,
            ytMusicClient: self.ytMusicClient,
            playerService: self.playerService,
            equalizerService: self.equalizerService
        )
        self.mainWindowController = controller
        controller.showWindow(nil)
        NSApplication.shared.activate(ignoringOtherApps: true)

        Task { @MainActor in
            await self.authService.checkLoginStatus()
            if self.authService.state.isLoggedIn {
                self.accountService.authenticationIdentityDidChange()
                await self.accountService.fetchAccounts()
            }
            self.playerService.restoreQueueFromPersistence()
            self.mainWindowController?.syncSingletonWebViewHost()
            self.mainWindowController?.refreshUI()
        }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_: NSApplication) -> Bool {
        false
    }

    func applicationShouldHandleReopen(_: NSApplication, hasVisibleWindows _: Bool) -> Bool {
        self.mainWindowController?.showWindow(nil)
        self.mainWindowController?.window?.makeKeyAndOrderFront(nil)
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
    }

    func application(_: NSApplication, open urls: [URL]) {
        for url in urls {
            guard let parsed = URLHandler.parse(url) else { continue }
            if case let .song(videoId) = parsed {
                Task { @MainActor in
                    await self.playerService.play(videoId: videoId)
                }
            }
        }
    }

    private func registerSleepWakeNotifications() {
        let nc = NSWorkspace.shared.notificationCenter
        nc.addObserver(self, selector: #selector(self.systemWillSleep), name: NSWorkspace.willSleepNotification, object: nil)
    }

    @objc private func systemWillSleep(_: Notification) {
        self.wasPlayingBeforeSleep = self.playerService.isPlaying
        if self.wasPlayingBeforeSleep {
            SingletonPlayerWebView.shared.pause()
        }
    }

    private func buildMainMenu() {
        let mainMenu = NSMenu()

        let appMenuItem = NSMenuItem()
        mainMenu.addItem(appMenuItem)
        let appMenu = NSMenu()
        appMenu.addItem(withTitle: "About Wenamp", action: #selector(NSApplication.orderFrontStandardAboutPanel(_:)), keyEquivalent: "")
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: "Hide Wenamp", action: #selector(NSApplication.hide(_:)), keyEquivalent: "h")
        appMenu.addItem(withTitle: "Quit Wenamp", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        appMenuItem.submenu = appMenu

        let editMenuItem = NSMenuItem()
        mainMenu.addItem(editMenuItem)
        let editMenu = NSMenu(title: "Edit")
        editMenu.addItem(withTitle: "Cut", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        editMenu.addItem(withTitle: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        editMenu.addItem(withTitle: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        editMenu.addItem(withTitle: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        editMenuItem.submenu = editMenu

        let windowMenuItem = NSMenuItem()
        mainMenu.addItem(windowMenuItem)
        let windowMenu = NSMenu(title: "Window")
        windowMenu.addItem(withTitle: "Show Wenamp", action: #selector(self.showMainWindowAction), keyEquivalent: "0")
        windowMenuItem.submenu = windowMenu

        NSApplication.shared.mainMenu = mainMenu
    }

    @objc private func showMainWindowAction() {
        self.mainWindowController?.showWindow(nil)
        self.mainWindowController?.window?.makeKeyAndOrderFront(nil)
    }

    nonisolated func userNotificationCenter(
        _: UNUserNotificationCenter,
        willPresent _: UNNotification,
        withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
    ) {
        completionHandler([.banner])
    }
}
