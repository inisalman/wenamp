import AppKit
import AudioDSP
import Foundation
import UniformTypeIdentifiers
import WinampSkinEngine

/// Classic 275×116 10-Band Graphic Equalizer window (and 275×14 Shade mode)
/// plus the built-in Audio Tap Permission banner state when macOS System Audio Recording is needed.
@MainActor
final class EqualizerPanelController: NSObject {
    private let coordinator: WenampPlaybackCoordinator

    let fullContentView = EqualizerFullView(frame: NSRect(x: 0, y: 0, width: 275, height: 116))
    let shadeContentView = EqualizerShadeView(frame: NSRect(x: 0, y: 0, width: 275, height: 14))

    private(set) var isShaded = false
    private var permissionBannerDismissed = false

    var onToggleShade: (() -> Void)?
    var onMinimizeRequested: (() -> Void)?
    var onCloseRequested: (() -> Void)?
    var onDragBegan: ((_ screenPoint: NSPoint) -> Void)?
    var onDragMoved: ((_ screenPoint: NSPoint) -> Void)?
    var onDragEnded: (() -> Void)?

    var logicalHeight: CGFloat {
        self.isShaded ? WenampTokens.shadeHeight : WenampTokens.eqHeight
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

    func refreshAll() {
        let eq = self.coordinator.equalizerService.settings
        let v = self.fullContentView

        v.onButton.isLit = eq.isEnabled
        v.autoButton.isLit = eq.autoEnabled

        v.splineView.isEQActive = eq.isEnabled
        v.splineView.preampDB = eq.preampDB
        v.splineView.bandGainsDB = eq.bandGainsDB

        v.preampFader.isEQActive = eq.isEnabled
        v.preampFader.gainDB = eq.preampDB
        for (i, fader) in v.bandFaders.enumerated() where i < eq.bandGainsDB.count {
            fader.isEQActive = eq.isEnabled
            fader.gainDB = eq.bandGainsDB[i]
        }

        // Show Audio Tap Permission banner when YouTube audio needs macOS System Audio Recording access.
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

        // Shade view refresh
        let s = self.shadeContentView
        s.onButton.isLit = eq.isEnabled
        if !s.preampSlider.isDragging {
            s.preampSlider.value = Double((eq.preampDB + 12.0) / 24.0)
        }
        if !s.balanceSlider.isDragging {
            s.balanceSlider.value = Double(eq.stereoBalance)
        }
        s.needsDisplay = true
    }

    private func wireFullView() {
        let v = self.fullContentView
        v.titleBar.onMinimize = { [weak self] in self?.onMinimizeRequested?() }
        v.titleBar.onToggleShade = { [weak self] in self?.onToggleShade?() }
        v.titleBar.onClose = { [weak self] in self?.onCloseRequested?() }
        v.titleBar.onDragBegan = { [weak self] pt in self?.onDragBegan?(pt) }
        v.titleBar.onDragMoved = { [weak self] pt in self?.onDragMoved?(pt) }
        v.titleBar.onDragEnded = { [weak self] in self?.onDragEnded?() }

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

    private func wireShadeView() {
        let s = self.shadeContentView
        s.onToggleShade = { [weak self] in self?.onToggleShade?() }
        s.onClose = { [weak self] in self?.onCloseRequested?() }
        s.onDragBegan = { [weak self] pt in self?.onDragBegan?(pt) }
        s.onDragMoved = { [weak self] pt in self?.onDragMoved?(pt) }
        s.onDragEnded = { [weak self] in self?.onDragEnded?() }

        s.onButton.actionHandler = { [weak self] in
            guard let self else { return }
            let next = !self.coordinator.equalizerService.settings.isEnabled
            self.coordinator.equalizerService.setEnabled(next)
            self.refreshAll()
        }
        s.preampSlider.onValueChanged = { [weak self] norm, _ in
            let db = Float(norm * 24.0 - 12.0).rounded()
            self?.coordinator.equalizerService.setPreamp(db)
            self?.refreshAll()
        }
        s.balanceSlider.onValueChanged = { [weak self] val, _ in
            self?.coordinator.setBalance(Float(val))
            self?.refreshAll()
        }
    }

    private func presentPresetsMenu() {
        let menu = NSMenu(title: "EQ Presets")
        let activePreset = self.coordinator.equalizerService.settings.preset

        // Primary presets matching 04-components-and-tokens.png
        for preset in EQPreset.primaryMenuOrder {
            let item = NSMenuItem(title: preset.displayName, action: #selector(self.selectPresetAction(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = preset.rawValue
            item.state = (activePreset == preset) ? .on : .off
            menu.addItem(item)
        }

        // Additional Winamp classic presets submenu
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

        menu.addItem(.separator())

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

        let btn = self.fullContentView.presetsButton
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
            let alert = NSAlert(error: error)
            alert.runModal()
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
            let alert = NSAlert(error: error)
            alert.runModal()
        }
    }
}

// MARK: - Equalizer Full View (275×116)

@MainActor
final class EqualizerFullView: NSView {
    let titleBar = WenampTitleBarView(
        frame: NSRect(x: 0.5, y: 0.5, width: 274, height: 15),
        title: "GRAPHIC EQ",
        leftDecoration: .legend("10 BAND"),
        classicSpriteKind: .equalizer
    )

    let onButton = WenampHardwareButton(frame: NSRect(x: 6.5, y: 28, width: 24, height: 13), style: .ledText("ON", fontSize: 5.5, ledOnRight: false), accessibilityLabel: "Enable Equalizer")
    let autoButton = WenampHardwareButton(frame: NSRect(x: 32.5, y: 28, width: 29.5, height: 13), style: .text("AUTO", fontSize: 5.5), accessibilityLabel: "Auto EQ Preset")
    let splineView = WenampEQSplineView(frame: NSRect(x: 66.5, y: 21.5, width: 152.5, height: 26))
    let presetsButton = WenampHardwareButton(frame: NSRect(x: 223.5, y: 28, width: 45, height: 13), style: .dropdownText("PRESETS", fontSize: 5.5), accessibilityLabel: "Equalizer Presets")

    let preampFader: WenampEQFaderView
    let bandFaders: [WenampEQFaderView]
    let permissionOverlay: AudioPermissionOverlayView

    override var isFlipped: Bool { true }

    override init(frame: NSRect) {
        // Exact rack x positions from docs/design/tokens.json `equalizer.bands`.
        self.preampFader = WenampEQFaderView(
            frame: NSRect(x: 11.5, y: 57, width: 24, height: 48),
            label: "PREAMP",
            accessibilityLabel: "Preamp gain"
        )

        let bandRackXs: [CGFloat] = [48.5, 70.5, 93, 115, 137, 159.5, 181.5, 204, 226, 248]
        self.bandFaders = EQBand.defaultBands.enumerated().map { idx, band in
            let rackX = bandRackXs[idx]
            return WenampEQFaderView(
                frame: NSRect(x: rackX - 3.5, y: 57, width: 20, height: 48),
                label: band.displayLabel,
                accessibilityLabel: "\(band.displayLabel) Hz band gain"
            )
        }

        self.permissionOverlay = AudioPermissionOverlayView(
            frame: NSRect(x: 5.5, y: 20.5, width: 264, height: 90)
        )
        self.permissionOverlay.isHidden = true

        super.init(frame: frame)

        self.onButton.spriteProvider = { [weak onButton] in .eqOnButton(active: onButton?.isLit ?? false, pressed: $0) }
        self.autoButton.spriteProvider = { [weak autoButton] in .eqAutoButton(active: autoButton?.isLit ?? false, pressed: $0) }
        self.presetsButton.spriteProvider = { .eqPresetsButton(pressed: $0) }

        self.addSubview(self.titleBar)
        self.addSubview(self.onButton)
        self.addSubview(self.autoButton)
        self.addSubview(self.splineView)
        self.addSubview(self.presetsButton)
        self.addSubview(self.preampFader)
        for fader in self.bandFaders {
            self.addSubview(fader)
        }
        self.addSubview(self.permissionOverlay)
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func draw(_: NSRect) {
        let b = self.bounds
        if WenampTokens.isClassicSpriteSkin, let bg = SkinManager.shared.currentSkin.sprite(.eqBackground) {
            let ctx = NSGraphicsContext.current
            let prev = ctx?.imageInterpolation
            ctx?.imageInterpolation = .none
            bg.draw(in: b)
            if let prev { ctx?.imageInterpolation = prev }
            return
        }

        WenampChrome.drawChassisBackground(in: b, view: self)

        // Recessed fader enclosure (6.5, 53, 262, 56)
        WenampChrome.drawRecessedBox(
            in: NSRect(x: 6.5, y: 53, width: 262, height: 56),
            view: self,
            fill: WenampTokens.surfaceControlWell
        )

        // Vertical divider separating PREAMP from the 10-band bank
        let px = WenampChrome.hairlineWidth(in: self)
        WenampTokens.edgeDivider.setFill()
        NSRect(x: 41.5, y: 57, width: px, height: 48).fill()
    }
}

// MARK: - Audio Tap Permission Overlay (matching 03-companion-and-states.png)

@MainActor
final class AudioPermissionOverlayView: NSView {
    var onGrantAccess: (() -> Void)?
    var onDismiss: (() -> Void)?

    let grantButton: WenampHardwareButton
    let dismissButton: WenampHardwareButton

    override var isFlipped: Bool { true }

    override init(frame: NSRect) {
        self.grantButton = WenampHardwareButton(
            frame: NSRect(x: 10, y: 40, width: 82, height: 14.5),
            style: .text("Grant Audio Access", fontSize: 5.5, tracking: 0.1),
            accessibilityLabel: "Grant System Audio Recording access"
        )
        self.dismissButton = WenampHardwareButton(
            frame: NSRect(x: frame.width - 16, y: 4, width: 11, height: 10),
            style: .icon(.close, size: 5.0),
            accessibilityLabel: "Hide permission notice"
        )
        super.init(frame: frame)
        self.grantButton.actionHandler = { [weak self] in self?.onGrantAccess?() }
        self.dismissButton.actionHandler = { [weak self] in self?.onDismiss?() }
        self.addSubview(self.grantButton)
        self.addSubview(self.dismissButton)
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func draw(_: NSRect) {
        let b = self.bounds
        WenampTokens.surfaceChassis.setFill()
        b.fill()

        // Upper permission banner well
        let bannerRect = NSRect(x: 0, y: 0, width: b.width, height: 61)
        WenampChrome.drawRecessedBox(in: bannerRect, view: self, fill: WenampTokens.surfaceWorkbench)

        WenampIcon.lock.draw(in: NSRect(x: 10, y: 8.5, width: 6.5, height: 6.5), color: WenampTokens.textPrimary)
        WenampTokens.attributed(
            "System Audio Recording",
            font: WenampTokens.uiFont(size: 7.0, weight: .semibold),
            color: WenampTokens.textPrimary
        ).draw(in: NSRect(x: 19.5, y: 7.5, width: b.width - 42, height: 10))

        WenampTokens.attributed(
            "Allow access in macOS to enable live 10-band EQ and the spectrum analyzer.",
            font: WenampTokens.uiFont(size: 6.0, weight: .regular),
            color: WenampTokens.textSecondary,
            lineBreakMode: .byWordWrapping
        ).draw(in: NSRect(x: 10, y: 20, width: b.width - 20, height: 18))

        WenampTokens.attributed(
            "Playback continues",
            font: WenampTokens.uiFont(size: 5.8, weight: .regular),
            color: WenampTokens.textSecondary,
            alignment: .right
        ).draw(in: NSRect(x: 100, y: 43, width: b.width - 110, height: 9))

        // Lower FFT IDLE strip
        let idleRect = NSRect(x: 0, y: 65, width: b.width, height: 24)
        WenampChrome.drawLCDWell(in: idleRect, view: self)

        WenampTokens.attributed(
            "FFT IDLE",
            font: WenampTokens.monoFont(size: 5.5, weight: .semibold),
            color: WenampTokens.textSecondary,
            tracking: 0.4
        ).draw(in: NSRect(x: 8, y: 73.5, width: 38, height: 8))

        // 10 idle recessed FFT cells
        let cellCount = 10
        let startX: CGFloat = 52
        let gap: CGFloat = 3.0
        let availW = b.width - startX - 8
        let cellW = (availW - CGFloat(cellCount - 1) * gap) / CGFloat(cellCount)
        for i in 0 ..< cellCount {
            let cx = startX + CGFloat(i) * (cellW + gap)
            WenampChrome.drawRecessedBox(
                in: NSRect(x: cx, y: 71.5, width: cellW, height: 11),
                view: self,
                fill: WenampTokens.surfaceControlWell
            )
            WenampTokens.edgeThumb.withAlphaComponent(0.55).setFill()
            NSRect(x: cx + 1.5, y: 80.5, width: cellW - 3.0, height: 1.0).fill()
        }
    }
}

// MARK: - Equalizer Shade View (275×14)

@MainActor
final class EqualizerShadeView: NSView {
    var isWindowActive: Bool = true { didSet { self.needsDisplay = true } }

    var onToggleShade: (() -> Void)?
    var onClose: (() -> Void)?
    var onDragBegan: ((_ screenPoint: NSPoint) -> Void)?
    var onDragMoved: ((_ screenPoint: NSPoint) -> Void)?
    var onDragEnded: (() -> Void)?

    let onButton = WenampHardwareButton(frame: NSRect(x: 24, y: 2.5, width: 20, height: 9), style: .ledText("ON", fontSize: 5.0), accessibilityLabel: "Toggle EQ")
    let preampSlider = WenampHorizontalSlider(frame: NSRect(x: 73, y: 3.5, width: 51.5, height: 7), mode: .compactRail, accessibilityLabel: "Preamp")
    let balanceSlider = WenampHorizontalSlider(frame: NSRect(x: 156, y: 3.5, width: 55, height: 7), mode: .balance, accessibilityLabel: "Balance")
    let expandButton = WenampHardwareButton(frame: NSRect(x: 251, y: 2.75, width: 10, height: 8.5), style: .icon(.shade, size: 4.8), accessibilityLabel: "Expand Equalizer")
    let closeButton = WenampHardwareButton(frame: NSRect(x: 262, y: 2.75, width: 10, height: 8.5), style: .icon(.close, size: 4.8), accessibilityLabel: "Close Equalizer")

    private var dragStart: NSPoint?

    override var isFlipped: Bool { true }

    override init(frame: NSRect) {
        super.init(frame: frame)
        self.expandButton.actionHandler = { [weak self] in self?.onToggleShade?() }
        self.closeButton.actionHandler = { [weak self] in self?.onClose?() }
        for sub in [self.onButton, self.preampSlider, self.balanceSlider, self.expandButton, self.closeButton] as [NSView] {
            self.addSubview(sub)
        }
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func mouseDown(with event: NSEvent) {
        if event.clickCount == 2 { self.onToggleShade?(); return }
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
        WenampTokens.attributed("EQ", font: WenampTokens.monoFont(size: 5.0, weight: .bold), color: WenampTokens.textPrimary)
            .draw(in: NSRect(x: 3.5, y: 4.0, width: 18, height: 7))
        WenampTokens.attributed("PREAMP", font: WenampTokens.monoFont(size: 4.8, weight: .semibold), color: WenampTokens.textSecondary)
            .draw(in: NSRect(x: 47, y: 4.0, width: 24, height: 7))
        WenampTokens.attributed("BALANCE", font: WenampTokens.monoFont(size: 4.8, weight: .semibold), color: WenampTokens.textSecondary)
            .draw(in: NSRect(x: 127.5, y: 4.0, width: 27, height: 7))
    }
}
