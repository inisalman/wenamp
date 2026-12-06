import AppKit
import Foundation
import UniformTypeIdentifiers
import WinampSkinEngine

/// Orchestrates the single unified Wenamp Landscape workstation window (`WenampUnifiedWindow`),
/// Jump to File & Skin Switcher modal popovers, custom Brand About dialog, Always-on-Top,
/// classic Winamp hotkeys, Menu Bar status item, and layout persistence.
@MainActor
final class WenampWindowCoordinator: NSObject {
    private enum PrefKeys {
        static let scaleMode = "wenamp.landscape.scaleMode"
        static let layoutMode = "wenamp.landscape.layoutMode"
        static let alwaysOnTop = "wenamp.landscape.alwaysOnTop"
        static let showEQ = "wenamp.landscape.showEQ"
    }

    let playbackCoordinator: WenampPlaybackCoordinator
    let lastFMService: LastFMService?

    let playerController: LandscapePlayerController
    let eqDrawerController: LandscapeEQDrawerController
    let workspaceController: LandscapeWorkspaceController

    let unifiedWindow: WenampUnifiedWindow
    let jumpToFileWindow: JumpToFileWindow
    let skinSwitcherWindow: SkinSwitcherWindow
    let videoPiPWindow: WenampVideoPiPWindow
    private var preferencesWindow: WenampPreferencesWindow?
    private var aboutWindow: WenampAboutWindow?

    private(set) var isAlwaysOnTop: Bool = false

    private var statusItem: NSStatusItem?
    private var lastCookieFreeMode: Bool?
    private var observers: [NSObjectProtocol] = []

    init(playbackCoordinator: WenampPlaybackCoordinator, lastFMService: LastFMService? = nil) {
        self.playbackCoordinator = playbackCoordinator
        self.lastFMService = lastFMService

        self.playerController = LandscapePlayerController(coordinator: playbackCoordinator)
        self.eqDrawerController = LandscapeEQDrawerController(coordinator: playbackCoordinator)
        self.workspaceController = LandscapeWorkspaceController(coordinator: playbackCoordinator)

        self.unifiedWindow = WenampUnifiedWindow(
            playerController: self.playerController,
            eqDrawerController: self.eqDrawerController,
            workspaceController: self.workspaceController
        )

        self.jumpToFileWindow = JumpToFileWindow(coordinator: playbackCoordinator, initialOrigin: NSPoint(x: 200, y: 300))
        self.skinSwitcherWindow = SkinSwitcherWindow(initialOrigin: NSPoint(x: 240, y: 340))
        self.videoPiPWindow = WenampVideoPiPWindow(initialOrigin: NSPoint(x: 96, y: 96))

        super.init()

        self.playbackCoordinator.ensureWebViewHostAttached = { [weak self] in
            self?.syncSingletonWebViewHost()
        }

        self.wireCallbacks()
        self.observeNotifications()
        self.setupStatusBarItem()
        self.restorePersistedPreferences()
    }

    isolated deinit {
        for token in self.observers {
            NotificationCenter.default.removeObserver(token)
        }
    }

    var isDoubleSize: Bool {
        self.unifiedWindow.scaleMode == .large
    }

    // MARK: - Startup Presentation

    func showInitialWindows() {
        SkinManager.shared.restorePersistedSkin()
        self.applySkinToAllPanels()
        self.applyThemeToAllWindows()
        self.syncSingletonWebViewHost()

        self.unifiedWindow.relayoutPanels(recenterOnScreen: true)
        self.unifiedWindow.makeKeyAndOrderFront(nil)
        self.workspaceController.loadInitialContentIfNeeded()
        NSApplication.shared.activate(ignoringOtherApps: true)
    }

    func showAllCoreWindows() {
        self.unifiedWindow.makeKeyAndOrderFront(nil)
        self.workspaceController.loadInitialContentIfNeeded()
        NSApplication.shared.activate(ignoringOtherApps: true)
    }

    func showAboutPanel() {
        let about = self.aboutWindow ?? WenampAboutWindow()
        self.aboutWindow = about
        about.applyThemeAppearance()
        self.centerModalWindow(about, over: self.unifiedWindow)
        about.makeKeyAndOrderFront(nil)
    }

    func openPreferences() {
        let prefs: WenampPreferencesWindow
        if let existing = self.preferencesWindow {
            prefs = existing
        } else {
            let created = WenampPreferencesWindow(
                playbackCoordinator: self.playbackCoordinator,
                lastFMService: self.lastFMService,
                currentScaleProvider: { [weak self] in self?.unifiedWindow.scaleMode ?? .normal },
                currentLayoutProvider: { [weak self] in self?.unifiedWindow.layoutMode ?? .landscape },
                currentAlwaysOnTopProvider: { [weak self] in self?.isAlwaysOnTop ?? false }
            )
            created.onSelectTheme = { [weak self] mode in self?.setThemeMode(mode) }
            created.onSelectScale = { [weak self] mode in self?.setScaleMode(mode) }
            created.onSelectLayout = { [weak self] mode in self?.setLayoutMode(mode) }
            created.onToggleAlwaysOnTop = { [weak self] enabled in self?.setAlwaysOnTop(enabled) }
            created.onOpenSkinSwitcher = { [weak self] in self?.openSkinSwitcher() }
            created.onOpenGoogleSignIn = { [weak self] in self?.workspaceController.openGoogleSignInFlow() }
            created.onAccountSwitched = { [weak self] in
                self?.workspaceController.refreshChromeState()
                self?.workspaceController.selectSection(self?.workspaceController.activeSection ?? .home, switchToCatalog: false)
            }
            self.preferencesWindow = created
            prefs = created
        }
        prefs.level = self.isAlwaysOnTop ? .floating : .modalPanel
        prefs.applyThemeAppearance()
        prefs.refreshAll()
        self.centerModalWindow(prefs, over: self.unifiedWindow)
        prefs.makeKeyAndOrderFront(nil)
    }

