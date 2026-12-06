import AppKit
import AudioDSP
import Foundation
import UniformTypeIdentifiers
import WinampSkinEngine

// MARK: - Landscape Main Player Controller (720×80 full-width deck + 720×16 shade)

@MainActor
final class LandscapePlayerController: NSObject {
    private let coordinator: WenampPlaybackCoordinator

    let fullContentView = LandscapeMainPlayerView(frame: NSRect(x: 0, y: 0, width: 720, height: 80))
    let shadeContentView = LandscapeShadeView(frame: NSRect(x: 0, y: 0, width: 720, height: 16))

    private(set) var isShaded = false

    var onToggleEQ: (() -> Void)?
    var onTogglePL: (() -> Void)?
    var onToggleML: (() -> Void)?
    var onToggleTheme: (() -> Void)?
    var onToggleShade: (() -> Void)?
    var onMinimizeRequested: (() -> Void)?
    var onOpenSkinSwitcher: (() -> Void)?
    var onOpenOptionsMenu: ((_ anchor: NSView) -> Void)?
    var onToggleAlwaysOnTop: (() -> Void)?
    var onShowTrackInfo: (() -> Void)?
    var onToggleDoubleSize: (() -> Void)?
    var onOpenFilePicker: (() -> Void)?
    var onDragBegan: ((_ screenPoint: NSPoint) -> Void)?
    var onDragMoved: ((_ screenPoint: NSPoint) -> Void)?
    var onDragEnded: (() -> Void)?
    var onCloseRequested: (() -> Void)?

    var logicalHeight: CGFloat {
        self.isShaded ? 16 : WenampTokens.landscapePlayerHeight
    }

    init(coordinator: WenampPlaybackCoordinator) {
        self.coordinator = coordinator
        super.init()
        self.shadeContentView.isHidden = true
        self.wireFullView()
        self.wireShadeView()
        self.refreshAll()
    }

    func setWindowActive(_ active: Bool) {
        self.fullContentView.titleBar.isWindowActive = active
        self.shadeContentView.isWindowActive = active
    }

    func setShaded(_ shaded: Bool) {
        guard self.isShaded != shaded else { return }
        self.isShaded = shaded
        self.fullContentView.isHidden = shaded
        self.shadeContentView.isHidden = !shaded
        self.refreshAll()
    }

    func updateToggleStates(
        isEQOpen: Bool,
        isQueueActive: Bool,
        isLibraryActive: Bool,
        isAlwaysOnTop: Bool,
        isLargeScale: Bool
    ) {
        self.fullContentView.eqToggle.isLit = isEQOpen
        self.fullContentView.plToggle.isLit = isQueueActive
        self.fullContentView.mlToggle.isLit = isLibraryActive
        self.fullContentView.clutterA.isChecked = isAlwaysOnTop
        self.fullContentView.clutterD.isChecked = isLargeScale
        self.updateThemeButtonAppearance()
    }

    func updateThemeButtonAppearance() {
        let isLight = WenampThemeManager.shared.isLight
        self.fullContentView.themeToggle.contentStyle = .iconAndText(
            isLight ? .moon : .sun,
            isLight ? "DARK" : "LIGHT",
            fontSize: 5.3
        )
        self.fullContentView.themeToggle.toolTip = isLight
            ? "Switch to Dark Theme (Cmd+Shift+L)"
            : "Switch to Light Theme (Cmd+Shift+L)"
    }

    func refreshSkinDisplay() {
        self.fullContentView.needsDisplay = true
        self.shadeContentView.needsDisplay = true
    }

    func refreshAll() {
        let c = self.coordinator
        let track = c.currentTrack
        let duration = c.duration
        let elapsed = c.elapsed
        let clockSeconds = c.showRemainingTime ? max(0, duration - elapsed) : elapsed

        let v = self.fullContentView
        v.playState = c.isPlaying ? .playing : (c.isPaused ? .paused : .stopped)
        v.clockView.displaySeconds = clockSeconds
        v.clockView.isRemaining = c.showRemainingTime
        v.clockView.isActive = (track != nil)

        v.marqueeView.text = track?.marqueeLine ?? "Wenamp - Search YouTube Music or drop local audio files"
        v.bitrateText = track?.bitrateKbps.map { "\($0)" } ?? "---"
        v.sampleRateText = track?.sampleRateKHz.map { "\($0)" } ?? "--"
        v.channelText = (track?.isStereo ?? true) ? "STEREO" : "MONO"
        v.sourceBadgeText = track?.sourceBadge ?? "YTM"

        let supportsLike = track?.supportsLike ?? false
        let liked = c.isCurrentTrackLiked
        v.likeButton.isEnabled = supportsLike
        v.likeButton.contentStyle = .icon(liked ? .heartFilled : .heart, size: 6.5)
        v.likeButton.iconTintOverride = liked ? WenampTokens.textPrimary : WenampTokens.textSecondary

        if !v.volumeSlider.isDragging {
            v.volumeSlider.value = c.volume
        }
        v.volumePercentText = "\(Int((c.volume * 100).rounded()))%"

        if !v.balanceSlider.isDragging {
            v.balanceSlider.value = Double(c.balance)
        }

        if !v.seekSlider.isDragging {
            v.seekSlider.value = duration > 0 ? min(1, max(0, elapsed / duration)) : 0
        }
        v.seekSlider.isEnabled = (duration > 0)

        v.playButton.isLit = c.isPlaying
        v.pauseButton.isLit = c.isPaused

        switch c.shuffleMode {
        case .off:
            v.shuffleButton.isLit = false
            v.shuffleButton.contentStyle = .modeKey(icon: .shuffle, title: "SHUF", subtitle: "OFF")
            v.shuffleButton.setAccessibilityValue("Off")
        case .on:
            v.shuffleButton.isLit = true
            v.shuffleButton.contentStyle = .modeKey(icon: .shuffle, title: "SHUF", subtitle: "ON")
            v.shuffleButton.setAccessibilityValue("Shuffle")
        case .smart:
            v.shuffleButton.isLit = true
            v.shuffleButton.contentStyle = .modeKey(icon: .smartShuffle, title: "SHUF", subtitle: "SMART")
            v.shuffleButton.setAccessibilityValue("Smart Shuffle")
        }

        switch c.repeatMode {
        case .off:
            v.repeatButton.isLit = false
            v.repeatButton.contentStyle = .modeKey(icon: .repeatIcon, title: "REP", subtitle: "OFF")
            v.repeatButton.setAccessibilityValue("Off")
        case .all:
            v.repeatButton.isLit = true
            v.repeatButton.contentStyle = .modeKey(icon: .repeatIcon, title: "REP", subtitle: "ALL")
            v.repeatButton.setAccessibilityValue("Repeat All")
        case .one:
            v.repeatButton.isLit = true
            v.repeatButton.contentStyle = .modeKey(icon: .repeatOne, title: "REP", subtitle: "ONE")
            v.repeatButton.setAccessibilityValue("Repeat One")
        }

        v.spectrumView.mode = c.visualizerMode
        v.clutterV.isChecked = (c.visualizerMode != .off)
        v.needsDisplay = true

        // Shade view refresh
        let s = self.shadeContentView
        s.trackText = track?.displayLine ?? "Wenamp"
        s.timeText = WenampTrack.formatTime(clockSeconds)
        s.isPlaying = c.isPlaying
        s.playButton.isLit = c.isPlaying
        s.pauseButton.isLit = c.isPaused
        s.spectrumView.mode = c.visualizerMode
        s.needsDisplay = true
    }

