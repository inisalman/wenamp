import AppKit
import Foundation
import WinampSkinEngine

/// Pixel-accurate Wonder Design Neo-Retro title bar with etched deck mark or left legend,
/// machined horizontal grip grooves, tracked uppercase SF Mono wordmark, Minimize / Shade / Close
/// buttons, cluster-aware drag handling, double-click-to-shade, and classic `.wsz` sprite support.
@MainActor
final class WenampTitleBarView: NSView {
    enum LeftDecoration {
        case deckMark
        case legend(String)
        case none
    }

    enum ClassicSpriteKind {
        case main
        case equalizer
        case playlist
        case none
    }

    let titleText: String
    let leftDecoration: LeftDecoration
    let classicSpriteKind: ClassicSpriteKind
    let showsBrandMarkPrefix: Bool

    var isWindowActive: Bool = true {
        didSet {
            if self.isWindowActive != oldValue {
                self.needsDisplay = true
            }
        }
    }

    var onMinimize: (() -> Void)?
    var onToggleShade: (() -> Void)?
    var onClose: (() -> Void)?
    var onDragBegan: ((_ screenPoint: NSPoint) -> Void)?
    var onDragMoved: ((_ screenPoint: NSPoint) -> Void)?
    var onDragEnded: (() -> Void)?

    let minimizeButton: WenampHardwareButton
    let shadeButton: WenampHardwareButton
    let closeButton: WenampHardwareButton

    private var dragStartScreenPoint: NSPoint?

    override var isFlipped: Bool { true }

