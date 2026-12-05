import AppKit
import Foundation

/// 220×260 Synced Lyrics window (`Alt+Y`) matching `docs/design/previews/03-companion-and-states.png`
/// and `docs/design/tokens.json`. Synchronizes to playback clock, centers active line in phosphor green,
/// allows clicking any synced line to seek, and provides a bottom seek rail.
@MainActor
final class SyncedLyricsPanelController: NSObject {
    private let coordinator: WenampPlaybackCoordinator

    let fullContentView = SyncedLyricsBodyView(frame: NSRect(origin: .zero, size: WenampTokens.syncedLyricsSize))

    private(set) var autoSyncEnabled = true
    private var lastHighlightedIndex: Int?

    var onMinimizeRequested: (() -> Void)?
    var onCloseRequested: (() -> Void)?
    var onDragBegan: ((_ screenPoint: NSPoint) -> Void)?
    var onDragMoved: ((_ screenPoint: NSPoint) -> Void)?
    var onDragEnded: (() -> Void)?

    init(coordinator: WenampPlaybackCoordinator) {
        self.coordinator = coordinator
        super.init()
        self.wireViews()
        self.refreshAll()
    }

    func setWindowActive(_ active: Bool) {
        self.fullContentView.titleBar.isWindowActive = active
    }

    func refreshAll() {
        let c = self.coordinator
        let track = c.currentTrack
        let v = self.fullContentView

        v.songTitle = track?.title ?? "No Track Playing"
        v.artistName = track?.artist ?? "Play a track to view lyrics"
        v.syncToggle.isLit = self.autoSyncEnabled
        v.timingText = "\(WenampTrack.formatTime(c.elapsed)) / \(WenampTrack.formatTime(c.duration))"

        if !v.seekSlider.isDragging {
            v.seekSlider.value = c.duration > 0 ? min(1, max(0, c.elapsed / c.duration)) : 0
        }
        v.seekSlider.isEnabled = (c.duration > 0)

        let svc = c.syncedLyricsService
        if svc.isLoading {
            v.modeLabel = "LOADING LYRICS..."
            v.updateLines([], activeIndex: nil, emptyMessage: "Searching synced lyrics providers...")
        } else {
            switch svc.currentLyrics {
            case let .synced(synced):
                v.modeLabel = "TIME-SYNCED"
                let timeMs = Int(c.elapsed * 1000.0)
                let activeIdx = synced.currentLineIndex(at: timeMs)
                let entries = synced.lines.map { line in
                    SyncedLyricsBodyView.LyricRow(
                        timestampText: Self.formatMs(line.timeInMs),
                        timeSeconds: TimeInterval(line.timeInMs) / 1000.0,
                        text: line.text
                    )
                }
                let indexChanged = (activeIdx != self.lastHighlightedIndex)
                self.lastHighlightedIndex = activeIdx
                v.updateLines(entries, activeIndex: activeIdx, emptyMessage: "")
                if indexChanged, self.autoSyncEnabled, let activeIdx {
                    v.scrollLineToCenter(activeIdx)
                }

            case let .plain(plain):
                v.modeLabel = "PLAIN LYRICS"
                let rawLines = plain.text
                    .components(separatedBy: .newlines)
                    .map { $0.trimmingCharacters(in: .whitespaces) }
                    .filter { !$0.isEmpty }
                let entries = rawLines.map {
                    SyncedLyricsBodyView.LyricRow(timestampText: nil, timeSeconds: nil, text: $0)
                }
                v.updateLines(entries, activeIndex: nil, emptyMessage: "No lyrics available for this track.")

            case .unavailable:
                v.modeLabel = "UNAVAILABLE"
                v.updateLines([], activeIndex: nil, emptyMessage: "No synced or plain lyrics found for this track.")
            }
        }
        v.needsDisplay = true
    }

    private func wireViews() {
        let v = self.fullContentView
        v.titleBar.onMinimize = { [weak self] in self?.onMinimizeRequested?() }
        v.titleBar.onToggleShade = { [weak self] in self?.onCloseRequested?() }
        v.titleBar.onClose = { [weak self] in self?.onCloseRequested?() }
        v.titleBar.onDragBegan = { [weak self] pt in self?.onDragBegan?(pt) }
        v.titleBar.onDragMoved = { [weak self] pt in self?.onDragMoved?(pt) }
        v.titleBar.onDragEnded = { [weak self] in self?.onDragEnded?() }

        v.syncToggle.actionHandler = { [weak self] in
            guard let self else { return }
            self.autoSyncEnabled.toggle()
            self.refreshAll()
        }
        v.onSeekToSeconds = { [weak self] seconds in
            self?.coordinator.seek(to: seconds)
        }
        v.seekSlider.onValueChanged = { [weak self] norm, isDragging in
            guard let self, !isDragging else { return }
            self.coordinator.seek(to: norm * self.coordinator.duration)
        }
    }

