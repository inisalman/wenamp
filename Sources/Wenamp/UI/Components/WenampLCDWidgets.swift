import AppKit
import AudioDSP
import Foundation
import WinampSkinEngine

// MARK: - 7-Segment Phosphor Clock (exact tokens.json 83×27 viewBox)

@MainActor
final class WenampSevenSegmentClockView: NSView {
    var displaySeconds: TimeInterval = 0 {
        didSet {
            if Int(self.displaySeconds) != Int(oldValue) {
                self.needsDisplay = true
                self.updateAccessibility()
            }
        }
    }

    var isRemaining: Bool = false {
        didSet {
            if self.isRemaining != oldValue {
                self.needsDisplay = true
                self.updateAccessibility()
            }
        }
    }

    var isActive: Bool = true {
        didSet {
            if self.isActive != oldValue {
                self.needsDisplay = true
            }
        }
    }

    var onToggleMode: (() -> Void)?

    override var isFlipped: Bool { true }

    // Geometry straight from docs/design/tokens.json `clock`.
    private static let viewBoxWidth: CGFloat = 83
    private static let viewBoxHeight: CGFloat = 27
    private static let digitOffsetsX: [CGFloat] = [0, 19, 48, 67]
    private static let colonRects: [CGRect] = [
        CGRect(x: 38, y: 7, width: 3, height: 3),
        CGRect(x: 38, y: 17, width: 3, height: 3),
    ]
    private static let segments: [Character: CGRect] = [
        "a": CGRect(x: 1, y: 0, width: 12, height: 3),
        "b": CGRect(x: 11, y: 3, width: 3, height: 9),
        "c": CGRect(x: 11, y: 15, width: 3, height: 9),
        "d": CGRect(x: 1, y: 24, width: 12, height: 3),
        "e": CGRect(x: 0, y: 15, width: 3, height: 9),
        "f": CGRect(x: 0, y: 3, width: 3, height: 9),
        "g": CGRect(x: 1, y: 12, width: 12, height: 3),
    ]
    private static let litSegments: [String] = [
        "abcdef",  // 0
        "bc",      // 1
        "abdeg",   // 2
        "abcdg",   // 3
        "bcfg",    // 4
        "acdfg",   // 5
        "acdefg",  // 6
        "abc",     // 7
        "abcdefg", // 8
        "abcdfg",  // 9
    ]

    override init(frame: NSRect) {
        super.init(frame: frame)
        self.toolTip = "Click to switch between elapsed and remaining time"
        self.setAccessibilityElement(true)
        self.setAccessibilityRole(.button)
        self.setAccessibilityLabel("Playback time")
        self.updateAccessibility()
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func mouseDown(with _: NSEvent) {
        self.onToggleMode?()
    }

    override func accessibilityPerformPress() -> Bool {
        self.onToggleMode?()
        return true
    }

    private func updateAccessibility() {
        let total = max(0, Int(self.displaySeconds.rounded(.down)))
        let m = total / 60
        let s = total % 60
        let prefix = self.isRemaining ? "Remaining " : "Elapsed "
        self.setAccessibilityValue(String(format: "%@%02d:%02d", prefix, m, s))
    }

    override func draw(_: NSRect) {
        let b = self.bounds
        let total = max(0, Int(self.displaySeconds.rounded(.down)))
        let mins = min(99, total / 60)
        let secs = total % 60
        let digits = [mins / 10, mins % 10, secs / 10, secs % 10]

        // Classic .wsz numbers.bmp sprites when active.
        if WenampTokens.isClassicSpriteSkin,
           SkinManager.shared.currentSkin.sprite(.digit(0)) != nil
        {
            let ctx = NSGraphicsContext.current
            let prev = ctx?.imageInterpolation
            ctx?.imageInterpolation = .none
            defer { if let prev { ctx?.imageInterpolation = prev } }

            let digitW = b.width * (9.0 / 41.5)
            let digitH = b.height
            let xs: [CGFloat] = [0, digitW + 1.5, digitW * 2 + 6.5, digitW * 3 + 8.0]
            for (i, d) in digits.enumerated() {
                if let img = SkinManager.shared.currentSkin.sprite(.digit(d)) {
                    img.draw(in: NSRect(x: b.minX + xs[i], y: b.minY, width: digitW, height: digitH))
                }
            }
            return
        }

        let sx = b.width / Self.viewBoxWidth
        let sy = b.height / Self.viewBoxHeight
        let litColor = self.isActive ? WenampTokens.signalOLEDPhosphor : WenampTokens.signalOLEDStandby
        let unlitColor = WenampTokens.signalOLEDStandby

        // Optional minus sign for remaining mode.
        if self.isRemaining, self.isActive {
            litColor.setFill()
            NSRect(x: b.minX - 4.0, y: b.midY - 0.75, width: 3.0, height: 1.5).fill()
        }

        // Draw 4 digits with unlit ghost segments + lit phosphor segments.
        for (index, digit) in digits.enumerated() {
            let ox = Self.digitOffsetsX[index]
            let lit = Self.litSegments[max(0, min(9, digit))]
            for (segKey, segRect) in Self.segments {
                let isSegLit = self.isActive && lit.contains(segKey)
                (isSegLit ? litColor : unlitColor).setFill()
                let mapped = NSRect(
                    x: b.minX + (ox + segRect.minX) * sx,
                    y: b.minY + segRect.minY * sy,
                    width: segRect.width * sx,
                    height: segRect.height * sy
                )
                mapped.fill()
            }
        }

        // Draw colon dots.
        for dot in Self.colonRects {
            litColor.setFill()
            let mapped = NSRect(
                x: b.minX + dot.minX * sx,
                y: b.minY + dot.minY * sy,
                width: dot.width * sx,
                height: dot.height * sy
            )
            mapped.fill()
        }
    }
}

// MARK: - Segmented 19-Bar / 8-Bar FFT Spectrum & Oscilloscope

@MainActor
final class WenampSpectrumView: NSView {
    enum LayoutStyle {
        case full19
        case shade8
    }

