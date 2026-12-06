import AppKit
import Foundation
import WinampSkinEngine

// MARK: - Horizontal Hardware Slider (Volume 12-Cell, Balance L-C-R, Seek Rail)

@MainActor
final class WenampHorizontalSlider: NSView {
    enum Mode {
        case volume       // 0...1, 12 stepped green/amber/red cells
        case balance      // -1...1, center detent L-C-R
        case seek         // 0...1, solid phosphor progress fill
        case compactRail  // 0...1, slim 5pt rail for shade / lyrics footer
    }

    let mode: Mode

    var value: Double = 0 {
        didSet {
            let clamped = self.clamp(self.value)
            if clamped != self.value { self.value = clamped }
            if abs(self.value - oldValue) > 0.0005 {
                self.needsDisplay = true
                self.updateAccessibility()
            }
        }
    }

    var isEnabled: Bool = true {
        didSet {
            if self.isEnabled != oldValue {
                self.needsDisplay = true
                self.setAccessibilityEnabled(self.isEnabled)
            }
        }
    }

    /// Invoked continuously on drag/keyboard/wheel changes.
    var onValueChanged: ((_ value: Double, _ isDragging: Bool) -> Void)?

    private(set) var isDragging = false
    private var isHovered = false
    private var trackingAreaRef: NSTrackingArea?

    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { self.isEnabled }

    init(frame: NSRect, mode: Mode, accessibilityLabel: String) {
        self.mode = mode
        super.init(frame: frame)
        self.setAccessibilityElement(true)
        self.setAccessibilityRole(.slider)
        self.setAccessibilityLabel(accessibilityLabel)
        self.updateAccessibility()
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    private var minVal: Double { self.mode == .balance ? -1.0 : 0.0 }
    private var maxVal: Double { 1.0 }

    private func clamp(_ v: Double) -> Double {
        min(self.maxVal, max(self.minVal, v))
    }

    private var normalizedValue: Double {
        (self.value - self.minVal) / (self.maxVal - self.minVal)
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let existing = self.trackingAreaRef {
            self.removeTrackingArea(existing)
        }
        let area = NSTrackingArea(
            rect: self.bounds,
            options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect],
            owner: self,
            userInfo: nil
        )
        self.addTrackingArea(area)
        self.trackingAreaRef = area
    }

    override func mouseEntered(with _: NSEvent) {
        self.isHovered = true
        self.needsDisplay = true
    }

    override func mouseExited(with _: NSEvent) {
        self.isHovered = false
        self.needsDisplay = true
    }

    override func mouseDown(with event: NSEvent) {
        guard self.isEnabled else { return }
        if event.clickCount == 2, self.mode == .balance {
            self.value = 0
            self.onValueChanged?(0, false)
            return
        }
        self.window?.makeFirstResponder(self)
        self.isDragging = true
        self.updateValue(from: event, isDragging: true)
    }

    override func mouseDragged(with event: NSEvent) {
        guard self.isEnabled, self.isDragging else { return }
        self.updateValue(from: event, isDragging: true)
    }

    override func mouseUp(with event: NSEvent) {
        guard self.isEnabled, self.isDragging else { return }
        self.isDragging = false
        self.updateValue(from: event, isDragging: false)
    }

    override func keyDown(with event: NSEvent) {
        guard self.isEnabled else {
            super.keyDown(with: event)
            return
        }
        let step: Double = self.mode == .balance ? 0.1 : 0.05
        switch event.keyCode {
        case 123: // Left arrow
            self.value = self.clamp(self.value - step)
            self.onValueChanged?(self.value, false)
        case 124: // Right arrow
            self.value = self.clamp(self.value + step)
            self.onValueChanged?(self.value, false)
        default:
            super.keyDown(with: event)
        }
    }

    override func becomeFirstResponder() -> Bool {
        self.needsDisplay = true
        return super.becomeFirstResponder()
    }

    override func resignFirstResponder() -> Bool {
        self.needsDisplay = true
        return super.resignFirstResponder()
    }

    private func updateValue(from event: NSEvent, isDragging: Bool) {
        let local = self.convert(event.locationInWindow, from: nil)
        let capW: CGFloat = self.capWidth
        let travel = max(1, self.bounds.width - capW)
        let norm = min(1, max(0, Double((local.x - capW / 2) / travel)))
        var next = self.minVal + norm * (self.maxVal - self.minVal)
        if self.mode == .balance, abs(next) < 0.06 {
            next = 0
        }
        self.value = next
        self.needsDisplay = true
        self.onValueChanged?(self.value, isDragging)
    }

