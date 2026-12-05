import AppKit
import Foundation
import UniformTypeIdentifiers
import WinampSkinEngine

/// 163×111 Skin Switcher window matching `docs/design/previews/03-companion-and-states.png`
/// and `docs/design/tokens.json`. Displays built-in Wenamp Neo-Retro + installed `.wsz` skins
/// with live preview thumbnails, silver selection border + phosphor pip, and `.wsz` loader.
@MainActor
final class SkinSwitcherWindow: WenampBorderlessWindow {
    private let bodyView = SkinSwitcherBodyView(frame: NSRect(origin: .zero, size: WenampTokens.skinSwitcherSize))

    var onSkinChanged: (() -> Void)?
    var onDragBegan: ((_ screenPoint: NSPoint) -> Void)?
    var onDragMoved: ((_ screenPoint: NSPoint) -> Void)?
    var onDragEnded: (() -> Void)?

    init(initialOrigin: NSPoint) {
        super.init(
            identifier: "skinSwitcher",
            logicalSize: WenampTokens.skinSwitcherSize,
            initialOrigin: initialOrigin
        )

        self.scaledRootView.addSubview(self.bodyView)
        self.onActiveChanged = { [weak self] active in
            self?.bodyView.titleBar.isWindowActive = active
        }

        self.bodyView.titleBar.onMinimize = { [weak self] in self?.miniaturize(nil) }
        self.bodyView.titleBar.onClose = { [weak self] in self?.orderOut(nil) }
        self.bodyView.titleBar.onDragBegan = { [weak self] pt in self?.onDragBegan?(pt) }
        self.bodyView.titleBar.onDragMoved = { [weak self] pt in self?.onDragMoved?(pt) }
        self.bodyView.titleBar.onDragEnded = { [weak self] in self?.onDragEnded?() }

        self.bodyView.onSelectSkin = { [weak self] item in
            self?.applySkinItem(item)
        }
        self.bodyView.onLoadWSZ = { [weak self] in
            self?.presentLoadWSZPicker()
        }
        self.reloadSkins()
    }

    func reloadSkins() {
        SkinManager.shared.refreshInstalledSkins()
        self.bodyView.reloadCards()
    }

    private func applySkinItem(_ item: InstalledSkinItem) {
        if item.isBuiltIn {
            SkinManager.shared.selectBuiltInSkin()
            self.reloadSkins()
            self.onSkinChanged?()
        } else if let url = item.url {
            Task { @MainActor in
                do {
                    try await SkinManager.shared.loadSkin(from: url)
                    self.reloadSkins()
                    self.onSkinChanged?()
                } catch {
                    NSAlert(error: error).runModal()
                }
            }
        }
    }

    func presentLoadWSZPicker() {
        let panel = NSOpenPanel()
        panel.title = "Load Winamp Skin (.wsz)"
        panel.allowedContentTypes = [
            UTType(filenameExtension: "wsz") ?? .zip,
            .zip,
        ]
        panel.allowsMultipleSelection = false
        guard panel.runModal() == .OK, let url = panel.url else { return }
        Task { @MainActor in
            do {
                try await SkinManager.shared.installAndLoadSkin(from: url)
                self.reloadSkins()
                self.onSkinChanged?()
            } catch {
                NSAlert(error: error).runModal()
            }
        }
    }
}

@MainActor
private final class SkinSwitcherBodyView: NSView {
    var onSelectSkin: ((InstalledSkinItem) -> Void)?
    var onLoadWSZ: (() -> Void)?

    let titleBar = WenampTitleBarView(
        frame: NSRect(x: 0.5, y: 0.5, width: 162, height: 15),
        title: "SKIN SWITCHER",
        leftDecoration: .deckMark,
        showsShade: false
    )

    let shelfScrollView = NSScrollView(frame: NSRect(x: 5.5, y: 21.5, width: 152, height: 54))
    let shelfDocumentView = FlippedContainerView(frame: NSRect(x: 0, y: 0, width: 152, height: 54))

    let loadButton = WenampHardwareButton(
        frame: NSRect(x: 5.5, y: 91.5, width: 152, height: 14),
        style: .iconAndText(.eject, "Load .wsz Skin", fontSize: 6.2),
        accessibilityLabel: "Load Winamp .wsz skin file"
    )

    override var isFlipped: Bool { true }

