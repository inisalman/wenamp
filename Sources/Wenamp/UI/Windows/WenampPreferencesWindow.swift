import AppKit
import Foundation
import WinampSkinEngine

/// Neo-Retro native AppKit Preferences window (`Cmd+,`) for Wenamp.
/// Exposes Appearance & Layout (Theme, UI Scale, Landscape vs Compact Deck, Always on Top, Skins),
/// Playback & Audio (Audio Quality, Media Key Style, Notifications, Core Audio Tap permission),
/// and Accounts & Scrobbling (Google Account / Brand Channel switcher + Last.fm Scrobbling).
@MainActor
final class WenampPreferencesWindow: WenampBorderlessWindow {
    private let bodyView: WenampPreferencesBodyView

    private var dragStartMouse: NSPoint?
    private var dragStartOrigin: NSPoint?

    init(
        playbackCoordinator: WenampPlaybackCoordinator,
        lastFMService: LastFMService?,
        currentScaleProvider: @escaping () -> WenampScaleMode,
        currentLayoutProvider: @escaping () -> WenampLayoutMode,
        currentAlwaysOnTopProvider: @escaping () -> Bool
    ) {
        let size = NSSize(width: 472, height: 432)
        self.bodyView = WenampPreferencesBodyView(
            frame: NSRect(origin: .zero, size: size),
            playbackCoordinator: playbackCoordinator,
            lastFMService: lastFMService,
            currentScaleProvider: currentScaleProvider,
            currentLayoutProvider: currentLayoutProvider,
            currentAlwaysOnTopProvider: currentAlwaysOnTopProvider
        )
        super.init(identifier: "wenampPreferences", logicalSize: size, initialOrigin: NSPoint(x: 200, y: 200))
        self.level = .modalPanel
        self.scaledRootView.addSubview(self.bodyView)

        self.onActiveChanged = { [weak self] active in
            self?.bodyView.titleBar.isWindowActive = active
        }
        self.bodyView.titleBar.onClose = { [weak self] in self?.orderOut(nil) }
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

    var onSelectTheme: ((WenampThemeMode) -> Void)? {
        get { self.bodyView.onSelectTheme }
        set { self.bodyView.onSelectTheme = newValue }
    }

    var onSelectScale: ((WenampScaleMode) -> Void)? {
        get { self.bodyView.onSelectScale }
        set { self.bodyView.onSelectScale = newValue }
    }

    var onSelectLayout: ((WenampLayoutMode) -> Void)? {
        get { self.bodyView.onSelectLayout }
        set { self.bodyView.onSelectLayout = newValue }
    }

    var onToggleAlwaysOnTop: ((Bool) -> Void)? {
        get { self.bodyView.onToggleAlwaysOnTop }
        set { self.bodyView.onToggleAlwaysOnTop = newValue }
    }

    var onOpenSkinSwitcher: (() -> Void)? {
        get { self.bodyView.onOpenSkinSwitcher }
        set { self.bodyView.onOpenSkinSwitcher = newValue }
    }

    var onOpenGoogleSignIn: (() -> Void)? {
        get { self.bodyView.onOpenGoogleSignIn }
        set { self.bodyView.onOpenGoogleSignIn = newValue }
    }

    var onAccountSwitched: (() -> Void)? {
        get { self.bodyView.onAccountSwitched }
        set { self.bodyView.onAccountSwitched = newValue }
    }

    func refreshAll() {
        self.bodyView.refreshControls()
    }

    override func applyThemeAppearance() {
        super.applyThemeAppearance()
        self.bodyView.refreshControls()
    }

    override func cancelOperation(_: Any?) {
        self.orderOut(nil)
    }
}

@MainActor
private final class WenampPreferencesBodyView: NSView {
    private let playbackCoordinator: WenampPlaybackCoordinator
    private let lastFMService: LastFMService?
    private let currentScaleProvider: () -> WenampScaleMode
    private let currentLayoutProvider: () -> WenampLayoutMode
    private let currentAlwaysOnTopProvider: () -> Bool

