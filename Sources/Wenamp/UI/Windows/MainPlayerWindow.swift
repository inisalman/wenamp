import AppKit
import AudioDSP
import Foundation
import WinampSkinEngine

/// Classic 275×116 Main Player window (and 275×14 Shade mode) implemented pixel-for-pixel
/// against `docs/design/DESIGN_SPEC.md`, `docs/design/tokens.json`, and `01-docked-classic-stack.png`.
@MainActor
final class MainPlayerPanelController: NSObject {
    private let coordinator: WenampPlaybackCoordinator

    let fullContentView = MainPlayerFullView(frame: NSRect(x: 0, y: 0, width: 275, height: 116))
    let shadeContentView = MainPlayerShadeView(frame: NSRect(x: 0, y: 0, width: 275, height: 14))

    private(set) var isShaded = false

    var onToggleEQ: (() -> Void)?
    var onTogglePL: (() -> Void)?
    var onToggleML: (() -> Void)?
    var onToggleShade: (() -> Void)?
    var onMinimizeRequested: (() -> Void)?
    var onOpenSkinSwitcher: (() -> Void)?
    var onToggleAlwaysOnTop: (() -> Void)?
    var onShowTrackInfo: (() -> Void)?
    var onToggleDoubleSize: (() -> Void)?
    var onOpenFilePicker: (() -> Void)?
    var onDragBegan: ((_ screenPoint: NSPoint) -> Void)?
    var onDragMoved: ((_ screenPoint: NSPoint) -> Void)?
    var onDragEnded: (() -> Void)?
    var onCloseRequested: (() -> Void)?

    var activeView: NSView {
        self.isShaded ? self.shadeContentView : self.fullContentView
    }