    private var capWidth: CGFloat {
        switch self.mode {
        case .compactRail: 7.0
        default: 10.0
        }
    }

    private var capHeight: CGFloat {
        switch self.mode {
        case .compactRail: 7.0
        default: 8.0
        }
    }

    private func updateAccessibility() {
        switch self.mode {
        case .volume:
            self.setAccessibilityValue("\(Int((self.value * 100).rounded()))%")
        case .balance:
            let pct = Int((self.value * 100).rounded())
            if pct == 0 {
                self.setAccessibilityValue("Center")
            } else if pct < 0 {
                self.setAccessibilityValue("Left \(-pct)%")
            } else {
                self.setAccessibilityValue("Right \(pct)%")
            }
        case .seek, .compactRail:
            self.setAccessibilityValue("\(Int((self.value * 100).rounded()))%")
        }
    }

    override func draw(_: NSRect) {
        let b = self.bounds
        let isFocused = (self.window?.firstResponder === self)

        // Classic .wsz sprites when active
        if WenampTokens.isClassicSpriteSkin {
            let skin = SkinManager.shared.currentSkin
            let ctx = NSGraphicsContext.current
            let prev = ctx?.imageInterpolation
            ctx?.imageInterpolation = .none
            defer { if let prev { ctx?.imageInterpolation = prev } }

            switch self.mode {
            case .volume:
                let step = Int((self.normalizedValue * 27.0).rounded())
                if let bg = skin.sprite(.volumeBackground(position: step)),
                   let thumb = skin.sprite(.volumeThumb(pressed: self.isDragging))
                {
                    bg.draw(in: b)
                    let thumbW: CGFloat = 14
                    let x = CGFloat(self.normalizedValue) * max(0, b.width - thumbW)
                    thumb.draw(in: NSRect(x: x, y: (b.height - 11) / 2, width: thumbW, height: 11))
                    return
                }
            case .balance:
                let step = Int((abs(self.value) * 27.0).rounded())
                if let bg = skin.sprite(.balanceBackground(position: step)),
                   let thumb = skin.sprite(.balanceThumb(pressed: self.isDragging))
                {
                    bg.draw(in: b)
                    let thumbW: CGFloat = 14
                    let x = CGFloat(self.normalizedValue) * max(0, b.width - thumbW)
                    thumb.draw(in: NSRect(x: x, y: (b.height - 11) / 2, width: thumbW, height: 11))
                    return
                }
            case .seek:
                if let bg = skin.sprite(.seekBackground),
                   let thumb = skin.sprite(.seekThumb(pressed: self.isDragging))
                {
                    bg.draw(in: b)
                    let thumbW: CGFloat = 29
                    let x = CGFloat(self.normalizedValue) * max(0, b.width - thumbW)
                    thumb.draw(in: NSRect(x: x, y: (b.height - 10) / 2, width: thumbW, height: 10))
                    return
                }
            case .compactRail:
                break
            }
        }

        let railH: CGFloat = switch self.mode {
        case .seek: 6.0
        default: 5.0
        }
        let railRect = NSRect(x: b.minX, y: b.midY - railH / 2.0, width: b.width, height: railH)
        WenampChrome.drawRecessedBox(in: railRect, view: self, fill: WenampTokens.surfaceOLED, radius: 1.0)

        let capW = self.capWidth
        let capH = self.capHeight
        let capX = b.minX + CGFloat(self.normalizedValue) * max(0, b.width - capW)
        let capRect = NSRect(x: capX, y: b.midY - capH / 2.0, width: capW, height: capH)

        switch self.mode {
        case .volume:
            // 12 stepped meter cells inside the volume well (phosphor -> amber -> red).
            let cellCount = 12
            let insetX: CGFloat = 1.5
            let insetY: CGFloat = 1.0
            let gap: CGFloat = 1.0
            let innerW = railRect.width - insetX * 2
            let cellW = (innerW - CGFloat(cellCount - 1) * gap) / CGFloat(cellCount)
            let cellH = railRect.height - insetY * 2
            let litCells = Int((self.normalizedValue * Double(cellCount)).rounded())
            for i in 0 ..< cellCount {
                let cx = railRect.minX + insetX + CGFloat(i) * (cellW + gap)
                let color: NSColor
                if i < litCells {
                    switch i {
                    case 0 ... 8: color = WenampTokens.signalOLEDPhosphor
                    case 9 ... 10: color = WenampTokens.signalOLEDAmber
                    default: color = WenampTokens.signalOLEDRed
                    }
                } else {
                    color = WenampTokens.surfaceOLEDWell
                }
                color.setFill()
                NSRect(x: cx, y: railRect.minY + insetY, width: cellW, height: cellH).fill()
            }

        case .balance:
            // Center detent notch
            let px = WenampChrome.hairlineWidth(in: self)
            WenampTokens.edgeThumb.setFill()
            NSRect(x: railRect.midX - px / 2, y: railRect.minY + 0.5, width: px * 2, height: railRect.height - 1).fill()

            // Highlight deviation from center when panned
            if abs(self.value) > 0.02 {
                let startX = min(railRect.midX, capRect.midX)
                let width = abs(capRect.midX - railRect.midX)
                WenampTokens.signalOLEDPhosphor.withAlphaComponent(0.75).setFill()
                NSRect(x: startX, y: railRect.minY + 1.5, width: width, height: railRect.height - 3.0).fill()
            }

        case .seek, .compactRail:
            let fillW = max(0, capRect.midX - railRect.minX - 1.0)
            if fillW > 0 {
                WenampTokens.signalOLEDPhosphor.setFill()
                NSRect(x: railRect.minX + 1.0, y: railRect.minY + 1.5, width: fillW, height: railRect.height - 3.0).fill()
            }
        }

        WenampChrome.drawMachinedCap(
            in: capRect,
            view: self,
            isHovered: self.isHovered,
            isPressed: self.isDragging,
            isFocused: isFocused
        )
    }
}

