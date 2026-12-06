import AppKit
import Foundation
import WebKit

// MARK: - Embedded Landscape Video / MV Pane (inside Shared Catalog Well)

@MainActor
final class LandscapeVideoPaneView: NSView {
    var songTitle: String = "No Video Playing" {
        didSet { if self.songTitle != oldValue { self.needsDisplay = true } }
    }

    var artistName: String = "Play a YouTube Music track or video to watch here" {
        didSet { if self.artistName != oldValue { self.needsDisplay = true } }
    }

    var statusText: String = "YOUTUBE MUSIC VIDEO" {
        didSet { if self.statusText != oldValue { self.needsDisplay = true } }
    }

    var timingText: String = "00:00 / 00:00" {
        didSet { if self.timingText != oldValue { self.needsDisplay = true } }
    }

    var hasStreamVideo: Bool = false {
        didSet {
            if self.hasStreamVideo != oldValue {
                self.updateStageOverlay()
                self.needsDisplay = true
            }
        }
    }

    var isFloatingPiPActive: Bool = false {
        didSet {
            if self.isFloatingPiPActive != oldValue {
                self.popOutButton.isLit = self.isFloatingPiPActive
                self.popOutButton.contentStyle = .text(self.isFloatingPiPActive ? "DOCK VIDEO" : "POP OUT PiP", fontSize: 5.3)
                self.updateStageOverlay()
                self.needsDisplay = true
            }
        }
    }

    var onToggleFloatingPiP: (() -> Void)?
    var onTriggerNativePiP: (() -> Void)?
    var onSearchVideos: (() -> Void)?
    var onBackToCatalog: (() -> Void)?

    let videoStageContainer = NSView(frame: .zero)
    let nativePiPButton = WenampHardwareButton(frame: .zero, style: .text("NATIVE PiP", fontSize: 5.3), accessibilityLabel: "Toggle Native Picture in Picture", tooltip: "Toggle macOS Picture-in-Picture if supported by video")
    let popOutButton = WenampHardwareButton(frame: .zero, style: .text("POP OUT PiP", fontSize: 5.3), accessibilityLabel: "Pop Out Floating Video Window", tooltip: "Detach video into floating always-on-top mini window")
    let backButton = WenampHardwareButton(frame: .zero, style: .text("Back to Songs", fontSize: 5.3), accessibilityLabel: "Return to Songs")
    let browseVideosButton = WenampHardwareButton(frame: .zero, style: .iconAndText(.search, "Search Videos", fontSize: 6.0), accessibilityLabel: "Search YouTube Videos")

    override var isFlipped: Bool { true }