    private static func formatMs(_ ms: Int) -> String {
        let total = max(0, ms / 1000)
        return String(format: "%02d:%02d", total / 60, total % 60)
    }
}

@MainActor
final class SyncedLyricsBodyView: NSView, NSTableViewDataSource, NSTableViewDelegate {
    struct LyricRow: Equatable {
        let timestampText: String?
        let timeSeconds: TimeInterval?
        let text: String
    }

    var songTitle: String = "No Track Playing"
    var artistName: String = ""
    var modeLabel: String = "TIME-SYNCED"
    var timingText: String = "00:00 / 00:00"

    private var lines: [LyricRow] = []
    private var activeIndex: Int?
    private var emptyMessage: String = ""

    var onSeekToSeconds: ((TimeInterval) -> Void)?

    let titleBar = WenampTitleBarView(
        frame: NSRect(x: 0.5, y: 0.5, width: 219, height: 15),
        title: "SYNCED LYRICS",
        leftDecoration: .legend("ALT+Y")
    )

    let syncToggle = WenampHardwareButton(
        frame: NSRect(x: 180, y: 28, width: 34, height: 12),
        style: .ledText("SYNC ON", fontSize: 4.8, ledOnRight: false),
        accessibilityLabel: "Auto-sync lyrics scroll"
    )

    let scrollView = NSScrollView()
    let tableView = NSTableView()
    let seekSlider = WenampHorizontalSlider(
        frame: NSRect(x: 7, y: 244, width: 206, height: 9),
        mode: .compactRail,
        accessibilityLabel: "Lyrics playback position"
    )

    override var isFlipped: Bool { true }

    override init(frame: NSRect) {
        super.init(frame: frame)
        self.addSubview(self.titleBar)
        self.addSubview(self.syncToggle)

        let col = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("lyric"))
        col.width = 199
        self.tableView.addTableColumn(col)
        self.tableView.headerView = nil
        self.tableView.rowHeight = 21.0
        self.tableView.intercellSpacing = .zero
        self.tableView.backgroundColor = .clear
        self.tableView.selectionHighlightStyle = .none
        self.tableView.dataSource = self
        self.tableView.delegate = self
        self.tableView.target = self
        self.tableView.action = #selector(self.handleRowClick)

        self.scrollView.frame = NSRect(x: 10.5, y: 58, width: 199, height: 164)
        self.scrollView.documentView = self.tableView
        self.scrollView.drawsBackground = false
        self.scrollView.borderType = .noBorder
        self.scrollView.hasVerticalScroller = true
        self.scrollView.autohidesScrollers = true
        self.scrollView.scrollerStyle = .overlay
        self.addSubview(self.scrollView)
        self.addSubview(self.seekSlider)
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func updateLines(_ newLines: [LyricRow], activeIndex: Int?, emptyMessage: String) {
        let changed = (newLines != self.lines) || (activeIndex != self.activeIndex) || (emptyMessage != self.emptyMessage)
        guard changed else { return }
        self.lines = newLines
        self.activeIndex = activeIndex
        self.emptyMessage = emptyMessage
        self.scrollView.isHidden = newLines.isEmpty
        self.tableView.reloadData()
        self.needsDisplay = true
    }

    func scrollLineToCenter(_ rowIndex: Int) {
        guard self.lines.indices.contains(rowIndex) else { return }
        let rowRect = self.tableView.rect(ofRow: rowIndex)
        let visibleH = self.scrollView.contentView.bounds.height
        let targetY = max(0, rowRect.midY - visibleH / 2.0)
        self.scrollView.contentView.scroll(to: NSPoint(x: 0, y: targetY))
        self.scrollView.reflectScrolledClipView(self.scrollView.contentView)
    }

    @objc private func handleRowClick() {
        let row = self.tableView.clickedRow
        guard self.lines.indices.contains(row), let seconds = self.lines[row].timeSeconds else { return }
        self.onSeekToSeconds?(seconds)
    }

    override func layout() {
        super.layout()
        let w = self.bounds.width
        let h = self.bounds.height
        self.titleBar.frame = NSRect(x: 0.5, y: 0.5, width: w - 1, height: 15)
        self.syncToggle.frame = NSRect(x: w - 40, y: 28, width: 34, height: 12)
        let readingH = max(80, h - 73.5)
        self.scrollView.frame = NSRect(x: 10.5, y: 58, width: w - 21, height: max(40, readingH - 22.5))
        if let col = self.tableView.tableColumns.first {
            col.width = self.scrollView.frame.width
        }
        self.seekSlider.frame = NSRect(x: 7, y: h - 16, width: w - 14, height: 9)
    }