// MARK: - Vertical Machined EQ Fader (tokens.json 13×33.5 rack + 13×6 cap)

@MainActor
final class WenampEQFaderView: NSView {
    let bandLabel: String

    /// Gain in dB (-12 ... +12).
    var gainDB: Float = 0 {
        didSet {
            let clamped = min(12, max(-12, self.gainDB))
            if clamped != self.gainDB { self.gainDB = clamped }
            if abs(self.gainDB - oldValue) > 0.05 {
                self.needsDisplay = true
                self.updateAccessibility()
            }
        }
    }

    var isEQActive: Bool = true {
        didSet {
            if self.isEQActive != oldValue {
                self.needsDisplay = true
            }
        }
    }

    var onGainChanged: ((_ gainDB: Float) -> Void)?

    private var isDragging = false
    private var isHovered = false
    private var trackingAreaRef: NSTrackingArea?

    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { true }

    init(frame: NSRect, label: String, accessibilityLabel: String) {
        self.bandLabel = label
        super.init(frame: frame)
        self.toolTip = "\(accessibilityLabel): drag or use Up/Down arrows, double-click to reset to 0 dB"
        self.setAccessibilityElement(true)
        self.setAccessibilityRole(.slider)
        self.setAccessibilityLabel(accessibilityLabel)
        self.updateAccessibility()
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    private var rackRect: NSRect {
        // Adapts cleanly to 48pt classic or taller landscape EQ drawer faders.
        let rackW: CGFloat = 13.0
        let rackH: CGFloat = max(28.0, self.bounds.height - 14.5)
        let rackX = (self.bounds.width - rackW) / 2.0
        return NSRect(x: rackX, y: 7.0, width: rackW, height: rackH)
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let existing = self.trackingAreaRef {
            self.removeTrackingArea(existing)
        }
        let area = NSTrackingArea(
            rect: self.bounds,
            options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect],
            owner: self,
            userInfo: nil
        )
        self.addTrackingArea(area)
        self.trackingAreaRef = area
    }

    override func mouseEntered(with _: NSEvent) {
        self.isHovered = true
        self.needsDisplay = true
    }

    override func mouseExited(with _: NSEvent) {
        self.isHovered = false
        self.needsDisplay = true
    }

    override func mouseDown(with event: NSEvent) {
        self.window?.makeFirstResponder(self)
        if event.clickCount == 2 {
            self.gainDB = 0
            self.onGainChanged?(0)
            return
        }
        self.isDragging = true
        self.updateGain(from: event)
    }

    override func mouseDragged(with event: NSEvent) {
        guard self.isDragging else { return }
        self.updateGain(from: event)
    }

    override func mouseUp(with _: NSEvent) {
        self.isDragging = false
        self.needsDisplay = true
    }

