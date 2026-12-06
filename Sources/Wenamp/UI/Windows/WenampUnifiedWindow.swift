import AppKit
import Foundation
import WinampSkinEngine

enum WenampLayoutMode: String, CaseIterable {
    case landscape
    case compactDeck

    var displayName: String {
        switch self {
        case .landscape: "Landscape Workstation"
        case .compactDeck: "Compact Deck (Player Only)"
        }
    }
}

enum WenampScaleMode: String, CaseIterable {
    case compact
    case normal
    case large

    var targetScale: CGFloat {
        switch self {
        case .compact: 1.35
        case .normal: 1.60
        case .large: 1.85
        }
    }

    var displayName: String {
        switch self {
        case .compact: "Compact (1.35x)"
        case .normal: "Normal (1.6x)"
        case .large: "Large (1.85x)"
        }
    }
}

/// Single unified borderless Wenamp Landscape workstation window matching
/// `docs/design/previews/05-wenamp-landscape-layout.png` and `docs/design/tokens.json` (`windows.landscape`).
///
/// Layout stack (0pt seams):
/// 1. Full-width Main Player (`720 × 80` logical, flexes width; `720 × 16` in Shade mode)
/// 2. Collapsible 10-Band Graphic EQ Drawer (`720 × 112` logical, hidden by default behind `EQ` toggle)
/// 3. Bottom Library Frame (`720 × 370` logical, flexes width & height): left navigation rail (`112.5pt`)
///    + single shared right-hand pane swapping between Catalog, Queue, and Synced Lyrics in place.
@MainActor
final class WenampUnifiedWindow: WenampBorderlessWindow, NSWindowDelegate {
    let playerController: LandscapePlayerController
    let eqDrawerController: LandscapeEQDrawerController
    let workspaceController: LandscapeWorkspaceController

    let hiddenWebViewHost = NSView(frame: NSRect(x: 0, y: 0, width: 1, height: 1))
    private let backdropView = LandscapeBackdropView(frame: .zero)

    /// EQ starts collapsed on launch so the lower frame focuses on the song list.
    var showEQ: Bool = false
    var scaleMode: WenampScaleMode = .normal
    var layoutMode: WenampLayoutMode = .landscape

    private var expandedLogicalSize: NSSize = WenampTokens.landscapeDefaultSize
    private var isProgrammaticResize = false
    private var dragStartMouse: NSPoint?
    private var dragStartOrigin: NSPoint?

    init(
        playerController: LandscapePlayerController,
        eqDrawerController: LandscapeEQDrawerController,
        workspaceController: LandscapeWorkspaceController
    ) {
        self.playerController = playerController
        self.eqDrawerController = eqDrawerController
        self.workspaceController = workspaceController

        super.init(
            identifier: "wenampLandscape",
            logicalSize: WenampTokens.landscapeDefaultSize,
            initialOrigin: NSPoint(x: 80, y: 120)
        )

        self.styleMask.insert(.resizable)
        self.delegate = self

        self.hiddenWebViewHost.alphaValue = 0.01
        self.scaledRootView.addSubview(self.hiddenWebViewHost)
        self.scaledRootView.addSubview(self.backdropView)

        self.scaledRootView.addSubview(self.playerController.fullContentView)
        self.scaledRootView.addSubview(self.playerController.shadeContentView)
        self.scaledRootView.addSubview(self.eqDrawerController.drawerView)
        self.scaledRootView.addSubview(self.workspaceController.frameView)

        self.wireUnifiedDragging()

        self.onActiveChanged = { [weak self] active in
            self?.playerController.setWindowActive(active)
        }
        self.onDragHoverChanged = { [weak self] hovering in
            self?.workspaceController.setDragHighlighted(hovering)
        }

        self.relayoutPanels(recenterOnScreen: true)
    }

    /// Computes effective display scale against the baseline 720×450 Landscape canvas so
    /// expanding/collapsing the EQ drawer never causes typography or chrome to jump size.
    var effectiveScale: CGFloat {
        let desired = self.scaleMode.targetScale
        let base = WenampTokens.landscapeDefaultSize
        let screen = (self.screen ?? NSScreen.main)?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        let maxScaleW = (screen.width * 0.94) / base.width
        let maxScaleH = (screen.height * 0.90) / base.height
        return min(desired, max(1.0, min(maxScaleW, maxScaleH)))
    }