    var onSelectTheme: ((WenampThemeMode) -> Void)?
    var onSelectScale: ((WenampScaleMode) -> Void)?
    var onSelectLayout: ((WenampLayoutMode) -> Void)?
    var onToggleAlwaysOnTop: ((Bool) -> Void)?
    var onOpenSkinSwitcher: (() -> Void)?
    var onOpenGoogleSignIn: (() -> Void)?
    var onAccountSwitched: (() -> Void)?
    var onClose: (() -> Void)?

    let titleBar = WenampTitleBarView(
        frame: NSRect(x: 0.5, y: 0.5, width: 471, height: 18),
        title: "PREFERENCES",
        leftDecoration: .legend("CMD+,"),
        showsBrandMarkPrefix: false,
        showsMinimize: false,
        showsShade: false,
        showsClose: true
    )

    // Appearance & Layout controls
    private let themePopup = NSPopUpButton(frame: .zero, pullsDown: false)
    private let scalePopup = NSPopUpButton(frame: .zero, pullsDown: false)
    private let layoutPopup = NSPopUpButton(frame: .zero, pullsDown: false)
    private let alwaysOnTopCheck = NSButton(checkboxWithTitle: "Always on Top", target: nil, action: nil)
    private let skinButton = WenampHardwareButton(frame: .zero, style: .text("Skin Switcher...", fontSize: 7.5), accessibilityLabel: "Open Skin Switcher")

    // Playback & Audio controls
    private let qualityPopup = NSPopUpButton(frame: .zero, pullsDown: false)
    private let mediaKeyPopup = NSPopUpButton(frame: .zero, pullsDown: false)
    private let notificationsCheck = NSButton(checkboxWithTitle: "Show Now Playing Notifications", target: nil, action: nil)
    private let audioPermissionButton = WenampHardwareButton(frame: .zero, style: .text("Grant Audio Access", fontSize: 7.5), accessibilityLabel: "Grant System Audio Recording Access")

    // Accounts & Scrobbling controls
    private let accountPopup = NSPopUpButton(frame: .zero, pullsDown: false)
    private let googleAuthButton = WenampHardwareButton(frame: .zero, style: .text("Sign In", fontSize: 7.5), accessibilityLabel: "Google Account Sign In or Sign Out")
    private let lastFMCheck = NSButton(checkboxWithTitle: "Enable Last.fm Scrobbling", target: nil, action: nil)
    private let lastFMButton = WenampHardwareButton(frame: .zero, style: .text("Connect Last.fm", fontSize: 7.5), accessibilityLabel: "Connect or Disconnect Last.fm")

    private let closeButton = WenampHardwareButton(frame: .zero, style: .text("DONE", fontSize: 7.5), accessibilityLabel: "Close Preferences")

    private var audioStatusText: String = "CHECKING..."
    private var audioPermissionGranted: Bool = false
    private var accountStatusText: String = "Not signed in"
    private var lastFMStatusText: String = "Disconnected"

    override var isFlipped: Bool { true }

