import AppKit
import Foundation

/// 240×180 Jump to File window (`J`) matching `docs/design/previews/03-companion-and-states.png`
/// and `docs/design/tokens.json`. Filters the active queue live as the user types, supports
/// Up/Down/Return/Escape keyboard navigation, and offers instant Search YouTube Music fallback.
@MainActor
final class JumpToFileWindow: WenampBorderlessWindow {
    private let coordinator: WenampPlaybackCoordinator
    private let bodyView = JumpToFileBodyView(frame: NSRect(origin: .zero, size: WenampTokens.jumpToFileSize))

    private weak var previousKeyWindow: NSWindow?

    var onSearchYouTubeMusic: ((_ query: String) -> Void)?
    var onDragBegan: ((_ screenPoint: NSPoint) -> Void)?
    var onDragMoved: ((_ screenPoint: NSPoint) -> Void)?
    var onDragEnded: (() -> Void)?

    init(coordinator: WenampPlaybackCoordinator, initialOrigin: NSPoint) {
        self.coordinator = coordinator
        super.init(
            identifier: "jumpToFile",
            logicalSize: WenampTokens.jumpToFileSize,
            initialOrigin: initialOrigin
        )

        self.scaledRootView.addSubview(self.bodyView)
        self.onActiveChanged = { [weak self] active in
            self?.bodyView.titleBar.isWindowActive = active
        }

        self.bodyView.titleBar.onMinimize = { [weak self] in self?.miniaturize(nil) }
        self.bodyView.titleBar.onClose = { [weak self] in self?.dismissAndRestoreFocus() }
        self.bodyView.titleBar.onDragBegan = { [weak self] pt in self?.onDragBegan?(pt) }
        self.bodyView.titleBar.onDragMoved = { [weak self] pt in self?.onDragMoved?(pt) }
        self.bodyView.titleBar.onDragEnded = { [weak self] in self?.onDragEnded?() }

        self.bodyView.onPlayTrackIndex = { [weak self] originalQueueIndex in
            self?.coordinator.playTrack(at: originalQueueIndex)
            self?.dismissAndRestoreFocus()
        }
        self.bodyView.onSearchYTMusic = { [weak self] query in
            self?.dismissAndRestoreFocus()
            self?.onSearchYouTubeMusic?(query)
        }
        self.bodyView.onDismiss = { [weak self] in
            self?.dismissAndRestoreFocus()
        }
    }

    override func applyThemeAppearance() {
        self.bodyView.applyThemeColors()
        super.applyThemeAppearance()
    }

    func present(restoringFocusTo previousWindow: NSWindow?) {
        self.previousKeyWindow = previousWindow
        self.reloadMatches()
        self.makeKeyAndOrderFront(nil)
        self.makeFirstResponder(self.bodyView.filterField)
    }

    func reloadMatches() {
        self.bodyView.allTracks = self.coordinator.tracks
        self.bodyView.applyFilter()
    }

    func dismissAndRestoreFocus() {
        self.orderOut(nil)
        self.previousKeyWindow?.makeKeyAndOrderFront(nil)
        self.previousKeyWindow = nil
    }

    override func cancelOperation(_: Any?) {
        self.dismissAndRestoreFocus()
    }
}

@MainActor
private final class JumpToFileBodyView: NSView, NSTableViewDataSource, NSTableViewDelegate, NSTextFieldDelegate {
    struct MatchEntry {
        let queueIndex: Int
        let track: WenampTrack
    }

    var allTracks: [WenampTrack] = []
    private var matches: [MatchEntry] = []

    var onPlayTrackIndex: ((Int) -> Void)?
    var onSearchYTMusic: ((String) -> Void)?
    var onDismiss: (() -> Void)?

    let titleBar = WenampTitleBarView(
        frame: NSRect(x: 0.5, y: 0.5, width: 239, height: 15),
        title: "JUMP TO FILE",
        leftDecoration: .legend("J"),
        showsShade: false
    )

    let filterField = NSTextField()
    let clearButton = WenampHardwareButton(
        frame: NSRect(x: 217, y: 25, width: 12, height: 10.5),
        style: .icon(.close, size: 5.0),
        accessibilityLabel: "Clear filter"
    )
    let scrollView = NSScrollView()
    let tableView = NSTableView()
    let searchYTMButton = WenampHardwareButton(
        frame: NSRect(x: 6.5, y: 145, width: 227, height: 17),
        style: .iconAndText(.search, "Search YouTube Music", fontSize: 6.5),
        accessibilityLabel: "Search YouTube Music for query"
    )

    override var isFlipped: Bool { true }

