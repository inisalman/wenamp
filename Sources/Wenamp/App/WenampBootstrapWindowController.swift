import AppKit
import Foundation

/// Phase 0 pure-AppKit bootstrap window for verifying YouTube Music sign-in,
/// InnerTube search, background WebKit playback, and Core Audio Process Tap EQ
/// before Phase 1 replaces this UI with the classic Winamp 2.x `.wsz` windows.
@MainActor
final class WenampBootstrapWindowController: NSWindowController, NSTableViewDataSource, NSTableViewDelegate {
    private let authService: AuthService
    private let accountService: AccountService
    private let webKitManager: WebKitManager
    private let ytMusicClient: any YTMusicClientProtocol
    private let playerService: PlayerService
    private let equalizerService: EqualizerService

    private let statusLabel = NSTextField(labelWithString: "Initializing YouTube Music...")
    private let authButton = NSButton(title: "Sign In to Google", target: nil, action: nil)
    private let eqToggleButton = NSButton(checkboxWithTitle: "Core Audio EQ Tap", target: nil, action: nil)
    private let eqStatusLabel = NSTextField(labelWithString: "EQ: Off")
    private let searchField = NSSearchField()
    private let searchButton = NSButton(title: "Search", target: nil, action: nil)

    private let nowPlayingLabel = NSTextField(labelWithString: "Not Playing")
    private let timeLabel = NSTextField(labelWithString: "0:00 / 0:00")
    private let progressSlider = NSSlider(value: 0, minValue: 0, maxValue: 1, target: nil, action: nil)
    private let prevButton = NSButton(title: "Prev", target: nil, action: nil)
    private let playPauseButton = NSButton(title: "Play", target: nil, action: nil)
    private let stopButton = NSButton(title: "Stop", target: nil, action: nil)
    private let nextButton = NSButton(title: "Next", target: nil, action: nil)
    private let volumeSlider = NSSlider(value: 0.8, minValue: 0, maxValue: 1, target: nil, action: nil)

    private let tableView = NSTableView()
    private let hiddenWebViewHost = NSView(frame: NSRect(x: 0, y: 0, width: 1, height: 1))

    private var songs: [Song] = []
    private var loginWindowController: WenampLoginWindowController?
    private var refreshTimer: Timer?
    private var lastCookieFreeMode: Bool?
    private var isUserScrubbing = false