    func refreshVisualizer(_ frame: VisualizerFrame) {
        let permissionIdle = !self.coordinator.hasLiveFFTInput && self.coordinator.isPlaying
        self.fullContentView.spectrumView.isIdlePermissionHint = permissionIdle
        self.fullContentView.spectrumView.frameData = frame
        self.shadeContentView.spectrumView.isIdlePermissionHint = permissionIdle
        self.shadeContentView.spectrumView.frameData = frame
    }

    private func wireFullView() {
        let v = self.fullContentView
        v.titleBar.onMinimize = { [weak self] in self?.onMinimizeRequested?() }
        v.titleBar.onToggleShade = { [weak self] in self?.onToggleShade?() }
        v.titleBar.onClose = { [weak self] in self?.onCloseRequested?() }
        v.titleBar.onDragBegan = { [weak self] pt in self?.onDragBegan?(pt) }
        v.titleBar.onDragMoved = { [weak self] pt in self?.onDragMoved?(pt) }
        v.titleBar.onDragEnded = { [weak self] in self?.onDragEnded?() }

        v.clutterO.actionHandler = { [weak self] in
            guard let self else { return }
            if let onOpenOptionsMenu = self.onOpenOptionsMenu {
                onOpenOptionsMenu(self.fullContentView.clutterO)
            } else {
                self.onOpenSkinSwitcher?()
            }
        }
        v.clutterA.actionHandler = { [weak self] in self?.onToggleAlwaysOnTop?() }
        v.clutterI.actionHandler = { [weak self] in self?.onShowTrackInfo?() }
        v.clutterD.actionHandler = { [weak self] in self?.onToggleDoubleSize?() }
        v.clutterV.actionHandler = { [weak self] in
            guard let self else { return }
            self.coordinator.visualizerMode = self.coordinator.visualizerMode.next
        }

        v.clockView.onToggleMode = { [weak self] in
            self?.coordinator.showRemainingTime.toggle()
        }
        v.spectrumView.onCycleMode = { [weak self] in
            guard let self else { return }
            self.coordinator.visualizerMode = self.coordinator.visualizerMode.next
        }
        v.likeButton.actionHandler = { [weak self] in
            self?.coordinator.toggleLikeCurrentTrack()
        }

        v.volumeSlider.onValueChanged = { [weak self] val, _ in
            self?.coordinator.setVolume(val)
        }
        v.balanceSlider.onValueChanged = { [weak self] val, _ in
            self?.coordinator.setBalance(Float(val))
        }
        v.seekSlider.onValueChanged = { [weak self] norm, isDragging in
            guard let self, !isDragging else { return }
            self.coordinator.seek(to: norm * self.coordinator.duration)
        }

        v.eqToggle.actionHandler = { [weak self] in self?.onToggleEQ?() }
        v.plToggle.actionHandler = { [weak self] in self?.onTogglePL?() }
        v.mlToggle.actionHandler = { [weak self] in self?.onToggleML?() }
        v.themeToggle.actionHandler = { [weak self] in self?.onToggleTheme?() }

        v.prevButton.actionHandler = { [weak self] in self?.coordinator.previous() }
        v.playButton.actionHandler = { [weak self] in self?.coordinator.play() }
        v.pauseButton.actionHandler = { [weak self] in self?.coordinator.playPause() }
        v.stopButton.actionHandler = { [weak self] in self?.coordinator.stop() }
        v.nextButton.actionHandler = { [weak self] in self?.coordinator.next() }
        v.ejectButton.actionHandler = { [weak self] in self?.onOpenFilePicker?() }

        v.shuffleButton.actionHandler = { [weak self] in self?.coordinator.cycleShuffleMode() }
        v.repeatButton.actionHandler = { [weak self] in self?.coordinator.cycleRepeatMode() }
    }

    private func wireShadeView() {
        let s = self.shadeContentView
        s.onToggleShade = { [weak self] in self?.onToggleShade?() }
        s.onClose = { [weak self] in self?.onCloseRequested?() }
        s.onDragBegan = { [weak self] pt in self?.onDragBegan?(pt) }
        s.onDragMoved = { [weak self] pt in self?.onDragMoved?(pt) }
        s.onDragEnded = { [weak self] in self?.onDragEnded?() }

        s.prevButton.actionHandler = { [weak self] in self?.coordinator.previous() }
        s.playButton.actionHandler = { [weak self] in self?.coordinator.play() }
        s.pauseButton.actionHandler = { [weak self] in self?.coordinator.playPause() }
        s.stopButton.actionHandler = { [weak self] in self?.coordinator.stop() }
        s.nextButton.actionHandler = { [weak self] in self?.coordinator.next() }
        s.spectrumView.onCycleMode = { [weak self] in
            guard let self else { return }
            self.coordinator.visualizerMode = self.coordinator.visualizerMode.next
        }
    }
}

// MARK: - Landscape Main Player View (720×80, flexible width)

@MainActor
final class LandscapeMainPlayerView: NSView {
    enum PlayState {
        case playing
        case paused
        case stopped
    }