    init(
        frame: NSRect,
        playbackCoordinator: WenampPlaybackCoordinator,
        lastFMService: LastFMService?,
        currentScaleProvider: @escaping () -> WenampScaleMode,
        currentLayoutProvider: @escaping () -> WenampLayoutMode,
        currentAlwaysOnTopProvider: @escaping () -> Bool
    ) {
        self.playbackCoordinator = playbackCoordinator
        self.lastFMService = lastFMService
        self.currentScaleProvider = currentScaleProvider
        self.currentLayoutProvider = currentLayoutProvider
        self.currentAlwaysOnTopProvider = currentAlwaysOnTopProvider
        super.init(frame: frame)
        self.buildControls()
        self.layoutControls()
        self.refreshControls()
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    private func buildControls() {
        self.addSubview(self.titleBar)

        // Theme popup
        self.themePopup.controlSize = .small
        self.themePopup.font = WenampTokens.uiFont(size: 11, weight: .regular)
        for mode in WenampThemeMode.allCases {
            self.themePopup.addItem(withTitle: mode.displayName)
        }
        self.themePopup.target = self
        self.themePopup.action = #selector(self.themeChanged)
        self.addSubview(self.themePopup)

        // Scale popup
        self.scalePopup.controlSize = .small
        self.scalePopup.font = WenampTokens.uiFont(size: 11, weight: .regular)
        for mode in WenampScaleMode.allCases {
            self.scalePopup.addItem(withTitle: mode.displayName)
        }
        self.scalePopup.target = self
        self.scalePopup.action = #selector(self.scaleChanged)
        self.addSubview(self.scalePopup)

        // Layout mode popup
        self.layoutPopup.controlSize = .small
        self.layoutPopup.font = WenampTokens.uiFont(size: 11, weight: .regular)
        for mode in WenampLayoutMode.allCases {
            self.layoutPopup.addItem(withTitle: mode.displayName)
        }
        self.layoutPopup.target = self
        self.layoutPopup.action = #selector(self.layoutChanged)
        self.addSubview(self.layoutPopup)

        // Always on top + Skin Switcher
        self.alwaysOnTopCheck.controlSize = .small
        self.alwaysOnTopCheck.font = WenampTokens.uiFont(size: 11, weight: .regular)
        self.alwaysOnTopCheck.target = self
        self.alwaysOnTopCheck.action = #selector(self.alwaysOnTopChanged)
        self.addSubview(self.alwaysOnTopCheck)

        self.skinButton.actionHandler = { [weak self] in self?.onOpenSkinSwitcher?() }
        self.addSubview(self.skinButton)

        // Audio quality popup
        self.qualityPopup.controlSize = .small
        self.qualityPopup.font = WenampTokens.uiFont(size: 11, weight: .regular)
        for q in SettingsManager.PlaybackAudioQuality.allCases {
            self.qualityPopup.addItem(withTitle: q.displayName)
        }
        self.qualityPopup.target = self
        self.qualityPopup.action = #selector(self.qualityChanged)
        self.addSubview(self.qualityPopup)

        // Media key style popup
        self.mediaKeyPopup.controlSize = .small
        self.mediaKeyPopup.font = WenampTokens.uiFont(size: 11, weight: .regular)
        for style in SettingsManager.MediaControlStyle.allCases {
            self.mediaKeyPopup.addItem(withTitle: style.displayName)
        }
        self.mediaKeyPopup.target = self
        self.mediaKeyPopup.action = #selector(self.mediaKeyStyleChanged)
        self.addSubview(self.mediaKeyPopup)

        // Notifications toggle
        self.notificationsCheck.controlSize = .small
        self.notificationsCheck.font = WenampTokens.uiFont(size: 11, weight: .regular)
        self.notificationsCheck.target = self
        self.notificationsCheck.action = #selector(self.notificationsChanged)
        self.addSubview(self.notificationsCheck)

        // Core Audio permission action
        self.audioPermissionButton.actionHandler = { [weak self] in
            self?.playbackCoordinator.equalizerService.requestAudioCaptureAccess()
            self?.refreshControls()
        }
        self.addSubview(self.audioPermissionButton)

        // Google Brand Account switcher + Sign In / Out
        self.accountPopup.controlSize = .small
        self.accountPopup.font = WenampTokens.uiFont(size: 11, weight: .regular)
        self.accountPopup.target = self
        self.accountPopup.action = #selector(self.accountChannelChanged)
        self.addSubview(self.accountPopup)

        self.googleAuthButton.actionHandler = { [weak self] in self?.handleGoogleAuthClick() }
        self.addSubview(self.googleAuthButton)

        // Last.fm Scrobbling toggle + connect/disconnect
        self.lastFMCheck.controlSize = .small
        self.lastFMCheck.font = WenampTokens.uiFont(size: 11, weight: .regular)
        self.lastFMCheck.target = self
        self.lastFMCheck.action = #selector(self.lastFMToggled)
        self.addSubview(self.lastFMCheck)

        self.lastFMButton.actionHandler = { [weak self] in self?.handleLastFMClick() }
        self.addSubview(self.lastFMButton)

        // Close button
        self.closeButton.actionHandler = { [weak self] in self?.onClose?() }
        self.addSubview(self.closeButton)
    }

    private func layoutControls() {
        let controlX: CGFloat = 190
        let controlW: CGFloat = 254

        // Section 1: Appearance & Layout (y: 28..162)
        self.themePopup.frame = NSRect(x: controlX, y: 48, width: 150, height: 22)
        self.scalePopup.frame = NSRect(x: controlX, y: 76, width: 150, height: 22)
        self.layoutPopup.frame = NSRect(x: controlX, y: 104, width: 210, height: 22)
        self.alwaysOnTopCheck.frame = NSRect(x: 26, y: 134, width: 150, height: 18)
        self.skinButton.frame = NSRect(x: controlX, y: 132, width: 120, height: 20)

        // Section 2: Playback & Audio (y: 170..286)
        self.qualityPopup.frame = NSRect(x: controlX, y: 192, width: 150, height: 22)
        self.mediaKeyPopup.frame = NSRect(x: controlX, y: 220, width: 200, height: 22)
        self.notificationsCheck.frame = NSRect(x: 26, y: 248, width: 240, height: 18)
        self.audioPermissionButton.frame = NSRect(x: controlX + controlW - 124, y: 256, width: 124, height: 20)

        // Section 3: Accounts & Scrobbling (y: 294..388)
        self.accountPopup.frame = NSRect(x: controlX, y: 314, width: 164, height: 22)
        self.googleAuthButton.frame = NSRect(x: controlX + 172, y: 315, width: 82, height: 20)
        self.lastFMCheck.frame = NSRect(x: 26, y: 348, width: 190, height: 18)
        self.lastFMButton.frame = NSRect(x: controlX + 130, y: 347, width: 124, height: 20)

        self.closeButton.frame = NSRect(x: self.bounds.width - 92, y: self.bounds.height - 32, width: 76, height: 22)
    }

    func refreshControls() {
        let settings = SettingsManager.shared

        if let themeIdx = WenampThemeMode.allCases.firstIndex(of: WenampThemeManager.shared.mode) {
            self.themePopup.selectItem(at: themeIdx)
        }
        if let scaleIdx = WenampScaleMode.allCases.firstIndex(of: self.currentScaleProvider()) {
            self.scalePopup.selectItem(at: scaleIdx)
        }
        if let layoutIdx = WenampLayoutMode.allCases.firstIndex(of: self.currentLayoutProvider()) {
            self.layoutPopup.selectItem(at: layoutIdx)
        }
        self.alwaysOnTopCheck.state = self.currentAlwaysOnTopProvider() ? .on : .off

        if let qIdx = SettingsManager.PlaybackAudioQuality.allCases.firstIndex(of: settings.playbackAudioQuality) {
            self.qualityPopup.selectItem(at: qIdx)
        }
        if let mIdx = SettingsManager.MediaControlStyle.allCases.firstIndex(of: settings.mediaControlStyle) {
            self.mediaKeyPopup.selectItem(at: mIdx)
        }
        self.notificationsCheck.state = settings.showNowPlayingNotifications ? .on : .off

        let eqSvc = self.playbackCoordinator.equalizerService
        self.audioPermissionGranted = eqSvc.hasAudioCapturePermission
        self.audioStatusText = self.audioPermissionGranted ? "AUDIO TAP READY" : "PERMISSION NEEDED"
        self.audioPermissionButton.isHidden = self.audioPermissionGranted

        // Google Account & Brand Channels
        let auth = self.playbackCoordinator.authService
        let acct = self.playbackCoordinator.accountService
        self.accountPopup.removeAllItems()
        if auth.state.isLoggedIn {
            let accounts = acct.accounts
            if accounts.isEmpty {
                self.accountPopup.addItem(withTitle: acct.currentAccount?.name ?? "Connected Account")
                self.accountPopup.isEnabled = false
            } else {
                for a in accounts {
                    self.accountPopup.addItem(withTitle: a.name)
                }
                if let current = acct.currentAccount,
                   let idx = accounts.firstIndex(where: { $0.id == current.id })
                {
                    self.accountPopup.selectItem(at: idx)
                }
                self.accountPopup.isEnabled = accounts.count > 1
            }
            self.accountStatusText = acct.currentAccount?.name ?? "Connected"
            self.googleAuthButton.contentStyle = .text("Sign Out", fontSize: 7.5)
        } else {
            self.accountPopup.addItem(withTitle: "Not signed in")
            self.accountPopup.isEnabled = false
            self.accountStatusText = "Signed out"
            self.googleAuthButton.contentStyle = .text("Sign In", fontSize: 7.5)
        }

        // Last.fm Scrobbling
        self.lastFMCheck.state = settings.lastFMEnabled ? .on : .off
        if let lfm = self.lastFMService {
            switch lfm.authState {
            case let .connected(username):
                self.lastFMStatusText = "Connected as \(username)"
                self.lastFMButton.contentStyle = .text("Disconnect", fontSize: 7.5)
                self.lastFMButton.isEnabled = true
            case .authenticating:
                self.lastFMStatusText = "Waiting for browser auth..."
                self.lastFMButton.contentStyle = .text("Authorizing...", fontSize: 7.5)
                self.lastFMButton.isEnabled = false
            case let .error(msg):
                self.lastFMStatusText = "Error: \(msg)"
                self.lastFMButton.contentStyle = .text("Retry Last.fm", fontSize: 7.5)
                self.lastFMButton.isEnabled = true
            case .disconnected:
                self.lastFMStatusText = "Disconnected"
                self.lastFMButton.contentStyle = .text("Connect Last.fm", fontSize: 7.5)
                self.lastFMButton.isEnabled = true
            }
        } else {
            self.lastFMStatusText = "Unavailable"
            self.lastFMButton.isEnabled = false
        }

        self.needsDisplay = true
    }

    // MARK: - Actions

    @objc private func themeChanged() {
        let idx = self.themePopup.indexOfSelectedItem
        if WenampThemeMode.allCases.indices.contains(idx) {
            self.onSelectTheme?(WenampThemeMode.allCases[idx])
        }
    }

    @objc private func scaleChanged() {
        let idx = self.scalePopup.indexOfSelectedItem
        if WenampScaleMode.allCases.indices.contains(idx) {
            self.onSelectScale?(WenampScaleMode.allCases[idx])
        }
    }

    @objc private func layoutChanged() {
        let idx = self.layoutPopup.indexOfSelectedItem
        if WenampLayoutMode.allCases.indices.contains(idx) {
            self.onSelectLayout?(WenampLayoutMode.allCases[idx])
        }
    }

    @objc private func alwaysOnTopChanged() {
        self.onToggleAlwaysOnTop?(self.alwaysOnTopCheck.state == .on)
    }

    @objc private func qualityChanged() {
        let idx = self.qualityPopup.indexOfSelectedItem
        if SettingsManager.PlaybackAudioQuality.allCases.indices.contains(idx) {
            SettingsManager.shared.playbackAudioQuality = SettingsManager.PlaybackAudioQuality.allCases[idx]
        }
    }

    @objc private func mediaKeyStyleChanged() {
        let idx = self.mediaKeyPopup.indexOfSelectedItem
        if SettingsManager.MediaControlStyle.allCases.indices.contains(idx) {
            SettingsManager.shared.mediaControlStyle = SettingsManager.MediaControlStyle.allCases[idx]
        }
    }

    @objc private func notificationsChanged() {
        SettingsManager.shared.showNowPlayingNotifications = (self.notificationsCheck.state == .on)
    }

    @objc private func accountChannelChanged() {
        let idx = self.accountPopup.indexOfSelectedItem
        let accounts = self.playbackCoordinator.accountService.accounts
        guard accounts.indices.contains(idx) else { return }
        let target = accounts[idx]
        Task { @MainActor [weak self] in
            guard let self else { return }
            do {
                try await self.playbackCoordinator.accountService.switchAccount(to: target)
                self.refreshControls()
                self.onAccountSwitched?()
            } catch {
                NSAlert(error: error).runModal()
            }
        }
    }

    private func handleGoogleAuthClick() {
        if self.playbackCoordinator.authService.state.isLoggedIn {
            Task { @MainActor [weak self] in
                guard let self else { return }
                _ = await self.playbackCoordinator.authService.signOut()
                self.playbackCoordinator.playerService.clearPlaybackForSignOut()
                self.playbackCoordinator.ensureWebViewHostAttached?()
                self.refreshControls()
                self.onAccountSwitched?()
            }
        } else {
            self.onOpenGoogleSignIn?()
        }
    }

    @objc private func lastFMToggled() {
        SettingsManager.shared.lastFMEnabled = (self.lastFMCheck.state == .on)
    }

    private func handleLastFMClick() {
        guard let lfm = self.lastFMService else { return }
        Task { @MainActor [weak self] in
            guard let self else { return }
            if case .connected = lfm.authState {
                await lfm.disconnect()
            } else {
                SettingsManager.shared.lastFMEnabled = true
                do {
                    try await lfm.authenticate()
                } catch {
                    NSAlert(error: error).runModal()
                }
            }
            self.refreshControls()
        }
    }

    // MARK: - Drawing

    override func draw(_: NSRect) {
        let b = self.bounds
        WenampChrome.drawChassisBackground(in: b, view: self)

        func drawSectionBox(title: String, rect: NSRect) {
            WenampChrome.drawRecessedBox(in: rect, view: self, fill: WenampTokens.surfaceControlWell)
            WenampTokens.attributed(
                title,
                font: WenampTokens.monoFont(size: 8.5, weight: .bold),
                color: WenampTokens.signalPhosphor,
                tracking: 0.8
            ).draw(in: NSRect(x: rect.minX + 10, y: rect.minY + 6, width: rect.width - 20, height: 12))
        }

        func drawLabel(_ text: String, y: CGFloat) {
            WenampTokens.attributed(
                text,
                font: WenampTokens.uiFont(size: 11, weight: .medium),
                color: WenampTokens.textPrimary
            ).draw(in: NSRect(x: 26, y: y, width: 158, height: 16))
        }

        // Section 1: Appearance & Layout
        drawSectionBox(title: "APPEARANCE & LAYOUT", rect: NSRect(x: 14, y: 26, width: b.width - 28, height: 136))
        drawLabel("Theme", y: 51)
        drawLabel("UI Scale", y: 79)
        drawLabel("Window Mode", y: 107)

        // Section 2: Playback & Audio
        drawSectionBox(title: "PLAYBACK & AUDIO", rect: NSRect(x: 14, y: 170, width: b.width - 28, height: 116))
        drawLabel("YouTube Audio Quality", y: 195)
        drawLabel("Media Key Controls", y: 223)

        WenampTokens.attributed(
            "EQ / FFT Tap: \(self.audioStatusText)",
            font: WenampTokens.monoFont(size: 8.5, weight: .semibold),
            color: self.audioPermissionGranted ? WenampTokens.signalPhosphor : WenampTokens.signalAmber
        ).draw(in: NSRect(x: 26, y: 269, width: 280, height: 12))

        // Section 3: Accounts & Scrobbling
        drawSectionBox(title: "ACCOUNTS & SCROBBLING", rect: NSRect(x: 14, y: 294, width: b.width - 28, height: 96))
        drawLabel("Google Account / Channel", y: 317)

        WenampTokens.attributed(
            "Last.fm Status: \(self.lastFMStatusText)",
            font: WenampTokens.monoFont(size: 8.5, weight: .regular),
            color: WenampTokens.textSecondary
        ).draw(in: NSRect(x: 26, y: 370, width: b.width - 52, height: 13))
    }
}