    func relayoutPanels(recenterOnScreen: Bool = false) {
        let scale = self.effectiveScale
        let screen = (self.screen ?? NSScreen.main)?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        let maxLogicalW = max(WenampTokens.landscapeMinSize.width, (screen.width * 0.96) / scale)
        let maxLogicalH = max(WenampTokens.landscapeMinSize.height, (screen.height * 0.94) / scale)

        let logicalW = min(maxLogicalW, max(WenampTokens.landscapeMinSize.width, self.expandedLogicalSize.width))
        let targetLogicalH: CGFloat
        if self.playerController.isShaded {
            targetLogicalH = self.playerController.logicalHeight
        } else if self.layoutMode == .compactDeck {
            let eqExtra: CGFloat = self.showEQ ? WenampTokens.landscapeEQDrawerHeight : 0
            targetLogicalH = WenampTokens.landscapePlayerHeight + eqExtra
        } else {
            let eqExtra: CGFloat = self.showEQ ? WenampTokens.landscapeEQDrawerHeight : 0
            let desiredH = self.expandedLogicalSize.height + eqExtra
            targetLogicalH = min(maxLogicalH, max(WenampTokens.landscapeMinSize.height, desiredH))
        }

        let totalSize = NSSize(width: logicalW.rounded(), height: targetLogicalH.rounded())
        let scaledW = (totalSize.width * scale).rounded()
        let scaledH = (totalSize.height * scale).rounded()

        let targetOrigin: NSPoint
        if recenterOnScreen {
            targetOrigin = NSPoint(
                x: (screen.minX + (screen.width - scaledW) / 2.0).rounded(),
                y: (screen.minY + (screen.height - scaledH) / 2.0).rounded()
            )
        } else {
            let oldTopY = self.frame.maxY
            var x = self.frame.minX
            var y = oldTopY - scaledH
            if x + scaledW > screen.maxX {
                x = max(screen.minX, screen.maxX - scaledW)
            }
            if y < screen.minY {
                y = screen.minY
            }
            if y + scaledH > screen.maxY {
                y = max(screen.minY, screen.maxY - scaledH)
            }
            targetOrigin = NSPoint(x: x.rounded(), y: y.rounded())
        }

        let minLogicalH: CGFloat = if self.playerController.isShaded {
            self.playerController.logicalHeight
        } else if self.layoutMode == .compactDeck {
            WenampTokens.landscapePlayerHeight + (self.showEQ ? WenampTokens.landscapeEQDrawerHeight : 0)
        } else {
            WenampTokens.landscapeMinSize.height
        }
        self.minSize = NSSize(
            width: (WenampTokens.landscapeMinSize.width * scale).rounded(),
            height: (minLogicalH * scale).rounded()
        )

        self.isProgrammaticResize = true
        self.setFrame(NSRect(x: targetOrigin.x, y: targetOrigin.y, width: scaledW, height: scaledH), display: true, animate: false)
        self.scaledRootView.frame = NSRect(x: 0, y: 0, width: scaledW, height: scaledH)
        self.scaledRootView.setBoundsSize(totalSize)
        self.isProgrammaticResize = false

        self.layoutSubviewsForLogicalSize(totalSize)
        self.syncPlayerToggleLEDs()
    }

    func syncPlayerToggleLEDs() {
        let mode = self.workspaceController.paneMode
        let isExpanded = (self.layoutMode == .landscape)
        self.playerController.updateToggleStates(
            isEQOpen: self.showEQ,
            isQueueActive: isExpanded && mode == .queue,
            isLibraryActive: isExpanded && mode != .queue,
            isAlwaysOnTop: self.level == .floating,
            isLargeScale: self.scaleMode == .large
        )
    }

    func applySkinAppearance() {
        self.isOpaque = true
        self.backgroundColor = WenampTokens.surfaceChassis
        self.scaledRootView.needsDisplay = true
        self.invalidateShadow()
    }