    var playState: PlayState = .stopped
    var bitrateText: String = "---"
    var sampleRateText: String = "--"
    var channelText: String = "STEREO"
    var sourceBadgeText: String = "YTM"
    var volumePercentText: String = "75%"

    let titleBar = WenampTitleBarView(
        frame: .zero,
        title: "WENAMP",
        leftDecoration: .deckMark,
        classicSpriteKind: .none,
        showsBrandMarkPrefix: true
    )

    // Clutterbar O A I D V
    let clutterO = WenampHardwareButton(frame: .zero, style: .clutterKey("O"), accessibilityLabel: "Options Menu", tooltip: "Options (Preferences, Skins, Layout)")
    let clutterA = WenampHardwareButton(frame: .zero, style: .clutterKey("A"), accessibilityLabel: "Always on Top", tooltip: "Always on Top (Cmd+T)")
    let clutterI = WenampHardwareButton(frame: .zero, style: .clutterKey("I"), accessibilityLabel: "Track Info", tooltip: "Track Info (Cmd+I)")
    let clutterD = WenampHardwareButton(frame: .zero, style: .clutterKey("D"), accessibilityLabel: "Toggle Large Scale", tooltip: "Toggle Large UI Scale (Cmd+Shift+D)")
    let clutterV = WenampHardwareButton(frame: .zero, style: .clutterKey("V"), accessibilityLabel: "Cycle Visualizer Mode", tooltip: "Cycle Spectrum / Scope / Off")

    // Wide OLED LCD controls
    let clockView = WenampSevenSegmentClockView(frame: .zero)
    let spectrumView = WenampSpectrumView(frame: .zero, style: .full19)
    let marqueeView = WenampMarqueeView(frame: .zero)
    let likeButton = WenampHardwareButton(frame: .zero, style: .icon(.heart, size: 6.5), accessibilityLabel: "Like Current Track", tooltip: "Like / Unlike on YouTube Music")

    // Transport cluster (middle column)
    let prevButton = WenampHardwareButton(frame: .zero, style: .icon(.prev, size: 6.5), accessibilityLabel: "Previous Track", tooltip: "Previous (Z)")
    let playButton = WenampHardwareButton(frame: .zero, style: .icon(.play, size: 6.5), accessibilityLabel: "Play", tooltip: "Play (X)")
    let pauseButton = WenampHardwareButton(frame: .zero, style: .icon(.pause, size: 6.5), accessibilityLabel: "Pause", tooltip: "Pause (C)")
    let stopButton = WenampHardwareButton(frame: .zero, style: .icon(.stop, size: 6.0), accessibilityLabel: "Stop", tooltip: "Stop (V)")
    let nextButton = WenampHardwareButton(frame: .zero, style: .icon(.next, size: 6.5), accessibilityLabel: "Next Track", tooltip: "Next (B)")
    let ejectButton = WenampHardwareButton(frame: .zero, style: .icon(.eject, size: 6.5), accessibilityLabel: "Open Files", tooltip: "Open Audio / Playlist / Skin (Cmd+O)")

    let shuffleButton = WenampHardwareButton(frame: .zero, style: .modeKey(icon: .shuffle, title: "SHUF", subtitle: "OFF"), accessibilityLabel: "Shuffle Mode", tooltip: "Cycle Shuffle: Off / On / Smart")
    let repeatButton = WenampHardwareButton(frame: .zero, style: .modeKey(icon: .repeatIcon, title: "REP", subtitle: "OFF"), accessibilityLabel: "Repeat Mode", tooltip: "Cycle Repeat: Off / All / One")

    // Mixer & visibility cluster (right column)
    let volumeSlider = WenampHorizontalSlider(frame: .zero, mode: .volume, accessibilityLabel: "Volume")
    let balanceSlider = WenampHorizontalSlider(frame: .zero, mode: .balance, accessibilityLabel: "Stereo Balance")
    let eqToggle = WenampHardwareButton(frame: .zero, style: .ledText("EQ", fontSize: 5.5, ledOnRight: true), accessibilityLabel: "Toggle Graphic Equalizer", tooltip: "Show / Hide 10-Band EQ (Alt+G)")
    let plToggle = WenampHardwareButton(frame: .zero, style: .ledText("PL", fontSize: 5.5, ledOnRight: true), accessibilityLabel: "Show Queue", tooltip: "Switch to Playback Queue (Alt+E)")
    let mlToggle = WenampHardwareButton(frame: .zero, style: .ledText("ML", fontSize: 5.5, ledOnRight: true), accessibilityLabel: "Show Media Library", tooltip: "Switch to Media Library (Alt+L)")
    let themeToggle = WenampHardwareButton(frame: .zero, style: .iconAndText(.sun, "LIGHT", fontSize: 5.3), accessibilityLabel: "Toggle Light or Dark Theme", tooltip: "Switch Dark / Light Theme (Cmd+Shift+L)")

    // Full-width Seek rail
    let seekSlider = WenampHorizontalSlider(frame: .zero, mode: .seek, accessibilityLabel: "Seek Track Position")

    private var currentMetrics = PlayerMetrics(width: 720)

    override var isFlipped: Bool { true }

