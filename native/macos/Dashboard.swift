import AppKit

// Presentation only: the dashboard shares the app's verified snapshots and has
// no service, file watcher, network connection or model calls of its own.
final class DashboardTasks {
    private(set) var current: [TaskSnapshot] = []
    private(set) var rows: [TaskSnapshot] = []
    private(set) var order: [String] = []
    var manualOrders: [String: [String]] = [:]
    private(set) var finishing: [String: (task: TaskSnapshot, until: Date, reached: Bool)] = [:]

    func update(_ incoming: [TaskSnapshot], sources: [String: SourceReadiness], presenting: Bool, now: Date = Date()) {
        var verified = incoming.filter { sources[$0.source]?.status == "ready" }
        // A refresh can end at a partial new record. Keep only previously
        // verified state, frozen, until reconciliation finishes. Initial load
        // has no such cache; withdrawal/absence of permission never uses it.
        for previous in current where ["loading", "error"].contains(sources[previous.source]?.status ?? "") {
            var frozen = previous
            frozen.progress = ProgressSnapshot(percent: previous.progress.percent, confidence: previous.progress.confidence, basis: previous.progress.basis, stale: true)
            verified.append(frozen)
        }
        if !presenting { finishing.removeAll() }
        if presenting {
            for next in verified where ["stopped", "completed", "failed"].contains(next.status) {
                guard let old = current.first(where: { $0.key == next.key }), old.roundIdentity == next.roundIdentity,
                      shouldDisplayTask(old.status), (next.status == "failed" || !old.progress.stale) else { continue }
                var ending = next
                let failed = next.status == "failed"
                ending.progress = failed ? old.progress : ProgressSnapshot(percent: 100, confidence: "reported", basis: "本轮已结束", stale: false)
                finishing[next.key] = (ending, now.addingTimeInterval(failed ? 5 : 6), failed)
            }
        }
        let allowed = Set(sources.filter { ["ready", "loading", "error"].contains($0.value.status) }.map(\.key))
        finishing = finishing.filter { key, value in
            guard allowed.contains(value.task.source), value.until > now else { return false }
            guard let next = verified.first(where: { $0.key == key }) else { return true }
            return next.roundIdentity == value.task.roundIdentity && next.status == value.task.status
        }
        current = verified
        rebuild(now: now)
    }

    func completionDisplayed(_ task: TaskSnapshot, now: Date = Date()) -> Bool {
        guard let value = finishing[task.key], !value.reached, value.task.roundIdentity == task.roundIdentity else { return false }
        finishing[task.key] = (value.task, now.addingTimeInterval(5), true)
        return true
    }

    func rebuild(now: Date = Date()) {
        finishing = finishing.filter { $0.value.until > now }
        var visible = current.filter { shouldDisplayTask($0.status) }
        visible.append(contentsOf: finishing.values.map(\.task))
        let known = Set(order)
        let added = visible.filter { !known.contains($0.key) }.sorted {
            if $0.startedAt != $1.startedAt { return ($0.startedAt ?? 0) < ($1.startedAt ?? 0) }
            return $0.key < $1.key
        }
        order.append(contentsOf: added.map(\.key))
        let active = Set(visible.map(\.key))
        if order.count > 1024 + active.count {
            let recent = Set(order.filter { !active.contains($0) }.suffix(1024))
            order.removeAll { !active.contains($0) && !recent.contains($0) }
        }
        let positions = Dictionary(uniqueKeysWithValues: order.enumerated().map { ($0.element, $0.offset) })
        let ranks = Dictionary(uniqueKeysWithValues: DesktopAgent.choices.enumerated().map { ($0.element.0, $0.offset) })
        let manual = manualOrders.mapValues { Dictionary($0.enumerated().map { ($0.element, $0.offset) }, uniquingKeysWith: { first, _ in first }) }
        rows = visible.sorted {
            if $0.source != $1.source { return ranks[$0.source, default: 9] < ranks[$1.source, default: 9] }
            let a = manual[$0.source]?[$0.key] ?? Int.max, b = manual[$1.source]?[$1.key] ?? Int.max
            return a == b ? positions[$0.key, default: 0] < positions[$1.key, default: 0] : a < b
        }
    }
}

final class DashboardTaskCell: NSTableCellView {
    let title = NSTextField(labelWithString: "")
    let context = NSTextField(labelWithString: "")
    let value = NSTextField(labelWithString: "")
    let waiting = NSView()
    let waitingLabel = NSTextField(labelWithString: "等待输入")
    let bar = AnimatedProgressView(frame: .zero)
    private var waitingWidth: NSLayoutConstraint!
    private var valueWidth: NSLayoutConstraint!
    private var identity: String?
    var task: TaskSnapshot?
    var onFull: ((TaskSnapshot) -> Void)?