    private func layoutSubviewsForLogicalSize(_ size: NSSize) {
        let w = size.width
        let h = size.height

        self.backdropView.frame = NSRect(origin: .zero, size: size)
        self.backdropView.needsDisplay = true

        if self.playerController.isShaded {
            self.playerController.fullContentView.isHidden = true
            self.playerController.shadeContentView.isHidden = false
            self.playerController.shadeContentView.frame = NSRect(x: 0, y: 0, width: w, height: h)
            self.eqDrawerController.drawerView.isHidden = true
            self.workspaceController.frameView.isHidden = true
            return
        }

        let playerH = WenampTokens.landscapePlayerHeight
        self.playerController.fullContentView.isHidden = false
        self.playerController.shadeContentView.isHidden = true
        self.playerController.fullContentView.frame = NSRect(x: 0, y: 0, width: w, height: playerH)
        self.playerController.fullContentView.needsLayout = true
        self.playerController.fullContentView.needsDisplay = true

        var y = playerH
        if self.showEQ {
            let eqH = WenampTokens.landscapeEQDrawerHeight
            self.eqDrawerController.drawerView.isHidden = false
            self.eqDrawerController.drawerView.frame = NSRect(x: 0, y: y, width: w, height: eqH)
            self.eqDrawerController.drawerView.needsLayout = true
            self.eqDrawerController.drawerView.needsDisplay = true
            y += eqH
        } else {
            self.eqDrawerController.drawerView.isHidden = true
        }

        if self.layoutMode == .compactDeck {
            self.workspaceController.frameView.isHidden = true
            return
        }

        let libraryH = max(140.0, h - y)
        self.workspaceController.frameView.isHidden = false
        self.workspaceController.frameView.frame = NSRect(x: 0, y: y, width: w, height: libraryH)
        self.workspaceController.frameView.needsLayout = true
        self.workspaceController.frameView.needsDisplay = true
    }

    // MARK: - Live User Resize (NSWindowDelegate)

    func windowDidResize(_: Notification) {
        guard !self.isProgrammaticResize else { return }
        let scale = self.effectiveScale
        let pixelSize = self.frame.size
        let logicalW = max(WenampTokens.landscapeMinSize.width, (pixelSize.width / scale).rounded())
        let logicalH: CGFloat
        if self.playerController.isShaded {
            logicalH = 16.0
        } else if self.layoutMode == .compactDeck {
            logicalH = WenampTokens.landscapePlayerHeight + (self.showEQ ? WenampTokens.landscapeEQDrawerHeight : 0)
        } else {
            logicalH = max(WenampTokens.landscapeMinSize.height, (pixelSize.height / scale).rounded())
        }
        let logicalSize = NSSize(width: logicalW, height: logicalH)

        if !self.playerController.isShaded, self.layoutMode == .landscape {
            let eqExtra: CGFloat = self.showEQ ? WenampTokens.landscapeEQDrawerHeight : 0
            self.expandedLogicalSize = NSSize(
                width: logicalW,
                height: max(WenampTokens.landscapeMinSize.height, logicalH - eqExtra)
            )
        } else {
            self.expandedLogicalSize.width = logicalW
        }

        self.scaledRootView.frame = NSRect(origin: .zero, size: pixelSize)
        self.scaledRootView.setBoundsSize(logicalSize)
        self.layoutSubviewsForLogicalSize(logicalSize)
    }

    // MARK: - Single-Window Dragging

    private func wireUnifiedDragging() {
        let begin: (NSPoint) -> Void = { [weak self] pt in
            guard let self else { return }
            self.dragStartMouse = pt
            self.dragStartOrigin = self.frame.origin
        }
        let move: (NSPoint) -> Void = { [weak self] pt in
            guard let self, let startMouse = self.dragStartMouse, let startOrigin = self.dragStartOrigin else { return }
            let proposed = CGPoint(
                x: startOrigin.x + (pt.x - startMouse.x),
                y: startOrigin.y + (pt.y - startMouse.y)
            )
            let snapped = WindowDockingGeometry.snappedOrigin(
                proposedOrigin: proposed,
                size: self.frame.size,
                peers: [],
                screenVisibleFrame: (self.screen ?? NSScreen.main)?.visibleFrame,
                threshold: 12.0
            )
            self.setFrameOrigin(snapped)
        }
        let end: () -> Void = { [weak self] in
            self?.dragStartMouse = nil
            self?.dragStartOrigin = nil
        }

        self.playerController.onDragBegan = begin
        self.playerController.onDragMoved = move
        self.playerController.onDragEnded = end
    }
}

@MainActor
private final class LandscapeBackdropView: NSView {
    override var isFlipped: Bool { true }

    override func draw(_: NSRect) {
        WenampChrome.drawChassisBackground(in: self.bounds, view: self, fill: WenampTokens.surfaceChassis)
    }
}