    override init(frame: NSRect) {
        super.init(frame: frame)
        self.addSubview(self.titleBar)

        self.filterField.frame = NSRect(x: 19, y: 24.5, width: 194, height: 12)
        self.filterField.isBordered = false
        self.filterField.drawsBackground = false
        self.filterField.focusRingType = .none
        self.filterField.font = WenampTokens.uiFont(size: 7.5, weight: .regular)
        self.filterField.textColor = WenampTokens.textPrimary
        self.filterField.placeholderAttributedString = WenampTokens.attributed(
            "Filter current queue...",
            font: WenampTokens.uiFont(size: 7.0, weight: .regular),
            color: WenampTokens.textSecondary
        )
        self.filterField.delegate = self
        self.addSubview(self.filterField)

        self.clearButton.actionHandler = { [weak self] in
            guard let self else { return }
            self.filterField.stringValue = ""
            self.applyFilter()
            self.window?.makeFirstResponder(self.filterField)
        }
        self.addSubview(self.clearButton)

        let col = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("match"))
        col.width = 221
        self.tableView.addTableColumn(col)
        self.tableView.headerView = nil
        self.tableView.rowHeight = 14.0
        self.tableView.intercellSpacing = .zero
        self.tableView.backgroundColor = .clear
        self.tableView.selectionHighlightStyle = .none
        self.tableView.dataSource = self
        self.tableView.delegate = self
        self.tableView.target = self
        self.tableView.doubleAction = #selector(self.handleDoubleClick)

        self.scrollView.frame = NSRect(x: 7, y: 55.5, width: 226, height: 85)
        self.scrollView.documentView = self.tableView
        self.scrollView.drawsBackground = false
        self.scrollView.borderType = .noBorder
        self.scrollView.hasVerticalScroller = true
        self.scrollView.autohidesScrollers = true
        self.scrollView.scrollerStyle = .overlay
        self.addSubview(self.scrollView)

        self.searchYTMButton.actionHandler = { [weak self] in
            guard let self else { return }
            self.onSearchYTMusic?(self.filterField.stringValue)
        }
        self.addSubview(self.searchYTMButton)
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func applyThemeColors() {
        self.filterField.textColor = WenampTokens.textPrimary
        self.filterField.placeholderAttributedString = WenampTokens.attributed(
            "Filter current queue...",
            font: WenampTokens.uiFont(size: 7.0, weight: .regular),
            color: WenampTokens.textSecondary
        )
        self.tableView.reloadData()
        self.needsDisplay = true
    }

    func applyFilter() {
        let q = self.filterField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        if q.isEmpty {
            self.matches = self.allTracks.enumerated().map { MatchEntry(queueIndex: $0.offset, track: $0.element) }
            self.searchYTMButton.contentStyle = .iconAndText(.search, "Search YouTube Music", fontSize: 6.5)
        } else {
            self.matches = self.allTracks.enumerated().compactMap { idx, track in
                let hay = "\(track.artist) \(track.title) \(track.album) \(track.sourceBadge)"
                return hay.localizedCaseInsensitiveContains(q) ? MatchEntry(queueIndex: idx, track: track) : nil
            }
            self.searchYTMButton.contentStyle = .iconAndText(.search, "Search YouTube Music for \"\(q)\"", fontSize: 6.3)
        }
        self.clearButton.isHidden = q.isEmpty
        self.tableView.reloadData()
        if !self.matches.isEmpty {
            self.tableView.selectRowIndexes(IndexSet(integer: 0), byExtendingSelection: false)
        }
        self.needsDisplay = true
    }

    func controlTextDidChange(_: Notification) {
        self.applyFilter()
    }

    func control(_: NSControl, textView _: NSTextView, doCommandBy commandSelector: Selector) -> Bool {
        switch commandSelector {
        case #selector(NSResponder.moveDown(_:)):
            self.moveSelection(by: 1)
            return true
        case #selector(NSResponder.moveUp(_:)):
            self.moveSelection(by: -1)
            return true
        case #selector(NSResponder.insertNewline(_:)):
            let sel = self.tableView.selectedRow
            if self.matches.indices.contains(sel) {
                self.onPlayTrackIndex?(self.matches[sel].queueIndex)
            } else {
                let q = self.filterField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
                if !q.isEmpty { self.onSearchYTMusic?(q) }
            }
            return true
        case #selector(NSResponder.cancelOperation(_:)):
            self.onDismiss?()
            return true
        default:
            return false
        }
    }

    private func moveSelection(by delta: Int) {
        guard !self.matches.isEmpty else { return }
        let current = self.tableView.selectedRow
        let next = current < 0 ? 0 : min(self.matches.count - 1, max(0, current + delta))
        self.tableView.selectRowIndexes(IndexSet(integer: next), byExtendingSelection: false)
        self.tableView.scrollRowToVisible(next)
        self.tableView.reloadData()
    }

    @objc private func handleDoubleClick() {
        let row = self.tableView.clickedRow
        guard self.matches.indices.contains(row) else { return }
        self.onPlayTrackIndex?(self.matches[row].queueIndex)
    }