    override init(frame: NSRect) {
        super.init(frame: frame)
        identifier = NSUserInterfaceItemIdentifier("dashboard-task")
        title.font = .systemFont(ofSize: 14, weight: .medium)
        title.lineBreakMode = .byTruncatingTail
        title.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        context.font = .systemFont(ofSize: 11); context.textColor = .secondaryLabelColor
        value.font = .monospacedDigitSystemFont(ofSize: 12, weight: .medium)
        value.alignment = .right
        waitingLabel.font = .systemFont(ofSize: 11, weight: .medium)
        waitingLabel.textColor = .white; waitingLabel.alignment = .center
        waiting.wantsLayer = true; waiting.layer?.backgroundColor = NSColor.systemBlue.cgColor
        waiting.layer?.cornerRadius = 6
        // Keep the text at its intrinsic height; a fixed-height NSTextField
        // centers horizontally but draws its text at the top of the badge.
        waitingLabel.translatesAutoresizingMaskIntoConstraints = false
        waiting.addSubview(waitingLabel)
        NSLayoutConstraint.activate([
            waitingLabel.centerXAnchor.constraint(equalTo: waiting.centerXAnchor),
            waitingLabel.centerYAnchor.constraint(equalTo: waiting.centerYAnchor)
        ])
        bar.dashboardStyle = true
        let separator = NSBox(); separator.boxType = .separator
        for view in [title, context, value, waiting, bar, separator] {
            view.translatesAutoresizingMaskIntoConstraints = false; addSubview(view)
        }
        waitingWidth = waiting.widthAnchor.constraint(equalToConstant: 72)
        valueWidth = value.widthAnchor.constraint(equalToConstant: 78)
        NSLayoutConstraint.activate([
            title.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 2),
            title.topAnchor.constraint(equalTo: topAnchor, constant: 15),
            title.trailingAnchor.constraint(lessThanOrEqualTo: value.leadingAnchor, constant: -18),
            value.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -2),
            valueWidth, value.centerYAnchor.constraint(equalTo: title.centerYAnchor),
            waiting.trailingAnchor.constraint(equalTo: value.trailingAnchor), waitingWidth,
            waiting.heightAnchor.constraint(equalToConstant: 22), waiting.centerYAnchor.constraint(equalTo: title.centerYAnchor),
            context.leadingAnchor.constraint(equalTo: title.leadingAnchor), context.topAnchor.constraint(equalTo: title.bottomAnchor, constant: 5),
            context.trailingAnchor.constraint(lessThanOrEqualTo: trailingAnchor),
            bar.leadingAnchor.constraint(equalTo: title.leadingAnchor), bar.trailingAnchor.constraint(equalTo: value.trailingAnchor),
            bar.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -15),
            separator.leadingAnchor.constraint(equalTo: leadingAnchor), separator.trailingAnchor.constraint(equalTo: trailingAnchor),
            separator.bottomAnchor.constraint(equalTo: bottomAnchor)
        ])
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func viewDidMoveToSuperview() { super.viewDidMoveToSuperview(); if superview == nil { suspend() } }
    override func viewDidMoveToWindow() { super.viewDidMoveToWindow(); if window == nil { suspend() } }

    func update(_ task: TaskSnapshot, animate: Bool) {
        self.task = task
        title.stringValue = task.title; title.toolTip = task.title
        let agent = DesktopAgent.choices.first { $0.0 == task.source }?.1 ?? task.source
        let state = L10n.status(task.status)
        waitingLabel.stringValue = L10n.t("等待输入")
        // Include the text cell's insets as well as visible padding; AppKit can
        // refine the intrinsic width after resolving the localized font.
        waitingWidth.constant = max(72, ceil(waitingLabel.intrinsicContentSize.width) + 20)
        valueWidth.constant = max(78, waitingWidth.constant)
        context.stringValue = "\(agent) · \(state)"
        waiting.isHidden = task.status != "waiting"; value.isHidden = !waiting.isHidden
        let changed = identity != task.roundIdentity
        if changed { identity = task.roundIdentity; bar.reset() }
        bar.onDisplay = { [weak self] percent in
            guard let self else { return }
            self.value.stringValue = (task.progress.confidence == "low" && percent > 0 && percent < 100 ? "≈" : "") + "\(percent)%"
            if self.bar.reachedCompletion { self.onFull?(task) }
        }
        if task.status == "waiting" || task.status == "failed" || task.progress.stale {
            bar.freeze(percent: changed ? task.progress.percent ?? 0 : nil)
        } else { bar.update(percent: task.progress.percent, running: task.status == "running") }
        bar.onDisplay?(bar.displayedPercent)
        bar.toolTip = L10n.estimateHint(percent: task.progress.percent, confidence: task.progress.confidence, stale: task.progress.stale, basis: task.progress.basis)
        if !animate { bar.suspendAnimation() }
    }
    func suspend() { bar.suspendAnimation() }
}

private final class DashboardSidebar: NSView {
    override func draw(_ dirtyRect: NSRect) {
        let dark = effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
        NSColor(white: dark ? 0.15 : 0.925, alpha: 1).setFill()
        bounds.intersection(dirtyRect).fill()
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        needsDisplay = true
    }
}

private final class SidebarButtonCell: NSButtonCell {
    override func drawInterior(withFrame cellFrame: NSRect, in controlView: NSView) {
        super.drawInterior(withFrame: cellFrame.insetBy(dx: 12, dy: 0), in: controlView)
    }
}

final class DashboardNavigationButton: NSButton {
    var restingOpacity: CGFloat = 0 { didSet { updateBackground() } }
    var selected = false { didSet { updateBackground() } }
    private(set) var hovered = false
    private var hoverArea: NSTrackingArea?
    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let hoverArea { removeTrackingArea(hoverArea) }
        let area = NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self)
        addTrackingArea(area); hoverArea = area
        if let window { hovered = bounds.contains(convert(window.mouseLocationOutsideOfEventStream, from: nil)) }
        updateBackground()
    }
    override func mouseEntered(with event: NSEvent) { hovered = true; updateBackground() }
    override func mouseExited(with event: NSEvent) { hovered = false; updateBackground() }
    override func viewDidChangeEffectiveAppearance() { super.viewDidChangeEffectiveAppearance(); updateBackground() }
    private func updateBackground() {
        wantsLayer = true; layer?.cornerRadius = 7
        layer?.backgroundColor = NSColor.labelColor.withAlphaComponent(selected ? 0.08 : hovered ? max(0.045, restingOpacity + 0.035) : restingOpacity).cgColor
    }
}

private final class DashboardDocumentView: NSView { override var isFlipped: Bool { true } }

final class DashboardScrollView: NSScrollView {
    override func tile() {
        super.tile()
        // contentInsets affect scrolling, not the overlay scroller's content
        // viewport. Reserve a real gutter without changing scrollbar behavior.
        var frame = contentView.frame
        frame.size.width = max(0, frame.width - 30)
        if contentView.frame != frame { contentView.frame = frame }
    }
}

enum DashboardPage: Int, CaseIterable {
    case tasks, agents, modes, settings, about
    var title: String { L10n.t(["全部任务", "选择工作Agent", "选择进度条Mode", "设置 Settings", "关于OnTheWay"][rawValue]) }
    var symbol: String { ["square.stack", "square.stack.3d.up", "paintpalette", "gearshape", "info.circle"][rawValue] }
}