    func refreshPreferences() {
        self.preferencesWindow?.refreshAll()
    }

    func setLayoutMode(_ mode: WenampLayoutMode) {
        guard self.unifiedWindow.layoutMode != mode else { return }
        if self.playerController.isShaded {
            self.playerController.setShaded(false)
        }
        self.unifiedWindow.layoutMode = mode
        UserDefaults.standard.set(mode.rawValue, forKey: PrefKeys.layoutMode)
        self.unifiedWindow.relayoutPanels()
        self.syncSingletonWebViewHost()
        self.preferencesWindow?.refreshAll()
    }

    func toggleCompactDeck() {
        let next: WenampLayoutMode = (self.unifiedWindow.layoutMode == .compactDeck) ? .landscape : .compactDeck
        self.setLayoutMode(next)
    }

    private func ensureLandscapeExpanded() {
        var needsRelayout = false
        if self.playerController.isShaded {
            self.playerController.setShaded(false)
            needsRelayout = true
        }
        if self.unifiedWindow.layoutMode == .compactDeck {
            self.unifiedWindow.layoutMode = .landscape
            UserDefaults.standard.set(WenampLayoutMode.landscape.rawValue, forKey: PrefKeys.layoutMode)
            needsRelayout = true
            self.preferencesWindow?.refreshAll()
        }
        if needsRelayout {
            self.unifiedWindow.relayoutPanels()
        }
    }

    func openExternalPlaylistOrAlbum(id: String, title: String) {
        self.ensureLandscapeExpanded()
        self.unifiedWindow.makeKeyAndOrderFront(nil)
        self.workspaceController.openExternalPlaylistOrAlbum(id: id, title: title)
        NSApplication.shared.activate(ignoringOtherApps: true)
    }

    func openExternalArtist(id: String) {
        self.ensureLandscapeExpanded()
        self.unifiedWindow.makeKeyAndOrderFront(nil)
        self.workspaceController.openExternalArtist(id: id)
        NSApplication.shared.activate(ignoringOtherApps: true)
    }