    override init(frame: NSRect) {
        super.init(frame: frame)
        self.addSubview(self.titleBar)

        self.shelfScrollView.documentView = self.shelfDocumentView
        self.shelfScrollView.drawsBackground = false
        self.shelfScrollView.borderType = .noBorder
        self.shelfScrollView.hasHorizontalScroller = true
        self.shelfScrollView.autohidesScrollers = true
        self.shelfScrollView.scrollerStyle = .overlay
        self.addSubview(self.shelfScrollView)

        self.loadButton.actionHandler = { [weak self] in self?.onLoadWSZ?() }
        self.addSubview(self.loadButton)
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func reloadCards() {
        for sub in self.shelfDocumentView.subviews {
            sub.removeFromSuperview()
        }
        let items = SkinManager.shared.installedSkins
        let activeURL = SkinManager.shared.activeSkinURL
        let cardW: CGFloat = 45.5
        let gap: CGFloat = 6.5

        for (index, item) in items.enumerated() {
            let x = CGFloat(index) * (cardW + gap)
            let isSelected = (item.url == activeURL)
            let card = SkinPreviewCardView(
                frame: NSRect(x: x, y: 0, width: cardW, height: 50),
                item: item,
                previewImage: SkinManager.shared.thumbnail(for: item),
                isSelected: isSelected
            )
            card.onSelect = { [weak self] in self?.onSelectSkin?(item) }
            self.shelfDocumentView.addSubview(card)
        }
        let totalW = max(152, CGFloat(items.count) * (cardW + gap))
        self.shelfDocumentView.frame = NSRect(x: 0, y: 0, width: totalW, height: 50)
        self.needsDisplay = true
    }

    override func draw(_: NSRect) {
        let b = self.bounds
        WenampChrome.drawChassisBackground(in: b, view: self)

        WenampTokens.attributed(
            "Skins apply as soon as you load them.",
            font: WenampTokens.uiFont(size: 5.8, weight: .regular),
            color: WenampTokens.textSecondary
        ).draw(in: NSRect(x: 5.5, y: 79.5, width: 152, height: 9))
    }
}

@MainActor
private final class FlippedContainerView: NSView {
    override var isFlipped: Bool { true }
}

@MainActor
private final class SkinPreviewCardView: NSView {
    let item: InstalledSkinItem
    let previewImage: NSImage?
    let isSelected: Bool
    var onSelect: (() -> Void)?

    private var isHovered = false
    private var tracking: NSTrackingArea?

    override var isFlipped: Bool { true }

    init(frame: NSRect, item: InstalledSkinItem, previewImage: NSImage?, isSelected: Bool) {
        self.item = item
        self.previewImage = previewImage
        self.isSelected = isSelected
        super.init(frame: frame)
        self.setAccessibilityElement(true)
        self.setAccessibilityRole(.button)
        self.setAccessibilityLabel("\(item.name) skin")
        self.setAccessibilityValue(isSelected ? "Selected" : "Not selected")
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let tracking { self.removeTrackingArea(tracking) }
        let area = NSTrackingArea(rect: self.bounds, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self)
        self.addTrackingArea(area)
        self.tracking = area
    }

    override func mouseEntered(with _: NSEvent) { self.isHovered = true; self.needsDisplay = true }
    override func mouseExited(with _: NSEvent) { self.isHovered = false; self.needsDisplay = true }
    override func mouseUp(with event: NSEvent) {
        if self.bounds.contains(self.convert(event.locationInWindow, from: nil)) {
            self.onSelect?()
        }
    }

    override func draw(_: NSRect) {
        let thumbRect = NSRect(x: 0.5, y: 0.5, width: 44.5, height: 23.5)
        WenampChrome.drawRecessedBox(in: thumbRect, view: self, fill: WenampTokens.surfaceLCD)

        if let previewImage {
            let ctx = NSGraphicsContext.current
            let prev = ctx?.imageInterpolation
            ctx?.imageInterpolation = .none
            previewImage.draw(in: thumbRect.insetBy(dx: 1, dy: 1))
            if let prev { ctx?.imageInterpolation = prev }
        } else {
            // Built-in Wenamp Neo-Retro miniature deck graphic
            WenampTokens.surfaceChassis.setFill()
            thumbRect.insetBy(dx: 1, dy: 1).fill()
            WenampTokens.surfaceLCD.setFill()
            NSRect(x: 3, y: 5, width: 39, height: 8).fill()
            WenampTokens.signalPhosphor.setFill()
            NSRect(x: 5, y: 7, width: 11, height: 2).fill()
            NSRect(x: 20, y: 7, width: 19, height: 1.5).fill()
            NSRect(x: 5, y: 15, width: 22, height: 1.5).fill()
            WenampTokens.surfaceRaised.setFill()
            for i in 0 ..< 5 {
                NSRect(x: 3 + CGFloat(i) * 5.2, y: 18.5, width: 4.2, height: 3).fill()
            }
        }

        if self.isSelected || self.isHovered {
            WenampChrome.drawFocusRing(around: thumbRect)
        }

        let nameAttr = WenampTokens.attributed(
            self.item.name,
            font: WenampTokens.uiFont(size: 6.2, weight: .semibold),
            color: WenampTokens.textPrimary
        )
        let nameW = min(38, nameAttr.size().width + 1)
        nameAttr.draw(in: NSRect(x: 0.5, y: 27, width: nameW, height: 9))

        if self.isSelected {
            WenampChrome.drawLEDPip(centeredAt: NSPoint(x: min(42, nameW + 3.5), y: 31.5), isLit: true)
        }

        WenampTokens.attributed(
            self.item.subtitle,
            font: WenampTokens.monoFont(size: 5.0, weight: .regular),
            color: WenampTokens.textSecondary
        ).draw(in: NSRect(x: 0.5, y: 37, width: 44.5, height: 8))
    }
}