final class DashboardWindowController: NSWindowController, NSWindowDelegate, NSTableViewDataSource, NSTableViewDelegate {
    enum Row {
        case header(String), task(TaskSnapshot), spacer
        var identity: String { switch self { case .header(let s): return "header:" + s; case .task(let t): return t.roundIdentity; case .spacer: return "spacer" } }
    }
    weak var coordinator: AppDelegate?
    let state = DashboardTasks(), table = NSTableView(), scroll = DashboardScrollView()
    let summary = NSTextField(labelWithString: "")
    let emptyTitle = NSTextField(labelWithString: ""), emptyDetail = NSTextField(labelWithString: ""), empty = NSStackView()
    let main = NSView(), taskPage = NSView(), detailPage = DashboardScrollView(), sourceTabs = NSStackView()
    private let pageTitle = NSTextField(labelWithString: "")
    private(set) var page = DashboardPage.tasks
    private(set) var navigation: [DashboardPage: DashboardNavigationButton] = [:]
    private(set) var switches: [String: NSSwitch] = [:]
    private(set) var items: [Row] = []
    private var observers: [NSObjectProtocol] = []
    private var completionTimer: Timer?
    private var isClosing = false, dragging = false
    private var taskScrollOrigin = NSPoint.zero
    private var tabTitles: [String] = []
    private var tabWidthConstraints: [NSLayoutConstraint] = []
    private static let dragType = NSPasteboard.PasteboardType("dev.ontheway.dashboard-task")
    var isPresenting: Bool { !isClosing && window?.isVisible == true && window?.isMiniaturized == false && window?.occlusionState.contains(.visible) == true }
    var presentsTasks: Bool { isPresenting && page == .tasks }
    var rowHeight: CGFloat { 90 + max(0, ProgressSkinCatalog.shared.current.laneHeight - 14) }