    init(
        authService: AuthService,
        accountService: AccountService,
        webKitManager: WebKitManager,
        ytMusicClient: any YTMusicClientProtocol,
        playerService: PlayerService,
        equalizerService: EqualizerService
    ) {
        self.authService = authService
        self.accountService = accountService
        self.webKitManager = webKitManager
        self.ytMusicClient = ytMusicClient
        self.playerService = playerService
        self.equalizerService = equalizerService

        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 720, height: 520),
            styleMask: [.titled, .closable, .miniaturizable, .resizable],
            backing: .buffered,
            defer: false
        )
        window.title = "Wenamp — Phase 0 Core Verification"
        window.minSize = NSSize(width: 560, height: 420)
        window.center()

        super.init(window: window)
        self.buildUI()
        self.syncSingletonWebViewHost()
        self.startUIStatePolling()
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    isolated deinit {
        self.refreshTimer?.invalidate()
    }

    func syncSingletonWebViewHost() {
        let usesCookieFree = self.authService.shouldUseCookieFreePlaybackDataStore
        if self.lastCookieFreeMode == usesCookieFree, SingletonPlayerWebView.shared.webView != nil {
            SingletonPlayerWebView.shared.ensureInHierarchy(container: self.hiddenWebViewHost)
            return
        }
        self.lastCookieFreeMode = usesCookieFree
        _ = SingletonPlayerWebView.shared.getWebView(
            webKitManager: self.webKitManager,
            playerService: self.playerService,
            usesCookieFreeDataStore: usesCookieFree
        )
        SingletonPlayerWebView.shared.ensureInHierarchy(container: self.hiddenWebViewHost)
    }

    private func buildUI() {
        guard let contentView = self.window?.contentView else { return }

        self.hiddenWebViewHost.isHidden = false
        self.hiddenWebViewHost.alphaValue = 0.01
        self.hiddenWebViewHost.translatesAutoresizingMaskIntoConstraints = false
        contentView.addSubview(self.hiddenWebViewHost)

        // Top auth + EQ bar
        self.statusLabel.font = .systemFont(ofSize: 12, weight: .medium)
        self.authButton.bezelStyle = .rounded
        self.authButton.target = self
        self.authButton.action = #selector(self.handleAuthButton)

        self.eqToggleButton.target = self
        self.eqToggleButton.action = #selector(self.handleEQToggle)
        self.eqStatusLabel.font = .monospacedSystemFont(ofSize: 11, weight: .regular)
        self.eqStatusLabel.textColor = .secondaryLabelColor

        let topBar = NSStackView(views: [
            self.statusLabel,
            NSView(),
            self.eqToggleButton,
            self.eqStatusLabel,
            self.authButton,
        ])
        topBar.orientation = .horizontal
        topBar.alignment = .centerY
        topBar.spacing = 10

        // Search row
        self.searchField.placeholderString = "Search YouTube Music songs (e.g. Daft Punk, Linkin Park)..."
        self.searchField.target = self
        self.searchField.action = #selector(self.handleSearch)
        self.searchButton.bezelStyle = .rounded
        self.searchButton.target = self
        self.searchButton.action = #selector(self.handleSearch)

        let searchBar = NSStackView(views: [self.searchField, self.searchButton])
        searchBar.orientation = .horizontal
        searchBar.spacing = 8

        // Results table
        let titleCol = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("title"))
        titleCol.title = "Song"
        titleCol.width = 280
        let artistCol = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("artist"))
        artistCol.title = "Artist"
        artistCol.width = 220
        let durCol = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("duration"))
        durCol.title = "Time"
        durCol.width = 70

        self.tableView.addTableColumn(titleCol)
        self.tableView.addTableColumn(artistCol)
        self.tableView.addTableColumn(durCol)
        self.tableView.dataSource = self
        self.tableView.delegate = self
        self.tableView.usesAlternatingRowBackgroundColors = true
        self.tableView.doubleAction = #selector(self.handleTableDoubleClick)
        self.tableView.target = self

        let scrollView = NSScrollView()
        scrollView.documentView = self.tableView
        scrollView.hasVerticalScroller = true
        scrollView.borderType = .bezelBorder

        // Transport controls
        self.nowPlayingLabel.font = .monospacedSystemFont(ofSize: 13, weight: .semibold)
        self.nowPlayingLabel.lineBreakMode = .byTruncatingTail
        self.timeLabel.font = .monospacedDigitSystemFont(ofSize: 12, weight: .regular)
        self.timeLabel.textColor = .secondaryLabelColor

        let nowPlayingRow = NSStackView(views: [self.nowPlayingLabel, NSView(), self.timeLabel])
        nowPlayingRow.orientation = .horizontal

        self.progressSlider.target = self
        self.progressSlider.action = #selector(self.handleSeekSlider)
        self.progressSlider.isContinuous = false

        for (btn, sel) in [
            (self.prevButton, #selector(self.handlePrev)),
            (self.playPauseButton, #selector(self.handlePlayPause)),
            (self.stopButton, #selector(self.handleStop)),
            (self.nextButton, #selector(self.handleNext)),
        ] {
            btn.bezelStyle = .rounded
            btn.target = self
            btn.action = sel
        }

        let volLabel = NSTextField(labelWithString: "Vol")
        volLabel.font = .systemFont(ofSize: 11)
        self.volumeSlider.doubleValue = self.playerService.volume
        self.volumeSlider.target = self
        self.volumeSlider.action = #selector(self.handleVolumeSlider)
        self.volumeSlider.widthAnchor.constraint(equalToConstant: 120).isActive = true

        let controlsRow = NSStackView(views: [
            self.prevButton,
            self.playPauseButton,
            self.stopButton,
            self.nextButton,
            NSView(),
            volLabel,
            self.volumeSlider,
        ])
        controlsRow.orientation = .horizontal
        controlsRow.alignment = .centerY
        controlsRow.spacing = 8

        let rootStack = NSStackView(views: [
            topBar,
            searchBar,
            scrollView,
            nowPlayingRow,
            self.progressSlider,
            controlsRow,
        ])
        rootStack.orientation = .vertical
        rootStack.alignment = .width
        rootStack.spacing = 10
        rootStack.translatesAutoresizingMaskIntoConstraints = false

        contentView.addSubview(rootStack)
        NSLayoutConstraint.activate([
            self.hiddenWebViewHost.widthAnchor.constraint(equalToConstant: 1),
            self.hiddenWebViewHost.heightAnchor.constraint(equalToConstant: 1),
            self.hiddenWebViewHost.leadingAnchor.constraint(equalTo: contentView.leadingAnchor),
            self.hiddenWebViewHost.bottomAnchor.constraint(equalTo: contentView.bottomAnchor),

            rootStack.topAnchor.constraint(equalTo: contentView.topAnchor, constant: 14),
            rootStack.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: 14),
            rootStack.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -14),
            rootStack.bottomAnchor.constraint(equalTo: contentView.bottomAnchor, constant: -14),
        ])
    }

    private func startUIStatePolling() {
        self.refreshTimer?.invalidate()
        self.refreshTimer = Timer.scheduledTimer(withTimeInterval: 0.35, repeats: true) { [weak self] _ in
            Task { @MainActor in
                self?.refreshUI()
            }
        }
        self.refreshUI()
    }

    func refreshUI() {
        self.syncSingletonWebViewHost()

        // Auth state
        switch self.authService.state {
        case .initializing:
            self.statusLabel.stringValue = "Checking YouTube Music session..."
            self.authButton.title = "Sign In"
            self.authButton.isEnabled = false
        case .loggedOut:
            self.statusLabel.stringValue = "Guest Mode (Sign in for Library & Premium audio)"
            self.authButton.title = "Sign In to Google"
            self.authButton.isEnabled = true
        case .loggingIn:
            self.statusLabel.stringValue = "Signing in..."
            self.authButton.title = "Signing In..."
            self.authButton.isEnabled = false
        case .loggedIn:
            let accountName = self.accountService.currentAccount?.name ?? "Signed In"
            self.statusLabel.stringValue = "YouTube Music: \(accountName)"
            self.authButton.title = "Sign Out"
            self.authButton.isEnabled = true
        }

        // EQ status
        self.eqToggleButton.state = self.equalizerService.settings.isEnabled ? .on : .off
        switch self.equalizerService.status {
        case .off:
            self.eqStatusLabel.stringValue = "EQ: Off"
        case .active:
            self.eqStatusLabel.stringValue = "EQ: Active"
        case .standby:
            self.eqStatusLabel.stringValue = "EQ: Standby"
        case .permissionNeeded:
            self.eqStatusLabel.stringValue = "EQ: Needs Audio Permission"
        case .error:
            self.eqStatusLabel.stringValue = "EQ: Error"
        }

        // Now playing
        if let track = self.playerService.currentTrack {
            let stateBadge = self.playerService.isPlaying ? "▶" : "⏸"
            self.nowPlayingLabel.stringValue = "\(stateBadge) \(track.artistsDisplay) - \(track.title)"
        } else {
            self.nowPlayingLabel.stringValue = "Not Playing — Double-click a track to play"
        }

        self.playPauseButton.title = self.playerService.isPlaying ? "Pause" : "Play"

        let duration = max(self.playerService.duration, 0)
        let progress = max(self.playerService.progress, 0)
        self.timeLabel.stringValue = "\(Self.formatTime(progress)) / \(Self.formatTime(duration))"
        if !self.isUserScrubbing {
            self.progressSlider.maxValue = max(duration, 1)
            self.progressSlider.doubleValue = min(progress, max(duration, 1))
        }
    }

    @objc private func handleAuthButton() {
        if self.authService.state.isLoggedIn {
            Task { @MainActor in
                _ = await self.authService.signOut()
                self.playerService.clearPlaybackForSignOut()
                self.syncSingletonWebViewHost()
                self.refreshUI()
            }
            return
        }

        let controller = WenampLoginWindowController(
            authService: self.authService,
            accountService: self.accountService,
            webKitManager: self.webKitManager
        ) { [weak self] in
            self?.syncSingletonWebViewHost()
            self?.refreshUI()
        }
        self.loginWindowController = controller
        controller.present()
    }

    @objc private func handleEQToggle() {
        self.equalizerService.settings.isEnabled = (self.eqToggleButton.state == .on)
        self.refreshUI()
    }

    @objc private func handleSearch() {
        let query = self.searchField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return }

        self.statusLabel.stringValue = "Searching \"\(query)\"..."
        Task { @MainActor in
            do {
                let response = try await self.ytMusicClient.search(query: query)
                let combined = response.songs + response.videos
                self.songs = combined
                self.tableView.reloadData()
                self.statusLabel.stringValue = "Found \(combined.count) tracks for \"\(query)\""
            } catch {
                self.statusLabel.stringValue = "Search failed: \(error.localizedDescription)"
            }
        }
    }

    @objc private func handleTableDoubleClick() {
        let row = self.tableView.clickedRow
        guard row >= 0, row < self.songs.count else { return }
        let selectedSong = self.songs[row]
        self.syncSingletonWebViewHost()
        Task { @MainActor in
            await self.playerService.play(song: selectedSong)
            self.equalizerService.retryStartIfEnabled()
            self.refreshUI()
        }
    }

    @objc private func handlePlayPause() {
        Task { @MainActor in
            await self.playerService.playPause()
            if self.playerService.isPlaying {
                self.equalizerService.retryStartIfEnabled()
            }
            self.refreshUI()
        }
    }

    @objc private func handleStop() {
        Task { @MainActor in
            await self.playerService.stop()
            self.refreshUI()
        }
    }

    @objc private func handlePrev() {
        Task { @MainActor in
            await self.playerService.previous()
            self.refreshUI()
        }
    }

    @objc private func handleNext() {
        Task { @MainActor in
            await self.playerService.next()
            self.refreshUI()
        }
    }

    @objc private func handleSeekSlider() {
        let target = self.progressSlider.doubleValue
        Task { @MainActor in
            await self.playerService.seek(to: target)
        }
    }

    @objc private func handleVolumeSlider() {
        let vol = self.volumeSlider.doubleValue
        Task { @MainActor in
            await self.playerService.setVolume(vol)
        }
    }

    // MARK: - NSTableViewDataSource & NSTableViewDelegate

    func numberOfRows(in _: NSTableView) -> Int {
        self.songs.count
    }

    func tableView(_: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        guard row >= 0, row < self.songs.count, let colId = tableColumn?.identifier.rawValue else {
            return nil
        }
        let song = self.songs[row]
        let text: String = switch colId {
        case "title": song.title
        case "artist": song.artistsDisplay
        case "duration": song.durationDisplay
        default: ""
        }
        let cell = NSTextField(labelWithString: text)
        cell.lineBreakMode = .byTruncatingTail
        return cell
    }

    private static func formatTime(_ seconds: TimeInterval) -> String {
        guard seconds.isFinite, seconds >= 0 else { return "0:00" }
        let total = Int(seconds)
        return String(format: "%d:%02d", total / 60, total % 60)
    }
}