    let layoutStyle: LayoutStyle

    var mode: VisualizerMode = .spectrum {
        didSet {
            if self.mode != oldValue {
                self.needsDisplay = true
                self.setAccessibilityValue(self.mode.label)
            }
        }
    }

    var frameData: VisualizerFrame = .idle {
        didSet { self.needsDisplay = true }
    }

    var isIdlePermissionHint: Bool = false {
        didSet {
            if self.isIdlePermissionHint != oldValue {
                self.needsDisplay = true
            }
        }
    }

    var onCycleMode: (() -> Void)?

    override var isFlipped: Bool { true }

    init(frame: NSRect, style: LayoutStyle) {
        self.layoutStyle = style
        super.init(frame: frame)
        self.toolTip = "Click to cycle visualizer: Spectrum, Oscilloscope, Off"
        self.setAccessibilityElement(true)
        self.setAccessibilityRole(.button)
        self.setAccessibilityLabel("Audio visualizer")
        self.setAccessibilityValue(self.mode.label)
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func mouseDown(with _: NSEvent) {
        self.onCycleMode?()
    }

    override func accessibilityPerformPress() -> Bool {
        self.onCycleMode?()
        return true
    }

    override func draw(_: NSRect) {
        let b = self.bounds
        let viscolors = SkinManager.shared.currentSkin.viscolors
        let usesClassicPalette = WenampTokens.isClassicSpriteSkin && viscolors.count >= 24

        switch self.mode {
        case .off:
            // Draw faint baseline ticks to signal visualizer is intentionally off.
            WenampTokens.edgeOLEDDivider.withAlphaComponent(0.6).setFill()
            let bands = self.layoutStyle == .full19 ? 19 : 8
            let pitch: CGFloat = self.layoutStyle == .full19 ? 3.65 : 3.0
            let barW: CGFloat = self.layoutStyle == .full19 ? 2.65 : 2.0
            for i in 0 ..< bands {
                NSRect(x: b.minX + CGFloat(i) * pitch, y: b.maxY - 1.0, width: barW, height: 0.75).fill()
            }

        case .spectrum:
            self.drawSpectrum(in: b, viscolors: viscolors, usesClassicPalette: usesClassicPalette)

        case .oscilloscope:
            self.drawOscilloscope(in: b, viscolors: viscolors, usesClassicPalette: usesClassicPalette)
        }
    }

    private func drawSpectrum(in b: NSRect, viscolors: [NSColor], usesClassicPalette: Bool) {
        let isFull = (self.layoutStyle == .full19)
        let bandCount = isFull ? 19 : 8
        let maxSegments = isFull ? 9 : 6
        let barPitch: CGFloat = isFull ? 3.65 : 3.0
        let segW: CGFloat = isFull ? 2.65 : 2.0
        let segH: CGFloat = isFull ? 0.775 : 0.7
        let segPitch: CGFloat = isFull ? 1.1 : 1.05

        let bars = isFull ? self.frameData.fullBars : self.frameData.shadeBars
        let peaks = isFull ? self.frameData.fullPeaks : []

        for band in 0 ..< bandCount {
            let x = b.minX + CGFloat(band) * barPitch
            let magnitude = band < bars.count ? CGFloat(bars[band]) : 0
            let litSegments = Int((magnitude * CGFloat(maxSegments)).rounded(.down))

            // Draw faint standby floor segment when idle so the meter cavity reads as live hardware.
            if litSegments == 0 {
                let floorColor = self.isIdlePermissionHint ? WenampTokens.edgeOLEDDivider : WenampTokens.signalOLEDStandby
                floorColor.setFill()
                NSRect(x: x, y: b.maxY - segH, width: segW, height: segH).fill()
            }

            for seg in 0 ..< min(litSegments, maxSegments) {
                let segY = b.maxY - segH - CGFloat(seg) * segPitch
                let color = self.segmentColor(
                    indexFromBottom: seg,
                    maxSegments: maxSegments,
                    viscolors: viscolors,
                    usesClassicPalette: usesClassicPalette
                )
                color.setFill()
                NSRect(x: x, y: segY, width: segW, height: segH).fill()
            }

            // Peak hold dot (full 19-band view)
            if isFull, band < peaks.count {
                let peakSeg = Int((CGFloat(peaks[band]) * CGFloat(maxSegments)).rounded(.down))
                if peakSeg > litSegments, peakSeg > 0, peakSeg <= maxSegments {
                    let clamped = min(maxSegments - 1, peakSeg)
                    let peakY = b.maxY - segH - CGFloat(clamped) * segPitch
                    let peakColor: NSColor = usesClassicPalette
                        ? viscolors[23]
                        : self.segmentColor(indexFromBottom: clamped, maxSegments: maxSegments, viscolors: viscolors, usesClassicPalette: false)
                    peakColor.setFill()
                    NSRect(x: x, y: peakY, width: segW, height: segH).fill()
                }
            }
        }
    }

    private func segmentColor(
        indexFromBottom seg: Int,
        maxSegments: Int,
        viscolors: [NSColor],
        usesClassicPalette: Bool
    ) -> NSColor {
        if usesClassicPalette {
            let ratio = Double(seg) / Double(max(1, maxSegments - 1))
            let visIdx = 17 - Int((ratio * 15.0).rounded())
            return viscolors[max(2, min(17, visIdx))]
        }
        // Exact docs/design/tokens.json `spectrum.colorsBottomUp`:
        // 0..4 phosphor, 5..6 amber, 7+ red.
        switch seg {
        case 0 ... 4: return WenampTokens.signalOLEDPhosphor
        case 5 ... 6: return WenampTokens.signalOLEDAmber
        default: return WenampTokens.signalOLEDRed
        }
    }

    private func drawOscilloscope(in b: NSRect, viscolors: [NSColor], usesClassicPalette: Bool) {
        let samples = self.frameData.oscilloscope
        let color = usesClassicPalette ? viscolors[18] : WenampTokens.signalOLEDPhosphor
        let midY = b.midY

        if !self.frameData.isActive || samples.isEmpty {
            WenampTokens.signalOLEDStandby.setFill()
            NSRect(x: b.minX, y: midY - 0.5, width: b.width, height: 1.0).fill()
            return
        }

        let path = NSBezierPath()
        let count = samples.count
        for i in 0 ..< count {
            let x = b.minX + (CGFloat(i) / CGFloat(max(1, count - 1))) * b.width
            let y = midY - CGFloat(samples[i]) * (b.height * 0.45)
            let pt = NSPoint(x: x, y: min(b.maxY - 0.5, max(b.minY + 0.5, y)))
            if i == 0 {
                path.move(to: pt)
            } else {
                path.line(to: pt)
            }
        }
        path.lineWidth = 1.0
        color.setStroke()
        path.stroke()
    }
}

// MARK: - Scrolling LCD Marquee (Respects Reduce Motion + Classic text.bmp)

@MainActor
final class WenampMarqueeView: NSView {
    var text: String = "Wenamp - Ready" {
        didSet {
            if self.text != oldValue {
                self.scrollOffset = 0
                self.pauseTicks = 20
                self.toolTip = self.text
                self.setAccessibilityValue(self.text)
                self.needsDisplay = true
            }
        }
    }