    init(owner: AppDelegate) {
        coordinator = owner
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1040, height: 700), styleMask: [.titled, .closable, .miniaturizable, .resizable], backing: .buffered, defer: false)
        super.init(window: window)
        window.title = "OnTheWay"; window.titleVisibility = .hidden; window.titlebarAppearsTransparent = true
        window.backgroundColor = .textBackgroundColor
        window.minSize = NSSize(width: 800, height: 480); window.isReleasedWhenClosed = false; window.delegate = self
        window.setFrameAutosaveName("OnTheWay.dashboard"); window.center()
        build()
        observers.append(NotificationCenter.default.addObserver(forName: NSView.boundsDidChangeNotification, object: scroll.contentView, queue: .main) { [weak self] _ in self?.updateVisibleCells() })
        observers.append(NotificationCenter.default.addObserver(forName: .progressSkinChanged, object: ProgressSkinCatalog.shared, queue: .main) { [weak self] _ in
            guard let self else { return }
            self.table.noteHeightOfRows(withIndexesChanged: IndexSet(integersIn: 0..<self.items.count))
            self.updateVisibleCells(); self.synchronizeNavigation()
        })
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }
    deinit { completionTimer?.invalidate(); for observer in observers { NotificationCenter.default.removeObserver(observer) } }
    private func build() {
        guard let content = window?.contentView else { return }
        let sidebar = DashboardSidebar()
        for view in [sidebar, main] { view.translatesAutoresizingMaskIntoConstraints = false; content.addSubview(view) }
        NSLayoutConstraint.activate([
            sidebar.leadingAnchor.constraint(equalTo: content.leadingAnchor), sidebar.topAnchor.constraint(equalTo: content.topAnchor), sidebar.bottomAnchor.constraint(equalTo: content.bottomAnchor), sidebar.widthAnchor.constraint(equalToConstant: 238),
            main.leadingAnchor.constraint(equalTo: sidebar.trailingAnchor), main.trailingAnchor.constraint(equalTo: content.trailingAnchor), main.topAnchor.constraint(equalTo: content.topAnchor), main.bottomAnchor.constraint(equalTo: content.bottomAnchor)])
        let titleDivider = NSBox()
        let sidebarDivider = NSBox()
        for divider in [titleDivider, sidebarDivider] {
            divider.boxType = .separator
            divider.translatesAutoresizingMaskIntoConstraints = false
            content.addSubview(divider)
        }
        NSLayoutConstraint.activate([
            titleDivider.topAnchor.constraint(equalTo: content.topAnchor),
            titleDivider.leadingAnchor.constraint(equalTo: content.leadingAnchor),
            titleDivider.trailingAnchor.constraint(equalTo: content.trailingAnchor),
            titleDivider.heightAnchor.constraint(equalToConstant: 1),
            sidebarDivider.topAnchor.constraint(equalTo: titleDivider.bottomAnchor),
            sidebarDivider.bottomAnchor.constraint(equalTo: content.bottomAnchor),
            sidebarDivider.trailingAnchor.constraint(equalTo: sidebar.trailingAnchor),
            sidebarDivider.widthAnchor.constraint(equalToConstant: 1)
        ])
        let brand = NSTextField(labelWithString: "OnTheWay"); brand.font = .systemFont(ofSize: 18, weight: .semibold)
        let icon = NSImageView(); icon.image = BrandLogo.sidebarImage(); icon.widthAnchor.constraint(equalToConstant: 28).isActive = true; icon.heightAnchor.constraint(equalToConstant: 28).isActive = true
        let brandRow = NSStackView(views: [icon, brand]); brandRow.spacing = 8
        let nav = NSStackView(); nav.orientation = .vertical; nav.alignment = .leading; nav.spacing = 7
        for page in DashboardPage.allCases {
            let button = DashboardNavigationButton(frame: .zero)
            button.cell = SidebarButtonCell(textCell: page.title)
            button.setButtonType(.momentaryPushIn)
            button.target = self; button.action = #selector(navigate(_:))
            button.tag = page.rawValue; button.isBordered = false; button.alignment = .left; button.font = .systemFont(ofSize: 12)
            button.image = NSImage(systemSymbolName: page.symbol, accessibilityDescription: nil); button.imagePosition = .imageLeading; button.imageScaling = .scaleProportionallyDown
            button.heightAnchor.constraint(equalToConstant: 36).isActive = true; button.widthAnchor.constraint(equalToConstant: 210).isActive = true
            button.wantsLayer = true; button.layer?.cornerRadius = 7
            navigation[page] = button; nav.addArrangedSubview(button)
        }
        let divider = NSBox(); divider.boxType = .separator
        divider.identifier = NSUserInterfaceItemIdentifier("sidebar-divider")
        let footer = NSTextField(labelWithString: "@0xJayceChen"); footer.font = .systemFont(ofSize: 11); footer.textColor = .tertiaryLabelColor
        for view in [brandRow, divider, nav, footer] { view.translatesAutoresizingMaskIntoConstraints = false; sidebar.addSubview(view) }
        NSLayoutConstraint.activate([brandRow.leadingAnchor.constraint(equalTo: sidebar.leadingAnchor, constant: 19), brandRow.topAnchor.constraint(equalTo: sidebar.topAnchor, constant: 18), nav.leadingAnchor.constraint(equalTo: sidebar.leadingAnchor, constant: 14), divider.leadingAnchor.constraint(equalTo: nav.leadingAnchor), divider.trailingAnchor.constraint(equalTo: nav.trailingAnchor), divider.topAnchor.constraint(equalTo: brandRow.bottomAnchor, constant: 22), divider.heightAnchor.constraint(equalToConstant: 1), nav.topAnchor.constraint(equalTo: divider.bottomAnchor, constant: 14), footer.leadingAnchor.constraint(equalTo: sidebar.leadingAnchor, constant: 22), footer.bottomAnchor.constraint(equalTo: sidebar.bottomAnchor, constant: -18)])
        pageTitle.font = .systemFont(ofSize: 26, weight: .semibold); pageTitle.translatesAutoresizingMaskIntoConstraints = false; main.addSubview(pageTitle)
        NSLayoutConstraint.activate([pageTitle.leadingAnchor.constraint(equalTo: main.leadingAnchor, constant: 36), pageTitle.topAnchor.constraint(equalTo: main.topAnchor, constant: 32)])
        for view in [taskPage, detailPage] {
            view.translatesAutoresizingMaskIntoConstraints = false; main.addSubview(view)
            NSLayoutConstraint.activate([view.leadingAnchor.constraint(equalTo: main.leadingAnchor, constant: 36), view.trailingAnchor.constraint(equalTo: main.trailingAnchor, constant: -8), view.topAnchor.constraint(equalTo: pageTitle.bottomAnchor, constant: 18), view.bottomAnchor.constraint(equalTo: main.bottomAnchor, constant: -20)])
        }
        detailPage.drawsBackground = false; detailPage.hasVerticalScroller = true; detailPage.autohidesScrollers = true
        summary.font = .systemFont(ofSize: 12); summary.textColor = .secondaryLabelColor
        sourceTabs.spacing = 0; sourceTabs.alignment = .centerY; sourceTabs.distribution = .fill
        let column = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("tasks")); column.resizingMask = .autoresizingMask
        table.addTableColumn(column); table.headerView = nil; table.rowHeight = rowHeight; table.intercellSpacing = .zero; table.backgroundColor = .clear
        table.selectionHighlightStyle = .none; table.allowsEmptySelection = true; table.allowsMultipleSelection = false
        table.dataSource = self; table.delegate = self; table.columnAutoresizingStyle = .lastColumnOnlyAutoresizingStyle
        table.registerForDraggedTypes([Self.dragType]); table.setDraggingSourceOperationMask(.move, forLocal: true); table.draggingDestinationFeedbackStyle = .gap
        scroll.documentView = table; scroll.hasVerticalScroller = true; scroll.autohidesScrollers = true; scroll.drawsBackground = false; scroll.contentView.postsBoundsChangedNotifications = true
        scroll.automaticallyAdjustsContentInsets = false
        empty.orientation = .vertical; empty.alignment = .centerX; empty.spacing = 9
        emptyTitle.font = .systemFont(ofSize: 16, weight: .medium); emptyDetail.font = .systemFont(ofSize: 12); emptyDetail.textColor = .secondaryLabelColor
        empty.addArrangedSubview(emptyTitle); empty.addArrangedSubview(emptyDetail)
        for view in [summary, sourceTabs, scroll, empty] { view.translatesAutoresizingMaskIntoConstraints = false; taskPage.addSubview(view) }
        NSLayoutConstraint.activate([summary.leadingAnchor.constraint(equalTo: taskPage.leadingAnchor), summary.topAnchor.constraint(equalTo: taskPage.topAnchor), sourceTabs.leadingAnchor.constraint(equalTo: taskPage.leadingAnchor), sourceTabs.topAnchor.constraint(equalTo: summary.bottomAnchor, constant: 18), sourceTabs.trailingAnchor.constraint(equalTo: taskPage.trailingAnchor, constant: -30), sourceTabs.heightAnchor.constraint(equalToConstant: 32), scroll.leadingAnchor.constraint(equalTo: taskPage.leadingAnchor), scroll.trailingAnchor.constraint(equalTo: taskPage.trailingAnchor), scroll.topAnchor.constraint(equalTo: sourceTabs.bottomAnchor, constant: 14), scroll.bottomAnchor.constraint(equalTo: taskPage.bottomAnchor), empty.centerXAnchor.constraint(equalTo: sourceTabs.centerXAnchor), empty.centerYAnchor.constraint(equalTo: scroll.centerYAnchor)])
        selectPage(.tasks)
    }
    @objc private func navigate(_ sender: NSButton) { if let value = DashboardPage(rawValue: sender.tag) { selectPage(value) } }
    func selectPage(_ value: DashboardPage) {
        let returningToTasks = value == .tasks && page != .tasks
        if page == .tasks { taskScrollOrigin = scroll.contentView.bounds.origin }
        page = value; pageTitle.stringValue = value.title; pageTitle.isHidden = false
        taskPage.isHidden = value != .tasks; detailPage.isHidden = value == .tasks
        for (key, button) in navigation { button.selected = key == value }
        buildDetails(); updateFromOwner()
        if returningToTasks {
            window?.contentView?.layoutSubtreeIfNeeded()
            scroll.contentView.scroll(to: taskScrollOrigin); scroll.reflectScrolledClipView(scroll.contentView)
        }
        updateVisibleCells()
        if !presentsTasks { completionTimer?.invalidate(); completionTimer = nil }
    }
    func languageDidChange() {
        for (key, button) in navigation { button.title = key.title }
        selectPage(page); table.reloadData(); render()
    }
    private func buildDetails() {
        switches.removeAll()
        let content = DashboardDocumentView(), stack = NSStackView(); stack.orientation = .vertical; stack.alignment = .leading; stack.spacing = 14
        detailPage.documentView = content; content.translatesAutoresizingMaskIntoConstraints = false
        stack.translatesAutoresizingMaskIntoConstraints = false; content.addSubview(stack)
        NSLayoutConstraint.activate([content.widthAnchor.constraint(equalTo: detailPage.contentView.widthAnchor), stack.leadingAnchor.constraint(equalTo: content.leadingAnchor), stack.trailingAnchor.constraint(equalTo: content.trailingAnchor), stack.topAnchor.constraint(equalTo: content.topAnchor, constant: 4), stack.bottomAnchor.constraint(equalTo: content.bottomAnchor, constant: -24)])
        @discardableResult func text(_ chinese: String, _ english: String, heading: Bool = false, secondary: Bool = false) -> NSTextField {
            let label = NSTextField(wrappingLabelWithString: L10n.t(chinese, english))
            label.font = .systemFont(ofSize: page == .about ? (heading ? 18 : 13) : (heading ? 14 : 12), weight: heading ? .semibold : .regular)
            label.textColor = !secondary && (heading || page == .about) ? .labelColor : .secondaryLabelColor
            if page == .about {
                let paragraph = NSMutableParagraphStyle(); paragraph.lineSpacing = 4
                label.attributedStringValue = NSAttributedString(string: label.stringValue, attributes: [.font: label.font!, .foregroundColor: label.textColor!, .paragraphStyle: paragraph])
                label.isSelectable = true
            }
            stack.addArrangedSubview(label); label.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true
            return label
        }
        func toggle(_ title: String, id: String) {
            let row = NSView(), label = NSTextField(labelWithString: title), control = NSSwitch()
            control.identifier = NSUserInterfaceItemIdentifier(id); control.target = self; control.action = #selector(toggleSetting(_:)); control.setAccessibilityLabel(title)
            switches[id] = control; label.font = .systemFont(ofSize: 13)
            for view in [label, control] { view.translatesAutoresizingMaskIntoConstraints = false; row.addSubview(view) }
            stack.addArrangedSubview(row); row.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true
            NSLayoutConstraint.activate([row.heightAnchor.constraint(equalToConstant: 42), label.leadingAnchor.constraint(equalTo: row.leadingAnchor, constant: 12), label.centerYAnchor.constraint(equalTo: row.centerYAnchor), label.trailingAnchor.constraint(lessThanOrEqualTo: control.leadingAnchor, constant: -16), control.trailingAnchor.constraint(equalTo: row.trailingAnchor, constant: -12), control.centerYAnchor.constraint(equalTo: row.centerYAnchor)])
            row.wantsLayer = true; row.layer?.cornerRadius = 8; row.layer?.backgroundColor = NSColor.labelColor.withAlphaComponent(0.035).cgColor
        }
        func sectionRule() {
            let rule = NSBox(); rule.boxType = .separator; rule.identifier = NSUserInterfaceItemIdentifier("settings-divider")
            stack.addArrangedSubview(rule); rule.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true
            rule.heightAnchor.constraint(equalToConstant: 1).isActive = true
        }
        switch page {
        case .agents:
            text("为所选Agent显示独立浮窗，可同时开启多个。", "Show a separate floating window for each selected Agent. Multiple Agents can be enabled.")
            for (source, name) in DesktopAgent.choices { toggle(name, id: "agent:" + source) }
        case .modes:
            let intro = NSTextField(wrappingLabelWithString: L10n.t("选择一种进度条外观，应用于全部任务和浮窗。", "Choose one progress appearance for all tasks and floating windows."))
            intro.font = .systemFont(ofSize: 12); intro.textColor = .secondaryLabelColor
            intro.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
            intro.setContentHuggingPriority(.defaultLow, for: .horizontal)
            let reload = NSButton(title: L10n.t("刷新Mode列表"), target: coordinator, action: #selector(AppDelegate.reloadSkins))
            reload.identifier = NSUserInterfaceItemIdentifier("reload-modes"); reload.isBordered = false; reload.font = intro.font
            reload.image = NSImage(systemSymbolName: "arrow.clockwise", accessibilityDescription: nil); reload.imagePosition = .imageTrailing; reload.imageScaling = .scaleProportionallyDown
            reload.setContentCompressionResistancePriority(.required, for: .horizontal)
            reload.setContentHuggingPriority(.required, for: .horizontal)
            reload.toolTip = L10n.t("重新读取本地皮肤配置，更新新增或修改的皮肤，无需重启应用。")
            let introRow = NSStackView(views: [intro, reload]); introRow.alignment = .firstBaseline; introRow.distribution = .fill; introRow.spacing = 16
            stack.addArrangedSubview(introRow); introRow.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true
            for mode in ProgressSkinCatalog.shared.skins { toggle(L10n.modeName(id: mode.id, name: mode.name), id: "mode:" + mode.id) }
            let folder = DashboardNavigationButton(title: L10n.t("打开自定义Mode文件夹") + " ↗", target: coordinator, action: #selector(AppDelegate.openSkinFolder))
            folder.identifier = NSUserInterfaceItemIdentifier("custom-modes-folder"); folder.isBordered = false; folder.font = .systemFont(ofSize: 13)
            folder.attributedTitle = NSAttributedString(string: folder.title, attributes: [.font: NSFont.systemFont(ofSize: 13), .foregroundColor: NSColor.labelColor])
            folder.restingOpacity = 0.035
            stack.addArrangedSubview(folder); folder.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true; folder.heightAnchor.constraint(equalToConstant: 42).isActive = true
        case .settings:
            sectionRule()
            text("本机任务共享与授权", "Local task sharing", heading: true)
            text("允许在本机读取所选Agent的任务名称、计划、状态和工具活动以估算进度。数据不上传，不保存对话正文，不代为批准操作；关闭即可撤回。", "Allow local access to task names, plans, status and tool activity to estimate progress. Nothing is uploaded; conversation text is not stored and actions are never approved for you. Turn off to withdraw access.")
            for (source, name) in DesktopAgent.choices { toggle(name, id: "sharing:" + source) }
            sectionRule()
            text("伴随工作Agent自启动", "Launch with work Agent", heading: true)
            if let issue = coordinator?.autoLaunchIssue { text(issue, issue) }
            else if AgentAutoLaunch.needsApproval { text("请在系统登录项中允许 OnTheWay，伴随启动才能生效。", "Allow OnTheWay in system Login Items to enable automatic launch.") }
            for (source, name) in DesktopAgent.choices { toggle(name, id: "launch:" + source) }
            sectionRule()
            text("浮窗显示", "Floating windows", heading: true)
            toggle(L10n.t("浮窗显示/隐藏", "Show/hide floating windows"), id: "display:all")
            sectionRule()
            text("语言设置 (Language Settings)", "Language Settings", heading: true)
            let language = NSPopUpButton(); language.addItems(withTitles: ["简体中文", "English"]); language.selectItem(at: L10n.isEnglish ? 1 : 0); language.target = self; language.action = #selector(changeLanguage(_:)); language.setAccessibilityLabel(L10n.t("语言设置")); stack.addArrangedSubview(language)
        case .about:
            let tagline = text("让等待有迹可循", "See progress while you wait.", secondary: true)
            tagline.identifier = NSUserInterfaceItemIdentifier("about-tagline")
            text("为 macOS 上 Codex、Claude 和 DeepSeek Harness 的任务处理实现进度可视化。无论对话任务持续几分钟、数小时甚至几天，用户都能随时直观地了解Agent的任务推进状态。", "Visualize task progress for Codex, Claude and DeepSeek Harness on macOS. Whether a conversation task lasts minutes, hours or even days, you can see at a glance how your Agent is progressing.")
            text("支持多 Agent、多任务并行展示，自定义排序与进度条 Mode。授权后读取本机任务记录，授权可随时撤回。进度百分比为估算值，随可用信息更新。", "View tasks across multiple Agents, customize their order and choose a progress Mode. Local task records are read with your permission, which you can withdraw at any time. Progress percentages are estimates that update as information becomes available.")
            sectionRule()
            text("隐私安全与资源开销", "Privacy and resource use", heading: true).identifier = NSUserInterfaceItemIdentifier("about-privacy-heading")
            text("本机处理，不保存对话正文、不上传任务数据、不额外调用模型或消耗 Token。且工具采用轻量动画与按需更新逻辑，实际资源占用极低。", "Everything is processed locally. No conversation text is stored, no task data is uploaded, and no extra model calls or tokens are used. Lightweight animations and on-demand updates keep resource usage extremely low.")
            let policy = NSButton(title: L10n.t("阅读隐私政策", "Read the privacy policy"), target: self, action: #selector(openPrivacyPolicy))
            policy.identifier = NSUserInterfaceItemIdentifier("about-privacy-policy")
            stack.addArrangedSubview(policy)
            sectionRule()
            text("独立开发", "Independently developed", heading: true).identifier = NSUserInterfaceItemIdentifier("about-developer-heading")
            let credit = text("由 @0xJayceChen 设计与开发。", "Designed and developed by @0xJayceChen.")
            let creditText = NSMutableAttributedString(attributedString: credit.attributedStringValue)
            creditText.addAttribute(.font, value: NSFont.systemFont(ofSize: 13, weight: .semibold), range: (credit.stringValue as NSString).range(of: "@0xJayceChen"))
            credit.attributedStringValue = creditText
            text("欢迎反馈问题或提出建议。", "Questions, issues and suggestions are welcome.")
            let contact = text("Contact Me — 0xjaycechen@gmail.com", "Contact Me — 0xjaycechen@gmail.com")
            contact.identifier = NSUserInterfaceItemIdentifier("about-contact")
        case .tasks: break
        }
        synchronizeNavigation()
        content.layoutSubtreeIfNeeded(); detailPage.contentView.scroll(to: .zero)
    }
    @objc private func openPrivacyPolicy() {
        let file = L10n.isEnglish ? "privacy.en.md" : "privacy.md"
        if let url = URL(string: "https://github.com/JayceChenn/OnTheWay/blob/main/docs/" + file) {
            NSWorkspace.shared.open(url)
        }
    }
    func modesDidReload() { if page == .modes { buildDetails() } }
    func synchronizeNavigation() {
        guard let owner = coordinator, !switches.isEmpty else { return }
        let sharing = owner.authorizedSources, launching = owner.readAutoLaunchSources().intersection(owner.authorizedSources)
        for (id, control) in switches {
            let parts = id.split(separator: ":", maxSplits: 1).map(String.init); guard parts.count == 2 else { continue }
            let on: Bool
            switch parts[0] { case "display": on = owner.floatingWindowsEnabled; case "agent": on = owner.enabledSources.contains(parts[1]); case "sharing": on = sharing.contains(parts[1]); case "launch": on = launching.contains(parts[1]); default: on = ProgressSkinCatalog.shared.current.id == parts[1] }
            control.state = on ? .on : .off
            if parts[0] == "agent" || parts[0] == "launch" { control.isEnabled = sharing.contains(parts[1]) }
        }
    }
    @objc func toggleSetting(_ sender: NSSwitch) {
        guard let id = sender.identifier?.rawValue, let owner = coordinator else { return }
        let parts = id.split(separator: ":", maxSplits: 1).map(String.init); guard parts.count == 2 else { return }
        switch parts[0] {
        case "display": owner.setFloatingWindowsEnabled(sender.state == .on)
        case "agent": owner.setAgentEnabled(parts[1], enabled: sender.state == .on)
        case "mode": let item = NSMenuItem(); item.representedObject = parts[1]; owner.chooseSkin(item)
        case "launch": let item = NSMenuItem(); item.representedObject = parts[1]; owner.toggleAutoLaunch(item)
        case "sharing":
            var selected = Set(owner.sharingConsent()?.sources ?? [])
            if sender.state == .on { selected.insert(parts[1]) } else { selected.remove(parts[1]) }
            if !owner.saveSharingSources(selected.sorted()) { let alert = BrandLogo.alert(); alert.messageText = L10n.t("无法保存共享设置，请检查本地目录权限"); alert.beginSheetModal(for: window!) }
        default: break
        }
        synchronizeNavigation()
    }
    @objc private func changeLanguage(_ sender: NSPopUpButton) { L10n.setLanguage(sender.indexOfSelectedItem == 1 ? "en" : "zh-Hans") }
    func present() {
        isClosing = false; updateFromOwner(); showWindow(nil); window?.makeKeyAndOrderFront(nil); NSApp.activate(ignoringOtherApps: true); render(); coordinator?.presentationDidChange()
    }
    func updateFromOwner() {
        guard let owner = coordinator else { return }
        state.manualOrders = Dictionary(uniqueKeysWithValues: DesktopAgent.choices.map { ($0.0, owner.taskOrder(for: $0.0)) })
        state.update(owner.latestTasks, sources: owner.latestSources, presenting: presentsTasks)
        if presentsTasks { render() }
    }
    func render() {
        guard let owner = coordinator, page == .tasks, !dragging else { return }
        state.rebuild()
        var next: [Row] = []
        // Include every source with verified tasks, even if its floating window is off.
        let shown = DesktopAgent.choices.filter { pair in state.rows.contains { $0.source == pair.0 } }
        for (source, _) in shown { next.append(.header(source)); next += state.rows.filter { $0.source == source }.map(Row.task) }
        next.append(.spacer)
        let changed = items.map(\.identity) != next.map(\.identity)
        let hadTasks = items.contains { if case .task = $0 { return true }; return false }
        let top = items.indices.first { table.rect(ofRow: $0).maxY > scroll.contentView.bounds.minY }
        let anchor = top.map { (items[$0].identity, scroll.contentView.bounds.minY - table.rect(ofRow: $0).minY) }
        items = next
        if changed {
            table.reloadData()
            let row = hadTasks ? anchor.flatMap { old in items.firstIndex { $0.identity == old.0 } } : nil
            let y = row.map { table.rect(ofRow: $0).minY + (anchor?.1 ?? 0) } ?? 0
            scroll.contentView.scroll(to: NSPoint(x: 0, y: max(0, y))); scroll.reflectScrolledClipView(scroll.contentView)
        }
        let titles = DesktopAgent.choices.map { source, name in "\(name) · \(L10n.tasks(state.rows.filter { $0.source == source }.count))" }
        if titles != tabTitles {
            tabTitles = titles
            NSLayoutConstraint.deactivate(tabWidthConstraints); tabWidthConstraints.removeAll()
            for view in sourceTabs.arrangedSubviews { sourceTabs.removeArrangedSubview(view); view.removeFromSuperview() }
            var buttons: [NSButton] = []
            for (index, pair) in DesktopAgent.choices.enumerated() {
                if index > 0 {
                    let divider = NSBox(); divider.boxType = .separator
                    divider.widthAnchor.constraint(equalToConstant: 1).isActive = true; divider.heightAnchor.constraint(equalToConstant: 16).isActive = true
                    sourceTabs.addArrangedSubview(divider)
                }
                let button = DashboardNavigationButton(title: titles[index], target: self, action: #selector(jumpToAgent(_:)))
                button.identifier = NSUserInterfaceItemIdentifier(pair.0); button.isBordered = false; button.font = .systemFont(ofSize: 11)
                button.setContentHuggingPriority(.defaultLow, for: .horizontal); button.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
                button.heightAnchor.constraint(equalToConstant: 32).isActive = true
                sourceTabs.addArrangedSubview(button); buttons.append(button)
            }
            if let first = buttons.first {
                let base = CGFloat(max(1, first.title.count))
                for button in buttons.dropFirst() { tabWidthConstraints.append(button.widthAnchor.constraint(equalTo: first.widthAnchor, multiplier: CGFloat(button.title.count) / base)) }
                NSLayoutConstraint.activate(tabWidthConstraints)
            }
        }

        let count = state.rows.filter { $0.status == "waiting" }.count
        summary.stringValue = L10n.tasks(state.rows.count) + (count > 0 ? L10n.t(" · \(count) 项等待输入", " · \(count) awaiting input") : "")
        empty.isHidden = !state.rows.isEmpty
        let statuses = owner.latestSources.values.map(\.status)
        let labels: (String, String)
        if statuses.isEmpty || statuses.contains("loading") { labels = ("正在读取任务…", "核对完成后显示正在进行的对话") }
        else if statuses.contains("error") { labels = ("暂时无法读取任务", "正在重试，请检查本机访问授权") }
        else if !statuses.contains("ready") { labels = ("尚未共享任务进度", "在设置中选择要共享的Agent") }
        else { labels = ("暂无进行中的任务", "Agent 开始任务后，进度会显示在这里") }
        emptyTitle.stringValue = L10n.t(labels.0); emptyDetail.stringValue = L10n.t(labels.1)
        updateVisibleCells(); scheduleCompletion()
    }
    @objc private func jumpToAgent(_ sender: NSButton) { if let source = sender.identifier?.rawValue { scrollToAgent(source) } }
    func scrollToAgent(_ source: String) {
        guard let row = items.firstIndex(where: { if case .header(let value) = $0 { return source == value }; return false }) else { return }
        scroll.contentView.scroll(to: NSPoint(x: 0, y: table.rect(ofRow: row).minY)); scroll.reflectScrolledClipView(scroll.contentView)
    }
    private func scheduleCompletion() {
        completionTimer?.invalidate(); completionTimer = nil
        guard presentsTasks, let next = state.finishing.values.map(\.until).min() else { return }
        completionTimer = Timer.scheduledTimer(withTimeInterval: max(0.02, next.timeIntervalSinceNow + 0.02), repeats: false) { [weak self] _ in self?.render() }
    }
    func updateVisibleCells() {
        table.enumerateAvailableRowViews { rowView, index in
            guard let cell = self.table.view(atColumn: 0, row: index, makeIfNecessary: false) as? DashboardTaskCell else { return }
            if self.presentsTasks, rowView.frame.intersects(self.table.visibleRect), self.items.indices.contains(index), case .task(let task) = self.items[index] { cell.update(task, animate: true) } else { cell.suspend() }
        }
    }
    func numberOfRows(in tableView: NSTableView) -> Int { items.count }
    func tableView(_ tableView: NSTableView, heightOfRow row: Int) -> CGFloat {
        guard items.indices.contains(row) else { return rowHeight }
        switch items[row] { case .header: return 48; case .task: return rowHeight; case .spacer: return max(1, scroll.contentSize.height - 48) }
    }
    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        guard items.indices.contains(row) else { return nil }
        switch items[row] {
        case .spacer: return NSView()
        case .header(let source):
            let id = NSUserInterfaceItemIdentifier("agent-section")
            let cell = tableView.makeView(withIdentifier: id, owner: self) as? NSTableCellView ?? NSTableCellView()
            cell.identifier = id
            if cell.textField == nil { let label = NSTextField(labelWithString: ""); label.font = .systemFont(ofSize: 15, weight: .semibold); label.translatesAutoresizingMaskIntoConstraints = false; cell.addSubview(label); cell.textField = label; NSLayoutConstraint.activate([label.leadingAnchor.constraint(equalTo: cell.leadingAnchor, constant: 2), label.centerYAnchor.constraint(equalTo: cell.centerYAnchor)]) }
            cell.textField?.stringValue = "\(DesktopAgent.choices.first { $0.0 == source }?.1 ?? source) · \(L10n.tasks(state.rows.filter { $0.source == source }.count))"
            return cell
        case .task(let task):
            let cell = tableView.makeView(withIdentifier: NSUserInterfaceItemIdentifier("dashboard-task"), owner: self) as? DashboardTaskCell ?? DashboardTaskCell(frame: .zero)
            cell.onFull = { [weak self] task in guard let self, self.state.completionDisplayed(task) else { return }; self.scheduleCompletion() }
            cell.update(task, animate: presentsTasks); return cell
        }
    }
    func tableView(_ tableView: NSTableView, shouldSelectRow row: Int) -> Bool { guard items.indices.contains(row), case .task = items[row] else { return false }; return true }
    func tableView(_ tableView: NSTableView, didRemove rowView: NSTableRowView, forRow row: Int) { for cell in rowView.subviews.compactMap({ $0 as? DashboardTaskCell }) { cell.suspend() } }
    func tableView(_ tableView: NSTableView, pasteboardWriterForRow row: Int) -> NSPasteboardWriting? {
        guard items.indices.contains(row), case .task(let task) = items[row] else { return nil }
        let writer = NSPasteboardItem(); writer.setString(task.roundIdentity, forType: Self.dragType); return writer
    }
    func tableView(_ tableView: NSTableView, draggingSession session: NSDraggingSession, willBeginAt screenPoint: NSPoint, forRowIndexes rowIndexes: IndexSet) { dragging = true }
    func tableView(_ tableView: NSTableView, draggingSession session: NSDraggingSession, endedAt screenPoint: NSPoint, operation: NSDragOperation) { dragging = false; render() }
    func reorderedKeys(identity: String, at row: Int) -> (String, [String])? {
        guard let task = state.rows.first(where: { $0.roundIdentity == identity }), let start = items.firstIndex(where: { if case .header(let source) = $0 { return source == task.source }; return false }) else { return nil }
        let end = items.indices.first { index in
            guard index > start else { return false }; if case .task = items[index] { return false }; return true
        } ?? items.count
        guard row > start, row <= end else { return nil }
        let rows = state.rows.filter { $0.source == task.source }
        let before = items[(start + 1)..<row].compactMap { if case .task(let t) = $0, t.key != task.key { return t.key }; return nil }
        var keys = rows.map(\.key).filter { $0 != task.key }; keys.insert(task.key, at: min(before.count, keys.count))
        keys += (coordinator?.taskOrder(for: task.source) ?? []).filter { !keys.contains($0) }
        return (task.source, keys)
    }
    func tableView(_ tableView: NSTableView, validateDrop info: NSDraggingInfo, proposedRow row: Int, proposedDropOperation operation: NSTableView.DropOperation) -> NSDragOperation {
        guard (info.draggingSource as? NSTableView) === table, let identity = info.draggingPasteboard.string(forType: Self.dragType), reorderedKeys(identity: identity, at: row) != nil else { return [] }
        table.setDropRow(row, dropOperation: .above); return .move
    }
    func tableView(_ tableView: NSTableView, acceptDrop info: NSDraggingInfo, row: Int, dropOperation: NSTableView.DropOperation) -> Bool {
        guard (info.draggingSource as? NSTableView) === table, let identity = info.draggingPasteboard.string(forType: Self.dragType), let (source, keys) = reorderedKeys(identity: identity, at: row) else { return false }
        coordinator?.saveTaskOrder(keys, source: source); return true
    }
    func windowDidResize(_ notification: Notification) { if !items.isEmpty { table.noteHeightOfRows(withIndexesChanged: IndexSet(integer: items.count - 1)) } }
    func windowDidChangeOcclusionState(_ notification: Notification) { visibilityChanged() }
    func windowDidMiniaturize(_ notification: Notification) { visibilityChanged() }
    func windowDidDeminiaturize(_ notification: Notification) { visibilityChanged() }
    func windowWillClose(_ notification: Notification) { isClosing = true; visibilityChanged() }
    private func visibilityChanged() { updateFromOwner(); if isPresenting { render() } else { completionTimer?.invalidate(); completionTimer = nil; updateVisibleCells() }; coordinator?.presentationDidChange() }
}