    init(
        frame: NSRect,
        title: String,
        leftDecoration: LeftDecoration = .none,
        classicSpriteKind: ClassicSpriteKind = .none,
        showsBrandMarkPrefix: Bool = false,
        showsMinimize: Bool = true,
        showsShade: Bool = true,
        showsClose: Bool = true
    ) {
        self.titleText = title
        self.leftDecoration = leftDecoration
        self.classicSpriteKind = classicSpriteKind
        self.showsBrandMarkPrefix = showsBrandMarkPrefix

        self.minimizeButton = WenampHardwareButton(
            frame: .zero,
            style: .icon(.minimize, size: 5.5),
            accessibilityLabel: "Minimize \(title)"
        )
        self.shadeButton = WenampHardwareButton(
            frame: .zero,
            style: .icon(.shade, size: 5.5),
            accessibilityLabel: "Toggle Window Shade for \(title)"
        )
        self.closeButton = WenampHardwareButton(
            frame: .zero,
            style: .icon(.close, size: 5.5),
            accessibilityLabel: "Close \(title)"
        )

        super.init(frame: frame)

        self.minimizeButton.isHidden = !showsMinimize
        self.shadeButton.isHidden = !showsShade
        self.closeButton.isHidden = !showsClose

        self.minimizeButton.spriteProvider = { .titleBarMinimizeButton(pressed: $0) }
        self.shadeButton.spriteProvider = { .titleBarShadeButton(pressed: $0) }
        self.closeButton.spriteProvider = { .titleBarCloseButton(pressed: $0) }

        self.minimizeButton.actionHandler = { [weak self] in self?.onMinimize?() }
        self.shadeButton.actionHandler = { [weak self] in self?.onToggleShade?() }
        self.closeButton.actionHandler = { [weak self] in self?.onClose?() }

        self.addSubview(self.minimizeButton)
        self.addSubview(self.shadeButton)
        self.addSubview(self.closeButton)
        self.layoutChromeButtons()
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func layout() {
        super.layout()
        self.layoutChromeButtons()
    }

    private func layoutChromeButtons() {
        let w = self.bounds.width
        let h = self.bounds.height
        let btnW: CGFloat = 9.5
        let btnH: CGFloat = 8.5
        let btnY = ((h - btnH) / 2.0).rounded(.down)
        let rightPad: CGFloat = 4.0
        let gap: CGFloat = 1.5

        let closeX = w - rightPad - btnW
        let shadeX = closeX - gap - btnW
        let minX = shadeX - gap - btnW

        self.closeButton.frame = NSRect(x: closeX, y: btnY, width: btnW, height: btnH)
        self.shadeButton.frame = NSRect(x: shadeX, y: btnY, width: btnW, height: btnH)
        self.minimizeButton.frame = NSRect(x: minX, y: btnY, width: btnW, height: btnH)
    }

    override func mouseDown(with event: NSEvent) {
        if event.clickCount == 2, !self.shadeButton.isHidden {
            self.onToggleShade?()
            return
        }
        let screenPoint = NSEvent.mouseLocation
        self.dragStartScreenPoint = screenPoint
        self.onDragBegan?(screenPoint)
    }

    override func mouseDragged(with _: NSEvent) {
        guard self.dragStartScreenPoint != nil else { return }
        let screenPoint = NSEvent.mouseLocation
        self.onDragMoved?(screenPoint)
    }

    override func mouseUp(with _: NSEvent) {
        if self.dragStartScreenPoint != nil {
            self.dragStartScreenPoint = nil
            self.onDragEnded?()
        }
    }

    override func draw(_: NSRect) {
        let b = self.bounds

        // Classic .wsz sprite title bar when active.
        if WenampTokens.isClassicSpriteSkin {
            let skin = SkinManager.shared.currentSkin
            let ctx = NSGraphicsContext.current
            let prev = ctx?.imageInterpolation
            ctx?.imageInterpolation = .none
            defer { if let prev { ctx?.imageInterpolation = prev } }

            switch self.classicSpriteKind {
            case .main:
                if let img = skin.sprite(self.isWindowActive ? .titleBarActive : .titleBarInactive) {
                    img.draw(in: b)
                    return
                }
            case .equalizer:
                if let img = skin.sprite(.eqTitleBar(active: self.isWindowActive)) {
                    img.draw(in: b)
                    return
                }
            case .playlist:
                if let tl = skin.sprite(.playlistTopLeftCorner(active: self.isWindowActive)),
                   let center = skin.sprite(.playlistTopTitleBar(active: self.isWindowActive)),
                   let tile = skin.sprite(.playlistTopTile(active: self.isWindowActive)),
                   let tr = skin.sprite(.playlistTopRightCorner(active: self.isWindowActive))
                {
                    tl.draw(in: NSRect(x: 0, y: 0, width: 25, height: b.height))
                    let centerX = ((b.width - 100) / 2).rounded()
                    var x: CGFloat = 25
                    while x < centerX {
                        let seg = min(25, centerX - x)
                        tile.draw(in: NSRect(x: x, y: 0, width: seg, height: b.height))
                        x += seg
                    }
                    center.draw(in: NSRect(x: centerX, y: 0, width: 100, height: b.height))
                    x = centerX + 100
                    let rightStart = b.width - 25
                    while x < rightStart {
                        let seg = min(25, rightStart - x)
                        tile.draw(in: NSRect(x: x, y: 0, width: seg, height: b.height))
                        x += seg
                    }
                    tr.draw(in: NSRect(x: rightStart, y: 0, width: 25, height: b.height))
                    return
                }
            case .none:
                break
            }
        }

        // Wenamp Neo-Retro matte anodized bar.
        let bg = self.isWindowActive ? WenampTokens.surfaceControlWell : WenampTokens.surfaceWorkbench
        bg.setFill()
        b.fill()

        let px = WenampChrome.hairlineWidth(in: self)
        WenampTokens.edgeDivider.setFill()
        NSRect(x: b.minX, y: b.maxY - px, width: b.width, height: px).fill()

        // Left decoration (deck mark or shortcut/spec legend)
        var leftContentMaxX: CGFloat = 8
        switch self.leftDecoration {
        case .deckMark:
            WenampIcon.deckMark.draw(
                in: NSRect(x: 5, y: b.midY - 3, width: 6, height: 6),
                color: WenampTokens.textSecondary
            )
            leftContentMaxX = 15
        case let .legend(text):
            let attr = WenampTokens.attributed(
                text,
                font: WenampTokens.monoFont(size: 5.5, weight: .semibold),
                color: WenampTokens.textSecondary,
                tracking: 0.4
            )
            let sz = attr.size()
            attr.draw(in: NSRect(x: 5.5, y: b.midY - sz.height / 2, width: sz.width + 2, height: sz.height))
            leftContentMaxX = 5.5 + sz.width + 6
        case .none:
            leftContentMaxX = 6
        }

        // Right limit before window chrome keys
        let rightLimitX = self.minimizeButton.frame.minX - 6

        // Centered wordmark (with optional phosphor W brand mark prefix)
        let titleAttr = WenampTokens.attributed(
            self.titleText.uppercased(),
            font: WenampTokens.monoFont(size: 6.0, weight: .bold),
            color: self.isWindowActive ? WenampTokens.textPrimary : WenampTokens.textSecondary,
            tracking: 1.44,
            alignment: .center
        )
        let titleSize = titleAttr.size()
        let markW: CGFloat = self.showsBrandMarkPrefix ? 8.5 : 0
        let markGap: CGFloat = self.showsBrandMarkPrefix ? 3.0 : 0
        let combinedW = markW + markGap + titleSize.width
        let combinedX = ((b.width - combinedW) / 2.0).rounded()
        let clampedX = max(leftContentMaxX + 4, min(combinedX, rightLimitX - combinedW - 4))
        if self.showsBrandMarkPrefix {
            let markColor = self.isWindowActive ? WenampTokens.signalPhosphor : WenampTokens.textSecondary
            WenampIcon.brandMark.draw(
                in: NSRect(x: clampedX, y: b.midY - 3.8, width: markW, height: 7.6),
                color: markColor
            )
        }
        titleAttr.draw(in: NSRect(
            x: clampedX + markW + markGap,
            y: b.midY - titleSize.height / 2,
            width: titleSize.width + 2,
            height: titleSize.height
        ))

        // Dual machined grip grooves left and right of wordmark
        let leftGrooveStart = max(leftContentMaxX, 16)
        let leftGrooveEnd = clampedX - 6
        if leftGrooveEnd - leftGrooveStart >= 8 {
            WenampChrome.drawGripGrooves(
                in: NSRect(x: leftGrooveStart, y: b.minY, width: leftGrooveEnd - leftGrooveStart, height: b.height),
                view: self
            )
        }

        let rightGrooveStart = clampedX + combinedW + 6
        let rightGrooveEnd = rightLimitX
        if rightGrooveEnd - rightGrooveStart >= 8 {
            WenampChrome.drawGripGrooves(
                in: NSRect(x: rightGrooveStart, y: b.minY, width: rightGrooveEnd - rightGrooveStart, height: b.height),
                view: self
            )
        }
    }
}