    override init(frame: NSRect) {
        super.init(frame: frame)
        self.marqueeView.fontSize = 8.2

        let subviews: [NSView] = [
            self.titleBar,
            self.clutterO, self.clutterA, self.clutterI, self.clutterD, self.clutterV,
            self.clockView, self.spectrumView, self.marqueeView, self.likeButton,
            self.prevButton, self.playButton, self.pauseButton, self.stopButton, self.nextButton, self.ejectButton,
            self.shuffleButton, self.repeatButton,
            self.volumeSlider, self.balanceSlider,
            self.eqToggle, self.plToggle, self.mlToggle, self.themeToggle,
            self.seekSlider,
        ]
        for sub in subviews {
            self.addSubview(sub)
        }
        self.layoutControls()
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func layout() {
        super.layout()
        self.layoutControls()
    }

    private struct PlayerMetrics {
        let width: CGFloat
        let mixerRect: NSRect
        let transportRect: NSRect
        let clutterRect: NSRect
        let lcdRect: NSRect
        let telemetryDividerX: CGFloat
        let rightPaneX: CGFloat
        let rightPaneMaxX: CGFloat
        let horizontalDividerY: CGFloat
        let seekRect: NSRect

        init(width: CGFloat) {
            self.width = width
            let rightMargin: CGFloat = 7.5
            let leftMargin: CGFloat = 7.5
            let colGap: CGFloat = 8.0
            let mixerW: CGFloat = 180.0
            let transportW: CGFloat = 155.0

            let mixerX = width - rightMargin - mixerW
            let transportX = mixerX - colGap - transportW
            let displayW = max(210, transportX - colGap - leftMargin)

            self.mixerRect = NSRect(x: mixerX, y: 19.5, width: mixerW, height: 40)
            self.transportRect = NSRect(x: transportX, y: 19.5, width: transportW, height: 40)
            self.clutterRect = NSRect(x: leftMargin, y: 20.5, width: 11.0, height: 38.0)
            self.lcdRect = NSRect(x: leftMargin + 13.5, y: 20.5, width: displayW - 13.5, height: 38.0)

            let telemetryW: CGFloat = 77.0
            self.telemetryDividerX = self.lcdRect.minX + telemetryW
            self.rightPaneX = self.telemetryDividerX + 6.0
            self.rightPaneMaxX = self.lcdRect.maxX - 5.0
            self.horizontalDividerY = self.lcdRect.minY + 20.5
            self.seekRect = NSRect(x: leftMargin, y: 63.0, width: max(100, width - leftMargin * 2), height: 9.5)
        }
    }

    private func layoutControls() {
        let w = self.bounds.width
        let m = PlayerMetrics(width: w)
        self.currentMetrics = m

        self.titleBar.frame = NSRect(x: 0.5, y: 0.5, width: max(0, w - 1), height: 15)

        // Clutterbar O A I D V inside 11×38 well
        let clutterButtons = [self.clutterO, self.clutterA, self.clutterI, self.clutterD, self.clutterV]
        for (i, btn) in clutterButtons.enumerated() {
            btn.frame = NSRect(x: m.clutterRect.minX + 1.0, y: m.clutterRect.minY + 1.5 + CGFloat(i) * 7.0, width: 9.0, height: 6.5)
        }

        // Wide OLED LCD internal layout
        self.clockView.frame = NSRect(x: m.lcdRect.minX + 16.5, y: m.lcdRect.minY + 4.0, width: 46.5, height: 15.0)
        self.spectrumView.frame = NSRect(x: m.lcdRect.minX + 5.0, y: m.lcdRect.minY + 22.5, width: 67.5, height: 11.5)

        let rightW = max(40, m.rightPaneMaxX - m.rightPaneX)
        self.marqueeView.frame = NSRect(x: m.rightPaneX, y: m.lcdRect.minY + 3.5, width: rightW, height: 14.0)
        self.likeButton.frame = NSRect(x: m.rightPaneMaxX - 14.0, y: m.horizontalDividerY + 3.0, width: 14.0, height: 11.5)

        // Transport cluster (6 top keys + 2 centered mode keys below)
        let tBtns = [self.prevButton, self.playButton, self.pauseButton, self.stopButton, self.nextButton, self.ejectButton]
        let tGap: CGFloat = 2.5
        let tBtnW = (m.transportRect.width - tGap * 5) / 6.0
        for (i, btn) in tBtns.enumerated() {
            btn.frame = NSRect(
                x: m.transportRect.minX + CGFloat(i) * (tBtnW + tGap),
                y: m.transportRect.minY + 1.0,
                width: tBtnW,
                height: 16.5
            )
        }

        let modeW: CGFloat = 53.0
        let modeGap: CGFloat = 6.0
        let modeStartX = m.transportRect.minX + (m.transportRect.width - (modeW * 2 + modeGap)) / 2.0
        self.shuffleButton.frame = NSRect(x: modeStartX, y: m.transportRect.minY + 21.0, width: modeW, height: 17.5)
        self.repeatButton.frame = NSRect(x: modeStartX + modeW + modeGap, y: m.transportRect.minY + 21.0, width: modeW, height: 17.5)

        // Mixer & visibility column (Volume + Balance top, EQ / PL / ML bottom)
        let volX = m.mixerRect.minX
        let balX = m.mixerRect.minX + 93.5
        self.volumeSlider.frame = NSRect(x: volX, y: 31.0, width: 86.5, height: 8.0)
        self.balanceSlider.frame = NSRect(x: balX, y: 31.0, width: 86.5, height: 8.0)

        let visW: CGFloat = 25.0
        let visGap: CGFloat = 3.5
        self.eqToggle.frame = NSRect(x: volX, y: 42.5, width: visW, height: 14.0)
        self.plToggle.frame = NSRect(x: volX + (visW + visGap), y: 42.5, width: visW, height: 14.0)
        self.mlToggle.frame = NSRect(x: volX + (visW + visGap) * 2, y: 42.5, width: visW, height: 14.0)
        self.themeToggle.frame = NSRect(x: balX + 86.5 - 48.0, y: 42.5, width: 48.0, height: 14.0)

        // Full-width seek rail
        self.seekSlider.frame = m.seekRect
    }

    override func draw(_: NSRect) {
        let b = self.bounds
        let m = self.currentMetrics
        let px = WenampChrome.hairlineWidth(in: self)

        WenampChrome.drawChassisBackground(in: b, view: self)

        // Clutterbar recessed well
        WenampChrome.drawRecessedBox(in: m.clutterRect, view: self, fill: WenampTokens.surfaceControlWell)

        // Wide OLED LCD well (stays smoked-glass obsidian with luminous phosphor in both Dark & Light themes)
        WenampChrome.drawOLEDWell(in: m.lcdRect, view: self)

        // Play / Pause / Stop status glyph inside LCD top-left
        let glyphRect = NSRect(x: m.lcdRect.minX + 6.5, y: m.lcdRect.minY + 9.0, width: 5.5, height: 5.5)
        switch self.playState {
        case .playing:
            WenampIcon.play.draw(in: glyphRect, color: WenampTokens.signalOLEDPhosphor)
        case .paused:
            WenampIcon.pause.draw(in: glyphRect, color: WenampTokens.signalOLEDAmber)
        case .stopped:
            WenampIcon.stop.draw(in: glyphRect, color: WenampTokens.signalOLEDStandby)
        }

        // Internal LCD dividers (vertical telemetry separator + horizontal track/format separator)
        WenampTokens.edgeOLEDDivider.setFill()
        NSRect(x: m.telemetryDividerX, y: m.lcdRect.minY + 2.0, width: px, height: m.lcdRect.height - 4.0).fill()
        NSRect(x: m.rightPaneX - 2.0, y: m.horizontalDividerY, width: max(0, m.rightPaneMaxX - m.rightPaneX + 2.0), height: px).fill()

        // Bottom LCD format strip: 256 kbps | 48 kHz | STEREO | [YTM] ... [Heart]
        let metaY = m.horizontalDividerY + 4.5
        let maxMetaX = self.likeButton.frame.minX - 6.0
        var cursorX = m.rightPaneX

        func drawValueAndUnit(_ value: String, _ unit: String, trailingSpace: CGFloat) {
            let valAttr = WenampTokens.attributed(
                value,
                font: WenampTokens.monoFont(size: 7.2, weight: .bold),
                color: WenampTokens.signalOLEDPhosphor
            )
            let unitAttr = WenampTokens.attributed(
                unit,
                font: WenampTokens.monoFont(size: 5.3, weight: .regular),
                color: WenampTokens.textOLEDSecondary
            )
            let vs = valAttr.size()
            let us = unitAttr.size()
            guard cursorX + vs.width + us.width + 4 < maxMetaX else { return }
            valAttr.draw(in: NSRect(x: cursorX, y: metaY, width: vs.width + 2, height: vs.height))
            cursorX += vs.width + 2.0
            unitAttr.draw(in: NSRect(x: cursorX, y: metaY + 1.5, width: us.width + 2, height: us.height))
            cursorX += us.width + trailingSpace
        }

        drawValueAndUnit(self.bitrateText, "kbps", trailingSpace: 18.0)
        drawValueAndUnit(self.sampleRateText, "kHz", trailingSpace: 18.0)

        let chAttr = WenampTokens.attributed(
            self.channelText,
            font: WenampTokens.monoFont(size: 6.2, weight: .bold),
            color: WenampTokens.signalOLEDPhosphor,
            tracking: 0.35
        )
        let chSz = chAttr.size()
        if cursorX + chSz.width + 6 < maxMetaX {
            chAttr.draw(in: NSRect(x: cursorX, y: metaY + 0.8, width: chSz.width + 2, height: chSz.height))
            cursorX += chSz.width + 18.0
        }

        let badgeW: CGFloat = 24.0
        if cursorX + badgeW < maxMetaX {
            let badgeX = min(cursorX, maxMetaX - badgeW)
            WenampChrome.drawSourceBadge(
                self.sourceBadgeText,
                in: NSRect(x: badgeX, y: m.horizontalDividerY + 4.0, width: badgeW, height: 10.0),
                view: self,
                onOLED: true
            )
        }

        // Mixer column legends (VOLUME + %, L / C / R)
        let volX = m.mixerRect.minX
        let balX = m.mixerRect.minX + 93.5
        let labelFont = WenampTokens.monoFont(size: 5.2, weight: .semibold)

        WenampTokens.attributed("VOLUME", font: labelFont, color: WenampTokens.textSecondary, tracking: 0.35)
            .draw(in: NSRect(x: volX, y: 23.0, width: 42, height: 7.5))
        WenampTokens.attributed(self.volumePercentText, font: labelFont, color: WenampTokens.textSecondary, alignment: .right)
            .draw(in: NSRect(x: volX + 52, y: 23.0, width: 34.5, height: 7.5))

        WenampTokens.attributed("L", font: labelFont, color: WenampTokens.textSecondary, alignment: .left)
            .draw(in: NSRect(x: balX, y: 23.0, width: 12, height: 7.5))
        WenampTokens.attributed("C", font: labelFont, color: WenampTokens.textSecondary, alignment: .center)
            .draw(in: NSRect(x: balX + 37, y: 23.0, width: 12, height: 7.5))
        WenampTokens.attributed("R", font: labelFont, color: WenampTokens.textSecondary, alignment: .right)
            .draw(in: NSRect(x: balX + 74.5, y: 23.0, width: 12, height: 7.5))

        // Bottom zero-gap seam hairline
        WenampTokens.edgeShadow.setFill()
        NSRect(x: b.minX, y: b.maxY - px, width: b.width, height: px).fill()
    }
}

// MARK: - Landscape Window Shade Bar (720×16)

@MainActor
final class LandscapeShadeView: NSView {
    var isWindowActive: Bool = true { didSet { self.needsDisplay = true } }
    var trackText: String = "Wenamp" { didSet { self.needsDisplay = true } }
    var timeText: String = "00:00" { didSet { self.needsDisplay = true } }
    var isPlaying: Bool = false { didSet { self.needsDisplay = true } }