    override init(frame: NSRect) {
        super.init(frame: frame)

        self.videoStageContainer.wantsLayer = true
        self.videoStageContainer.layer?.backgroundColor = NSColor.black.cgColor
        self.addSubview(self.videoStageContainer)

        self.nativePiPButton.actionHandler = { [weak self] in self?.onTriggerNativePiP?() }
        self.popOutButton.actionHandler = { [weak self] in self?.onToggleFloatingPiP?() }
        self.backButton.actionHandler = { [weak self] in self?.onBackToCatalog?() }
        self.browseVideosButton.actionHandler = { [weak self] in self?.onSearchVideos?() }

        self.addSubview(self.nativePiPButton)
        self.addSubview(self.popOutButton)
        self.addSubview(self.backButton)
        self.addSubview(self.browseVideosButton)
        self.updateStageOverlay()
        self.layoutPane()
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func layout() {
        super.layout()
        self.layoutPane()
    }

    private func layoutPane() {
        let w = self.bounds.width
        let h = self.bounds.height

        self.backButton.frame = NSRect(x: w - 60.0, y: 8.5, width: 52.0, height: 13.5)
        self.popOutButton.frame = NSRect(x: self.backButton.frame.minX - 54.0, y: 8.5, width: 50.0, height: 13.5)
        self.nativePiPButton.frame = NSRect(x: self.popOutButton.frame.minX - 50.0, y: 8.5, width: 46.0, height: 13.5)

        let stageY: CGFloat = 30.0
        let stageH = max(40.0, h - stageY - 13.0)
        self.videoStageContainer.frame = NSRect(x: 0, y: stageY, width: w, height: stageH)
        self.browseVideosButton.frame = NSRect(x: w / 2.0 - 48.0, y: stageY + stageH / 2.0 + 12.0, width: 96.0, height: 16.0)

        if self.hasStreamVideo, !self.isFloatingPiPActive {
            SingletonPlayerWebView.shared.refreshVideoModeCSS()
        }
    }

    private func updateStageOverlay() {
        let showLiveStage = self.hasStreamVideo && !self.isFloatingPiPActive
        self.videoStageContainer.isHidden = !showLiveStage
        self.browseVideosButton.isHidden = self.hasStreamVideo || self.isFloatingPiPActive
        self.nativePiPButton.isEnabled = self.hasStreamVideo
        self.popOutButton.isEnabled = self.hasStreamVideo || self.isFloatingPiPActive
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

        let titleMaxW = max(60.0, self.nativePiPButton.frame.minX - 16.0)
        WenampTokens.attributed(self.songTitle, font: WenampTokens.uiFont(size: 8.5, weight: .semibold), color: WenampTokens.textPrimary)
            .draw(in: NSRect(x: 10.0, y: 4.5, width: titleMaxW, height: 11.5))
        WenampTokens.attributed(self.artistName, font: WenampTokens.uiFont(size: 6.5, weight: .regular), color: WenampTokens.textSecondary)
            .draw(in: NSRect(x: 10.0, y: 16.5, width: titleMaxW, height: 9.5))

        // Stage backdrop when empty or popped out into floating PiP
        let stageRect = NSRect(x: 0, y: 30.0, width: b.width, height: max(40.0, b.height - 43.0))
        WenampTokens.surfaceOLED.setFill()
        stageRect.fill()

        if self.isFloatingPiPActive {
            WenampTokens.attributed(
                "Playing in floating Picture-in-Picture window.",
                font: WenampTokens.uiFont(size: 8.0, weight: .semibold),
                color: WenampTokens.signalOLEDPhosphor,
                alignment: .center
            ).draw(in: NSRect(x: 24.0, y: stageRect.midY - 12.0, width: b.width - 48.0, height: 14.0))
            WenampTokens.attributed(
                "Click DOCK VIDEO above to return video playback here.",
                font: WenampTokens.uiFont(size: 7.0, weight: .regular),
                color: WenampTokens.textOLEDSecondary,
                alignment: .center
            ).draw(in: NSRect(x: 24.0, y: stageRect.midY + 4.0, width: b.width - 48.0, height: 12.0))
        } else if !self.hasStreamVideo {
            WenampTokens.attributed(
                "Video / Music Video Stage",
                font: WenampTokens.monoFont(size: 7.5, weight: .bold),
                color: WenampTokens.signalOLEDPhosphor,
                tracking: 0.6,
                alignment: .center
            ).draw(in: NSRect(x: 24.0, y: stageRect.midY - 22.0, width: b.width - 48.0, height: 12.0))
            WenampTokens.attributed(
                "Play any YouTube Music track or music video to watch here.",
                font: WenampTokens.uiFont(size: 7.2, weight: .regular),
                color: WenampTokens.textOLEDSecondary,
                alignment: .center
            ).draw(in: NSRect(x: 24.0, y: stageRect.midY - 6.0, width: b.width - 48.0, height: 14.0))
        }

        // Footer bar
        let footerRect = NSRect(x: 0, y: b.height - 13.0, width: b.width, height: 13.0)
        WenampTokens.surfaceControlWell.setFill()
        footerRect.fill()
        WenampTokens.edgeDivider.setFill()
        NSRect(x: 0, y: footerRect.minY, width: b.width, height: px).fill()

        WenampTokens.attributed(self.statusText, font: WenampTokens.monoFont(size: 5.2, weight: .semibold), color: WenampTokens.textSecondary, tracking: 0.35)
            .draw(in: NSRect(x: 8.0, y: footerRect.minY + 3.0, width: 150.0, height: 8.0))
        WenampTokens.attributed(self.timingText, font: WenampTokens.monoFont(size: 5.8, weight: .semibold), color: WenampTokens.signalPhosphor, alignment: .right)
            .draw(in: NSRect(x: b.width - 110.0, y: footerRect.minY + 2.5, width: 102.0, height: 8.5))
    }
}

// MARK: - Floating Always-on-Top Resizable Video PiP Window

@MainActor
final class WenampVideoPiPWindow: WenampBorderlessWindow, NSWindowDelegate {
    private let bodyView = WenampVideoPiPBodyView(frame: NSRect(x: 0, y: 0, width: 420, height: 266))

    var onDockBack: (() -> Void)?
    var onClosePiP: (() -> Void)?
    var onPrev: (() -> Void)?
    var onPlayPause: (() -> Void)?
    var onNext: (() -> Void)?

    private var dragStartMouse: NSPoint?
    private var dragStartOrigin: NSPoint?

    var videoStageContainer: NSView {
        self.bodyView.videoStageContainer
    }

    init(initialOrigin: NSPoint = NSPoint(x: 80, y: 80)) {
        super.init(
            identifier: "wenampVideoPiP",
            logicalSize: NSSize(width: 420, height: 266),
            initialOrigin: initialOrigin
        )
        self.styleMask.insert(.resizable)
        self.level = .floating
        self.minSize = NSSize(width: 280, height: 186)
        self.delegate = self

        self.scaledRootView.addSubview(self.bodyView)
        self.onActiveChanged = { [weak self] active in
            self?.bodyView.titleBar.isWindowActive = active
        }

        self.bodyView.titleBar.onClose = { [weak self] in self?.onClosePiP?() }
        self.bodyView.titleBar.onMinimize = { [weak self] in self?.miniaturize(nil) }
        self.bodyView.titleBar.onToggleShade = { [weak self] in self?.onDockBack?() }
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

        self.bodyView.prevButton.actionHandler = { [weak self] in self?.onPrev?() }
        self.bodyView.playPauseButton.actionHandler = { [weak self] in self?.onPlayPause?() }
        self.bodyView.nextButton.actionHandler = { [weak self] in self?.onNext?() }
        self.bodyView.dockButton.actionHandler = { [weak self] in self?.onDockBack?() }
    }

