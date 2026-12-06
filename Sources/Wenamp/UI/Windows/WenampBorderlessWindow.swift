import AppKit
import Foundation
import UniformTypeIdentifiers

/// Shared borderless window base for all Wenamp panels.
/// Handles Double Size 2x scaling (independently of Retina backing scale),
/// classic Winamp keyboard shortcuts outside text fields, active state updates,
/// and external drag-and-drop (`.wsz` skins, audio/CUE/M3U/PLS files, YouTube URLs).
@MainActor
class WenampBorderlessWindow: NSWindow {
    let windowIdentifierKey: String

    private(set) var logicalSize: NSSize
    private(set) var uiScale: CGFloat = 1.0

    var onKeyEvent: ((_ event: NSEvent) -> Bool)?
    var onActiveChanged: ((_ isActive: Bool) -> Void)?
    var onDroppedURLs: ((_ urls: [URL]) -> Void)?
    var onDroppedText: ((_ text: String) -> Void)?
    var onDragHoverChanged: ((_ isHovering: Bool) -> Void)?

    let scaledRootView: WenampDropContainerView

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }

    init(identifier: String, logicalSize: NSSize, initialOrigin: NSPoint = NSPoint(x: 120, y: 420)) {
        self.windowIdentifierKey = identifier
        self.logicalSize = logicalSize
        self.scaledRootView = WenampDropContainerView(frame: NSRect(origin: .zero, size: logicalSize))

        let rect = NSRect(origin: initialOrigin, size: logicalSize)
        super.init(
            contentRect: rect,
            styleMask: [.borderless, .miniaturizable],
            backing: .buffered,
            defer: false
        )

        self.isMovableByWindowBackground = false
        self.appearance = WenampThemeManager.shared.nsAppearance
        self.backgroundColor = WenampTokens.surfaceChassis
        self.isOpaque = true
        self.hasShadow = true
        self.isReleasedWhenClosed = false
        self.collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary]

        self.scaledRootView.wantsLayer = true
        self.scaledRootView.onDroppedURLs = { [weak self] urls in
            self?.onDroppedURLs?(urls)
        }
        self.scaledRootView.onDroppedText = { [weak self] text in
            self?.onDroppedText?(text)
        }
        self.scaledRootView.onDragHoverChanged = { [weak self] hovering in
            self?.onDragHoverChanged?(hovering)
        }
        self.contentView = self.scaledRootView
    }

    /// Updates logical size (in 1x pt) while preserving the top-left screen corner.
    func setLogicalSize(_ newLogicalSize: NSSize, animate: Bool = false) {
        self.logicalSize = newLogicalSize
        let scaledW = (newLogicalSize.width * self.uiScale).rounded()
        let scaledH = (newLogicalSize.height * self.uiScale).rounded()
        let oldTopY = self.frame.maxY
        let newFrame = NSRect(
            x: self.frame.minX,
            y: oldTopY - scaledH,
            width: scaledW,
            height: scaledH
        )
        self.setFrame(newFrame, display: true, animate: animate)
        self.applyRootBounds()
    }

    /// Applies 1x or 2x Double Size scaling (preserving top-left corner).
    func setUIScale(_ scale: CGFloat) {
        guard abs(self.uiScale - scale) > 0.01 else { return }
        self.uiScale = scale
        self.setLogicalSize(self.logicalSize, animate: false)
    }

    func applyRootBounds() {
        let scaledW = (self.logicalSize.width * self.uiScale).rounded()
        let scaledH = (self.logicalSize.height * self.uiScale).rounded()
        self.scaledRootView.frame = NSRect(x: 0, y: 0, width: scaledW, height: scaledH)
        self.scaledRootView.setBoundsSize(self.logicalSize)
        self.scaledRootView.needsLayout = true
        self.scaledRootView.needsDisplay = true
    }

    func applyThemeAppearance() {
        self.appearance = WenampThemeManager.shared.nsAppearance
        self.backgroundColor = WenampTokens.surfaceChassis
        Self.markSubtreeNeedsDisplay(self.scaledRootView)
        self.invalidateShadow()
    }

    private static func markSubtreeNeedsDisplay(_ view: NSView) {
        view.needsDisplay = true
        for child in view.subviews {
            self.markSubtreeNeedsDisplay(child)
        }
    }

    override func becomeKey() {
        super.becomeKey()
        self.onActiveChanged?(true)
    }

    override func resignKey() {
        super.resignKey()
        self.onActiveChanged?(false)
    }

    override func keyDown(with event: NSEvent) {
        // Do not hijack single-letter shortcuts while editing an NSTextView / NSSearchField.
        let isEditingText = (self.firstResponder is NSTextView)
        if !isEditingText, self.onKeyEvent?(event) == true {
            return
        }
        super.keyDown(with: event)
    }
}

@MainActor
final class WenampDropContainerView: NSView {
    var onDroppedURLs: ((_ urls: [URL]) -> Void)?
    var onDroppedText: ((_ text: String) -> Void)?
    var onDragHoverChanged: ((_ isHovering: Bool) -> Void)?

    override var isFlipped: Bool { true }

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        self.registerForDraggedTypes([.fileURL, .URL, .string])
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func draggingEntered(_: any NSDraggingInfo) -> NSDragOperation {
        self.onDragHoverChanged?(true)
        return .copy
    }

    override func draggingExited(_: (any NSDraggingInfo)?) {
        self.onDragHoverChanged?(false)
    }

    override func concludeDragOperation(_: (any NSDraggingInfo)?) {
        self.onDragHoverChanged?(false)
    }

    override func performDragOperation(_ sender: any NSDraggingInfo) -> Bool {
        self.onDragHoverChanged?(false)
        let pb = sender.draggingPasteboard

        if let urls = pb.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL],
           !urls.isEmpty
        {
            self.onDroppedURLs?(urls)
            return true
        }
        if let str = pb.string(forType: .URL) ?? pb.string(forType: .string), !str.isEmpty {
            self.onDroppedText?(str)
            return true
        }
        return false
    }
}