    var fontSize: CGFloat = 7.5
    var textColor: NSColor?
    var scrollEnabled: Bool = true

    private var scrollOffset: CGFloat = 0
    private var pauseTicks: Int = 20
    private var timer: Timer?

    override var isFlipped: Bool { true }

    override init(frame: NSRect) {
        super.init(frame: frame)
        self.wantsLayer = true
        self.layer?.masksToBounds = true
        self.setAccessibilityElement(true)
        self.setAccessibilityRole(.staticText)
        self.setAccessibilityLabel("Now playing track")
        self.setAccessibilityValue(self.text)
        self.startTimer()
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    isolated deinit {
        self.timer?.invalidate()
    }

    private func startTimer() {
        self.timer?.invalidate()
        self.timer = Timer.scheduledTimer(withTimeInterval: 0.08, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.stepScroll()
            }
        }
    }

    private func stepScroll() {
        guard self.scrollEnabled,
              self.window?.isVisible == true,
              !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        else { return }

        let textW = self.measuredWidth()
        guard textW > self.bounds.width else {
            if self.scrollOffset != 0 {
                self.scrollOffset = 0
                self.needsDisplay = true
            }
            return
        }

        if self.pauseTicks > 0 {
            self.pauseTicks -= 1
            return
        }

        let spacer: CGFloat = 28
        self.scrollOffset += 1.0
        if self.scrollOffset >= textW + spacer {
            self.scrollOffset = 0
            self.pauseTicks = 18
        }
        self.needsDisplay = true
    }