    var onToggleShade: (() -> Void)?
    var onClose: (() -> Void)?
    var onDragBegan: ((_ screenPoint: NSPoint) -> Void)?
    var onDragMoved: ((_ screenPoint: NSPoint) -> Void)?
    var onDragEnded: (() -> Void)?

    let spectrumView = WenampSpectrumView(frame: .zero, style: .shade8)
    let prevButton = WenampHardwareButton(frame: .zero, style: .icon(.prev, size: 5.5), accessibilityLabel: "Previous")
    let playButton = WenampHardwareButton(frame: .zero, style: .icon(.play, size: 5.5), accessibilityLabel: "Play")
    let pauseButton = WenampHardwareButton(frame: .zero, style: .icon(.pause, size: 5.5), accessibilityLabel: "Pause")
    let stopButton = WenampHardwareButton(frame: .zero, style: .icon(.stop, size: 5.0), accessibilityLabel: "Stop")
    let nextButton = WenampHardwareButton(frame: .zero, style: .icon(.next, size: 5.5), accessibilityLabel: "Next")
    let expandButton = WenampHardwareButton(frame: .zero, style: .icon(.shade, size: 5.5), accessibilityLabel: "Restore Full Window")
    let closeButton = WenampHardwareButton(frame: .zero, style: .icon(.close, size: 5.5), accessibilityLabel: "Close Window")

    private var dragStart: NSPoint?

    override var isFlipped: Bool { true }