    func updatePlaybackInfo(title: String, isPlaying: Bool) {
        self.bodyView.trackTitle = title
        self.bodyView.playPauseButton.contentStyle = .icon(isPlaying ? .pause : .play, size: 7.0)
        self.bodyView.playPauseButton.isLit = isPlaying
    }

    func windowDidResize(_: Notification) {
        let size = self.frame.size
        self.scaledRootView.frame = NSRect(origin: .zero, size: size)
        self.scaledRootView.setBoundsSize(size)
        self.bodyView.frame = NSRect(origin: .zero, size: size)
        self.bodyView.needsLayout = true
        SingletonPlayerWebView.shared.refreshVideoModeCSS()
    }

    override func cancelOperation(_: Any?) {
        self.onClosePiP?()
    }
}

@MainActor
private final class WenampVideoPiPBodyView: NSView {
    var trackTitle: String = "Wenamp Video" {
        didSet { if self.trackTitle != oldValue { self.needsDisplay = true } }
    }

    let titleBar = WenampTitleBarView(
        frame: .zero,
        title: "VIDEO / PIP",
        leftDecoration: .legend("ALT+V"),
        showsBrandMarkPrefix: false,
        showsMinimize: true,
        showsShade: true,
        showsClose: true
    )

    let videoStageContainer = NSView(frame: .zero)
    let prevButton = WenampHardwareButton(frame: .zero, style: .icon(.prev, size: 7.0), accessibilityLabel: "Previous")
    let playPauseButton = WenampHardwareButton(frame: .zero, style: .icon(.play, size: 7.0), accessibilityLabel: "Play or Pause")
    let nextButton = WenampHardwareButton(frame: .zero, style: .icon(.next, size: 7.0), accessibilityLabel: "Next")
    let dockButton = WenampHardwareButton(frame: .zero, style: .text("DOCK", fontSize: 6.5), accessibilityLabel: "Dock Video back into Main Window")

    override var isFlipped: Bool { true }

    override init(frame: NSRect) {
        super.init(frame: frame)
        self.videoStageContainer.wantsLayer = true
        self.videoStageContainer.layer?.backgroundColor = NSColor.black.cgColor

        self.addSubview(self.titleBar)
        self.addSubview(self.videoStageContainer)
        self.addSubview(self.prevButton)
        self.addSubview(self.playPauseButton)
        self.addSubview(self.nextButton)
        self.addSubview(self.dockButton)
        self.layoutSubviews()
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func layout() {
        super.layout()
        self.layoutSubviews()
    }

    private func layoutSubviews() {
        let w = self.bounds.width
        let h = self.bounds.height
        let titleH: CGFloat = 20.0
        let barH: CGFloat = 26.0

        self.titleBar.frame = NSRect(x: 0.5, y: 0.5, width: max(0, w - 1), height: titleH)
        self.videoStageContainer.frame = NSRect(x: 1, y: titleH + 1, width: max(0, w - 2), height: max(60, h - titleH - barH - 2))

        let y = h - barH + 4.0
        self.prevButton.frame = NSRect(x: 8, y: y, width: 22, height: 18)
        self.playPauseButton.frame = NSRect(x: 33, y: y, width: 22, height: 18)
        self.nextButton.frame = NSRect(x: 58, y: y, width: 22, height: 18)
        self.dockButton.frame = NSRect(x: w - 52, y: y, width: 44, height: 18)
    }

    override func draw(_: NSRect) {
        let b = self.bounds
        WenampChrome.drawChassisBackground(in: b, view: self)

        let titleX: CGFloat = 88.0
        let titleW = max(40.0, self.dockButton.frame.minX - titleX - 8.0)
        WenampTokens.attributed(
            self.trackTitle,
            font: WenampTokens.uiFont(size: 10.0, weight: .semibold),
            color: WenampTokens.textPrimary
        ).draw(in: NSRect(x: titleX, y: b.height - 20.0, width: titleW, height: 14.0))
    }
}

// MARK: - Helper for HTML5/WebKit Native Picture-in-Picture Request

extension SingletonPlayerWebView {
    func toggleNativePictureInPicture() {
        guard let webView else { return }
        let script = """
        (function() {
            const video = document.querySelector('video');
            if (!video) return { ok: false, reason: 'no-video' };
            if (typeof video.webkitSetPresentationMode === 'function') {
                const next = video.webkitPresentationMode === 'picture-in-picture' ? 'inline' : 'picture-in-picture';
                video.webkitSetPresentationMode(next);
                return { ok: true, mode: next };
            }
            if (document.pictureInPictureElement) {
                document.exitPictureInPicture();
                return { ok: true, mode: 'inline' };
            }
            if (typeof video.requestPictureInPicture === 'function') {
                video.requestPictureInPicture();
                return { ok: true, mode: 'pip' };
            }
            return { ok: false, reason: 'unsupported' };
        })();
        """
        webView.evaluateJavaScript(script) { _, _ in }
    }
}