    override func draw(_: NSRect) {
        let b = self.bounds
        WenampChrome.drawChassisBackground(in: b, view: self)

        // Focused filter LCD box (6.5, 21.5, 227, 17.5) with silver focus border
        let filterRect = NSRect(x: 6.5, y: 21.5, width: 227, height: 17.5)
        WenampChrome.drawLCDWell(in: filterRect, view: self)
        WenampChrome.drawFocusRing(around: filterRect)
        WenampIcon.search.draw(in: NSRect(x: 10.5, y: 27, width: 6.5, height: 6.5), color: WenampTokens.textSecondary)

        // Result well (6.5, 43, 227, 98)
        let resultWell = NSRect(x: 6.5, y: 43, width: 227, height: 98)
        WenampChrome.drawLCDWell(in: resultWell, view: self)

        // Results heading (7, 43.5, 226, 12)
        let headRect = NSRect(x: 7, y: 43.5, width: 226, height: 12)
        WenampTokens.surfaceWorkbench.setFill()
        headRect.fill()
        let px = WenampChrome.hairlineWidth(in: self)
        WenampTokens.edgeDivider.setFill()
        NSRect(x: headRect.minX, y: headRect.maxY - px, width: headRect.width, height: px).fill()

        let hFont = WenampTokens.monoFont(size: 5.0, weight: .semibold)
        WenampTokens.attributed("CURRENT QUEUE", font: hFont, color: WenampTokens.textSecondary, tracking: 0.35)
            .draw(in: NSRect(x: 10, y: 46.5, width: 110, height: 7))
        let matchCountStr = self.matches.count == 1 ? "1 MATCH" : "\(self.matches.count) MATCHES"
        WenampTokens.attributed(matchCountStr, font: hFont, color: WenampTokens.textSecondary, tracking: 0.35, alignment: .right)
            .draw(in: NSRect(x: 140, y: 46.5, width: 89, height: 7))

        if self.matches.isEmpty {
            WenampTokens.attributed("No queue matches", font: WenampTokens.uiFont(size: 6.5, weight: .regular), color: WenampTokens.textSecondary, alignment: .center)
                .draw(in: NSRect(x: 12, y: 92, width: 216, height: 10))
        }

        // Bottom keyboard hints (6.5, 166, 227, 7.5)
        let hintFont = WenampTokens.monoFont(size: 5.0, weight: .medium)
        WenampTokens.attributed("↑ ↓ Move   ↵ Play Track", font: hintFont, color: WenampTokens.textSecondary)
            .draw(in: NSRect(x: 6.5, y: 166, width: 140, height: 8))
        WenampTokens.attributed("ESC CLOSE", font: hintFont, color: WenampTokens.textSecondary, alignment: .right)
            .draw(in: NSRect(x: 160, y: 166, width: 73.5, height: 8))
    }

    func numberOfRows(in _: NSTableView) -> Int {
        self.matches.count
    }

    func tableView(_: NSTableView, viewFor _: NSTableColumn?, row: Int) -> NSView? {
        guard self.matches.indices.contains(row) else { return nil }
        let entry = self.matches[row]
        let cell = JumpMatchRowView(frame: NSRect(x: 0, y: 0, width: 221, height: 14))
        cell.indexNumber = entry.queueIndex + 1
        cell.titleText = entry.track.displayLine
        cell.sourceBadge = entry.track.sourceBadge
        cell.durationText = WenampTrack.formatCompactTime(entry.track.duration)
        cell.isRowSelected = (self.tableView.selectedRow == row)
        return cell
    }

    func tableViewSelectionDidChange(_: Notification) {
        self.tableView.reloadData()
    }
}

@MainActor
private final class JumpMatchRowView: NSView {
    var indexNumber = 1
    var titleText = ""
    var sourceBadge = "YTM"
    var durationText = "0:00"
    var isRowSelected = false

    override var isFlipped: Bool { true }

    override func draw(_: NSRect) {
        let b = self.bounds
        if self.isRowSelected {
            WenampTokens.surfaceSelected.setFill()
            b.fill()
        }
        let px = WenampChrome.hairlineWidth(in: self)
        WenampTokens.edgeDivider.withAlphaComponent(0.55).setFill()
        NSRect(x: b.minX, y: b.maxY - px, width: b.width, height: px).fill()

        let metaColor = self.isRowSelected ? WenampTokens.textPrimary : WenampTokens.textSecondary
        WenampTokens.attributed(String(format: "%02d", self.indexNumber), font: WenampTokens.monoFont(size: 5.2, weight: .regular), color: metaColor)
            .draw(in: NSRect(x: 4, y: 3.5, width: 13, height: 8))
        WenampTokens.attributed(self.titleText, font: WenampTokens.uiFont(size: 6.5, weight: self.isRowSelected ? .semibold : .regular), color: WenampTokens.textPrimary)
            .draw(in: NSRect(x: 18, y: 2.8, width: b.width - 70, height: 9.5))
        WenampTokens.attributed(self.sourceBadge, font: WenampTokens.monoFont(size: 5.0, weight: .semibold), color: metaColor, alignment: .right)
            .draw(in: NSRect(x: b.width - 48, y: 3.5, width: 20, height: 8))
        WenampTokens.attributed(self.durationText, font: WenampTokens.monoFont(size: 5.5, weight: .regular), color: metaColor, alignment: .right)
            .draw(in: NSRect(x: b.width - 26, y: 3.2, width: 22, height: 8.5))
    }
}