    override func keyDown(with event: NSEvent) {
        switch event.keyCode {
        case 126: // Up arrow
            self.gainDB = min(12, self.gainDB + 1)
            self.onGainChanged?(self.gainDB)
        case 125: // Down arrow
            self.gainDB = max(-12, self.gainDB - 1)
            self.onGainChanged?(self.gainDB)
        default:
            super.keyDown(with: event)
        }
    }

    override func becomeFirstResponder() -> Bool {
        self.needsDisplay = true
        return super.becomeFirstResponder()
    }

    override func resignFirstResponder() -> Bool {
        self.needsDisplay = true
        return super.resignFirstResponder()
    }

    private func updateGain(from event: NSEvent) {
        let local = self.convert(event.locationInWindow, from: nil)
        let rack = self.rackRect
        let capH: CGFloat = 6.0
        let travel = max(1, rack.height - capH)
        let normTopDown = min(1, max(0, (local.y - rack.minY - capH / 2.0) / travel))
        var db = Float(12.0 - normTopDown * 24.0)
        if abs(db) < 0.45 {
            db = 0
        } else {
            db = db.rounded()
        }
        self.gainDB = db
        self.needsDisplay = true
        self.onGainChanged?(self.gainDB)
    }

    private func updateAccessibility() {
        let rounded = Int(self.gainDB.rounded())
        let formatted = rounded > 0 ? "+\(rounded) dB" : "\(rounded) dB"
        self.setAccessibilityValue(formatted)
    }

    override func draw(_: NSRect) {
        let b = self.bounds
        let rack = self.rackRect
        let isFocused = (self.window?.firstResponder === self)

        // Classic .wsz eqmain.bmp slider sprites when active
        if WenampTokens.isClassicSpriteSkin {
            let skin = SkinManager.shared.currentSkin
            let pos = Int(((self.gainDB + 12.0) / 24.0 * 27.0).rounded())
            if let track = skin.sprite(.eqSliderBackground(position: pos)),
               let thumb = skin.sprite(.eqSliderThumb(pressed: self.isDragging))
            {
                let ctx = NSGraphicsContext.current
                let prev = ctx?.imageInterpolation
                ctx?.imageInterpolation = .none
                defer { if let prev { ctx?.imageInterpolation = prev } }

                let spriteRect = NSRect(x: b.midX - 7, y: b.minY, width: 14, height: b.height)
                track.draw(in: spriteRect)
                let normTopDown = CGFloat((12.0 - self.gainDB) / 24.0)
                let thumbY = spriteRect.minY + normTopDown * max(0, spriteRect.height - 11)
                thumb.draw(in: NSRect(x: b.midX - 5.5, y: thumbY, width: 11, height: 11))
                return
            }
        }

        // Top numeric gain readout ("+4", "0", "-2")
        let rounded = Int(self.gainDB.rounded())
        let readout = rounded > 0 ? "+\(rounded)" : "\(rounded)"
        let readoutAttr = WenampTokens.attributed(
            readout,
            font: WenampTokens.monoFont(size: 4.8, weight: .medium),
            color: WenampTokens.textSecondary,
            alignment: .center
        )
        let rSz = readoutAttr.size()
        readoutAttr.draw(in: NSRect(x: 0, y: 0, width: b.width, height: rSz.height))

        // Vertical recessed slot (3 × 33.5 pt)
        let slotRect = NSRect(x: rack.minX + 5.0, y: rack.minY, width: 3.0, height: rack.height)
        WenampChrome.drawRecessedBox(in: slotRect, view: self, fill: WenampTokens.surfaceOLED, radius: 0.5)

        // Center 0 dB tick marks on either side of the slot
        let px = WenampChrome.hairlineWidth(in: self)
        WenampTokens.edgeDivider.setFill()
        NSRect(x: rack.minX + 1.0, y: rack.midY - px / 2, width: 3.0, height: px).fill()
        NSRect(x: rack.maxX - 4.0, y: rack.midY - px / 2, width: 3.0, height: px).fill()

        // Cap position mapped over [-12, +12] dB
        let capH: CGFloat = 6.0
        let normTopDown = CGFloat((12.0 - self.gainDB) / 24.0)
        let capY = rack.minY + normTopDown * (rack.height - capH)
        let capRect = NSRect(x: rack.minX, y: capY, width: rack.width, height: capH)

        // Live phosphor signal line in slot below cap when EQ is active
        if self.isEQActive {
            let fillTop = capRect.midY
            let fillH = max(0, slotRect.maxY - fillTop - 1.0)
            if fillH > 0 {
                let signalColor: NSColor = self.gainDB >= 8 ? WenampTokens.signalOLEDAmber : WenampTokens.signalOLEDPhosphor
                signalColor.setFill()
                NSRect(x: slotRect.minX + 1.0, y: fillTop, width: 1.0, height: fillH).fill()
            }
        }

        // Machined horizontal fader cap (13 × 6 pt)
        WenampChrome.drawMachinedCap(
            in: capRect,
            view: self,
            isHovered: self.isHovered,
            isPressed: self.isDragging,
            isFocused: isFocused
        )

        // Bottom band legend ("PREAMP", "60", ..., "16K")
        let labelAttr = WenampTokens.attributed(
            self.bandLabel,
            font: WenampTokens.monoFont(size: 5.0, weight: .semibold),
            color: WenampTokens.textPrimary,
            tracking: 0.25,
            alignment: .center
        )
        let lSz = labelAttr.size()
        labelAttr.draw(in: NSRect(x: -4, y: b.maxY - lSz.height - 0.5, width: b.width + 8, height: lSz.height))
    }
}

