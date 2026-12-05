import AppKit
import Foundation
import WinampSkinEngine

/// Tactile Neo-Retro hardware key supporting hover, pressed bevel inversion,
/// lit phosphor/standby LED pip, silver keyboard focus ring, disabled state,
/// dual-line mode keys (`SHUF / SMART`, `REP / ALL`), and classic `.wsz` sprites.
@MainActor
final class WenampHardwareButton: NSView {
    enum ContentStyle {
        case icon(WenampIcon, size: CGFloat)
        case text(String, fontSize: CGFloat = 5.5, tracking: CGFloat = 0.385, uppercase: Bool = false)
        case ledText(String, fontSize: CGFloat = 5.5, ledOnRight: Bool = false)
        case iconAndText(WenampIcon, String, fontSize: CGFloat = 6.0)
        case dropdownText(String, fontSize: CGFloat = 5.5)
        case modeKey(icon: WenampIcon, title: String, subtitle: String)
        case clutterKey(String)
    }

    var contentStyle: ContentStyle {
        didSet { self.needsDisplay = true }
    }

    var isLit: Bool = false {
        didSet {
            if self.isLit != oldValue {
                self.needsDisplay = true
                self.updateAccessibilityValue()
            }
        }
    }

    var isChecked: Bool = false {
        didSet {
            if self.isChecked != oldValue {
                self.needsDisplay = true
                self.updateAccessibilityValue()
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

    var iconTintOverride: NSColor? {
        didSet { self.needsDisplay = true }
    }

    var flatWellStyle: Bool = false {
        didSet { self.needsDisplay = true }
    }

    /// Active-tab highlight style matching Wonder Design Landscape filter/Queue pills (`#263B59` blue fill).
    var selectedTabStyle: Bool = false {
        didSet { self.needsDisplay = true }
    }

    var spriteProvider: ((_ isPressed: Bool) -> SpriteKey?)?
    var actionHandler: (() -> Void)?

    private var isHovered = false
    private var isPressed = false
    private var trackingAreaRef: NSTrackingArea?

    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { self.isEnabled }

    init(
        frame: NSRect,
        style: ContentStyle,
        accessibilityLabel: String,
        tooltip: String? = nil,
        action: (() -> Void)? = nil
    ) {
        self.contentStyle = style
        self.actionHandler = action
        super.init(frame: frame)
        self.toolTip = tooltip ?? accessibilityLabel
        self.setAccessibilityElement(true)
        self.setAccessibilityRole(.button)
        self.setAccessibilityLabel(accessibilityLabel)
        self.updateAccessibilityValue()
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        fatalError("init(coder:) has not been implemented")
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
        guard self.isEnabled else { return }
        self.isHovered = true
        self.needsDisplay = true
    }

    override func mouseExited(with _: NSEvent) {
        self.isHovered = false
        self.isPressed = false
        self.needsDisplay = true
    }

    override func mouseDown(with _: NSEvent) {
        guard self.isEnabled else { return }
        self.isPressed = true
        self.needsDisplay = true
    }

    override func mouseDragged(with event: NSEvent) {
        guard self.isEnabled else { return }
        let local = self.convert(event.locationInWindow, from: nil)
        let inside = self.bounds.contains(local)
        if inside != self.isPressed {
            self.isPressed = inside
            self.needsDisplay = true
        }
    }

    override func mouseUp(with event: NSEvent) {
        guard self.isEnabled else { return }
        let local = self.convert(event.locationInWindow, from: nil)
        let shouldFire = self.isPressed && self.bounds.contains(local)
        self.isPressed = false
        self.needsDisplay = true
        if shouldFire {
            self.actionHandler?()
        }
    }

    override func keyDown(with event: NSEvent) {
        guard self.isEnabled else {
            super.keyDown(with: event)
            return
        }
        if event.keyCode == 49 || event.keyCode == 36 || event.keyCode == 76 {
            self.actionHandler?()
            return
        }
        super.keyDown(with: event)
    }

    override func becomeFirstResponder() -> Bool {
        self.needsDisplay = true
        return super.becomeFirstResponder()
    }

    override func resignFirstResponder() -> Bool {
        self.needsDisplay = true
        return super.resignFirstResponder()
    }

    override func accessibilityPerformPress() -> Bool {
        guard self.isEnabled else { return false }
        self.actionHandler?()
        return true
    }

    private func updateAccessibilityValue() {
        if self.isLit || self.isChecked {
            self.setAccessibilityValue("On")
        } else {
            self.setAccessibilityValue("Off")
        }
    }

    override func draw(_: NSRect) {
        let b = self.bounds
        let isFocused = (self.window?.firstResponder === self)

        // Classic .wsz sprite path when active.
        if WenampTokens.isClassicSpriteSkin,
           let spriteKey = self.spriteProvider?(self.isPressed),
           let sprite = SkinManager.shared.currentSkin.sprite(spriteKey)
        {
            let ctx = NSGraphicsContext.current
            let prev = ctx?.imageInterpolation
            ctx?.imageInterpolation = .none
            sprite.draw(in: b)
            if let prev { ctx?.imageInterpolation = prev }
            if isFocused {
                WenampChrome.drawFocusRing(around: b.insetBy(dx: 0.5, dy: 0.5))
            }
            return
        }

        // Clutterbar compact key style.
        if case let .clutterKey(letter) = self.contentStyle {
            if self.isPressed || self.isChecked {
                WenampChrome.drawRecessedBox(in: b, view: self, fill: WenampTokens.surfaceControlWell)
            } else if self.isHovered {
                WenampChrome.drawRaisedBox(in: b, view: self, fill: WenampTokens.surfaceHover)
            }
            let fg: NSColor = if !self.isEnabled {
                WenampTokens.textSecondary.withAlphaComponent(0.5)
            } else if self.isChecked || self.isLit {
                WenampTokens.signalPhosphor
            } else if self.isHovered {
                WenampTokens.textPrimary
            } else {
                WenampTokens.textSecondary
            }
            let attr = WenampTokens.attributed(
                letter,
                font: WenampTokens.monoFont(size: 4.5, weight: .bold),
                color: fg,
                alignment: .center
            )
            let sz = attr.size()
            attr.draw(in: NSRect(x: b.minX, y: b.midY - sz.height / 2, width: b.width, height: sz.height))
            if isFocused {
                WenampChrome.drawFocusRing(around: b)
            }
            return
        }

        // Draw hardware cap surface & bevel.
        if !self.isEnabled {
            WenampChrome.drawRaisedBox(in: b, view: self, fill: WenampTokens.surfaceChassis)
        } else if self.isPressed {
            WenampChrome.drawRecessedBox(in: b, view: self, fill: WenampTokens.surfaceControlWell)
        } else if self.selectedTabStyle {
            WenampChrome.drawRaisedBox(in: b, view: self, fill: WenampTokens.surfaceSelected)
        } else if self.isLit || self.isChecked {
            WenampChrome.drawRecessedBox(in: b, view: self, fill: WenampTokens.surfaceControlWell)
        } else if self.flatWellStyle {
            if self.isHovered {
                WenampChrome.drawRaisedBox(in: b, view: self, fill: WenampTokens.surfaceHover)
            } else {
                WenampChrome.drawRecessedBox(in: b, view: self, fill: WenampTokens.surfaceControlWell)
            }
        } else if self.isHovered {
            WenampChrome.drawRaisedBox(in: b, view: self, fill: WenampTokens.surfaceHover)
        } else {
            WenampChrome.drawRaisedBox(in: b, view: self, fill: WenampTokens.surfaceRaised)
        }

        let fg: NSColor = if !self.isEnabled {
            WenampTokens.textSecondary
        } else {
            self.iconTintOverride ?? WenampTokens.textPrimary
        }

        let pressOffset: CGFloat = self.isPressed ? 0.5 : 0

        switch self.contentStyle {
        case let .icon(icon, size):
            let iconRect = NSRect(
                x: b.midX - size / 2,
                y: b.midY - size / 2 + pressOffset,
                width: size,
                height: size
            )
            icon.draw(in: iconRect, color: fg)

        case let .text(title, fontSize, tracking, uppercase):
            let display = uppercase ? title.uppercased() : title
            let attr = WenampTokens.attributed(
                display,
                font: WenampTokens.monoFont(size: fontSize, weight: .semibold),
                color: fg,
                tracking: tracking,
                alignment: .center
            )
            let sz = attr.size()
            attr.draw(in: NSRect(x: b.minX + 1, y: b.midY - sz.height / 2 + pressOffset, width: b.width - 2, height: sz.height))

        case let .ledText(title, fontSize, ledOnRight):
            let pipX = ledOnRight ? (b.maxX - 4.0) : (b.minX + 4.5)
            WenampChrome.drawLEDPip(centeredAt: NSPoint(x: pipX, y: b.midY + pressOffset), isLit: self.isLit)
            let textColor = self.isLit ? WenampTokens.textPrimary : (self.isEnabled ? WenampTokens.textSecondary : WenampTokens.textSecondary)
            let attr = WenampTokens.attributed(
                title,
                font: WenampTokens.monoFont(size: fontSize, weight: .semibold),
                color: textColor,
                tracking: 0.35,
                alignment: ledOnRight ? .left : .center
            )
            let sz = attr.size()
            let textX = ledOnRight ? (b.minX + 3.0) : (b.minX + 7.0)
            let textW = ledOnRight ? (b.width - 10.0) : (b.width - 8.5)
            attr.draw(in: NSRect(x: textX, y: b.midY - sz.height / 2 + pressOffset, width: textW, height: sz.height))

        case let .iconAndText(icon, title, fontSize):
            let attr = WenampTokens.attributed(
                title,
                font: WenampTokens.uiFont(size: fontSize, weight: .semibold),
                color: fg,
                alignment: .left
            )
            let sz = attr.size()
            let iconSize: CGFloat = fontSize + 1.5
            let gap: CGFloat = 3.5
            let totalW = iconSize + gap + sz.width
            let startX = max(b.minX + 4, b.midX - totalW / 2)
            icon.draw(in: NSRect(x: startX, y: b.midY - iconSize / 2 + pressOffset, width: iconSize, height: iconSize), color: fg)
            attr.draw(in: NSRect(x: startX + iconSize + gap, y: b.midY - sz.height / 2 + pressOffset, width: sz.width + 2, height: sz.height))

        case let .dropdownText(title, fontSize):
            let attr = WenampTokens.attributed(
                title,
                font: WenampTokens.monoFont(size: fontSize, weight: .semibold),
                color: fg,
                tracking: 0.35,
                alignment: .center
            )
            let sz = attr.size()
            let chevSize: CGFloat = 4.5
            let totalW = sz.width + 2.5 + chevSize
            let startX = max(b.minX + 2, b.midX - totalW / 2)
            attr.draw(in: NSRect(x: startX, y: b.midY - sz.height / 2 + pressOffset, width: sz.width + 1, height: sz.height))
            WenampIcon.chevronDown.draw(
                in: NSRect(x: startX + sz.width + 2, y: b.midY - chevSize / 2 + pressOffset, width: chevSize, height: chevSize),
                color: WenampTokens.textSecondary
            )

        case let .modeKey(icon, title, subtitle):
            let iconSize: CGFloat = 6.5
            let iconRect = NSRect(x: b.minX + 4.5, y: b.midY - iconSize / 2 + pressOffset, width: iconSize, height: iconSize)
            icon.draw(in: iconRect, color: self.isLit ? WenampTokens.textPrimary : WenampTokens.textSecondary)

            let titleAttr = WenampTokens.attributed(
                title,
                font: WenampTokens.monoFont(size: 5.5, weight: .semibold),
                color: self.isLit ? WenampTokens.textPrimary : WenampTokens.textSecondary,
                tracking: 0.35,
                alignment: .left
            )
            let subAttr = WenampTokens.attributed(
                subtitle,
                font: WenampTokens.monoFont(size: 4.5, weight: .regular),
                color: self.isLit ? WenampTokens.textSecondary : WenampTokens.textSecondary.withAlphaComponent(0.7),
                alignment: .left
            )
            let textX = b.minX + 14.0
            let textW = b.width - 21.0
            titleAttr.draw(in: NSRect(x: textX, y: b.minY + 2.5 + pressOffset, width: textW, height: 6.5))
            subAttr.draw(in: NSRect(x: textX, y: b.minY + 9.0 + pressOffset, width: textW, height: 5.5))

            WenampChrome.drawLEDPip(
                centeredAt: NSPoint(x: b.maxX - 5.5, y: b.midY + 0.5 + pressOffset),
                isLit: self.isLit
            )

        case .clutterKey:
            break
        }

        if isFocused {
            WenampChrome.drawFocusRing(around: b.insetBy(dx: 0.5, dy: 0.5))
        }
    }
}