    override func draw(_: NSRect) {
        let b = self.bounds
        let w = b.width
        let h = b.height
        WenampChrome.drawChassisBackground(in: b, view: self)

        // Track metadata header
        WenampTokens.attributed(
            self.songTitle,
            font: WenampTokens.uiFont(size: 9.5, weight: .semibold),
            color: WenampTokens.textPrimary
        ).draw(in: NSRect(x: 7, y: 21, width: w - 52, height: 13))

        WenampTokens.attributed(
            self.artistName,
            font: WenampTokens.uiFont(size: 6.5, weight: .regular),
            color: WenampTokens.textSecondary
        ).draw(in: NSRect(x: 7, y: 35, width: w - 52, height: 10))

        // Reading well (stretches dynamically with window height)
        let readingH = max(80, h - 73.5)
        let readingRect = NSRect(x: 6, y: 52.5, width: w - 12, height: readingH)
        let wellBG = WenampTokens.isClassicSpriteSkin ? WenampTokens.activePlaylistStyle.normalBG : WenampTokens.surfaceLCD
        WenampChrome.drawRecessedBox(in: readingRect, view: self, fill: wellBG)

        if self.lines.isEmpty {
            WenampTokens.attributed(
                self.emptyMessage,
                font: WenampTokens.uiFont(size: 6.8, weight: .regular),
                color: WenampTokens.textSecondary,
                alignment: .center,
                lineBreakMode: .byWordWrapping
            ).draw(in: NSRect(x: 16, y: readingRect.midY - 14, width: w - 32, height: 34))
        }

        // Sync timing footer inside reading well
        let footerLineY = readingRect.maxY - 15.5
        let px = WenampChrome.hairlineWidth(in: self)
        WenampTokens.edgeDivider.setFill()
        NSRect(x: 10.5, y: footerLineY, width: w - 21, height: px).fill()

        WenampTokens.attributed(
            self.modeLabel,
            font: WenampTokens.monoFont(size: 5.0, weight: .semibold),
            color: WenampTokens.textSecondary,
            tracking: 0.35
        ).draw(in: NSRect(x: 10.5, y: footerLineY + 4.5, width: 95, height: 8))

        WenampTokens.attributed(
            self.timingText,
            font: WenampTokens.monoFont(size: 5.8, weight: .semibold),
            color: WenampTokens.signalPhosphor,
            alignment: .right
        ).draw(in: NSRect(x: w - 100, y: footerLineY + 4.0, width: 89.5, height: 8.5))
    }

    func numberOfRows(in _: NSTableView) -> Int {
        self.lines.count
    }

    func tableView(_: NSTableView, viewFor _: NSTableColumn?, row: Int) -> NSView? {
        guard self.lines.indices.contains(row) else { return nil }
        let item = self.lines[row]
        let cell = LyricLineRowView(frame: NSRect(x: 0, y: 0, width: 199, height: 21))
        cell.timestampText = item.timestampText
        cell.lyricText = item.text
        cell.isActiveLine = (row == self.activeIndex)
        return cell
    }
}

@MainActor
private final class LyricLineRowView: NSView {
    var timestampText: String?
    var lyricText: String = ""
    var isActiveLine: Bool = false

    override var isFlipped: Bool { true }

    override func draw(_: NSRect) {
        let b = self.bounds
        if self.isActiveLine {
            WenampTokens.surfaceControlWell.setFill()
            NSBezierPath(roundedRect: b.insetBy(dx: 0, dy: 1), xRadius: 1.0, yRadius: 1.0).fill()
        }

        let hasTimestamp = (self.timestampText != nil)
        if let ts = self.timestampText {
            WenampTokens.attributed(
                ts,
                font: WenampTokens.monoFont(size: 5.5, weight: .regular),
                color: self.isActiveLine ? WenampTokens.signalPhosphor : WenampTokens.textSecondary
            ).draw(in: NSRect(x: 4, y: 6.5, width: 24, height: 9))
        }

        let textX: CGFloat = hasTimestamp ? 30 : 6
        let textW = b.width - textX - 4
        let font = WenampTokens.uiFont(size: self.isActiveLine ? 8.3 : 7.3, weight: self.isActiveLine ? .semibold : .regular)
        let color = self.isActiveLine ? WenampTokens.signalPhosphor : WenampTokens.textSecondary
        WenampTokens.attributed(self.lyricText, font: font, color: color)
            .draw(in: NSRect(x: textX, y: self.isActiveLine ? 4.5 : 5.5, width: textW, height: 12))
    }
}