    func presentClutterOptionsMenu(from anchor: NSView) {
        let menu = NSMenu(title: "Options")
        menu.addItem(self.menuItem("Preferences... (Cmd+,)", #selector(self.mbOpenPreferences)))
        menu.addItem(self.menuItem("Skin Switcher...", #selector(self.mbOpenSkins)))
        menu.addItem(.separator())
        let compactItem = self.menuItem("Compact Deck (Player Only)", #selector(self.mbToggleCompactDeck))
        compactItem.state = (self.unifiedWindow.layoutMode == .compactDeck) ? .on : .off
        menu.addItem(compactItem)
        let themeTitle = WenampThemeManager.shared.isLight ? "Switch to Dark Theme" : "Switch to Light Theme"
        menu.addItem(self.menuItem(themeTitle, #selector(self.mbToggleTheme)))
        menu.popUp(positioning: nil, at: NSPoint(x: 0, y: anchor.bounds.height + 2), in: anchor)
    }

    func toggleTheme() {
        WenampThemeManager.shared.toggleDarkLight()
    }

    func setThemeMode(_ mode: WenampThemeMode) {
        WenampThemeManager.shared.setMode(mode)
    }

    func applyThemeToAllWindows() {
        self.unifiedWindow.applyThemeAppearance()
        self.jumpToFileWindow.applyThemeAppearance()
        self.skinSwitcherWindow.applyThemeAppearance()
        self.videoPiPWindow.applyThemeAppearance()
        self.preferencesWindow?.applyThemeAppearance()
        self.aboutWindow?.applyThemeAppearance()
        self.playerController.updateThemeButtonAppearance()
        self.playerController.refreshAll()
        self.eqDrawerController.refreshAll()
        self.workspaceController.frameView.applyThemeAppearance()
        self.workspaceController.refreshAll()
    }

    func syncSingletonWebViewHost() {
        let usesCookieFree = self.playbackCoordinator.authService.shouldUseCookieFreePlaybackDataStore
        let needsCreate = (self.lastCookieFreeMode != usesCookieFree) || (SingletonPlayerWebView.shared.webView == nil)
        if needsCreate {
            self.lastCookieFreeMode = usesCookieFree
            _ = SingletonPlayerWebView.shared.getWebView(
                webKitManager: self.playbackCoordinator.webKitManager,
                playerService: self.playbackCoordinator.playerService,
                usesCookieFreeDataStore: usesCookieFree
            )
        }

        let hasStreamVideo = (self.playbackCoordinator.currentTrack?.song != nil)
        let targetContainer: NSView
        let targetMode: SingletonPlayerWebView.DisplayMode

        if self.videoPiPWindow.isVisible, hasStreamVideo {
            targetContainer = self.videoPiPWindow.videoStageContainer
            targetMode = .video
        } else if self.workspaceController.paneMode == .video,
                  !self.playerController.isShaded,
                  self.unifiedWindow.layoutMode == .landscape,
                  self.unifiedWindow.isVisible,
                  hasStreamVideo
        {
            targetContainer = self.workspaceController.frameView.videoView.videoStageContainer
            targetMode = .video
        } else {
            targetContainer = self.unifiedWindow.hiddenWebViewHost
            targetMode = .hidden
        }

        let containerChanged = (SingletonPlayerWebView.shared.webView?.superview !== targetContainer)
        SingletonPlayerWebView.shared.ensureInHierarchy(container: targetContainer)
        SingletonPlayerWebView.shared.updateDisplayMode(targetMode)
        if containerChanged, targetMode == .video {
            SingletonPlayerWebView.shared.refreshVideoModeCSS()
        }
    }

    // MARK: - Panel & View Toggles

    func toggleEqualizer() {
        if self.playerController.isShaded {
            self.playerController.setShaded(false)
        }
        self.unifiedWindow.showEQ.toggle()
        UserDefaults.standard.set(self.unifiedWindow.showEQ, forKey: PrefKeys.showEQ)
        if self.unifiedWindow.showEQ {
            self.eqDrawerController.refreshAll()
        }
        self.unifiedWindow.relayoutPanels()
    }

    func togglePlaylist() {
        let wasCompact = (self.unifiedWindow.layoutMode == .compactDeck)
        self.ensureLandscapeExpanded()
        if wasCompact {
            self.workspaceController.setPaneMode(.queue)
        } else {
            self.workspaceController.toggleQueuePane()
        }
        self.unifiedWindow.syncPlayerToggleLEDs()
    }

    func toggleMediaLibrary() {
        self.ensureLandscapeExpanded()
        self.workspaceController.setPaneMode(.catalog)
        self.workspaceController.loadInitialContentIfNeeded()
        self.unifiedWindow.syncPlayerToggleLEDs()
    }

    func toggleLyrics() {
        let wasCompact = (self.unifiedWindow.layoutMode == .compactDeck)
        self.ensureLandscapeExpanded()
        if wasCompact {
            self.workspaceController.setPaneMode(.lyrics)
        } else {
            self.workspaceController.toggleLyricsPane()
        }
        self.unifiedWindow.syncPlayerToggleLEDs()
        self.syncSingletonWebViewHost()
    }

    func toggleVideo() {
        let wasCompact = (self.unifiedWindow.layoutMode == .compactDeck)
        self.ensureLandscapeExpanded()
        if wasCompact {
            self.workspaceController.setPaneMode(.video)
        } else {
            self.workspaceController.toggleVideoPane()
        }
        self.unifiedWindow.syncPlayerToggleLEDs()
        self.syncSingletonWebViewHost()
    }

    func toggleFloatingVideoPiP() {
        if self.videoPiPWindow.isVisible {
            self.closeFloatingVideoPiP(dockToVideoPane: true)
        } else {
            self.openFloatingVideoPiP()
        }
    }

    private func openFloatingVideoPiP() {
        let title = self.playbackCoordinator.currentTrack?.displayLine ?? "Wenamp Video"
        self.videoPiPWindow.updatePlaybackInfo(title: title, isPlaying: self.playbackCoordinator.isPlaying)
        self.videoPiPWindow.applyThemeAppearance()
        self.videoPiPWindow.orderFront(nil)
        self.workspaceController.isFloatingPiPActive = true
        self.syncSingletonWebViewHost()
    }

    private func closeFloatingVideoPiP(dockToVideoPane: Bool) {
        self.videoPiPWindow.orderOut(nil)
        self.workspaceController.isFloatingPiPActive = false
        if dockToVideoPane {
            self.ensureLandscapeExpanded()
            self.workspaceController.setPaneMode(.video)
        }
        self.syncSingletonWebViewHost()
    }

    func openJumpToFile() {
        let scale = max(1.5, self.unifiedWindow.effectiveScale)
        self.jumpToFileWindow.setUIScale(scale)
        self.centerModalWindow(self.jumpToFileWindow, over: self.unifiedWindow)
        self.jumpToFileWindow.present(restoringFocusTo: self.unifiedWindow)
    }

    func openSkinSwitcher() {
        let scale = max(1.5, self.unifiedWindow.effectiveScale)
        self.skinSwitcherWindow.setUIScale(scale)
        self.skinSwitcherWindow.reloadSkins()
        self.centerModalWindow(self.skinSwitcherWindow, over: self.unifiedWindow)
        self.skinSwitcherWindow.makeKeyAndOrderFront(nil)
    }

    func toggleDoubleSize() {
        let next: WenampScaleMode = (self.unifiedWindow.scaleMode == .large) ? .normal : .large
        self.setScaleMode(next)
    }

    func setScaleMode(_ mode: WenampScaleMode) {
        self.unifiedWindow.scaleMode = mode
        UserDefaults.standard.set(mode.rawValue, forKey: PrefKeys.scaleMode)
        self.unifiedWindow.relayoutPanels()
        self.preferencesWindow?.refreshAll()
    }

    func toggleAlwaysOnTop() {
        self.setAlwaysOnTop(!self.isAlwaysOnTop)
    }

    func setAlwaysOnTop(_ enabled: Bool) {
        self.isAlwaysOnTop = enabled
        UserDefaults.standard.set(enabled, forKey: PrefKeys.alwaysOnTop)
        let level: NSWindow.Level = enabled ? .floating : .normal
        self.unifiedWindow.level = level
        self.jumpToFileWindow.level = enabled ? .floating : .modalPanel
        self.skinSwitcherWindow.level = enabled ? .floating : .modalPanel
        self.preferencesWindow?.level = enabled ? .floating : .modalPanel
        self.aboutWindow?.level = enabled ? .floating : .modalPanel
        self.unifiedWindow.syncPlayerToggleLEDs()
        self.preferencesWindow?.refreshAll()
    }

    private func centerModalWindow(_ modal: NSWindow, over parent: NSWindow) {
        let pf = parent.frame
        let mf = modal.frame
        let x = (pf.midX - mf.width / 2.0).rounded()
        let y = (pf.midY - mf.height / 2.0).rounded()
        modal.setFrameOrigin(NSPoint(x: x, y: y))
    }

    // MARK: - File, URL & Skin Opening

    func handleIncomingURLs(_ urls: [URL]) {
        var skinURLs: [URL] = []
        var audioURLs: [URL] = []

        for url in urls {
            let ext = url.pathExtension.lowercased()
            if ext == "wsz" || ext == "zip" {
                skinURLs.append(url)
            } else {
                audioURLs.append(url)
            }
        }

        if let skinURL = skinURLs.last {
            Task { @MainActor in
                try? await SkinManager.shared.installAndLoadSkin(from: skinURL)
                self.applySkinToAllPanels()
                self.skinSwitcherWindow.reloadSkins()
            }
        }

        if !audioURLs.isEmpty {
            self.playbackCoordinator.enqueueLocalURLs(audioURLs, autoPlay: true)
        }
    }

    func presentOpenFilePicker() {
        let panel = NSOpenPanel()
        panel.title = "Open Audio, Playlist (.cue / .m3u / .pls), or Winamp Skin (.wsz)"
        panel.canChooseFiles = true
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = true
        var types: [UTType] = [.audio, .mp3, .wav, .aiff, .mpeg4Audio, .zip]
        for ext in ["flac", "alac", "cue", "m3u", "m3u8", "pls", "wsz"] {
            if let t = UTType(filenameExtension: ext) {
                types.append(t)
            }
        }
        panel.allowedContentTypes = types
        guard panel.runModal() == .OK else { return }
        self.handleIncomingURLs(panel.urls)
    }

    func presentAddYouTubeURLPrompt() {
        let alert = NSAlert()
        alert.messageText = "Play YouTube / YouTube Music URL"
        alert.informativeText = "Paste a YouTube Music or YouTube track URL (or 11-character video ID)."
        alert.addButton(withTitle: "Play")
        alert.addButton(withTitle: "Cancel")

        let input = NSTextField(frame: NSRect(x: 0, y: 0, width: 320, height: 24))
        input.placeholderString = "https://music.youtube.com/watch?v=..."
        alert.accessoryView = input
        alert.window.initialFirstResponder = input

        if alert.runModal() == .alertFirstButtonReturn {
            self.playbackCoordinator.openURLString(input.stringValue)
        }
    }

    func showTrackInfoAlert() {
        let alert = NSAlert()
        if let track = self.playbackCoordinator.currentTrack {
            alert.messageText = track.title
            var lines: [String] = [
                "Artist: \(track.artist)",
                "Album: \(track.album.isEmpty ? "Unknown" : track.album)",
                "Source: \(track.sourceBadge)",
                "Duration: \(WenampTrack.formatTime(self.playbackCoordinator.duration))",
            ]
            if let kbps = track.bitrateKbps {
                lines.append("Bitrate: \(kbps) kbps")
            }
            if let khz = track.sampleRateKHz {
                lines.append("Sample Rate: \(khz) kHz (\(track.isStereo ? "Stereo" : "Mono"))")
            }
            if let song = track.song {
                lines.append("Video ID: \(song.videoId)")
            } else if let local = track.localTrack {
                lines.append("File: \(local.url.path)")
            }
            alert.informativeText = lines.joined(separator: "\n")
        } else {
            alert.messageText = "No Track Loaded"
            alert.informativeText = "Search YouTube Music in Media Library or drop audio files onto Wenamp."
        }
        alert.addButton(withTitle: "OK")
        alert.runModal()
    }

    // MARK: - Classic Winamp Keyboard Shortcuts

    private func handleClassicHotkey(_ event: NSEvent) -> Bool {
        let mods = event.modifierFlags.intersection([.command, .option, .control, .shift])
        let chars = (event.charactersIgnoringModifiers ?? "").lowercased()

        if mods == [.command, .shift], chars == "d" {
            self.toggleDoubleSize()
            return true
        }
        if mods == [.command, .shift], chars == "l" {
            self.toggleTheme()
            return true
        }
        if mods == [.command], chars == "," {
            self.openPreferences()
            return true
        }
        if mods == [.command], chars == "t" {
            self.toggleAlwaysOnTop()
            return true
        }
        if mods == [.command], chars == "f" {
            self.ensureLandscapeExpanded()
            self.workspaceController.focusSearch()
            return true
        }
        if mods == [.command], chars == "i" {
            self.showTrackInfoAlert()
            return true
        }
        if mods == [.command], chars == "o" {
            self.presentOpenFilePicker()
            return true
        }

        if mods == [.option] {
            switch event.keyCode {
            case 14: self.togglePlaylist(); return true     // E -> Queue view
            case 5: self.toggleEqualizer(); return true     // G -> EQ drawer
            case 37: self.toggleMediaLibrary(); return true // L -> Media Library view
            case 16: self.toggleLyrics(); return true       // Y -> Synced Lyrics view
            case 9: self.toggleVideo(); return true         // V -> Video / MV view
            default: break
            }
        }

        if mods.isEmpty {
            switch chars {
            case "z": self.playbackCoordinator.previous(); return true
            case "x": self.playbackCoordinator.play(); return true
            case "c": self.playbackCoordinator.playPause(); return true
            case "v": self.playbackCoordinator.stop(); return true
            case "b": self.playbackCoordinator.next(); return true
            case "j": self.openJumpToFile(); return true
            case " ": self.playbackCoordinator.playPause(); return true
            default: break
            }

            switch event.keyCode {
            case 123: self.playbackCoordinator.seekBy(delta: -5); return true
            case 124: self.playbackCoordinator.seekBy(delta: 5); return true
            case 126: self.playbackCoordinator.setVolume(self.playbackCoordinator.volume + 0.05); return true
            case 125: self.playbackCoordinator.setVolume(self.playbackCoordinator.volume - 0.05); return true
            default: break
            }
        }

        return false
    }

    // MARK: - Wiring & Observers

    private func wireCallbacks() {
        for window in [self.unifiedWindow, self.jumpToFileWindow, self.skinSwitcherWindow, self.videoPiPWindow] as [WenampBorderlessWindow] {
            window.onKeyEvent = { [weak self] event in
                self?.handleClassicHotkey(event) ?? false
            }
            window.onDroppedURLs = { [weak self] urls in
                self?.handleIncomingURLs(urls)
            }
            window.onDroppedText = { [weak self] text in
                self?.playbackCoordinator.openURLString(text)
            }
        }

        // Main Player bar
        self.playerController.onToggleEQ = { [weak self] in self?.toggleEqualizer() }
        self.playerController.onTogglePL = { [weak self] in self?.togglePlaylist() }
        self.playerController.onToggleML = { [weak self] in self?.toggleMediaLibrary() }
        self.playerController.onToggleTheme = { [weak self] in self?.toggleTheme() }
        self.playerController.onToggleShade = { [weak self] in
            guard let self else { return }
            self.playerController.setShaded(!self.playerController.isShaded)
            self.unifiedWindow.relayoutPanels()
            self.syncSingletonWebViewHost()
        }
        self.playerController.onMinimizeRequested = { [weak self] in self?.unifiedWindow.miniaturize(nil) }
        self.playerController.onOpenSkinSwitcher = { [weak self] in self?.openSkinSwitcher() }
        self.playerController.onOpenOptionsMenu = { [weak self] anchor in self?.presentClutterOptionsMenu(from: anchor) }
        self.playerController.onToggleAlwaysOnTop = { [weak self] in self?.toggleAlwaysOnTop() }
        self.playerController.onShowTrackInfo = { [weak self] in self?.showTrackInfoAlert() }
        self.playerController.onToggleDoubleSize = { [weak self] in self?.toggleDoubleSize() }
        self.playerController.onOpenFilePicker = { [weak self] in self?.presentOpenFilePicker() }
        self.playerController.onCloseRequested = { [weak self] in
            self?.unifiedWindow.orderOut(nil)
            self?.jumpToFileWindow.orderOut(nil)
            self?.skinSwitcherWindow.orderOut(nil)
            self?.preferencesWindow?.orderOut(nil)
        }

        // Collapsible EQ drawer
        self.eqDrawerController.onCloseRequested = { [weak self] in self?.toggleEqualizer() }

        // Shared Library / Catalog / Queue / Lyrics / Video workspace
        self.workspaceController.onPaneModeChanged = { [weak self] _ in
            self?.unifiedWindow.syncPlayerToggleLEDs()
            self?.syncSingletonWebViewHost()
        }
        self.workspaceController.onOpenFilePicker = { [weak self] in self?.presentOpenFilePicker() }
        self.workspaceController.onPromptYouTubeURL = { [weak self] in self?.presentAddYouTubeURLPrompt() }
        self.workspaceController.onOpenJumpToFile = { [weak self] in self?.openJumpToFile() }
        self.workspaceController.onToggleFloatingPiP = { [weak self] in self?.toggleFloatingVideoPiP() }
        self.workspaceController.onTriggerNativePiP = {
            SingletonPlayerWebView.shared.toggleNativePictureInPicture()
        }
        self.workspaceController.onAuthStateChanged = { [weak self] in
            self?.preferencesWindow?.refreshAll()
        }

        // Floating Video PiP window controls
        self.videoPiPWindow.onDockBack = { [weak self] in
            self?.closeFloatingVideoPiP(dockToVideoPane: true)
        }
        self.videoPiPWindow.onClosePiP = { [weak self] in
            self?.closeFloatingVideoPiP(dockToVideoPane: false)
        }
        self.videoPiPWindow.onPrev = { [weak self] in self?.playbackCoordinator.previous() }
        self.videoPiPWindow.onPlayPause = { [weak self] in self?.playbackCoordinator.playPause() }
        self.videoPiPWindow.onNext = { [weak self] in self?.playbackCoordinator.next() }

        // Popovers
        self.jumpToFileWindow.onSearchYouTubeMusic = { [weak self] query in
            guard let self else { return }
            self.ensureLandscapeExpanded()
            self.workspaceController.focusSearch(withQuery: query)
        }
        self.skinSwitcherWindow.onSkinChanged = { [weak self] in self?.applySkinToAllPanels() }

        for modal in [self.jumpToFileWindow, self.skinSwitcherWindow] as [WenampBorderlessWindow] {
            var startMouse: NSPoint?
            var startOrigin: NSPoint?
            let onBegan: (NSPoint) -> Void = { pt in
                startMouse = pt
                startOrigin = modal.frame.origin
            }
            let onMoved: (NSPoint) -> Void = { pt in
                guard let sm = startMouse, let so = startOrigin else { return }
                modal.setFrameOrigin(NSPoint(x: so.x + (pt.x - sm.x), y: so.y + (pt.y - sm.y)))
            }
            let onEnded: () -> Void = {
                startMouse = nil
                startOrigin = nil
            }
            if let jump = modal as? JumpToFileWindow {
                jump.onDragBegan = onBegan
                jump.onDragMoved = onMoved
                jump.onDragEnded = onEnded
            } else if let skin = modal as? SkinSwitcherWindow {
                skin.onDragBegan = onBegan
                skin.onDragMoved = onMoved
                skin.onDragEnded = onEnded
            }
        }
    }

    private func observeNotifications() {
        let nc = NotificationCenter.default

        self.observers.append(nc.addObserver(
            forName: .wenampPlaybackStateDidUpdate,
            object: self.playbackCoordinator,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.refreshAllVisiblePanels()
            }
        })

        self.observers.append(nc.addObserver(
            forName: .wenampVisualizerFrameDidUpdate,
            object: self.playbackCoordinator,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.playbackCoordinator.isVisualizerVisible = self.unifiedWindow.isVisible
                if self.unifiedWindow.isVisible {
                    self.playerController.refreshVisualizer(self.playbackCoordinator.visualizerFrame)
                }
            }
        })

        self.observers.append(nc.addObserver(
            forName: .wenampQueueDidUpdate,
            object: self.playbackCoordinator,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.workspaceController.refreshQueue()
                if self?.jumpToFileWindow.isVisible == true {
                    self?.jumpToFileWindow.reloadMatches()
                }
            }
        })

        self.observers.append(nc.addObserver(
            forName: .wenampSkinDidChange,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.applySkinToAllPanels()
            }
        })

        self.observers.append(nc.addObserver(
            forName: .wenampThemeDidChange,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.applyThemeToAllWindows()
            }
        })
    }

    private func refreshAllVisiblePanels() {
        self.syncSingletonWebViewHost()
        self.playbackCoordinator.isVisualizerVisible = self.unifiedWindow.isVisible
        if self.videoPiPWindow.isVisible {
            let title = self.playbackCoordinator.currentTrack?.displayLine ?? "Wenamp Video"
            self.videoPiPWindow.updatePlaybackInfo(title: title, isPlaying: self.playbackCoordinator.isPlaying)
        }
        guard self.unifiedWindow.isVisible else { return }
        self.playerController.refreshAll()
        if self.unifiedWindow.showEQ {
            self.eqDrawerController.refreshAll()
        }
        self.workspaceController.refreshAll()
    }

    private func applySkinToAllPanels() {
        self.unifiedWindow.applySkinAppearance()
        self.playerController.refreshSkinDisplay()
        self.playerController.refreshAll()
        self.eqDrawerController.refreshAll()
        self.workspaceController.refreshAll()
    }

    private func restorePersistedPreferences() {
        let defaults = UserDefaults.standard
        if let rawScale = defaults.string(forKey: PrefKeys.scaleMode),
           let mode = WenampScaleMode(rawValue: rawScale)
        {
            self.unifiedWindow.scaleMode = mode
        } else {
            self.unifiedWindow.scaleMode = .normal
        }

        if let rawLayout = defaults.string(forKey: PrefKeys.layoutMode),
           let layout = WenampLayoutMode(rawValue: rawLayout)
        {
            self.unifiedWindow.layoutMode = layout
        } else {
            self.unifiedWindow.layoutMode = .landscape
        }

        // EQ stays collapsed by default on initial launch per Wenamp Landscape spec
        self.unifiedWindow.showEQ = defaults.object(forKey: PrefKeys.showEQ) as? Bool ?? false

        if defaults.bool(forKey: PrefKeys.alwaysOnTop) {
            self.setAlwaysOnTop(true)
        }
    }

    // MARK: - Menu Bar Controller (official Wenamp W brand mark)

    private func setupStatusBarItem() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        if let button = item.button {
            button.image = WenampIcon.brandMark.templateImage(size: NSSize(width: 16, height: 16))
            button.toolTip = "Wenamp"
        }
        let menu = NSMenu(title: "Wenamp")
        menu.delegate = self
        item.menu = menu
        self.statusItem = item
    }
}

extension WenampWindowCoordinator: NSMenuDelegate {
    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()