    override init(frame: NSRect) {
        super.init(frame: frame)
        self.expandButton.actionHandler = { [weak self] in self?.onToggleShade?() }
        self.closeButton.actionHandler = { [weak self] in self?.onClose?() }
        for sub in [
            self.spectrumView, self.prevButton, self.playButton, self.pauseButton,
            self.stopButton, self.nextButton, self.expandButton, self.closeButton,
        ] as [NSView] {
            self.addSubview(sub)
        }
        self.layoutControls()
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func layout() {
        super.layout()
        self.layoutControls()
    }

    private func layoutControls() {
        let w = self.bounds.width
        self.closeButton.frame = NSRect(x: w - 14.0, y: 3.5, width: 10.0, height: 9.0)
        self.expandButton.frame = NSRect(x: w - 25.5, y: 3.5, width: 10.0, height: 9.0)

        let transportRight = w - 34.0
        let btns = [self.prevButton, self.playButton, self.pauseButton, self.stopButton, self.nextButton]
        let btnW: CGFloat = 12.0
        let gap: CGFloat = 1.5
        let startX = transportRight - (btnW * 5 + gap * 4)
        for (i, btn) in btns.enumerated() {
            btn.frame = NSRect(x: startX + CGFloat(i) * (btnW + gap), y: 3.5, width: btnW, height: 9.0)
        }

        self.spectrumView.frame = NSRect(x: startX - 54.0, y: 3.5, width: 46.0, height: 9.0)
    }

    override func mouseDown(with event: NSEvent) {
        if event.clickCount == 2 {
            self.onToggleShade?()
            return
        }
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
        WenampChrome.drawChassisBackground(
            in: b,
            view: self,
            fill: self.isWindowActive ? WenampTokens.surfaceControlWell : WenampTokens.surfaceWorkbench
        )

        WenampIcon.brandMark.draw(
            in: NSRect(x: 6.0, y: 4.5, width: 9.0, height: 7.0),
            color: WenampTokens.signalPhosphor
        )

        let timeX = self.spectrumView.frame.minX - 36.0
        let titleW = max(60, timeX - 24.0)
        WenampTokens.attributed(
            self.trackText,
            font: WenampTokens.monoFont(size: 6.2, weight: .semibold),
            color: self.isPlaying ? WenampTokens.signalPhosphor : WenampTokens.textPrimary
        ).draw(in: NSRect(x: 20.0, y: 4.0, width: titleW, height: 9.0))

        WenampTokens.attributed(
            self.timeText,
            font: WenampTokens.monoFont(size: 6.2, weight: .bold),
            color: WenampTokens.signalPhosphor,
            alignment: .right
        ).draw(in: NSRect(x: timeX, y: 4.0, width: 32.0, height: 9.0))

        WenampChrome.drawOLEDWell(in: self.spectrumView.frame.insetBy(dx: -1.5, dy: -1.0), view: self)
    }
}

// MARK: - Collapsible Landscape Graphic EQ Drawer Controller (720×112, hidden by default)

@MainActor
final class LandscapeEQDrawerController: NSObject {
    private let coordinator: WenampPlaybackCoordinator

    let drawerView = LandscapeEqualizerDrawerView(frame: NSRect(x: 0, y: 0, width: 720, height: WenampTokens.landscapeEQDrawerHeight))
    private var permissionBannerDismissed = false

    var onCloseRequested: (() -> Void)?

    init(coordinator: WenampPlaybackCoordinator) {
        self.coordinator = coordinator
        super.init()
        self.wireView()
        self.refreshAll()
    }

    func refreshAll() {
        let eq = self.coordinator.equalizerService.settings
        let v = self.drawerView

        v.onButton.isLit = eq.isEnabled
        v.autoButton.isLit = eq.autoEnabled
        v.activePresetName = eq.preset.displayName

        v.splineView.isEQActive = eq.isEnabled
        v.splineView.preampDB = eq.preampDB
        v.splineView.bandGainsDB = eq.bandGainsDB

        v.preampFader.isEQActive = eq.isEnabled
        v.preampFader.gainDB = eq.preampDB
        for (i, fader) in v.bandFaders.enumerated() where i < eq.bandGainsDB.count {
            fader.isEQActive = eq.isEnabled
            fader.gainDB = eq.bandGainsDB[i]
        }

        let needsPermission: Bool
        if case .permissionNeeded = self.coordinator.equalizerService.status,
           self.coordinator.activeBackend != .local,
           !self.permissionBannerDismissed
        {
            needsPermission = true
        } else {
            needsPermission = false
        }
        v.permissionOverlay.isHidden = !needsPermission
        v.needsDisplay = true
    }

    private func wireView() {
        let v = self.drawerView
        v.closeButton.actionHandler = { [weak self] in self?.onCloseRequested?() }

        v.onButton.actionHandler = { [weak self] in
            guard let self else { return }
            self.permissionBannerDismissed = false
            let next = !self.coordinator.equalizerService.settings.isEnabled
            self.coordinator.equalizerService.setEnabled(next)
            self.refreshAll()
        }

        v.autoButton.actionHandler = { [weak self] in
            guard let self else { return }
            let next = !self.coordinator.equalizerService.settings.autoEnabled
            self.coordinator.equalizerService.setAutoEnabled(next)
            self.refreshAll()
        }

        v.presetsButton.actionHandler = { [weak self] in
            self?.presentPresetsMenu()
        }

        v.preampFader.onGainChanged = { [weak self] db in
            self?.coordinator.equalizerService.setPreamp(db)
            self?.refreshAll()
        }

        for (index, fader) in v.bandFaders.enumerated() {
            fader.onGainChanged = { [weak self] db in
                self?.coordinator.equalizerService.setGain(forBandAt: index, to: db)
                self?.refreshAll()
            }
        }

        v.permissionOverlay.onGrantAccess = { [weak self] in
            self?.coordinator.equalizerService.requestAudioCaptureAccess()
            self?.refreshAll()
        }
        v.permissionOverlay.onDismiss = { [weak self] in
            self?.permissionBannerDismissed = true
            self?.refreshAll()
        }
    }