    var logicalHeight: CGFloat {
        self.isShaded ? WenampTokens.shadeHeight : WenampTokens.mainHeight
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
        isPLOpen: Bool,
        isMLOpen: Bool,
        isAlwaysOnTop: Bool,
        isDoubleSize: Bool
    ) {
        self.fullContentView.eqToggle.isLit = isEQOpen
        self.fullContentView.plToggle.isLit = isPLOpen
        self.fullContentView.mlToggle.isLit = isMLOpen
        self.fullContentView.clutterA.isChecked = isAlwaysOnTop
        self.fullContentView.clutterD.isChecked = isDoubleSize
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

        self.fullContentView.playState = c.isPlaying ? .playing : (c.isPaused ? .paused : .stopped)
        self.fullContentView.clockView.displaySeconds = clockSeconds
        self.fullContentView.clockView.isRemaining = c.showRemainingTime
        self.fullContentView.clockView.isActive = (track != nil)

        self.fullContentView.marqueeView.text = track?.marqueeLine ?? "Wenamp - Open Media Library (Alt+L) or drop audio files"
        self.fullContentView.bitrateText = track?.bitrateKbps.map { "\($0)" } ?? "---"
        self.fullContentView.sampleRateText = track?.sampleRateKHz.map { "\($0)" } ?? "--"
        self.fullContentView.channelText = (track?.isStereo ?? true) ? "STEREO" : "MONO"
        self.fullContentView.sourceBadgeText = track?.sourceBadge ?? "YTM"

        let supportsLike = track?.supportsLike ?? false
        let liked = c.isCurrentTrackLiked
        self.fullContentView.likeButton.isEnabled = supportsLike
        self.fullContentView.likeButton.contentStyle = .icon(liked ? .heartFilled : .heart, size: 6.5)
        self.fullContentView.likeButton.iconTintOverride = liked ? WenampTokens.textPrimary : WenampTokens.textSecondary

        if !self.fullContentView.volumeSlider.isDragging {
            self.fullContentView.volumeSlider.value = c.volume
        }
        self.fullContentView.volumePercentText = "\(Int((c.volume * 100).rounded()))%"

        if !self.fullContentView.balanceSlider.isDragging {
            self.fullContentView.balanceSlider.value = Double(c.balance)
        }

        if !self.fullContentView.seekSlider.isDragging {
            self.fullContentView.seekSlider.value = duration > 0 ? min(1, max(0, elapsed / duration)) : 0
        }
        self.fullContentView.seekSlider.isEnabled = (duration > 0)

        self.fullContentView.playButton.isLit = c.isPlaying
        self.fullContentView.pauseButton.isLit = c.isPaused

        // Tri-state Shuffle
        switch c.shuffleMode {
        case .off:
            self.fullContentView.shuffleButton.isLit = false
            self.fullContentView.shuffleButton.contentStyle = .modeKey(icon: .shuffle, title: "SHUF", subtitle: "OFF")
            self.fullContentView.shuffleButton.setAccessibilityValue("Off")
        case .on:
            self.fullContentView.shuffleButton.isLit = true
            self.fullContentView.shuffleButton.contentStyle = .modeKey(icon: .shuffle, title: "SHUF", subtitle: "ON")
            self.fullContentView.shuffleButton.setAccessibilityValue("Shuffle")
        case .smart:
            self.fullContentView.shuffleButton.isLit = true
            self.fullContentView.shuffleButton.contentStyle = .modeKey(icon: .smartShuffle, title: "SHUF", subtitle: "SMART")
            self.fullContentView.shuffleButton.setAccessibilityValue("Smart Shuffle")
        }

        // Tri-state Repeat
        switch c.repeatMode {
        case .off:
            self.fullContentView.repeatButton.isLit = false
            self.fullContentView.repeatButton.contentStyle = .modeKey(icon: .repeatIcon, title: "REP", subtitle: "OFF")
            self.fullContentView.repeatButton.setAccessibilityValue("Off")
        case .all:
            self.fullContentView.repeatButton.isLit = true
            self.fullContentView.repeatButton.contentStyle = .modeKey(icon: .repeatIcon, title: "REP", subtitle: "ALL")
            self.fullContentView.repeatButton.setAccessibilityValue("Repeat All")
        case .one:
            self.fullContentView.repeatButton.isLit = true
            self.fullContentView.repeatButton.contentStyle = .modeKey(icon: .repeatOne, title: "REP", subtitle: "ONE")
            self.fullContentView.repeatButton.setAccessibilityValue("Repeat One")
        }

        self.fullContentView.spectrumView.mode = c.visualizerMode
        self.fullContentView.clutterV.isChecked = (c.visualizerMode != .off)
        self.fullContentView.needsDisplay = true

        // Shade view refresh
        self.shadeContentView.trackText = track?.displayLine ?? "Wenamp"
        self.shadeContentView.timeText = WenampTrack.formatTime(clockSeconds)
        self.shadeContentView.isPlaying = c.isPlaying
        self.shadeContentView.playButton.isLit = c.isPlaying
        self.shadeContentView.pauseButton.isLit = c.isPaused
        self.shadeContentView.spectrumView.mode = c.visualizerMode
        self.shadeContentView.needsDisplay = true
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

        v.clutterO.actionHandler = { [weak self] in self?.onOpenSkinSwitcher?() }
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

// MARK: - Full Main Player Surface (275×116)

@MainActor
final class MainPlayerFullView: NSView {
    enum PlayGlyphState {
        case playing, paused, stopped
    }

    var playState: PlayGlyphState = .stopped
    var bitrateText: String = "---"
    var sampleRateText: String = "--"
    var channelText: String = "STEREO"
    var sourceBadgeText: String = "YTM"
    var volumePercentText: String = "80%"

    let titleBar = WenampTitleBarView(
        frame: NSRect(x: 0.5, y: 0.5, width: 274, height: 15),
        title: "WENAMP",
        leftDecoration: .deckMark,
        classicSpriteKind: .main
    )

    // Clutterbar O-A-I-D-V
    let clutterO = WenampHardwareButton(frame: NSRect(x: 8, y: 21, width: 8, height: 6.5), style: .clutterKey("O"), accessibilityLabel: "Options and Skins")
    let clutterA = WenampHardwareButton(frame: NSRect(x: 8, y: 28, width: 8, height: 6.5), style: .clutterKey("A"), accessibilityLabel: "Always on Top")
    let clutterI = WenampHardwareButton(frame: NSRect(x: 8, y: 34.5, width: 8, height: 6.5), style: .clutterKey("I"), accessibilityLabel: "Track Info")
    let clutterD = WenampHardwareButton(frame: NSRect(x: 8, y: 41.5, width: 8, height: 6.5), style: .clutterKey("D"), accessibilityLabel: "Double Size 2x")
    let clutterV = WenampHardwareButton(frame: NSRect(x: 8, y: 48, width: 8, height: 6.5), style: .clutterKey("V"), accessibilityLabel: "Cycle Visualizer")

    // LCD telemetry & marquee
    let clockView = WenampSevenSegmentClockView(frame: NSRect(x: 35.5, y: 24, width: 41.5, height: 13.5))
    let spectrumView = WenampSpectrumView(frame: NSRect(x: 26, y: 41, width: 69, height: 10.5), style: .full19)
    let marqueeView = WenampMarqueeView(frame: NSRect(x: 105, y: 24, width: 158.5, height: 12))
    let likeButton = WenampHardwareButton(
        frame: NSRect(x: 251.5, y: 41.5, width: 12, height: 10.5),
        style: .icon(.heart, size: 6.5),
        accessibilityLabel: "Like track"
    )

    // Sliders & window toggles
    let volumeSlider = WenampHorizontalSlider(frame: NSRect(x: 6.5, y: 67.5, width: 90.5, height: 9.5), mode: .volume, accessibilityLabel: "Volume")
    let balanceSlider = WenampHorizontalSlider(frame: NSRect(x: 101.5, y: 67.5, width: 96.5, height: 9.5), mode: .balance, accessibilityLabel: "Stereo Balance")

    let eqToggle = WenampHardwareButton(frame: NSRect(x: 204, y: 61.5, width: 20.5, height: 13.5), style: .ledText("EQ", fontSize: 5.5, ledOnRight: true), accessibilityLabel: "Toggle Equalizer")
    let plToggle = WenampHardwareButton(frame: NSRect(x: 226, y: 61.5, width: 20.5, height: 13.5), style: .ledText("PL", fontSize: 5.5, ledOnRight: true), accessibilityLabel: "Toggle Playlist Editor")
    let mlToggle = WenampHardwareButton(frame: NSRect(x: 248, y: 61.5, width: 20.5, height: 13.5), style: .ledText("ML", fontSize: 5.5, ledOnRight: true), accessibilityLabel: "Toggle Media Library")

    let seekSlider = WenampHorizontalSlider(frame: NSRect(x: 6.5, y: 80.5, width: 262, height: 10), mode: .seek, accessibilityLabel: "Playback position")

    // Transport bank
    let prevButton = WenampHardwareButton(frame: NSRect(x: 6.5, y: 95, width: 21.5, height: 16.5), style: .icon(.prev, size: 6.5), accessibilityLabel: "Previous track (Z)")
    let playButton = WenampHardwareButton(frame: NSRect(x: 29.5, y: 95, width: 21.5, height: 16.5), style: .icon(.play, size: 6.5), accessibilityLabel: "Play (X)")
    let pauseButton = WenampHardwareButton(frame: NSRect(x: 52.5, y: 95, width: 21.5, height: 16.5), style: .icon(.pause, size: 6.5), accessibilityLabel: "Pause (C)")
    let stopButton = WenampHardwareButton(frame: NSRect(x: 75.5, y: 95, width: 21.5, height: 16.5), style: .icon(.stop, size: 6.5), accessibilityLabel: "Stop (V)")
    let nextButton = WenampHardwareButton(frame: NSRect(x: 98.5, y: 95, width: 21.5, height: 16.5), style: .icon(.next, size: 6.5), accessibilityLabel: "Next track (B)")
    let ejectButton = WenampHardwareButton(frame: NSRect(x: 121.5, y: 95, width: 21.5, height: 16.5), style: .icon(.eject, size: 6.5), accessibilityLabel: "Open audio files or skin")

    // Mode toggles
    let shuffleButton = WenampHardwareButton(frame: NSRect(x: 173, y: 95, width: 47, height: 16.5), style: .modeKey(icon: .shuffle, title: "SHUF", subtitle: "OFF"), accessibilityLabel: "Shuffle mode")
    let repeatButton = WenampHardwareButton(frame: NSRect(x: 221.5, y: 95, width: 47, height: 16.5), style: .modeKey(icon: .repeatIcon, title: "REP", subtitle: "OFF"), accessibilityLabel: "Repeat mode")

    override var isFlipped: Bool { true }

    override init(frame: NSRect) {
        super.init(frame: frame)
        self.likeButton.flatWellStyle = true

        // Classic .wsz sprite mappings
        self.prevButton.spriteProvider = { .previous(pressed: $0) }
        self.playButton.spriteProvider = { .play(pressed: $0) }
        self.pauseButton.spriteProvider = { .pause(pressed: $0) }
        self.stopButton.spriteProvider = { .stop(pressed: $0) }
        self.nextButton.spriteProvider = { .next(pressed: $0) }
        self.ejectButton.spriteProvider = { .eject(pressed: $0) }
        self.eqToggle.spriteProvider = { [weak eqToggle] in .eqToggleButton(active: eqToggle?.isLit ?? false, pressed: $0) }
        self.plToggle.spriteProvider = { [weak plToggle] in .plToggleButton(active: plToggle?.isLit ?? false, pressed: $0) }
        self.shuffleButton.spriteProvider = { [weak shuffleButton] in .shuffleButton(active: shuffleButton?.isLit ?? false, pressed: $0) }
        self.repeatButton.spriteProvider = { [weak repeatButton] in .repeatButton(active: repeatButton?.isLit ?? false, pressed: $0) }

        let controls: [NSView] = [
            self.titleBar,
            self.clutterO, self.clutterA, self.clutterI, self.clutterD, self.clutterV,
            self.clockView, self.spectrumView, self.marqueeView, self.likeButton,
            self.volumeSlider, self.balanceSlider,
            self.eqToggle, self.plToggle, self.mlToggle,
            self.seekSlider,
            self.prevButton, self.playButton, self.pauseButton, self.stopButton, self.nextButton, self.ejectButton,
            self.shuffleButton, self.repeatButton,
        ]
        for subview in controls {
            self.addSubview(subview)
        }
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func draw(_: NSRect) {
        let b = self.bounds

        // Classic .wsz main.bmp backdrop when active
        if WenampTokens.isClassicSpriteSkin, let mainBg = SkinManager.shared.currentSkin.sprite(.mainBackground) {
            let ctx = NSGraphicsContext.current
            let prev = ctx?.imageInterpolation
            ctx?.imageInterpolation = .none
            mainBg.draw(in: b)
            if let prev { ctx?.imageInterpolation = prev }
            return
        }

        // Neo-Retro matte anodized chassis
        WenampChrome.drawChassisBackground(in: b, view: self)

        // Clutterbar recessed tray (6.5, 19.5, 11, 36.5)
        WenampChrome.drawRecessedBox(in: NSRect(x: 6.5, y: 19.5, width: 11, height: 36.5), view: self)

        // LCD recessed well (21, 19.5, 247.5, 36.5)
        let lcdRect = NSRect(x: 21, y: 19.5, width: 247.5, height: 36.5)
        WenampChrome.drawLCDWell(in: lcdRect, view: self)

        let px = WenampChrome.hairlineWidth(in: self)
        // Vertical telemetry divider inside LCD at x = 100.5
        WenampTokens.edgeDivider.setFill()
        NSRect(x: 100.5, y: 21.5, width: px, height: 32.5).fill()
        // Horizontal format tray divider inside LCD at y = 37.5
        NSRect(x: 105, y: 37.5, width: 158.5, height: px).fill()

        // Play-state glyph inside LCD telemetry column (26, 28, 5, 5)
        let glyphRect = NSRect(x: 26, y: 28, width: 5, height: 5)
        switch self.playState {
        case .playing:
            WenampIcon.play.draw(in: glyphRect, color: WenampTokens.signalPhosphor)
        case .paused:
            WenampIcon.pause.draw(in: glyphRect, color: WenampTokens.signalAmber)
        case .stopped:
            WenampIcon.stop.draw(in: glyphRect, color: WenampTokens.signalStandby)
        }

        // Format telemetry row inside LCD
        self.drawTelemetryPair(value: self.bitrateText, unit: "kbps", at: NSPoint(x: 105, y: 40.5))
        self.drawTelemetryPair(value: self.sampleRateText, unit: "kHz", at: NSPoint(x: 148, y: 40.5))

        let stereoAttr = WenampTokens.attributed(
            self.channelText,
            font: WenampTokens.monoFont(size: 5.5, weight: .semibold),
            color: WenampTokens.signalPhosphor,
            tracking: 0.35
        )
        stereoAttr.draw(in: NSRect(x: 183.5, y: 42.5, width: 28, height: 8))

        // Source badge pill ("YTM", "YT", "FLAC", "MP3", "WAV")
        let badgeW: CGFloat = max(16.5, CGFloat(self.sourceBadgeText.count) * 4.2 + 5.0)
        WenampChrome.drawSourceBadge(
            self.sourceBadgeText,
            in: NSRect(x: 220.5, y: 42, width: min(26, badgeW), height: 9.5),
            view: self
        )

        // Volume & Balance micro headers
        WenampTokens.attributed(
            "VOLUME",
            font: WenampTokens.monoFont(size: 5.0, weight: .semibold),
            color: WenampTokens.textSecondary,
            tracking: 0.38
        ).draw(in: NSRect(x: 6.5, y: 59.5, width: 42, height: 7))

        WenampTokens.attributed(
            self.volumePercentText,
            font: WenampTokens.monoFont(size: 5.5, weight: .semibold),
            color: WenampTokens.textSecondary,
            alignment: .right
        ).draw(in: NSRect(x: 65, y: 59.5, width: 32, height: 7))

        WenampTokens.attributed("L", font: WenampTokens.monoFont(size: 5.0, weight: .semibold), color: WenampTokens.textSecondary)
            .draw(in: NSRect(x: 101.5, y: 59.5, width: 8, height: 7))
        WenampTokens.attributed("C", font: WenampTokens.monoFont(size: 5.0, weight: .semibold), color: WenampTokens.textSecondary, alignment: .center)
            .draw(in: NSRect(x: 145, y: 59.5, width: 10, height: 7))
        WenampTokens.attributed("R", font: WenampTokens.monoFont(size: 5.0, weight: .semibold), color: WenampTokens.textSecondary, alignment: .right)
            .draw(in: NSRect(x: 190, y: 59.5, width: 8, height: 7))
    }

    private func drawTelemetryPair(value: String, unit: String, at origin: NSPoint) {
        let valAttr = WenampTokens.attributed(
            value,
            font: WenampTokens.monoFont(size: 7.5, weight: .bold),
            color: WenampTokens.signalPhosphor
        )
        let valSize = valAttr.size()
        valAttr.draw(at: origin)

        let unitAttr = WenampTokens.attributed(
            unit,
            font: WenampTokens.monoFont(size: 5.0, weight: .regular),
            color: WenampTokens.textSecondary
        )
        unitAttr.draw(at: NSPoint(x: origin.x + valSize.width + 2.0, y: origin.y + 2.2))
    }
}

// MARK: - Main Player Shade Surface (275×14)

@MainActor
final class MainPlayerShadeView: NSView {
    var trackText: String = "Wenamp"
    var timeText: String = "00:00"
    var isPlaying: Bool = false
    var isWindowActive: Bool = true { didSet { self.needsDisplay = true } }

    var onToggleShade: (() -> Void)?
    var onClose: (() -> Void)?
    var onDragBegan: ((_ screenPoint: NSPoint) -> Void)?
    var onDragMoved: ((_ screenPoint: NSPoint) -> Void)?
    var onDragEnded: (() -> Void)?

    let spectrumView = WenampSpectrumView(frame: NSRect(x: 160, y: 3.5, width: 25.5, height: 7), style: .shade8)
    let prevButton = WenampHardwareButton(frame: NSRect(x: 188.5, y: 2.75, width: 10, height: 8.5), style: .icon(.prev, size: 4.8), accessibilityLabel: "Previous")
    let playButton = WenampHardwareButton(frame: NSRect(x: 199.5, y: 2.75, width: 10, height: 8.5), style: .icon(.play, size: 4.8), accessibilityLabel: "Play")
    let pauseButton = WenampHardwareButton(frame: NSRect(x: 210.5, y: 2.75, width: 10, height: 8.5), style: .icon(.pause, size: 4.8), accessibilityLabel: "Pause")
    let stopButton = WenampHardwareButton(frame: NSRect(x: 221.5, y: 2.75, width: 10, height: 8.5), style: .icon(.stop, size: 4.8), accessibilityLabel: "Stop")
    let nextButton = WenampHardwareButton(frame: NSRect(x: 232.5, y: 2.75, width: 10, height: 8.5), style: .icon(.next, size: 4.8), accessibilityLabel: "Next")
    let expandButton = WenampHardwareButton(frame: NSRect(x: 251, y: 2.75, width: 10, height: 8.5), style: .icon(.shade, size: 4.8), accessibilityLabel: "Expand Main Player")
    let closeButton = WenampHardwareButton(frame: NSRect(x: 262, y: 2.75, width: 10, height: 8.5), style: .icon(.close, size: 4.8), accessibilityLabel: "Close Main Player")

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
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        fatalError("init(coder:) has not been implemented")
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
        WenampChrome.drawChassisBackground(in: b, view: self, fill: WenampTokens.surfaceControlWell)

        WenampTokens.attributed(
            "WENAMP",
            font: WenampTokens.monoFont(size: 5.0, weight: .bold),
            color: self.isWindowActive ? WenampTokens.textPrimary : WenampTokens.textSecondary,
            tracking: 0.4
        ).draw(in: NSRect(x: 3.5, y: 4.0, width: 28, height: 7))

        // Mini LCD marquee + clock well (33.5, 2.25, 123.5, 9.5)
        let miniLCD = NSRect(x: 33.5, y: 2.25, width: 123.5, height: 9.5)
        WenampChrome.drawLCDWell(in: miniLCD, view: self)

        WenampIcon.play.draw(
            in: NSRect(x: 36, y: 5.0, width: 4, height: 4),
            color: self.isPlaying ? WenampTokens.signalPhosphor : WenampTokens.signalStandby
        )
        WenampTokens.attributed(
            self.trackText,
            font: WenampTokens.monoFont(size: 5.5, weight: .semibold),
            color: WenampTokens.signalPhosphor
        ).draw(in: NSRect(x: 42, y: 3.5, width: 88, height: 7.5))

        WenampTokens.attributed(
            self.timeText,
            font: WenampTokens.monoFont(size: 5.5, weight: .bold),
            color: WenampTokens.signalPhosphor,
            alignment: .right
        ).draw(in: NSRect(x: 131, y: 3.5, width: 23, height: 7.5))
    }
}