        let nowPlayingTitle = self.playbackCoordinator.currentTrack?.displayLine ?? "Wenamp - Idle"
        let header = NSMenuItem(title: nowPlayingTitle, action: nil, keyEquivalent: "")
        header.isEnabled = false
        menu.addItem(header)
        menu.addItem(.separator())

        menu.addItem(self.menuItem(self.playbackCoordinator.isPlaying ? "Pause" : "Play", #selector(self.mbPlayPause)))
        menu.addItem(self.menuItem("Next Track", #selector(self.mbNext)))
        menu.addItem(self.menuItem("Previous Track", #selector(self.mbPrev)))
        menu.addItem(.separator())

        menu.addItem(self.menuItem("Show Wenamp", #selector(self.mbShowAll)))

        let eqItem = self.menuItem("Equalizer Drawer (Alt+G)", #selector(self.mbToggleEQ))
        eqItem.state = self.unifiedWindow.showEQ ? .on : .off
        menu.addItem(eqItem)

        let plItem = self.menuItem("Queue View (Alt+E)", #selector(self.mbTogglePL))
        plItem.state = (self.workspaceController.paneMode == .queue) ? .on : .off
        menu.addItem(plItem)

        let mlItem = self.menuItem("Catalog View (Alt+L)", #selector(self.mbToggleML))
        mlItem.state = (self.workspaceController.paneMode == .catalog) ? .on : .off
        menu.addItem(mlItem)

        let lyItem = self.menuItem("Synced Lyrics (Alt+Y)", #selector(self.mbToggleLyrics))
        lyItem.state = (self.workspaceController.paneMode == .lyrics) ? .on : .off
        menu.addItem(lyItem)

        let vidItem = self.menuItem("Video / MV (Alt+V)", #selector(self.mbToggleVideo))
        vidItem.state = (self.workspaceController.paneMode == .video || self.videoPiPWindow.isVisible) ? .on : .off
        menu.addItem(vidItem)

        menu.addItem(self.menuItem("Jump to File (J)", #selector(self.mbJump)))
        menu.addItem(.separator())

        let themeMenuItem = NSMenuItem(title: "Theme", action: nil, keyEquivalent: "")
        let themeSub = NSMenu(title: "Theme")
        for mode in WenampThemeMode.allCases {
            let item = NSMenuItem(title: mode.displayName, action: #selector(self.mbSelectTheme(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = mode.rawValue
            item.state = (WenampThemeManager.shared.mode == mode) ? .on : .off
            themeSub.addItem(item)
        }
        themeMenuItem.submenu = themeSub
        menu.addItem(themeMenuItem)

        let scaleMenuItem = NSMenuItem(title: "UI Scale", action: nil, keyEquivalent: "")
        let scaleSub = NSMenu(title: "UI Scale")
        for mode in WenampScaleMode.allCases {
            let item = NSMenuItem(title: mode.displayName, action: #selector(self.mbSelectScale(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = mode.rawValue
            item.state = (self.unifiedWindow.scaleMode == mode) ? .on : .off
            scaleSub.addItem(item)
        }
        scaleMenuItem.submenu = scaleSub
        menu.addItem(scaleMenuItem)

        let layoutMenuItem = NSMenuItem(title: "Window Mode", action: nil, keyEquivalent: "")
        let layoutSub = NSMenu(title: "Window Mode")
        for mode in WenampLayoutMode.allCases {
            let item = NSMenuItem(title: mode.displayName, action: #selector(self.mbSelectLayout(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = mode.rawValue
            item.state = (self.unifiedWindow.layoutMode == mode) ? .on : .off
            layoutSub.addItem(item)
        }
        layoutMenuItem.submenu = layoutSub
        menu.addItem(layoutMenuItem)

        let topItem = self.menuItem("Always on Top", #selector(self.mbToggleTop))
        topItem.state = self.isAlwaysOnTop ? .on : .off
        menu.addItem(topItem)

        menu.addItem(self.menuItem("Preferences... (Cmd+,)", #selector(self.mbOpenPreferences)))
        menu.addItem(self.menuItem("Skin Switcher...", #selector(self.mbOpenSkins)))
        menu.addItem(self.menuItem("About Wenamp", #selector(self.mbAbout)))
        menu.addItem(.separator())
        menu.addItem(withTitle: "Quit Wenamp", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
    }

    private func menuItem(_ title: String, _ sel: Selector) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: sel, keyEquivalent: "")
        item.target = self
        return item
    }

    @objc private func mbPlayPause() { self.playbackCoordinator.playPause() }
    @objc private func mbNext() { self.playbackCoordinator.next() }
    @objc private func mbPrev() { self.playbackCoordinator.previous() }
    @objc private func mbShowAll() { self.showAllCoreWindows() }
    @objc private func mbToggleML() { self.toggleMediaLibrary() }
    @objc private func mbToggleEQ() { self.toggleEqualizer() }
    @objc private func mbTogglePL() { self.togglePlaylist() }
    @objc private func mbToggleLyrics() { self.toggleLyrics() }
    @objc private func mbToggleVideo() { self.toggleVideo() }
    @objc private func mbJump() { self.openJumpToFile() }
    @objc private func mbToggleTop() { self.toggleAlwaysOnTop() }
    @objc private func mbToggleTheme() { self.toggleTheme() }
    @objc private func mbToggleCompactDeck() { self.toggleCompactDeck() }
    @objc private func mbOpenPreferences() { self.openPreferences() }
    @objc private func mbOpenSkins() { self.openSkinSwitcher() }
    @objc private func mbAbout() { self.showAboutPanel() }
    @objc private func mbSelectLayout(_ sender: NSMenuItem) {
        if let raw = sender.representedObject as? String, let mode = WenampLayoutMode(rawValue: raw) {
            self.setLayoutMode(mode)
        }
    }
    @objc private func mbSelectScale(_ sender: NSMenuItem) {
        if let raw = sender.representedObject as? String, let mode = WenampScaleMode(rawValue: raw) {
            self.setScaleMode(mode)
        }
    }

    @objc private func mbSelectTheme(_ sender: NSMenuItem) {
        if let raw = sender.representedObject as? String, let mode = WenampThemeMode(rawValue: raw) {
            self.setThemeMode(mode)
        }
    }
}

// MARK: - Branded Neo-Retro About Panel (showcasing official wenamp-logo.png)

@MainActor
final class WenampAboutWindow: WenampBorderlessWindow {
    private let bodyView = WenampAboutContentView(frame: NSRect(x: 0, y: 0, width: 340, height: 196))
    private var dragStartMouse: NSPoint?
    private var dragStartOrigin: NSPoint?

    init() {
        super.init(identifier: "wenampAbout", logicalSize: NSSize(width: 340, height: 196), initialOrigin: NSPoint(x: 240, y: 300))
        self.level = .modalPanel
        self.scaledRootView.addSubview(self.bodyView)
        self.bodyView.onClose = { [weak self] in self?.orderOut(nil) }
        self.bodyView.titleBar.onDragBegan = { [weak self] pt in
            guard let self else { return }
            self.dragStartMouse = pt
            self.dragStartOrigin = self.frame.origin
        }
        self.bodyView.titleBar.onDragMoved = { [weak self] pt in
            guard let self, let sm = self.dragStartMouse, let so = self.dragStartOrigin else { return }
            self.setFrameOrigin(NSPoint(x: so.x + (pt.x - sm.x), y: so.y + (pt.y - sm.y)))
        }
        self.bodyView.titleBar.onDragEnded = { [weak self] in
            self?.dragStartMouse = nil
            self?.dragStartOrigin = nil
        }
    }

    override func cancelOperation(_: Any?) {
        self.orderOut(nil)
    }
}

@MainActor
private final class WenampAboutContentView: NSView {
    var onClose: (() -> Void)?

    let titleBar = WenampTitleBarView(
        frame: NSRect(x: 0.5, y: 0.5, width: 339, height: 15),
        title: "ABOUT WENAMP",
        leftDecoration: .deckMark,
        showsBrandMarkPrefix: true,
        showsMinimize: false,
        showsShade: false,
        showsClose: true
    )
    private let logoImageView = NSImageView(frame: NSRect(x: 42, y: 34, width: 256, height: 74))
    private let closeBtn = WenampHardwareButton(frame: NSRect(x: 135, y: 162, width: 70, height: 20), style: .text("CLOSE", fontSize: 6.5), accessibilityLabel: "Close About")

    override var isFlipped: Bool { true }

    override init(frame: NSRect) {
        super.init(frame: frame)
        self.logoImageView.image = WenampBrandAssets.logoLockupImage() ?? WenampBrandAssets.appMarkImage()
        self.logoImageView.imageScaling = .scaleProportionallyUpOrDown
        self.logoImageView.imageAlignment = .alignCenter

        self.titleBar.onClose = { [weak self] in self?.onClose?() }
        self.closeBtn.actionHandler = { [weak self] in self?.onClose?() }

        self.addSubview(self.titleBar)
        self.addSubview(self.logoImageView)
        self.addSubview(self.closeBtn)
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func draw(_: NSRect) {
        let b = self.bounds
        WenampChrome.drawChassisBackground(in: b, view: self)

        let displayWell = NSRect(x: 16, y: 24, width: b.width - 32, height: 94)
        // Official wenamp-logo.png has light wordmark artwork, so showcase it inside a dedicated dark plaque.
        WenampChrome.drawRecessedBox(in: displayWell, view: self, fill: NSColor.wenampHex(0x11161D))

        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0.1.0"
        WenampTokens.attributed(
            "VERSION \(version)  |  NEO-RETRO LANDSCAPE EDITION",
            font: WenampTokens.monoFont(size: 7.5, weight: .semibold),
            color: WenampTokens.signalPhosphor,
            tracking: 0.6,
            alignment: .center
        ).draw(in: NSRect(x: 16, y: 126, width: b.width - 32, height: 12))

        WenampTokens.attributed(
            "Native macOS YouTube Music + Local Hi-Res Player with 10-Band EQ & .wsz Skins",
            font: WenampTokens.uiFont(size: 8.5, weight: .regular),
            color: WenampTokens.textSecondary,
            alignment: .center
        ).draw(in: NSRect(x: 16, y: 141, width: b.width - 32, height: 14))
    }
}