// MARK: - Live EQ Frequency Response Spline View

@MainActor
final class WenampEQSplineView: NSView {
    var bandGainsDB: [Float] = Array(repeating: 0, count: 10) {
        didSet { self.needsDisplay = true }
    }

    var preampDB: Float = 0 {
        didSet { self.needsDisplay = true }
    }

    var isEQActive: Bool = true {
        didSet { self.needsDisplay = true }
    }

    override var isFlipped: Bool { true }

    override func draw(_: NSRect) {
        let b = self.bounds
        WenampChrome.drawOLEDWell(in: b, view: self)

        let splineRect = NSRect(x: 28.0, y: 3.0, width: b.width - 34.0, height: b.height - 6.0)

        // Classic .wsz eqGraphBackground when active
        if WenampTokens.isClassicSpriteSkin, let bg = SkinManager.shared.currentSkin.sprite(.eqGraphBackground) {
            let ctx = NSGraphicsContext.current
            let prev = ctx?.imageInterpolation
            ctx?.imageInterpolation = .none
            bg.draw(in: splineRect)
            if let prev { ctx?.imageInterpolation = prev }
        }

        // Left dB labels: +12dB, 0dB, -12dB
        let labels: [(String, CGFloat)] = [
            ("+12dB", splineRect.minY - 1.5),
            ("0dB", splineRect.midY - 3.0),
            ("-12dB", splineRect.maxY - 5.0),
        ]
        for (text, y) in labels {
            let attr = WenampTokens.attributed(
                text,
                font: WenampTokens.monoFont(size: 4.5, weight: .regular),
                color: WenampTokens.textOLEDSecondary,
                alignment: .right
            )
            attr.draw(in: NSRect(x: 3.0, y: y, width: 22.0, height: 6.5))
        }

        // Guide lines (+12, 0, -12 dB + vertical band grid)
        let px = WenampChrome.hairlineWidth(in: self)
        WenampTokens.edgeOLEDDivider.setFill()
        NSRect(x: splineRect.minX, y: splineRect.minY, width: splineRect.width, height: px).fill()
        NSRect(x: splineRect.minX, y: splineRect.maxY - px, width: splineRect.width, height: px).fill()

        // Vertical guides across the 10 bands
        WenampTokens.edgeOLEDDivider.withAlphaComponent(0.55).setFill()
        for i in 1 ..< 10 {
            let gx = splineRect.minX + splineRect.width * CGFloat(i) / 10.0
            NSRect(x: gx, y: splineRect.minY, width: px, height: splineRect.height).fill()
        }

        // Center 0 dB reference guide (slightly brighter)
        WenampTokens.edgeOLEDHighlight.withAlphaComponent(0.75).setFill()
        NSRect(x: splineRect.minX, y: splineRect.midY, width: splineRect.width, height: px).fill()

        // Natural cubic spline curve
        guard self.bandGainsDB.count >= 10 else { return }
        let gains = self.bandGainsDB.prefix(10).map { gain -> Double in
            self.isEQActive ? Double(min(12, max(-12, gain + self.preampDB * 0.35))) : 0
        }

        let xs = (0 ..< 10).map { Double($0) / 9.0 * Double(splineRect.width) }
        let ys = gains.map { db -> Double in
            let norm = (12.0 - db) / 24.0
            return Double(splineRect.minY) + norm * Double(splineRect.height)
        }
        let slopes = Self.naturalSplineSlopes(xs: xs, ys: ys)

        let curve = NSBezierPath()
        let fillPath = NSBezierPath()
        let steps = max(24, Int(splineRect.width * 2))
        for step in 0 ... steps {
            let lx = Double(step) / Double(steps) * Double(splineRect.width)
            let ly = Self.evaluateSpline(xs: xs, ys: ys, ks: slopes, at: lx)
            let pt = NSPoint(
                x: splineRect.minX + CGFloat(lx),
                y: min(splineRect.maxY - 0.5, max(splineRect.minY + 0.5, CGFloat(ly)))
            )
            if step == 0 {
                curve.move(to: pt)
                fillPath.move(to: NSPoint(x: pt.x, y: splineRect.midY))
                fillPath.line(to: pt)
            } else {
                curve.line(to: pt)
                fillPath.line(to: pt)
            }
        }
        fillPath.line(to: NSPoint(x: splineRect.maxX, y: splineRect.midY))
        fillPath.close()

        let maxBoost = gains.max() ?? 0
        let strokeColor: NSColor
        if !self.isEQActive {
            strokeColor = WenampTokens.textOLEDSecondary.withAlphaComponent(0.6)
        } else if maxBoost >= 10.5 {
            strokeColor = WenampTokens.signalOLEDRed
        } else if maxBoost >= 7.5 {
            strokeColor = WenampTokens.signalOLEDAmber
        } else {
            strokeColor = WenampTokens.signalOLEDPhosphor
        }

        strokeColor.withAlphaComponent(0.14).setFill()
        fillPath.fill()

        curve.lineWidth = 1.25
        curve.lineJoinStyle = .round
        strokeColor.setStroke()
        curve.stroke()
    }