    private func presentPresetsMenu() {
        let menu = NSMenu(title: "EQ Presets")
        let activePreset = self.coordinator.equalizerService.settings.preset

        for preset in EQPreset.primaryMenuOrder {
            let item = NSMenuItem(title: preset.displayName, action: #selector(self.selectPresetAction(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = preset.rawValue
            item.state = (activePreset == preset) ? .on : .off
            menu.addItem(item)
        }

        let moreItem = NSMenuItem(title: "More Presets", action: nil, keyEquivalent: "")
        let moreSubmenu = NSMenu(title: "More Presets")
        for preset in EQPreset.pickerOrder where !EQPreset.primaryMenuOrder.contains(preset) {
            let item = NSMenuItem(title: preset.displayName, action: #selector(self.selectPresetAction(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = preset.rawValue
            item.state = (activePreset == preset) ? .on : .off
            moreSubmenu.addItem(item)
        }
        moreItem.submenu = moreSubmenu
        menu.addItem(moreItem)

        let customPresets = self.coordinator.equalizerService.customPresets
        if !customPresets.isEmpty {
            menu.addItem(.separator())
            let header = NSMenuItem(title: "Custom Presets", action: nil, keyEquivalent: "")
            header.isEnabled = false
            menu.addItem(header)
            for custom in customPresets {
                let item = NSMenuItem(title: custom.name, action: #selector(self.selectCustomPresetAction(_:)), keyEquivalent: "")
                item.target = self
                item.representedObject = custom.id.uuidString
                menu.addItem(item)
            }
            let deleteMenuItem = NSMenuItem(title: "Delete Custom Preset", action: nil, keyEquivalent: "")
            let deleteSub = NSMenu(title: "Delete Custom Preset")
            for custom in customPresets {
                let item = NSMenuItem(title: custom.name, action: #selector(self.deleteCustomPresetAction(_:)), keyEquivalent: "")
                item.target = self
                item.representedObject = custom.id.uuidString
                deleteSub.addItem(item)
            }
            deleteMenuItem.submenu = deleteSub
            menu.addItem(deleteMenuItem)
        }

        menu.addItem(.separator())

        let saveCustomItem = NSMenuItem(title: "Save Custom Preset...", action: #selector(self.saveCustomPresetAction), keyEquivalent: "")
        saveCustomItem.target = self
        menu.addItem(saveCustomItem)

        let importItem = NSMenuItem(title: "Import .eqf...", action: #selector(self.importEQFAction), keyEquivalent: "")
        importItem.target = self
        menu.addItem(importItem)

        let exportItem = NSMenuItem(title: "Export .eqf...", action: #selector(self.exportEQFAction), keyEquivalent: "")
        exportItem.target = self
        menu.addItem(exportItem)

        menu.addItem(.separator())

        let resetItem = NSMenuItem(title: "Zero All Bands", action: #selector(self.resetEQAction), keyEquivalent: "")
        resetItem.target = self
        menu.addItem(resetItem)

        let btn = self.drawerView.presetsButton
        menu.popUp(positioning: nil, at: NSPoint(x: 0, y: btn.bounds.height + 2), in: btn)
    }

    @objc private func selectPresetAction(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String,
              let preset = EQPreset(rawValue: raw)
        else { return }
        self.coordinator.equalizerService.apply(preset: preset)
        self.refreshAll()
    }

    @objc private func resetEQAction() {
        self.coordinator.equalizerService.reset()
        self.refreshAll()
    }

    @objc private func saveCustomPresetAction() {
        let alert = NSAlert()
        alert.messageText = "Save Custom EQ Preset"
        alert.informativeText = "Enter a name for the current 10-band EQ and preamp settings."
        alert.addButton(withTitle: "Save")
        alert.addButton(withTitle: "Cancel")

        let input = NSTextField(frame: NSRect(x: 0, y: 0, width: 240, height: 24))
        input.placeholderString = "e.g. Late Night Bass"
        alert.accessoryView = input
        alert.window.initialFirstResponder = input

        if alert.runModal() == .alertFirstButtonReturn {
            self.coordinator.equalizerService.saveCustomPreset(name: input.stringValue)
            self.refreshAll()
        }
    }

    @objc private func selectCustomPresetAction(_ sender: NSMenuItem) {
        guard let rawID = sender.representedObject as? String,
              let uuid = UUID(uuidString: rawID),
              let preset = self.coordinator.equalizerService.customPresets.first(where: { $0.id == uuid })
        else { return }
        self.coordinator.equalizerService.applyCustomPreset(preset)
        self.refreshAll()
    }

    @objc private func deleteCustomPresetAction(_ sender: NSMenuItem) {
        guard let rawID = sender.representedObject as? String,
              let uuid = UUID(uuidString: rawID)
        else { return }
        self.coordinator.equalizerService.deleteCustomPreset(id: uuid)
        self.refreshAll()
    }

    @objc private func importEQFAction() {
        let panel = NSOpenPanel()
        panel.title = "Import Winamp EQ Preset (.eqf)"
        panel.allowedContentTypes = [UTType(filenameExtension: "eqf") ?? .data]
        panel.allowsMultipleSelection = false
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            let data = try Data(contentsOf: url)
            let presets = try EQFParser.parse(data)
            if let first = presets.first {
                self.coordinator.equalizerService.applyEQFPreset(first)
                self.refreshAll()
            }
        } catch {
            NSAlert(error: error).runModal()
        }
    }

    @objc private func exportEQFAction() {
        let panel = NSSavePanel()
        panel.title = "Export Winamp EQ Preset (.eqf)"
        panel.nameFieldStringValue = "WenampPreset.eqf"
        panel.allowedContentTypes = [UTType(filenameExtension: "eqf") ?? .data]
        guard panel.runModal() == .OK, let url = panel.url else { return }
        let presetName = url.deletingPathExtension().lastPathComponent
        let eqf = self.coordinator.equalizerService.currentEQFPreset(name: presetName)
        let data = EQFParser.serialize([eqf])
        do {
            try data.write(to: url, options: .atomic)
        } catch {
            NSAlert(error: error).runModal()
        }
    }
}

// MARK: - Landscape Graphic EQ Drawer View (Full-width 10-Band Rack)

@MainActor
final class LandscapeEqualizerDrawerView: NSView {
    var activePresetName: String = "Flat" { didSet { self.needsDisplay = true } }

    let onButton = WenampHardwareButton(frame: .zero, style: .ledText("ON", fontSize: 5.5, ledOnRight: false), accessibilityLabel: "Enable Equalizer")
    let autoButton = WenampHardwareButton(frame: .zero, style: .text("AUTO", fontSize: 5.5), accessibilityLabel: "Auto EQ Preset")
    let presetsButton = WenampHardwareButton(frame: .zero, style: .dropdownText("PRESETS", fontSize: 5.5), accessibilityLabel: "Equalizer Presets")
    let closeButton = WenampHardwareButton(frame: .zero, style: .icon(.close, size: 5.0), accessibilityLabel: "Hide Equalizer")

    let splineView = WenampEQSplineView(frame: .zero)
    let preampFader: WenampEQFaderView
    let bandFaders: [WenampEQFaderView]
    let permissionOverlay = AudioPermissionOverlayView(frame: .zero)

    private var faderEnclosureRect: NSRect = .zero
    private var preampDividerX: CGFloat = 0

    override var isFlipped: Bool { true }

    override init(frame: NSRect) {
        self.preampFader = WenampEQFaderView(
            frame: .zero,
            label: "PREAMP",
            accessibilityLabel: "Preamp gain"
        )
        self.bandFaders = EQBand.defaultBands.map { band in
            WenampEQFaderView(
                frame: .zero,
                label: band.displayLabel,
                accessibilityLabel: "\(band.displayLabel) Hz band gain"
            )
        }

        super.init(frame: frame)
        self.permissionOverlay.isHidden = true

        self.addSubview(self.onButton)
        self.addSubview(self.autoButton)
        self.addSubview(self.presetsButton)
        self.addSubview(self.closeButton)
        self.addSubview(self.splineView)
        self.addSubview(self.preampFader)
        for fader in self.bandFaders {
            self.addSubview(fader)
        }
        self.addSubview(self.permissionOverlay)
        self.layoutDrawer()
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func layout() {
        super.layout()
        self.layoutDrawer()
    }

    private func layoutDrawer() {
        let w = self.bounds.width
        let h = self.bounds.height

        // Left bank: header controls + wide live cubic spline curve
        let leftX: CGFloat = 7.5
        let leftW: CGFloat = min(248.0, max(200.0, w * 0.34))

        self.onButton.frame = NSRect(x: leftX, y: 20.0, width: 28.0, height: 14.0)
        self.autoButton.frame = NSRect(x: leftX + 31.0, y: 20.0, width: 32.0, height: 14.0)
        self.presetsButton.frame = NSRect(x: leftX + leftW - 56.0, y: 20.0, width: 56.0, height: 14.0)
        self.splineView.frame = NSRect(x: leftX, y: 39.0, width: leftW, height: max(46.0, h - 47.0))

        // Close button top-right of drawer
        self.closeButton.frame = NSRect(x: w - 18.0, y: 5.5, width: 10.5, height: 9.5)

        // Right bank: recessed fader enclosure with PREAMP + 10 evenly distributed bands
        let rightX = leftX + leftW + 10.0
        let rightW = max(280.0, w - rightX - 7.5)
        self.faderEnclosureRect = NSRect(x: rightX, y: 20.0, width: rightW, height: max(68.0, h - 28.0))

        let faderH = self.faderEnclosureRect.height - 10.0
        let faderY = self.faderEnclosureRect.minY + 5.0

        let preampColW: CGFloat = 38.0
        self.preampFader.frame = NSRect(
            x: self.faderEnclosureRect.minX + 6.0,
            y: faderY,
            width: preampColW,
            height: faderH
        )
        self.preampDividerX = self.faderEnclosureRect.minX + preampColW + 11.0

        let bankStartX = self.preampDividerX + 6.0
        let bankW = max(200.0, self.faderEnclosureRect.maxX - bankStartX - 6.0)
        let bandCount = max(1, self.bandFaders.count)
        let colStep = bankW / CGFloat(bandCount)
        let faderW = min(26.0, max(18.0, colStep - 2.0))
        for (i, fader) in self.bandFaders.enumerated() {
            let cx = bankStartX + colStep * (CGFloat(i) + 0.5)
            fader.frame = NSRect(x: cx - faderW / 2.0, y: faderY, width: faderW, height: faderH)
        }

        // Permission banner overlay centered cleanly when macOS audio tap permission is missing
        let overlayW = min(380.0, w - 20.0)
        self.permissionOverlay.frame = NSRect(x: (w - overlayW) / 2.0, y: 11.0, width: overlayW, height: 90.0)
        self.permissionOverlay.dismissButton.frame = NSRect(x: overlayW - 16.0, y: 4.0, width: 11.0, height: 10.0)
    }

    override func draw(_: NSRect) {
        let b = self.bounds
        let px = WenampChrome.hairlineWidth(in: self)

        WenampChrome.drawChassisBackground(in: b, view: self, fill: WenampTokens.surfaceChassis)

        // Compact drawer header strip (GRAPHIC EQ · 10 BAND · Active Preset)
        WenampIcon.equalizer.draw(in: NSRect(x: 8.0, y: 6.5, width: 7.0, height: 7.0), color: WenampTokens.signalPhosphor)
        WenampTokens.attributed(
            "GRAPHIC EQ",
            font: WenampTokens.monoFont(size: 5.8, weight: .bold),
            color: WenampTokens.textPrimary,
            tracking: 0.7
        ).draw(in: NSRect(x: 18.0, y: 6.0, width: 64.0, height: 8.5))

        WenampTokens.attributed(
            "10 BAND  |  \(self.activePresetName.uppercased())",
            font: WenampTokens.monoFont(size: 5.3, weight: .medium),
            color: WenampTokens.textSecondary,
            tracking: 0.4
        ).draw(in: NSRect(x: 82.0, y: 6.3, width: 220.0, height: 8.0))

        // Recessed fader enclosure
        WenampChrome.drawRecessedBox(in: self.faderEnclosureRect, view: self, fill: WenampTokens.surfaceControlWell)

        // Divider between PREAMP and 10-band rack
        WenampTokens.edgeDivider.setFill()
        NSRect(
            x: self.preampDividerX,
            y: self.faderEnclosureRect.minY + 6.0,
            width: px,
            height: self.faderEnclosureRect.height - 12.0
        ).fill()

        // Bottom zero-gap seam hairline separating EQ drawer from Library Frame
        WenampTokens.edgeShadow.setFill()
        NSRect(x: b.minX, y: b.maxY - px, width: b.width, height: px).fill()
    }
}
