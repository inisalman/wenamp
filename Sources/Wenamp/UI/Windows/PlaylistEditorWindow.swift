import AppKit
import Foundation
import UniformTypeIdentifiers
import WinampSkinEngine

/// Classic Playlist Editor window (`275×232` default, tiled resizable in `25×29` steps,
/// `275×14` Shade mode) with Empty Queue drop state, ADD/REM/SEL/MISC/LIST OPTS menus,
/// drag-and-drop track reordering, and mini transport bar matching `01-docked-classic-stack.png`
/// and `03-companion-and-states.png`.
@MainActor
final class PlaylistPanelController: NSObject {
    private let coordinator: WenampPlaybackCoordinator

    let fullContentView = PlaylistFullView(frame: NSRect(x: 0, y: 0, width: 275, height: 232))
    let shadeContentView = PlaylistShadeView(frame: NSRect(x: 0, y: 0, width: 275, height: 14))

    private(set) var isShaded = false
    private(set) var preferredExpandedHeight: CGFloat = WenampTokens.playlistDefaultHeight

    var onToggleShade: (() -> Void)?
    var onMinimizeRequested: (() -> Void)?
    var onCloseRequested: (() -> Void)?
    var onOpenMediaLibrarySearch: (() -> Void)?
    var onOpenJumpToFile: (() -> Void)?
    var onOpenFilePicker: (() -> Void)?
    var onPromptYouTubeURL: (() -> Void)?
    var onDragBegan: ((_ screenPoint: NSPoint) -> Void)?
    var onDragMoved: ((_ screenPoint: NSPoint) -> Void)?
    var onDragEnded: (() -> Void)?
    var onPreferredHeightChanged: (() -> Void)?