    private static func naturalSplineSlopes(xs: [Double], ys: [Double]) -> [Double] {
        let n = xs.count - 1
        guard n > 0 else { return Array(repeating: 0, count: xs.count) }
        let size = n + 1
        var m = [[Double]](repeating: [Double](repeating: 0, count: size + 1), count: size)

        for i in 1 ..< n {
            let dx0 = xs[i] - xs[i - 1]
            let dx1 = xs[i + 1] - xs[i]
            m[i][i - 1] = 1 / dx0
            m[i][i] = 2 * (1 / dx0 + 1 / dx1)
            m[i][i + 1] = 1 / dx1
            m[i][size] = 3 * ((ys[i] - ys[i - 1]) / (dx0 * dx0) + (ys[i + 1] - ys[i]) / (dx1 * dx1))
        }

        let dxFirst = xs[1] - xs[0]
        m[0][0] = 2 / dxFirst
        m[0][1] = 1 / dxFirst
        m[0][size] = 3 * (ys[1] - ys[0]) / (dxFirst * dxFirst)

        let dxLast = xs[n] - xs[n - 1]
        m[n][n - 1] = 1 / dxLast
        m[n][n] = 2 / dxLast
        m[n][size] = 3 * (ys[n] - ys[n - 1]) / (dxLast * dxLast)

        for col in 0 ..< size {
            var maxRow = col
            var maxVal = abs(m[col][col])
            for row in (col + 1) ..< size {
                let v = abs(m[row][col])
                if v > maxVal { maxVal = v; maxRow = row }
            }
            if maxRow != col { m.swapAt(col, maxRow) }
            for row in (col + 1) ..< size {
                let factor = m[row][col] / m[col][col]
                for j in col ... size { m[row][j] -= factor * m[col][j] }
            }
        }

        var ks = [Double](repeating: 0, count: size)
        for i in stride(from: n, through: 0, by: -1) {
            var sum = m[i][size]
            for j in (i + 1) ..< size { sum -= m[i][j] * ks[j] }
            ks[i] = sum / m[i][i]
        }
        return ks
    }

    private static func evaluateSpline(xs: [Double], ys: [Double], ks: [Double], at x: Double) -> Double {
        var i = 1
        while i < xs.count - 1, xs[i] < x { i += 1 }
        let dx = xs[i] - xs[i - 1]
        let t = (x - xs[i - 1]) / dx
        let a = ks[i - 1] * dx - (ys[i] - ys[i - 1])
        let b = -ks[i] * dx + (ys[i] - ys[i - 1])
        return (1 - t) * ys[i - 1] + t * ys[i] + t * (1 - t) * (a * (1 - t) + b * t)
    }
}