    private func measuredWidth() -> CGFloat {
        if WenampTokens.isClassicSpriteSkin, SkinManager.shared.currentSkin.textSheet != nil {
            return TextSpriteRenderer.width(of: self.text)
        }
        return self.attributedText().size().width
    }

    private func attributedText() -> NSAttributedString {
        WenampTokens.attributed(
            self.text,
            font: WenampTokens.monoFont(size: self.fontSize, weight: .semibold),
            color: self.textColor ?? WenampTokens.signalOLEDPhosphor,
            tracking: -0.15,
            alignment: .left,
            lineBreakMode: .byClipping
        )
    }

    override func draw(_: NSRect) {
        let b = self.bounds
        NSGraphicsContext.saveGraphicsState()
        NSBezierPath(rect: b).addClip()
        defer { NSGraphicsContext.restoreGraphicsState() }

        let reduceMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion

        // Classic .wsz text.bmp bitmap font path
        if WenampTokens.isClassicSpriteSkin, let sheet = SkinManager.shared.currentSkin.textSheet {
            let y = ((b.height - TextSpriteRenderer.glyphHeight) / 2.0).rounded()
            let width = TextSpriteRenderer.width(of: self.text)
            if width <= b.width || reduceMotion {
                TextSpriteRenderer.draw(self.text, at: NSPoint(x: 0, y: y), sheet: sheet)
            } else {
                let spacer: CGFloat = 28
                TextSpriteRenderer.draw(self.text, at: NSPoint(x: -self.scrollOffset, y: y), sheet: sheet)
                TextSpriteRenderer.draw(self.text, at: NSPoint(x: width + spacer - self.scrollOffset, y: y), sheet: sheet)
            }
            return
        }

        // Neo-Retro SF Mono phosphor display
        let attr = self.attributedText()
        let sz = attr.size()
        let y = (b.midY - sz.height / 2.0)

        if sz.width <= b.width || reduceMotion {
            let staticAttr = WenampTokens.attributed(
                self.text,
                font: WenampTokens.monoFont(size: self.fontSize, weight: .semibold),
                color: self.textColor ?? WenampTokens.signalOLEDPhosphor,
                tracking: -0.15,
                alignment: .left,
                lineBreakMode: .byTruncatingTail
            )
            staticAttr.draw(in: NSRect(x: 0, y: y, width: b.width, height: sz.height + 1))
        } else {
            let spacer: CGFloat = 28
            attr.draw(at: NSPoint(x: -self.scrollOffset, y: y))
            attr.draw(at: NSPoint(x: sz.width + spacer - self.scrollOffset, y: y))
        }
    }
}