    var logicalHeight: CGFloat {
        self.isShaded ? WenampTokens.shadeHeight : self.preferredExpandedHeight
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

    func setDragHighlighted(_ hovering: Bool) {
        self.fullContentView.emptyStateView.isDragHighlighted = hovering
    }

    func setShaded(_ shaded: Bool) {
        guard self.isShaded != shaded else { return }
        self.isShaded = shaded
        self.fullContentView.isHidden = shaded
        self.shadeContentView.isHidden = !shaded
        self.refreshAll()
    }

    func applyTiledHeightDelta(_ deltaHeight: CGFloat) {
        let proposed = self.preferredExpandedHeight + deltaHeight
        let snapped = WenampTokens.playlistMinHeight + max(0, ((proposed - WenampTokens.playlistMinHeight) / WenampTokens.playlistResizeStepY).rounded()) * WenampTokens.playlistResizeStepY
        let clamped = min(522, max(WenampTokens.playlistMinHeight, snapped))
        guard abs(clamped - self.preferredExpandedHeight) > 0.5 else { return }
        self.preferredExpandedHeight = clamped
        self.onPreferredHeightChanged?()
    }

    func refreshQueue() {
        self.fullContentView.tracks = self.coordinator.tracks
        self.fullContentView.currentTrackIndex = self.coordinator.currentTrackIndex
        self.fullContentView.queueSourceSummary = self.coordinator.queueSourceSummary
        self.fullContentView.reloadQueueTable()
        self.refreshAll()
    }

    func refreshAll() {
        let c = self.coordinator
        self.fullContentView.currentTrackIndex = c.currentTrackIndex
        self.fullContentView.queueSourceSummary = c.queueSourceSummary
        let trackDur = WenampTrack.formatTime(c.duration)
        let totalDur = WenampTrack.formatTime(c.totalQueueDuration)
        self.fullContentView.timingText = "\(trackDur) / \(totalDur)"
        self.fullContentView.miniPlay.isLit = c.isPlaying
        self.fullContentView.miniPause.isLit = c.isPaused
        self.fullContentView.needsDisplay = true

        // Shade view
        let s = self.shadeContentView
        let idxPrefix = c.currentTrackIndex.map { String(format: "%02d ", $0 + 1) } ?? ""
        s.titleText = c.currentTrack.map { "\(idxPrefix)\($0.displayLine.uppercased())" } ?? "QUEUE EMPTY"
        s.durationText = totalDur
        s.countText = "\(c.tracks.count)"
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

        v.onPlayIndex = { [weak self] idx in self?.coordinator.playTrack(at: idx) }
        v.onMoveRow = { [weak self] from, to in self?.coordinator.moveTrack(from: from, to: to) }
        v.onRemoveSelected = { [weak self] rows in self?.coordinator.removeTracks(at: rows) }
        v.onCropSelected = { [weak self] rows in self?.coordinator.cropTracks(keeping: rows) }
        v.onStartRadioAt = { [weak self] idx in
            guard let self, self.coordinator.tracks.indices.contains(idx),
                  let song = self.coordinator.tracks[idx].song
            else { return }
            self.coordinator.startRadio(for: song)
        }
        v.onToggleLikeAt = { [weak self] idx in
            guard let self, self.coordinator.tracks.indices.contains(idx),
                  let song = self.coordinator.tracks[idx].song
            else { return }
            self.coordinator.toggleLike(song: song)
        }
        v.onResizeDelta = { [weak self] delta in
            self?.applyTiledHeightDelta(delta.height)
        }

        v.emptyStateView.onSearchYouTubeMusic = { [weak self] in self?.onOpenMediaLibrarySearch?() }
        v.emptyStateView.onBrowseFiles = { [weak self] in self?.onOpenFilePicker?() }

        v.addButton.actionHandler = { [weak self] in self?.presentAddMenu() }
        v.remButton.actionHandler = { [weak self] in self?.presentRemMenu() }
        v.selButton.actionHandler = { [weak self] in self?.presentSelMenu() }
        v.miscButton.actionHandler = { [weak self] in self?.presentMiscMenu() }
        v.listOptsButton.actionHandler = { [weak self] in self?.presentListOptsMenu() }

        v.miniPrev.actionHandler = { [weak self] in self?.coordinator.previous() }
        v.miniPlay.actionHandler = { [weak self] in
            let selected = self?.fullContentView.tableView.selectedRow
            self?.coordinator.play(preferring: (selected ?? -1) >= 0 ? selected : nil)
        }
        v.miniPause.actionHandler = { [weak self] in self?.coordinator.playPause() }
        v.miniStop.actionHandler = { [weak self] in self?.coordinator.stop() }
        v.miniNext.actionHandler = { [weak self] in self?.coordinator.next() }
    }

    private func wireShadeView() {
        let s = self.shadeContentView
        s.onToggleShade = { [weak self] in self?.onToggleShade?() }
        s.onClose = { [weak self] in self?.onCloseRequested?() }
        s.onDragBegan = { [weak self] pt in self?.onDragBegan?(pt) }
        s.onDragMoved = { [weak self] pt in self?.onDragMoved?(pt) }
        s.onDragEnded = { [weak self] in self?.onDragEnded?() }
    }

    // MARK: - Bottom Bar Menus (ADD, REM, SEL, MISC, LIST OPTS)

    private func presentAddMenu() {
        let menu = NSMenu(title: "ADD")
        menu.addItem(self.item("Add Local Files / Folders...", #selector(self.addLocalFilesAction)))
        menu.addItem(self.item("Add YouTube / YTMusic URL...", #selector(self.addURLAction)))
        menu.addItem(self.item("Browse Media Library...", #selector(self.openLibraryAction)))
        self.pop(menu, from: self.fullContentView.addButton)
    }

    private func presentRemMenu() {
        let menu = NSMenu(title: "REM")
        menu.addItem(self.item("Remove Selected", #selector(self.remSelectedAction)))
        menu.addItem(self.item("Crop Selected", #selector(self.cropSelectedAction)))
        menu.addItem(.separator())
        menu.addItem(self.item("Remove Duplicates", #selector(self.remDuplicatesAction)))
        menu.addItem(self.item("Clear Queue", #selector(self.remAllAction)))
        self.pop(menu, from: self.fullContentView.remButton)
    }

    private func presentSelMenu() {
        let menu = NSMenu(title: "SEL")
        menu.addItem(self.item("Select All", #selector(self.selectAllAction)))
        menu.addItem(self.item("Select None", #selector(self.selectNoneAction)))
        menu.addItem(self.item("Invert Selection", #selector(self.invertSelectionAction)))
        self.pop(menu, from: self.fullContentView.selButton)
    }

    private func presentMiscMenu() {
        let menu = NSMenu(title: "MISC")
        menu.addItem(self.item("Jump to File (J)", #selector(self.jumpAction)))
        menu.addItem(.separator())
        menu.addItem(self.item("Sort by Title", #selector(self.sortTitleAction)))
        menu.addItem(self.item("Sort by Artist", #selector(self.sortArtistAction)))
        menu.addItem(self.item("Sort by Duration", #selector(self.sortDurationAction)))
        menu.addItem(.separator())
        menu.addItem(self.item("Reverse List", #selector(self.reverseListAction)))
        menu.addItem(self.item("Randomize List", #selector(self.randomizeListAction)))
        self.pop(menu, from: self.fullContentView.miscButton)
    }

    private func presentListOptsMenu() {
        let menu = NSMenu(title: "LIST OPTS")
        menu.addItem(self.item("Load Playlist (.m3u / .pls / .cue)...", #selector(self.addLocalFilesAction)))
        menu.addItem(self.item("Save Queue as .m3u8...", #selector(self.saveM3UAction)))
        menu.addItem(.separator())
        menu.addItem(self.item("New Playlist (Clear)", #selector(self.remAllAction)))
        self.pop(menu, from: self.fullContentView.listOptsButton)
    }

    private func item(_ title: String, _ selector: Selector) -> NSMenuItem {
        let m = NSMenuItem(title: title, action: selector, keyEquivalent: "")
        m.target = self
        return m
    }

    private func pop(_ menu: NSMenu, from button: NSView) {
        menu.popUp(positioning: nil, at: NSPoint(x: 0, y: button.bounds.height + 2), in: button)
    }

    @objc private func addLocalFilesAction() { self.onOpenFilePicker?() }
    @objc private func addURLAction() { self.onPromptYouTubeURL?() }
    @objc private func openLibraryAction() { self.onOpenMediaLibrarySearch?() }
    @objc private func jumpAction() { self.onOpenJumpToFile?() }
    @objc private func remSelectedAction() { self.coordinator.removeTracks(at: self.fullContentView.tableView.selectedRowIndexes) }
    @objc private func cropSelectedAction() { self.coordinator.cropTracks(keeping: self.fullContentView.tableView.selectedRowIndexes) }
    @objc private func remDuplicatesAction() { self.coordinator.removeDuplicates() }
    @objc private func remAllAction() { self.coordinator.removeAllTracks() }
    @objc private func selectAllAction() { self.fullContentView.tableView.selectAll(nil) }
    @objc private func selectNoneAction() { self.fullContentView.tableView.deselectAll(nil) }
    @objc private func invertSelectionAction() {
        let tv = self.fullContentView.tableView
        let inverted = IndexSet((0 ..< tv.numberOfRows).filter { !tv.selectedRowIndexes.contains($0) })
        tv.selectRowIndexes(inverted, byExtendingSelection: false)
    }
    @objc private func sortTitleAction() { self.coordinator.sortByTitle() }
    @objc private func sortArtistAction() { self.coordinator.sortByArtist() }
    @objc private func sortDurationAction() { self.coordinator.sortByDuration() }
    @objc private func reverseListAction() { self.coordinator.reverseQueue() }
    @objc private func randomizeListAction() { self.coordinator.randomizeQueue() }

    @objc private func saveM3UAction() {
        let panel = NSSavePanel()
        panel.title = "Export Playlist (.m3u8)"
        panel.nameFieldStringValue = "WenampQueue.m3u8"
        panel.allowedContentTypes = [UTType(filenameExtension: "m3u8") ?? .plainText]
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            try self.coordinator.exportQueueAsM3U(to: url)
        } catch {
            NSAlert(error: error).runModal()
        }
    }
}

// MARK: - Playlist Full View (275×232+)

@MainActor
final class PlaylistFullView: NSView, NSTableViewDataSource, NSTableViewDelegate {
    private static let rowDragType = NSPasteboard.PasteboardType("com.inisalman.wenamp.playlistRowIndex")

    var tracks: [WenampTrack] = []
    var currentTrackIndex: Int? { didSet { self.tableView.reloadData() } }
    var queueSourceSummary: String = "EMPTY"
    var timingText: String = "00:00 / 00:00"

    var onPlayIndex: ((Int) -> Void)?
    var onMoveRow: ((_ from: Int, _ to: Int) -> Void)?
    var onRemoveSelected: ((IndexSet) -> Void)?
    var onCropSelected: ((IndexSet) -> Void)?
    var onStartRadioAt: ((Int) -> Void)?
    var onToggleLikeAt: ((Int) -> Void)?
    var onResizeDelta: ((NSSize) -> Void)?

    let titleBar = WenampTitleBarView(
        frame: NSRect(x: 0.5, y: 0.5, width: 274, height: 15),
        title: "PLAYLIST EDITOR",
        leftDecoration: .legend("ALT+E"),
        classicSpriteKind: .playlist
    )

    let scrollView = NSScrollView()
    let tableView = PlaylistTableView()
    let emptyStateView = EmptyQueueHardwareView(frame: .zero)

    let addButton = WenampHardwareButton(frame: .zero, style: .dropdownText("ADD", fontSize: 5.5), accessibilityLabel: "Add tracks")
    let remButton = WenampHardwareButton(frame: .zero, style: .dropdownText("REM", fontSize: 5.5), accessibilityLabel: "Remove tracks")
    let selButton = WenampHardwareButton(frame: .zero, style: .dropdownText("SEL", fontSize: 5.5), accessibilityLabel: "Select tracks")
    let miscButton = WenampHardwareButton(frame: .zero, style: .dropdownText("MISC", fontSize: 5.5), accessibilityLabel: "Miscellaneous queue actions")
    let listOptsButton = WenampHardwareButton(frame: .zero, style: .dropdownText("LIST OPTS", fontSize: 5.5), accessibilityLabel: "Playlist options")

    let miniPrev = WenampHardwareButton(frame: .zero, style: .icon(.prev, size: 5.0), accessibilityLabel: "Previous")
    let miniPlay = WenampHardwareButton(frame: .zero, style: .icon(.play, size: 5.0), accessibilityLabel: "Play")
    let miniPause = WenampHardwareButton(frame: .zero, style: .icon(.pause, size: 5.0), accessibilityLabel: "Pause")
    let miniStop = WenampHardwareButton(frame: .zero, style: .icon(.stop, size: 5.0), accessibilityLabel: "Stop")
    let miniNext = WenampHardwareButton(frame: .zero, style: .icon(.next, size: 5.0), accessibilityLabel: "Next")

    private var resizeStartScreen: NSPoint?

    override var isFlipped: Bool { true }

    override init(frame: NSRect) {
        super.init(frame: frame)

        let col = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("track"))
        col.resizingMask = .autoresizingMask
        self.tableView.addTableColumn(col)
        self.tableView.headerView = nil
        self.tableView.rowHeight = 14.5
        self.tableView.intercellSpacing = .zero
        self.tableView.backgroundColor = .clear
        self.tableView.selectionHighlightStyle = .none
        self.tableView.allowsMultipleSelection = true
        self.tableView.dataSource = self
        self.tableView.delegate = self
        self.tableView.target = self
        self.tableView.doubleAction = #selector(self.handleDoubleClick)
        self.tableView.registerForDraggedTypes([Self.rowDragType])
        self.tableView.onDeleteKey = { [weak self] in
            guard let self, !self.tableView.selectedRowIndexes.isEmpty else { return }
            self.onRemoveSelected?(self.tableView.selectedRowIndexes)
        }

        self.scrollView.documentView = self.tableView
        self.scrollView.drawsBackground = false
        self.scrollView.borderType = .noBorder
        self.scrollView.hasVerticalScroller = true
        self.scrollView.autohidesScrollers = true
        self.scrollView.scrollerStyle = .overlay

        // Context menu on right click
        let ctxMenu = NSMenu(title: "Track")
        ctxMenu.addItem(self.ctxItem("Play Track", #selector(self.ctxPlay)))
        ctxMenu.addItem(self.ctxItem("Start Radio", #selector(self.ctxRadio)))
        ctxMenu.addItem(self.ctxItem("Toggle Like", #selector(self.ctxLike)))
        ctxMenu.addItem(.separator())
        ctxMenu.addItem(self.ctxItem("Remove Selected", #selector(self.ctxRemove)))
        ctxMenu.addItem(self.ctxItem("Crop Selected", #selector(self.ctxCrop)))
        self.tableView.menu = ctxMenu

        for sub in [
            self.titleBar, self.scrollView, self.emptyStateView,
            self.addButton, self.remButton, self.selButton, self.miscButton, self.listOptsButton,
            self.miniPrev, self.miniPlay, self.miniPause, self.miniStop, self.miniNext,
        ] as [NSView] {
            self.addSubview(sub)
        }
        self.layoutControls()
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func layout() {
        super.layout()
        self.layoutControls()
    }

    private func layoutControls() {
        let w = self.bounds.width
        let h = self.bounds.height
        self.titleBar.frame = NSRect(x: 0.5, y: 0.5, width: w - 1, height: 15)

        let wellRect = NSRect(x: 6.5, y: 20, width: w - 13, height: max(40, h - 60.5))
        self.emptyStateView.frame = wellRect.insetBy(dx: 0.5, dy: 0.5)
        self.scrollView.frame = NSRect(
            x: wellRect.minX + 0.5,
            y: wellRect.minY + 14.5,
            width: wellRect.width - 1,
            height: max(14, wellRect.height - 26.5)
        )
        if let col = self.tableView.tableColumns.first {
            col.width = self.scrollView.frame.width
        }

        // Bottom button bar (ADD, REM, SEL, MISC, LIST OPTS)
        let btnY = h - 36.0
        let btnH: CGFloat = 12.5
        let scaleX = (w - 13.0) / 262.0
        self.addButton.frame = NSRect(x: 6.5, y: btnY, width: 46 * scaleX, height: btnH)
        self.remButton.frame = NSRect(x: 6.5 + 48 * scaleX, y: btnY, width: 45.5 * scaleX, height: btnH)
        self.selButton.frame = NSRect(x: 6.5 + 95.5 * scaleX, y: btnY, width: 43.5 * scaleX, height: btnH)
        self.miscButton.frame = NSRect(x: 6.5 + 141 * scaleX, y: btnY, width: 48.5 * scaleX, height: btnH)
        self.listOptsButton.frame = NSRect(x: 6.5 + 191.5 * scaleX, y: btnY, width: 70.5 * scaleX, height: btnH)

        // Totals & mini transport well
        let miniY = h - 18.0
        let miniButtons = [self.miniPrev, self.miniPlay, self.miniPause, self.miniStop, self.miniNext]
        for (i, btn) in miniButtons.enumerated() {
            btn.frame = NSRect(x: 10.5 + CGFloat(i) * 13.5, y: miniY, width: 11.5, height: 9.5)
        }
    }

    func reloadQueueTable() {
        let isEmpty = self.tracks.isEmpty
        self.emptyStateView.isHidden = !isEmpty
        self.scrollView.isHidden = isEmpty
        self.tableView.reloadData()
        self.needsDisplay = true
    }

    // Bottom-right tiled resize handle (last 10×10 pt corner)
    override func mouseDown(with event: NSEvent) {
        let pt = self.convert(event.locationInWindow, from: nil)
        let corner = NSRect(x: self.bounds.width - 10, y: self.bounds.height - 10, width: 10, height: 10)
        if corner.contains(pt) {
            self.resizeStartScreen = NSEvent.mouseLocation
            return
        }
        super.mouseDown(with: event)
    }

    override func mouseDragged(with event: NSEvent) {
        guard let start = self.resizeStartScreen else {
            super.mouseDragged(with: event)
            return
        }
        let now = NSEvent.mouseLocation
        let dx = now.x - start.x
        let dy = start.y - now.y // screen Y is bottom-up
        if abs(dx) >= WenampTokens.playlistResizeStepX || abs(dy) >= WenampTokens.playlistResizeStepY {
            self.resizeStartScreen = now
            self.onResizeDelta?(NSSize(width: dx, height: dy))
        }
    }

    override func mouseUp(with event: NSEvent) {
        self.resizeStartScreen = nil
        super.mouseUp(with: event)
    }

    override func draw(_: NSRect) {
        let b = self.bounds
        let style = WenampTokens.activePlaylistStyle
        let wellBG = WenampTokens.isClassicSpriteSkin ? style.normalBG : WenampTokens.surfaceLCD

        WenampChrome.drawChassisBackground(in: b, view: self)

        // Queue well
        let wellRect = NSRect(x: 6.5, y: 20, width: b.width - 13, height: max(40, b.height - 60.5))
        WenampChrome.drawRecessedBox(in: wellRect, view: self, fill: wellBG)

        let px = WenampChrome.hairlineWidth(in: self)

        if !self.tracks.isEmpty {
            // Column header row (# TRACK SOURCE TIME)
            let headerRect = NSRect(x: wellRect.minX + 0.5, y: wellRect.minY + 0.5, width: wellRect.width - 1, height: 14)
            WenampTokens.surfaceWorkbench.setFill()
            headerRect.fill()
            WenampTokens.edgeDivider.setFill()
            NSRect(x: headerRect.minX, y: headerRect.maxY - px, width: headerRect.width, height: px).fill()

            let hFont = WenampTokens.monoFont(size: 5.0, weight: .semibold)
            let hCol = WenampTokens.textSecondary
            WenampTokens.attributed("#", font: hFont, color: hCol).draw(in: NSRect(x: headerRect.minX + 4.5, y: headerRect.minY + 4, width: 14, height: 7))
            WenampTokens.attributed("TRACK", font: hFont, color: hCol, tracking: 0.35).draw(in: NSRect(x: headerRect.minX + 18.5, y: headerRect.minY + 4, width: 120, height: 7))
            WenampTokens.attributed("SOURCE", font: hFont, color: hCol, tracking: 0.35).draw(in: NSRect(x: headerRect.maxX - 58, y: headerRect.minY + 4, width: 30, height: 7))
            WenampTokens.attributed("TIME", font: hFont, color: hCol, tracking: 0.35, alignment: .right).draw(in: NSRect(x: headerRect.maxX - 28, y: headerRect.minY + 4, width: 24, height: 7))

            // Queue status footer inside well
            let statusY = wellRect.maxY - 11.5
            WenampTokens.edgeDivider.setFill()
            NSRect(x: wellRect.minX + 0.5, y: statusY, width: wellRect.width - 1, height: px).fill()
            let countLabel = self.tracks.count == 1 ? "1 TRACK" : "\(self.tracks.count) TRACKS"
            WenampTokens.attributed(countLabel, font: WenampTokens.monoFont(size: 5.0, weight: .semibold), color: WenampTokens.textSecondary, tracking: 0.35)
                .draw(in: NSRect(x: wellRect.minX + 5, y: statusY + 3, width: 100, height: 7))
            WenampTokens.attributed(self.queueSourceSummary, font: WenampTokens.monoFont(size: 5.0, weight: .semibold), color: WenampTokens.textSecondary, tracking: 0.35, alignment: .right)
                .draw(in: NSRect(x: wellRect.maxX - 115, y: statusY + 3, width: 110, height: 7))
        }

        // Totals & mini-transport recessed well
        let footerRect = NSRect(x: 6.5, y: b.height - 20.5, width: b.width - 13, height: 14)
        WenampChrome.drawRecessedBox(in: footerRect, view: self, fill: WenampTokens.surfaceControlWell)

        WenampTokens.attributed(
            "TRACK / QUEUE",
            font: WenampTokens.monoFont(size: 5.0, weight: .semibold),
            color: WenampTokens.textSecondary,
            tracking: 0.35,
            alignment: .right
        ).draw(in: NSRect(x: footerRect.maxX - 118, y: footerRect.minY + 4, width: 58, height: 7))

        WenampTokens.attributed(
            self.timingText,
            font: WenampTokens.monoFont(size: 6.2, weight: .semibold),
            color: WenampTokens.textPrimary,
            alignment: .right
        ).draw(in: NSRect(x: footerRect.maxX - 58, y: footerRect.minY + 3.2, width: 53, height: 8.5))

        // Corner resize diagonal ticks
        WenampTokens.edgeThumb.setFill()
        for i in 0 ..< 3 {
            let offset = CGFloat(i) * 2.0
            NSRect(x: b.maxX - 3.0 - offset, y: b.maxY - 2.0, width: 1.0, height: 1.0).fill()
            NSRect(x: b.maxX - 2.0, y: b.maxY - 3.0 - offset, width: 1.0, height: 1.0).fill()
        }
    }

    // MARK: - Table DataSource & Delegate

    func numberOfRows(in _: NSTableView) -> Int {
        self.tracks.count
    }

    func tableView(_: NSTableView, viewFor _: NSTableColumn?, row: Int) -> NSView? {
        guard self.tracks.indices.contains(row) else { return nil }
        let track = self.tracks[row]
        let cell = PlaylistTrackRowView(frame: NSRect(x: 0, y: 0, width: self.scrollView.bounds.width, height: 14.5))
        cell.indexNumber = row + 1
        cell.trackTitle = track.displayLine
        cell.sourceBadge = track.sourceBadge
        cell.durationText = WenampTrack.formatCompactTime(track.duration)
        cell.isPlayingTrack = (row == self.currentTrackIndex)
        cell.isRowSelected = self.tableView.selectedRowIndexes.contains(row)
        return cell
    }

    func tableViewSelectionDidChange(_: Notification) {
        self.tableView.reloadData()
    }

    func tableView(_: NSTableView, pasteboardWriterForRow row: Int) -> (any NSPasteboardWriting)? {
        let item = NSPasteboardItem()
        item.setString("\(row)", forType: Self.rowDragType)
        return item
    }

    func tableView(
        _: NSTableView,
        validateDrop info: any NSDraggingInfo,
        proposedRow _: Int,
        proposedDropOperation operation: NSTableView.DropOperation
    ) -> NSDragOperation {
        guard info.draggingPasteboard.string(forType: Self.rowDragType) != nil else { return [] }
        return operation == .above ? .move : []
    }

    func tableView(
        _: NSTableView,
        acceptDrop info: any NSDraggingInfo,
        row: Int,
        dropOperation _: NSTableView.DropOperation
    ) -> Bool {
        guard let str = info.draggingPasteboard.string(forType: Self.rowDragType),
              let from = Int(str)
        else { return false }
        self.onMoveRow?(from, row)
        return true
    }

    @objc private func handleDoubleClick() {
        let row = self.tableView.clickedRow
        guard self.tracks.indices.contains(row) else { return }
        self.onPlayIndex?(row)
    }

    private func ctxItem(_ title: String, _ sel: Selector) -> NSMenuItem {
        let m = NSMenuItem(title: title, action: sel, keyEquivalent: "")
        m.target = self
        return m
    }

    @objc private func ctxPlay() {
        let row = self.tableView.clickedRow >= 0 ? self.tableView.clickedRow : self.tableView.selectedRow
        if self.tracks.indices.contains(row) { self.onPlayIndex?(row) }
    }

    @objc private func ctxRadio() {
        let row = self.tableView.clickedRow >= 0 ? self.tableView.clickedRow : self.tableView.selectedRow
        if self.tracks.indices.contains(row) { self.onStartRadioAt?(row) }
    }

    @objc private func ctxLike() {
        let row = self.tableView.clickedRow >= 0 ? self.tableView.clickedRow : self.tableView.selectedRow
        if self.tracks.indices.contains(row) { self.onToggleLikeAt?(row) }
    }

    @objc private func ctxRemove() {
        let rows = self.tableView.selectedRowIndexes
        if !rows.isEmpty { self.onRemoveSelected?(rows) }
    }

    @objc private func ctxCrop() {
        let rows = self.tableView.selectedRowIndexes
        if !rows.isEmpty { self.onCropSelected?(rows) }
    }
}

@MainActor
final class PlaylistTableView: NSTableView {
    var onDeleteKey: (() -> Void)?

    override func keyDown(with event: NSEvent) {
        if event.keyCode == 51 || event.keyCode == 117 { // Backspace or Forward Delete
            self.onDeleteKey?()
            return
        }
        super.keyDown(with: event)
    }
}

@MainActor
final class PlaylistTrackRowView: NSView {
    var indexNumber: Int = 1
    var trackTitle: String = ""
    var sourceBadge: String = "YTM"
    var durationText: String = "0:00"
    var isPlayingTrack: Bool = false
    var isRowSelected: Bool = false

    override var isFlipped: Bool { true }

    override func draw(_: NSRect) {
        let b = self.bounds
        let style = WenampTokens.activePlaylistStyle
        let useSkinColors = WenampTokens.isClassicSpriteSkin

        if self.isRowSelected {
            (useSkinColors ? style.selectedBG : WenampTokens.surfaceSelected).setFill()
            b.fill()
        }

        let px = WenampChrome.hairlineWidth(in: self)
        WenampTokens.edgeDivider.withAlphaComponent(0.65).setFill()
        NSRect(x: b.minX, y: b.maxY - px, width: b.width, height: px).fill()

        let indexColor: NSColor = self.isRowSelected ? WenampTokens.textPrimary : WenampTokens.textSecondary
        let titleColor: NSColor
        if self.isPlayingTrack {
            titleColor = useSkinColors ? style.current : WenampTokens.signalPhosphor
        } else if self.isRowSelected {
            titleColor = WenampTokens.textPrimary
        } else {
            titleColor = useSkinColors ? style.normal : WenampTokens.textPrimary
        }
        let durColor: NSColor = self.isRowSelected ? WenampTokens.textPrimary : WenampTokens.textSecondary

        // Index column (01, 02...)
        WenampTokens.attributed(
            String(format: "%02d", self.indexNumber),
            font: WenampTokens.monoFont(size: 5.5, weight: .regular),
            color: indexColor
        ).draw(in: NSRect(x: 4.5, y: 3.5, width: 13, height: 8.5))

        // Track title
        let titleW = max(40, b.width - 78)
        WenampTokens.attributed(
            self.trackTitle,
            font: WenampTokens.uiFont(size: 7.0, weight: self.isPlayingTrack ? .semibold : .regular),
            color: titleColor
        ).draw(in: NSRect(x: 18.5, y: 2.5, width: titleW, height: 10.5))

        // Source tag pill (YTM, YT, FLAC, WAV, MP3)
        let tagRect = NSRect(x: b.width - 57, y: 3.0, width: 22, height: 8.5)
        WenampChrome.drawSourceBadge(self.sourceBadge, in: tagRect, view: self, isSelectedRow: self.isRowSelected)

        // Duration right-aligned tabular
        WenampTokens.attributed(
            self.durationText,
            font: WenampTokens.monoFont(size: 6.0, weight: .regular),
            color: durColor,
            alignment: .right
        ).draw(in: NSRect(x: b.width - 31, y: 3.0, width: 27, height: 9))
    }
}

// MARK: - Empty Queue State View (matching 03-companion-and-states.png)

@MainActor
final class EmptyQueueHardwareView: NSView {
    var onSearchYouTubeMusic: (() -> Void)?
    var onBrowseFiles: (() -> Void)?

    var isDragHighlighted: Bool = false {
        didSet {
            if self.isDragHighlighted != oldValue {
                self.needsDisplay = true
            }
        }
    }

    let searchButton = WenampHardwareButton(
        frame: .zero,
        style: .iconAndText(.search, "Search YouTube Music", fontSize: 6.5),
        accessibilityLabel: "Search YouTube Music"
    )

    let dropButton = WenampHardwareButton(
        frame: .zero,
        style: .text("Drop Audio / .cue / .wsz Files", fontSize: 5.8, tracking: 0.1),
        accessibilityLabel: "Select or drop local audio, CUE, or skin files"
    )

    override var isFlipped: Bool { true }

    override init(frame: NSRect) {
        super.init(frame: frame)
        self.dropButton.flatWellStyle = true
        self.searchButton.actionHandler = { [weak self] in self?.onSearchYouTubeMusic?() }
        self.dropButton.actionHandler = { [weak self] in self?.onBrowseFiles?() }
        self.addSubview(self.searchButton)
        self.addSubview(self.dropButton)
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func layout() {
        super.layout()
        let w = self.bounds.width
        let h = self.bounds.height
        let pad: CGFloat = 10
        let btnW = w - pad * 2
        self.dropButton.frame = NSRect(x: pad, y: h - 24, width: btnW, height: 15)
        self.searchButton.frame = NSRect(x: pad, y: h - 43, width: btnW, height: 16)
    }

    override func draw(_: NSRect) {
        let b = self.bounds
        let msgH = max(48, b.height - 54)
        let msgRect = NSRect(x: 10, y: 10, width: b.width - 20, height: msgH)
        WenampChrome.drawRecessedBox(in: msgRect, view: self, fill: WenampTokens.surfaceWorkbench)

        if self.isDragHighlighted {
            WenampChrome.drawFocusRing(around: msgRect)
        }

        let cy = msgRect.midY
        WenampIcon.playlist.draw(
            in: NSRect(x: msgRect.midX - 5, y: cy - 18, width: 10, height: 10),
            color: WenampTokens.textSecondary
        )
        WenampTokens.attributed(
            "Your queue is empty",
            font: WenampTokens.uiFont(size: 7.5, weight: .semibold),
            color: WenampTokens.textPrimary,
            alignment: .center
        ).draw(in: NSRect(x: msgRect.minX + 6, y: cy - 4, width: msgRect.width - 12, height: 11))

        WenampTokens.attributed(
            "Find a track or add files to start playback.",
            font: WenampTokens.uiFont(size: 6.0, weight: .regular),
            color: WenampTokens.textSecondary,
            alignment: .center
        ).draw(in: NSRect(x: msgRect.minX + 6, y: cy + 9, width: msgRect.width - 12, height: 10))
    }
}

// MARK: - Playlist Shade View (275×14)

@MainActor
final class PlaylistShadeView: NSView {
    var titleText: String = "QUEUE EMPTY"
    var durationText: String = "00:00"
    var countText: String = "0"
    var isWindowActive: Bool = true { didSet { self.needsDisplay = true } }

    var onToggleShade: (() -> Void)?
    var onClose: (() -> Void)?
    var onDragBegan: ((_ screenPoint: NSPoint) -> Void)?
    var onDragMoved: ((_ screenPoint: NSPoint) -> Void)?
    var onDragEnded: (() -> Void)?

    let expandButton = WenampHardwareButton(frame: .zero, style: .icon(.shade, size: 4.8), accessibilityLabel: "Expand Playlist")
    let closeButton = WenampHardwareButton(frame: .zero, style: .icon(.close, size: 4.8), accessibilityLabel: "Close Playlist")

    private var dragStart: NSPoint?

    override var isFlipped: Bool { true }

    override init(frame: NSRect) {
        super.init(frame: frame)
        self.expandButton.actionHandler = { [weak self] in self?.onToggleShade?() }
        self.closeButton.actionHandler = { [weak self] in self?.onClose?() }
        self.addSubview(self.expandButton)
        self.addSubview(self.closeButton)
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func layout() {
        super.layout()
        let w = self.bounds.width
        self.closeButton.frame = NSRect(x: w - 13, y: 2.75, width: 10, height: 8.5)
        self.expandButton.frame = NSRect(x: w - 24, y: 2.75, width: 10, height: 8.5)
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

        WenampTokens.attributed("QUEUE", font: WenampTokens.monoFont(size: 5.0, weight: .bold), color: WenampTokens.textPrimary)
            .draw(in: NSRect(x: 3.5, y: 4.0, width: 26, height: 7))

        let lcdW = max(80, b.width - 108)
        let lcd = NSRect(x: 33.5, y: 2.25, width: lcdW, height: 9.5)
        WenampChrome.drawLCDWell(in: lcd, view: self)

        WenampTokens.attributed(self.titleText, font: WenampTokens.monoFont(size: 5.5, weight: .semibold), color: WenampTokens.signalPhosphor)
            .draw(in: NSRect(x: lcd.minX + 3, y: 3.5, width: lcd.width - 34, height: 7.5))
        WenampTokens.attributed(self.durationText, font: WenampTokens.monoFont(size: 5.5, weight: .regular), color: WenampTokens.textSecondary, alignment: .right)
            .draw(in: NSRect(x: lcd.maxX - 30, y: 3.5, width: 27, height: 7.5))

        // Count pill
        let countRect = NSRect(x: lcd.maxX + 4, y: 2.5, width: 24, height: 9)
        WenampChrome.drawRaisedBox(in: countRect, view: self)
        WenampIcon.playlist.draw(in: NSRect(x: countRect.minX + 3, y: 4.5, width: 5, height: 5), color: WenampTokens.textSecondary)
        WenampTokens.attributed(self.countText, font: WenampTokens.monoFont(size: 5.5, weight: .semibold), color: WenampTokens.textPrimary, alignment: .right)
            .draw(in: NSRect(x: countRect.minX + 8, y: 3.5, width: 13, height: 7.5))
    }
}
