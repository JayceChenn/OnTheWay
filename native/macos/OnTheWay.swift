import AppKit
import CoreGraphics
import QuartzCore

final class AnimatedProgressView: NSView {
    private let catalog = ProgressSkinCatalog.shared
    private var skin: ProgressSkinRendering!
    private var skinObserver: NSObjectProtocol?
    private var motionObserver: NSObjectProtocol?
    private var percent: Double = 0
    private var initialized = false
    private var tween: Timer?
    private var idleTimer: Timer?
    private var motion = ProgressMotion()
    private var fromPercent: Double = 0
    private var targetPercent: Double = 0
    private var beganAt: CFTimeInterval = 0
    private var duration: Double = 0.9
    private var running = false
    private var frozen = false
    private var indeterminate = false
    private var suspended = false
    private var laneHeightConstraint: NSLayoutConstraint!
    private var renderedState: ProgressSkinState?
    private var renderedBounds = CGRect.zero
    var dashboardStyle = false {
        didSet { (skin as? DJProgressSkin)?.outlinesIdleBars = dashboardStyle; renderedState = nil; renderSkin() }
    }
    private(set) var skinRenderCount = 0
    var onDisplay: ((Int) -> Void)?
    var displayedPercent: Int { Int(percent.rounded()) }
    var reachedCompletion: Bool { percent >= 100 }
    var renderedProgressWidth: CGFloat { skin.filledExtent }
    var hasDecorativeAnimations: Bool { ProgressSkinRenderers.hasAnimations(skin.layer) }
    var animationSuspended: Bool { suspended }
    var skinID: String { catalog.current.id }
    deinit {
        tween?.invalidate(); idleTimer?.invalidate(); skin?.stopAnimations()
        if let skinObserver { NotificationCenter.default.removeObserver(skinObserver) }
        if let motionObserver { NSWorkspace.shared.notificationCenter.removeObserver(motionObserver) }
    }
    func reset() {
        suspendAnimation()
        initialized = false; frozen = false; percent = 0; targetPercent = 0; motion = ProgressMotion()
        renderSkin(); onDisplay?(0)
    }
    func advance(at time: CFTimeInterval) {
        let t = min(1, max(0, (time - beganAt) / duration))
        let eased = t * t * (3 - 2 * t)
        percent = fromPercent + (targetPercent - fromPercent) * eased
        renderSkin(); onDisplay?(displayedPercent)
        setAccessibilityValue("\(displayedPercent)%")
        if t >= 1 { tween?.invalidate(); tween = nil }
    }
    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layer?.masksToBounds = true
        laneHeightConstraint = heightAnchor.constraint(equalToConstant: catalog.current.laneHeight)
        laneHeightConstraint.isActive = true
        // This view survives row/layout rebuilds. Install its width constraint
        // once, instead of adding another constraint in every replacement row.
        widthAnchor.constraint(greaterThanOrEqualToConstant: 32).isActive = true
        setAccessibilityRole(.progressIndicator)
        installSkin()
        skinObserver = NotificationCenter.default.addObserver(forName: .progressSkinChanged, object: catalog, queue: .main) { [weak self] _ in self?.installSkin() }
        motionObserver = NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.accessibilityDisplayOptionsDidChangeNotification, object: nil, queue: .main) { [weak self] _ in
            guard let self else { return }
            if NSWorkspace.shared.accessibilityDisplayShouldReduceMotion, self.tween != nil { self.advance(at: self.beganAt + self.duration) }
            self.renderSkin()
        }
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }
    override var intrinsicContentSize: NSSize { NSSize(width: NSView.noIntrinsicMetric, height: catalog.current.laneHeight) }
    override func layout() { super.layout(); renderSkin() }
    override func viewDidChangeEffectiveAppearance() { super.viewDidChangeEffectiveAppearance(); renderSkin() }
    private func installSkin() {
        renderedState = nil
        skin?.stopAnimations(); skin?.layer.removeFromSuperlayer()
        skin = ProgressSkinRenderers.make(catalog.current)
        (skin as? DJProgressSkin)?.outlinesIdleBars = dashboardStyle
        laneHeightConstraint.constant = catalog.current.laneHeight
        invalidateIntrinsicContentSize()
        layer?.addSublayer(skin.layer)
        renderSkin()
        scheduleIdlePose()
    }
    private func renderSkin() {
        guard let skin else { return }
        let completionMotion = targetPercent >= 100 && ["classic", "flow", "dj", "pacman", "dna", "ecg"].contains(catalog.current.renderer)
        let state = ProgressSkinState(fraction: CGFloat(percent / 100), active: !suspended && (running || (frozen && ["dj", "ecg"].contains(catalog.current.renderer)) || completionMotion),
            indeterminate: indeterminate, reducedMotion: NSWorkspace.shared.accessibilityDisplayShouldReduceMotion,
            dark: effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua,
            advancing: motion.isAdvancing(at: CACurrentMediaTime()))
        // Core Animation continues existing motion without reconfiguring every
        // column/sprite on identical polling or window-following updates.
        guard state != renderedState || bounds != renderedBounds else { return }
        renderedState = state; renderedBounds = bounds; skinRenderCount += 1
        CATransaction.begin(); CATransaction.setDisableActions(true)
        skin.render(in: bounds, state: state)
        CATransaction.commit()
    }
    private func scheduleIdlePose() {
        idleTimer?.invalidate(); idleTimer = nil
        guard catalog.current.renderer == "milkfrog", running, !suspended,
              let changed = motion.changedAt else { return }
        let remaining = changed + ProgressMotion.grace - CACurrentMediaTime()
        guard remaining > 0 else { return }
        let timer = Timer(timeInterval: remaining, repeats: false) { [weak self] _ in
            self?.idleTimer = nil
            self?.renderSkin()
        }
        idleTimer = timer; RunLoop.main.add(timer, forMode: .common)
    }
    func suspendAnimation() {
        guard !suspended else { return }
        renderedState = nil
        suspended = true; tween?.invalidate(); tween = nil
        idleTimer?.invalidate(); idleTimer = nil; skin?.stopAnimations()
    }
    func freeze(percent value: Int? = nil) {
        // Freeze the measured progress without restarting DJ's decorative beat
        // on every waiting/stale snapshot. Hidden views still suspend all motion.
        tween?.invalidate(); tween = nil
        idleTimer?.invalidate(); idleTimer = nil
        running = false; frozen = true; suspended = false
        if let value { percent = Double(min(100, max(0, value))) }
        fromPercent = percent; targetPercent = percent
        initialized = true
        renderSkin(); onDisplay?(displayedPercent)
        setAccessibilityValue("\(displayedPercent)%")
    }
    func update(percent value: Int?, running: Bool) {
        self.running = running; frozen = false; indeterminate = value == nil; suspended = false
        let next = Double(min(100, max(0, value ?? 0)))
        motion.record(next, at: CACurrentMediaTime())
        let reduceMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        if next != targetPercent || !initialized || (tween == nil && percent != next) {
            tween?.invalidate()
            fromPercent = percent; targetPercent = next
            duration = initialized ? 0.45 : 0.9
            beganAt = CACurrentMediaTime(); initialized = true
            if reduceMotion { percent = next; renderSkin(); onDisplay?(displayedPercent) }
            else {
                advance(at: beganAt)
                let timer = Timer(timeInterval: 1.0 / 30, repeats: true) { [weak self] _ in self?.advance(at: CACurrentMediaTime()) }
                tween = timer; RunLoop.main.add(timer, forMode: .common)
            }
        }
        renderSkin()
        scheduleIdlePose()
        setAccessibilityValue("\(displayedPercent)%")
    }
}

struct Connection: Decodable { let url: String }
struct SourceReadiness: Decodable, Equatable {
    let status: String
    let progress: Double
}
struct Snapshot: Decodable {
    let tasks: [TaskSnapshot]
    let sources: [String: SourceReadiness]?
    var now: Double? = nil
}

// One localhost stream for all panels. Changes update hidden task state without
// rendering it; periodic HTTP snapshots remain the reconnect/freshness fallback.
final class TaskStream: NSObject, URLSessionDataDelegate {
    var onSnapshot: ((Snapshot) -> Void)?
    private var session: URLSession?
    private var task: URLSessionDataTask?
    private var pending = Data()
    func connect(_ url: URL) {
        guard task == nil else { return }
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 30
        configuration.timeoutIntervalForResource = 86400
        session = URLSession(configuration: configuration, delegate: self, delegateQueue: .main)
        task = session!.dataTask(with: url); task!.resume()
    }
    func consume(_ data: Data) {
        pending.append(data)
        guard pending.count <= 4_000_000 else { stop(); return }
        let separator = Data("\n\n".utf8)
        while let range = pending.range(of: separator) {
            let frame = pending.subdata(in: pending.startIndex..<range.lowerBound)
            pending.removeSubrange(pending.startIndex..<range.upperBound)
            guard frame.starts(with: Data("data: ".utf8)), let snapshot = try? JSONDecoder().decode(Snapshot.self, from: frame.dropFirst(6)) else { continue }
            onSnapshot?(snapshot)
        }
        if pending.isEmpty { pending = Data() }
    }
    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) { consume(data) }
    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        guard self.task === task else { return }
        self.task = nil; pending = Data(); session.finishTasksAndInvalidate(); self.session = nil
    }
    func stop() { task?.cancel(); task = nil; session?.invalidateAndCancel(); session = nil; pending = Data() }
}

final class StartupRingView: NSView {
    let track = CAShapeLayer()
    let ring = CAShapeLayer()
    let check = CAShapeLayer()
    private(set) var progress: Double = 0
    private(set) var completed = false

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        for shape in [track, ring, check] {
            shape.fillColor = NSColor.clear.cgColor
            shape.lineWidth = 3
            shape.lineCap = .round
            shape.lineJoin = .round
            layer!.addSublayer(shape)
        }
        track.strokeColor = NSColor.quaternaryLabelColor.cgColor
        ring.strokeColor = NSColor.systemBlue.cgColor
        check.strokeColor = NSColor.systemGreen.cgColor
        check.isHidden = true
        setAccessibilityElement(true)
        setAccessibilityRole(.progressIndicator)
        setAccessibilityLabel(L10n.t("正在核对当前任务"))
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }
    // Decoration only: keep edge resizing and panel dragging available underneath.
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
    override func layout() {
        super.layout()
        CATransaction.begin(); CATransaction.setDisableActions(true)
        let center = CGPoint(x: bounds.midX, y: bounds.midY)
        let circle = CGMutablePath()
        circle.addArc(center: center, radius: 14, startAngle: .pi / 2, endAngle: -.pi * 1.5, clockwise: true)
        track.path = circle; ring.path = circle
        let tick = CGMutablePath()
        tick.move(to: CGPoint(x: center.x - 6, y: center.y))
        tick.addLine(to: CGPoint(x: center.x - 1, y: center.y - 4))
        tick.addLine(to: CGPoint(x: center.x + 7, y: center.y + 5))
        check.path = tick
        CATransaction.commit()
    }
    func update(_ value: Double, complete: Bool = false) {
        let previous = ring.presentation()?.strokeEnd ?? ring.strokeEnd
        progress = max(0, min(1, value.isFinite ? value : 0)); completed = complete
        CATransaction.begin(); CATransaction.setDisableActions(true)
        ring.strokeEnd = complete ? 1 : max(0.035, progress)
        ring.strokeColor = (complete ? NSColor.systemGreen : NSColor.systemBlue).cgColor
        check.isHidden = !complete
        CATransaction.commit()
        ring.removeAllAnimations(); check.removeAllAnimations()
        if !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion && window?.occlusionState.contains(.visible) == true && !isHidden {
            let fill = CABasicAnimation(keyPath: "strokeEnd")
            fill.fromValue = previous; fill.toValue = ring.strokeEnd; fill.duration = 0.3
            ring.add(fill, forKey: "fill")
            if complete {
                let draw = CABasicAnimation(keyPath: "strokeEnd")
                draw.fromValue = 0; draw.toValue = 1; draw.duration = 0.2
                check.add(draw, forKey: "check")
            } else if progress < 1 {
                let pulse = CABasicAnimation(keyPath: "opacity")
                pulse.fromValue = 0.5; pulse.toValue = 1; pulse.duration = 0.7
                pulse.autoreverses = true; pulse.repeatCount = .infinity
                ring.add(pulse, forKey: "activity")
            }
        }
        setAccessibilityLabel(L10n.t(complete ? "任务核对完成" : "正在核对当前任务"))
        setAccessibilityValue(L10n.t(complete ? "完成" : "读取中"))
    }
    func suspend() { ring.removeAllAnimations(); check.removeAllAnimations() }
}
struct ProgressSnapshot: Decodable, Equatable {
    let percent: Int?
    let confidence: String
    let basis: String
    let stale: Bool
}
struct TaskSnapshot: Decodable, Equatable {
    let key: String
    let source: String
    let title: String
    var status: String
    let detail: String
    let updatedAt: Double
    let toolsDone: Int
    var progress: ProgressSnapshot
    var inputVersion: Int? = nil
    var startedAt: Double? = nil
    var roundIdentity: String { "\(key):\(inputVersion.map(String.init) ?? startedAt.map(String.init(describing:)) ?? "unknown")" }
}

final class TaskDragPreviewWindow: NSWindow {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }
}

final class TaskRowView: NSStackView {
    static let statusWidth: CGFloat = 68
    static let horizontalInset: CGFloat = 8
    static let verticalInset: CGFloat = 5
    static func rowHeight(compact: Bool) -> CGFloat {
        let lane = ProgressSkinCatalog.shared.current.laneHeight
        return (compact ? 40 + max(0, lane - 14) : max(24, lane)) + 2 * verticalInset
    }
    static func rowStride(compact: Bool) -> CGFloat { rowHeight(compact: compact) + 4 }
    let titleLabel = NSTextField(labelWithString: "")
    var onPin: (() -> Void)?
    var onDragStart: (() -> Void)?
    var onDragMove: ((CGPoint) -> Void)?
    var taskKey = ""
    var onDrop: ((CGPoint?) -> TaskRowView?)?
    private(set) var dragPreview: NSWindow?
    private var previewOrigin = CGPoint.zero
    private var previewMouseOrigin = CGPoint.zero
    private var mouseOrigin: CGPoint?
    private var movingTask = false
    let bar: AnimatedProgressView
    let valueLabel = NSTextField(labelWithString: "")
    let stateLabel = NSTextField(labelWithString: "")
    let waitingBadge = NSView()
    let waitingLabel = NSTextField(labelWithString: L10n.t("等待输入"))
    private var waitingWidth: NSLayoutConstraint?
    private var waitingHeight: NSLayoutConstraint?
    private var waitingLabelCenterY: NSLayoutConstraint?
    let valueSlot = NSView()
    var onCompletion: (() -> Void)?
    var titleWidth: NSLayoutConstraint?
    let compact: Bool
    private var roundIdentity: String?
    private var approximate = false

    init(compact: Bool, previous: TaskRowView? = nil) {
        self.compact = compact
        bar = previous?.bar ?? AnimatedProgressView(frame: .zero)
        roundIdentity = previous?.roundIdentity
        super.init(frame: .zero)
        titleLabel.font = .systemFont(ofSize: 11)
        titleLabel.lineBreakMode = .byClipping
        titleWidth = titleLabel.widthAnchor.constraint(equalToConstant: 100)
        titleWidth?.isActive = true
        wantsLayer = true
        layer?.cornerRadius = 6
        edgeInsets = NSEdgeInsets(top: Self.verticalInset, left: Self.horizontalInset,
                                  bottom: Self.verticalInset, right: Self.horizontalInset)
        valueLabel.font = .monospacedDigitSystemFont(ofSize: 10, weight: .regular)
        valueLabel.alignment = .right
        valueLabel.setContentCompressionResistancePriority(.required, for: .horizontal)
        valueSlot.widthAnchor.constraint(equalToConstant: Self.statusWidth).isActive = true
        valueSlot.heightAnchor.constraint(equalToConstant: 22).isActive = true
        waitingBadge.wantsLayer = true
        waitingBadge.layer?.backgroundColor = NSColor.systemBlue.cgColor
        waitingBadge.layer?.cornerRadius = 5
        waitingBadge.layer?.cornerCurve = .continuous
        waitingLabel.font = .systemFont(ofSize: 11, weight: .medium)
        waitingLabel.textColor = .white
        waitingLabel.alignment = .center
        waitingBadge.addSubview(waitingLabel)
        waitingLabel.translatesAutoresizingMaskIntoConstraints = false
        waitingLabelCenterY = waitingLabel.centerYAnchor.constraint(equalTo: waitingBadge.centerYAnchor)
        waitingLabelCenterY?.isActive = true
        NSLayoutConstraint.activate([
            waitingLabel.centerXAnchor.constraint(equalTo: waitingBadge.centerXAnchor)
        ])
        for view in [valueLabel, waitingBadge] {
            valueSlot.addSubview(view)
            view.translatesAutoresizingMaskIntoConstraints = false
            NSLayoutConstraint.activate([
                view.trailingAnchor.constraint(equalTo: valueSlot.trailingAnchor),
                view.centerYAnchor.constraint(equalTo: valueSlot.centerYAnchor)
            ])
        }
        valueLabel.leadingAnchor.constraint(equalTo: valueSlot.leadingAnchor).isActive = true
        waitingWidth = waitingBadge.widthAnchor.constraint(equalToConstant: Self.statusWidth)
        waitingWidth?.isActive = true
        waitingBadge.toolTip = L10n.t("等待输入")
        waitingLabel.setAccessibilityLabel(L10n.t("等待输入"))
        waitingHeight = waitingBadge.heightAnchor.constraint(equalToConstant: 22)
        waitingHeight?.isActive = true
        stateLabel.font = .systemFont(ofSize: 9)
        stateLabel.textColor = .secondaryLabelColor
        stateLabel.widthAnchor.constraint(equalToConstant: 28).isActive = true
        if compact {
            let nameLine = NSStackView(views: [titleLabel, valueSlot])
            nameLine.orientation = .horizontal
            nameLine.spacing = 6
            for view in nameLine.arrangedSubviews { nameLine.setVisibilityPriority(.mustHold, for: view) }
            let progressLine = NSStackView(views: [bar])
            progressLine.orientation = .horizontal
            progressLine.spacing = 4
            for view in progressLine.arrangedSubviews { progressLine.setVisibilityPriority(.mustHold, for: view) }
            for line in [nameLine, progressLine] {
                addArrangedSubview(line)
                line.widthAnchor.constraint(equalTo: widthAnchor, constant: -2 * Self.horizontalInset).isActive = true
            }
        } else {
            for view in [titleLabel, bar, valueSlot] { addArrangedSubview(view) }
        }
        if compact { bar.widthAnchor.constraint(equalTo: widthAnchor, constant: -2 * Self.horizontalInset).isActive = true }
        for view in arrangedSubviews { setVisibilityPriority(.mustHold, for: view) }
        orientation = compact ? .vertical : .horizontal
        spacing = compact ? 3 : 8
        alignment = compact ? .leading : .centerY
        heightAnchor.constraint(equalToConstant: Self.rowHeight(compact: compact)).isActive = true
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    @objc func pinTask() { onPin?() }

    func setSelected(_ selected: Bool) {
        layer?.borderWidth = selected ? 1 : 0
        layer?.borderColor = NSColor.secondaryLabelColor.withAlphaComponent(0.32).cgColor
    }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override var mouseDownCanMoveWindow: Bool { false }
    override func hitTest(_ point: NSPoint) -> NSView? {
        super.hitTest(point) == nil ? nil : self
    }
    override func mouseDown(with event: NSEvent) {
        if event.modifierFlags.contains(.control) { rightMouseDown(with: event); return }
        mouseOrigin = event.locationInWindow
        movingTask = false
    }
    override func mouseDragged(with event: NSEvent) {
        guard let origin = mouseOrigin else { return }
        if !movingTask && hypot(event.locationInWindow.x - origin.x, event.locationInWindow.y - origin.y) >= 4 {
            movingTask = true
            onDragStart?()
            beginLift(at: origin)
        }
        if movingTask {
            autoscroll(with: event)
            moveLift(to: event.locationInWindow)
            onDragMove?(event.locationInWindow)
        }
    }
    override func mouseUp(with event: NSEvent) {
        let dropped = movingTask
        mouseOrigin = nil; movingTask = false
        alphaValue = 1
        let destination = onDrop?(dropped ? event.locationInWindow : nil)
        finishLift(to: destination)
    }
    private func beginLift(at mousePoint: CGPoint) {
        guard let window, let bitmap = bitmapImageRepForCachingDisplay(in: bounds) else { return }
        // Keep the outline separate from the bitmap so mouse-up removes it immediately.
        setSelected(false)
        cacheDisplay(in: bounds, to: bitmap)
        setSelected(true)
        let image = NSImage(size: bounds.size)
        image.addRepresentation(bitmap)
        let frame = window.convertToScreen(convert(bounds, to: nil))
        let preview = TaskDragPreviewWindow(contentRect: frame, styleMask: [.borderless], backing: .buffered, defer: false)
        preview.isReleasedWhenClosed = false
        preview.isOpaque = false
        preview.backgroundColor = .clear
        preview.hasShadow = true
        preview.ignoresMouseEvents = true
        preview.level = window.level
        let card = NSImageView(frame: CGRect(origin: .zero, size: frame.size))
        card.image = image
        card.imageScaling = .scaleAxesIndependently
        card.wantsLayer = true
        card.layer?.backgroundColor = NSColor.windowBackgroundColor.withAlphaComponent(0.96).cgColor
        card.layer?.cornerRadius = 6
        card.layer?.borderColor = layer?.borderColor
        card.layer?.borderWidth = 1
        preview.contentView = card
        window.addChildWindow(preview, ordered: .above)
        dragPreview = preview
        previewOrigin = frame.origin
        previewMouseOrigin = window.convertPoint(toScreen: mousePoint)
        alphaValue = 0.18
    }

    private func moveLift(to mousePoint: CGPoint) {
        guard let window, let preview = dragPreview else { return }
        let point = window.convertPoint(toScreen: mousePoint)
        // Direct positioning avoids animation lag and preserves the original grab offset.
        preview.setFrameOrigin(CGPoint(x: previewOrigin.x + point.x - previewMouseOrigin.x,
                                      y: previewOrigin.y + point.y - previewMouseOrigin.y))
    }

    private func finishLift(to destination: TaskRowView?) {
        guard let preview = dragPreview else { return }
        dragPreview = nil
        preview.contentView?.layer?.borderWidth = 0
        guard let destination, let window = destination.window else {
            preview.parent?.removeChildWindow(preview); preview.orderOut(nil)
            return
        }
        let frame = window.convertToScreen(destination.convert(destination.bounds, to: nil))
        destination.alphaValue = 0
        NSAnimationContext.runAnimationGroup { context in
            context.duration = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion ? 0 : 0.16
            context.timingFunction = CAMediaTimingFunction(name: .easeOut)
            preview.animator().setFrame(frame, display: true)
        } completionHandler: { [weak destination] in
            destination?.alphaValue = 1
            preview.parent?.removeChildWindow(preview)
            preview.orderOut(nil)
        }
    }

    override func menu(for event: NSEvent) -> NSMenu? {
        let menu = NSMenu()
        let item = NSMenuItem(title: L10n.t("置顶"), action: #selector(pinTask), keyEquivalent: "")
        item.target = self
        item.image = NSImage(systemSymbolName: "arrow.up.to.line", accessibilityDescription: L10n.t("置顶"))
        menu.addItem(item)
        return menu
    }
    override func rightMouseDown(with event: NSEvent) {
        if let menu = menu(for: event) { NSMenu.popUpContextMenu(menu, with: event, for: self) }
    }

    func update(_ task: TaskSnapshot, width: CGFloat, minimumNameWidth: CGFloat? = nil, preferredNameWidth: CGFloat? = nil) {
        let measure: (String) -> CGFloat = { ($0 as NSString).size(withAttributes: [.font: NSFont.systemFont(ofSize: 11)]).width }
        let waiting = task.status == "waiting"
        waitingBadge.isHidden = !waiting
        valueLabel.isHidden = waiting
        let inlineSpace = max(0, width - 2 * Self.horizontalInset - 16 - Self.statusWidth)
        let available = compact
            ? max(0, width - 2 * Self.horizontalInset - 6 - Self.statusWidth)
            : max(minimumNameWidth ?? minimumTaskNameWidth(task.title, measure: measure),
                  min(preferredNameWidth ?? measure(task.title), inlineSpace * 0.4))
        titleWidth?.constant = available
        titleLabel.stringValue = fittedTaskName(task.title, width: available, measure: measure)
        // Inline rows already reserve the full status column. Their proportional
        // title allocation is not evidence of a cramped window: switching to it
        // while expanding must not turn the full waiting label back into a glyph.
        let abbreviated = compact && titleLabel.stringValue != task.title
        waitingLabel.stringValue = abbreviated ? "↵" : L10n.t("等待输入")
        waitingLabel.font = .systemFont(ofSize: 11, weight: abbreviated ? .regular : .medium)
        // The return glyph sits high within its font metrics; lower it optically.
        waitingLabelCenterY?.constant = abbreviated ? 1 : 0
        waitingWidth?.constant = abbreviated ? 20 : Self.statusWidth
        waitingHeight?.constant = abbreviated ? 16 : 22
        waitingBadge.layer?.cornerRadius = abbreviated ? 7 : 5
        titleLabel.toolTip = task.title
        titleLabel.setAccessibilityLabel(task.title)
        approximate = task.progress.confidence == "low"
        stateLabel.stringValue = ["paused": L10n.t("暂停"), "failed": L10n.t("失败")][task.status] ?? ""
        bar.onDisplay = { [weak self] value in
            guard let self else { return }
            if self.bar.reachedCompletion { self.onCompletion?() }
            self.valueLabel.stringValue = (!self.stateLabel.stringValue.isEmpty ? self.stateLabel.stringValue + " " : "") + (self.approximate && value > 0 && value < 100 ? "≈" : "") + "\(value)%"
        }
        let newRound = roundIdentity != task.roundIdentity
        if newRound { roundIdentity = task.roundIdentity; bar.reset() }
        if waiting || task.status == "failed" || (task.status == "running" && task.progress.stale) {
            // Waiting or stale evidence preserves the exact visible fill, including an in-flight interpolation.
            bar.freeze(percent: newRound ? (task.progress.percent ?? 0) : nil)
        } else {
            bar.update(percent: task.progress.percent, running: task.status == "running" && !task.progress.stale)
        }
        bar.setAccessibilityLabel(L10n.isEnglish ? "Estimated progress for \(task.title)" : "\(task.title)的估算进度")
        bar.onDisplay?(bar.displayedPercent)
        waitingBadge.toolTip = L10n.t("等待输入"); waitingLabel.setAccessibilityLabel(L10n.t("等待输入"))
        toolTip = L10n.isEnglish
            ? "\(task.title)\n\(L10n.status(task.status)) · \(task.toolsDone) completed tool calls\n\(L10n.estimateHint(percent: task.progress.percent, confidence: task.progress.confidence, stale: task.progress.stale, basis: task.progress.basis))"
            : "\(task.title)\n\(task.detail)\n已返回 \(task.toolsDone) 次工具；活动次数不代表完成比例\n\(task.progress.basis)"
        bar.toolTip = toolTip
        valueLabel.toolTip = toolTip
    }
}

final class TaskListView: NSStackView {
    override var isFlipped: Bool { true }
}

final class DockPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }
    override func sendEvent(_ event: NSEvent) {
        super.sendEvent(event)
        if event.type == .mouseMoved || event.type == .leftMouseDragged {
            (contentView as? DockSurface)?.updateEdgeCursor(event)
        }
    }
}

final class DockSurface: NSVisualEffectView {
#if UI_TEST
    var cursorObservation: ((CGPoint, ResizeEdges) -> Void)?
#endif
    var beginDrag: ((CGPoint) -> Void)?
    var drag: ((CGPoint) -> Void)?
    var endDrag: (() -> Void)?
    var beginResize: ((CGPoint, ResizeEdges) -> Void)?
    var resize: ((CGPoint, ResizeEdges) -> Void)?
    private var resizing: ResizeEdges = []
    private var edgeTracking: NSTrackingArea?
    private var cursorTracking: NSTrackingArea?
    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let edgeTracking { removeTrackingArea(edgeTracking) }
        if let cursorTracking { removeTrackingArea(cursorTracking) }
        // AppKit explicitly does not support cursorUpdate together with activeAlways.
        // Track inactive-panel hover with mouse events; keep cursorUpdate in a separate key-window area.
        let tracking = NSTrackingArea(rect: .zero, options: [.activeAlways, .inVisibleRect, .mouseMoved, .mouseEnteredAndExited, .enabledDuringMouseDrag], owner: self, userInfo: nil)
        addTrackingArea(tracking); edgeTracking = tracking
        let cursor = NSTrackingArea(rect: .zero, options: [.activeInKeyWindow, .inVisibleRect, .cursorUpdate], owner: self, userInfo: nil)
        addTrackingArea(cursor); cursorTracking = cursor
    }
    static func resizeCursor(for edges: ResizeEdges) -> NSCursor {
        guard !edges.isEmpty else { return .arrow }
        if #available(macOS 15.0, *) {
            let position: NSCursor.FrameResizePosition
            switch edges {
            case [.top, .left]: position = .topLeft
            case [.top, .right]: position = .topRight
            case [.bottom, .left]: position = .bottomLeft
            case [.bottom, .right]: position = .bottomRight
            case .left: position = .left
            case .right: position = .right
            case .top: position = .top
            default: position = .bottom
            }
            return .frameResize(position: position, directions: .all)
        }
        return edges.contains(.left) || edges.contains(.right) ? .resizeLeftRight : .resizeUpDown
    }
    func updateEdgeCursor(_ event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        let edges = resizing.isEmpty ? ResizeEdges.hit(point, in: bounds) : resizing
        Self.resizeCursor(for: edges).set()
#if UI_TEST
        cursorObservation?(point, edges)
#endif
    }
    override func cursorUpdate(with event: NSEvent) { updateEdgeCursor(event) }
    override func mouseEntered(with event: NSEvent) { updateEdgeCursor(event) }
    override func mouseMoved(with event: NSEvent) { updateEdgeCursor(event) }
    override func mouseExited(with event: NSEvent) { Self.resizeCursor(for: resizing).set() }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override var needsPanelToBecomeKey: Bool { true }
    override var mouseDownCanMoveWindow: Bool { false }
    override func resetCursorRects() {
        super.resetCursorRects()
        let strip: CGFloat = 5
        for (x, width, horizontal) in [(CGFloat(0), strip, ResizeEdges.left), (strip, max(0, bounds.width - 2 * strip), ResizeEdges()), (bounds.width - strip, strip, ResizeEdges.right)] {
            for (y, height, vertical) in [(CGFloat(0), strip, ResizeEdges.bottom), (strip, max(0, bounds.height - 2 * strip), ResizeEdges()), (bounds.height - strip, strip, ResizeEdges.top)] {
                let edges = horizontal.union(vertical)
                if !edges.isEmpty { addCursorRect(NSRect(x: x, y: y, width: width, height: height), cursor: Self.resizeCursor(for: edges)) }
            }
        }
    }
    override func mouseDown(with event: NSEvent) {
        resizing = ResizeEdges.hit(convert(event.locationInWindow, from: nil), in: bounds)
        if resizing.isEmpty { beginDrag?(NSEvent.mouseLocation) }
        else {
            window?.disableCursorRects()
            Self.resizeCursor(for: resizing).set()
            beginResize?(NSEvent.mouseLocation, resizing)
        }
    }
    override func mouseDragged(with event: NSEvent) {
        if resizing.isEmpty { drag?(NSEvent.mouseLocation) }
        else {
            resize?(NSEvent.mouseLocation, resizing)
            Self.resizeCursor(for: resizing).set()
        }
    }
    override func mouseUp(with event: NSEvent) {
        if !resizing.isEmpty { window?.enableCursorRects() }
        resizing = []; endDrag?()
        window?.invalidateCursorRects(for: self)
        updateEdgeCursor(event)
    }
    override func hitTest(_ point: NSPoint) -> NSView? {
        if !ResizeEdges.hit(point, in: bounds).isEmpty { return self }
        let hit = super.hitTest(point)
        // Buttons and scrolling keep their own interaction; the heading is the drag handle.
        if point.y > bounds.height - 32 && !(hit is NSButton) { return self }
        return hit
    }
}

final class AgentPanelController: NSObject {
    enum StartupPhase { case ready, checking, filling, success, blocked }
    private(set) var startupPhase: StartupPhase = .ready
    private var startupGeneration = 0
    private var pendingStartupTasks: [TaskSnapshot] = []
    private var startupProgress: Double = 0
    private var startupMessage = ""
    let startupRing = StartupRingView(frame: .zero)
    var panel: NSPanel!
    var terminateApplication: () -> Void = { NSApp.terminate(nil) }
    var minimized = false
    var displayEnabled = true
    var tracksOcclusion = false
    private(set) var occluded = false
    private var fullyCoveredByWindow = false
    private(set) var awaitingFreshSnapshot = false
    private(set) var resumeGeneration = 0
    var presentationChanged: (() -> Void)?
    private var occlusionObserver: NSObjectProtocol?
    var hasVisiblePresentation: Bool { displayEnabled && !minimized && panel?.isVisible == true && (!tracksOcclusion || !occluded) }
    var compactLayout = false
    var followedPID: pid_t?
    var followedSource: String?
    var agentSelectionLocked = false
    var selectedWindowNumber: Int?
    var choosingAgent = false
    var targetFrame: CGRect?
    var targetWindowNumber: Int?
    var agentFrames: [CGRect] = []
    var preferredEdge: DockEdge?
    var edgeFraction: CGFloat = 0.5
    var dragging = false
    var dragAnchor = CGPoint.zero
    var dragSize = CGSize.zero
    var manualSize: CGSize?
    var currentPlacement: DockPlacement?
    var resizeOrigin: DockPlacement?
    var resizeStart = CGPoint.zero
    var restingPlacement: DockPlacement?
    var restingTarget: CGRect?
    var tasks: [TaskSnapshot] = []
    static let taskOrderKey = "manualTaskOrder.v1"
    private let orderDefaults: UserDefaults?
    private let orderKey: String
    let panelSource: String?
    var automaticTaskKeys: [String] = []
    static let inactiveOrderLimit = 1024
    var manualTaskKeys: [String]
    var draggedRound: String?
    var draggingTask = false
    var dragOriginalRows: [TaskRowView] = []
    var lastRows = ""
    var lastRenderedKeys: [String] = []
    private var renderedTasks: [TaskSnapshot] = []
    private var renderedWidth: CGFloat?
    private var renderedLanguage = ""
    private var renderedCompact = false
    private(set) var rowUpdateCount = 0
    var finishing: [String: (task: TaskSnapshot, until: Date, reachedFull: Bool)] = [:]
    let heading = NSTextField(labelWithString: "OnTheWay")
    let footer = NSTextField(labelWithString: L10n.t("正在连接本地服务…"))
    let rows = TaskListView()
    let scroll = NSScrollView()
    var scrollHeight: NSLayoutConstraint!
    private var skinObserver: NSObjectProtocol?
    private var headerButtons: [NSButton] = []

    deinit {
        if let skinObserver { NotificationCenter.default.removeObserver(skinObserver) }
        if let occlusionObserver { NotificationCenter.default.removeObserver(occlusionObserver) }
    }

    init(source: String? = nil, orderDefaults: UserDefaults? = .standard) {
        self.orderDefaults = orderDefaults
        self.panelSource = source
        self.followedSource = source
        orderKey = source.map { Self.taskOrderKey + "." + $0 } ?? Self.taskOrderKey
        var seen = Set<String>()
        manualTaskKeys = (orderDefaults?.stringArray(forKey: orderKey) ?? orderDefaults?.stringArray(forKey: Self.taskOrderKey) ?? []).filter { !$0.isEmpty && seen.insert($0).inserted }
        super.init()
        skinObserver = NotificationCenter.default.addObserver(forName: .progressSkinChanged, object: ProgressSkinCatalog.shared, queue: .main) { [weak self] _ in
            guard let self, self.panel != nil else { return }
            self.renderedWidth = nil
            self.refresh()
        }
    }

    func saveTaskOrder(_ order: [String]) {
        guard manualTaskKeys != order else { return }
        manualTaskKeys = order
        orderDefaults?.set(order, forKey: orderKey)
        NotificationCenter.default.post(name: .onTheWayOrderChanged, object: self)
    }

    func makePanel() {
        // Use normal mouse activation. Nonactivating panels can retain another app's
        // system cursor even while AppKit reports our resize cursor as current.
        panel = DockPanel(contentRect: NSRect(x: 0, y: 0, width: 320, height: 90), styleMask: [.borderless], backing: .buffered, defer: false)
        panel.title = panelSource.flatMap { source in DesktopAgent.choices.first { $0.0 == source }?.1 }.map { "OnTheWay · " + $0 } ?? "OnTheWay"
        panel.level = .normal
        panel.isFloatingPanel = false
        panel.hidesOnDeactivate = false
        panel.becomesKeyOnlyIfNeeded = true
        panel.isMovable = false
        panel.acceptsMouseMovedEvents = true
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.isReleasedWhenClosed = false
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        occlusionObserver = NotificationCenter.default.addObserver(forName: NSWindow.didChangeOcclusionStateNotification, object: panel, queue: .main) { [weak self] _ in
            guard let self, self.tracksOcclusion else { return }
            self.setOccluded(!self.panel.occlusionState.contains(.visible) || self.fullyCoveredByWindow)
        }
        let surface = DockSurface(frame: NSRect(x: 0, y: 0, width: 320, height: 90))
        surface.material = .hudWindow
        surface.blendingMode = .behindWindow
        surface.state = .active
        surface.wantsLayer = true
        surface.layer?.cornerRadius = 9
        surface.layer?.masksToBounds = true
        surface.beginDrag = { [weak self] point in
            guard let self else { return }
            self.dragging = true
            self.dragSize = self.panelSize(compact: false)
            self.dragAnchor = CGPoint(x: point.x - self.panel.frame.minX, y: self.dragSize.height - (self.panel.frame.maxY - point.y))
        }
        surface.drag = { [weak self] point in
            guard let self, let target = self.targetFrame else { return }
            guard let placement = WindowPlacement.dragPlacement(point: point, anchor: self.dragAnchor, originalSize: self.dragSize, target: target, screens: NSScreen.screens.map(\.visibleFrame), compactHeight: self.panelSize(compact: true).height, previous: self.preferredEdge, obstacles: self.agentFrames, minimumWidth: self.minimumPanelWidth(), limitBottomWidth: self.manualSize == nil) else { return }
            self.preferredEdge = placement.edge
            self.restingPlacement = placement
            self.restingTarget = target
            self.applyPlacement(placement)
        }
        surface.beginResize = { [weak self] point, _ in
            guard let self else { return }
            self.dragging = true
            self.resizeStart = point
            self.resizeOrigin = self.currentPlacement
        }
        surface.resize = { [weak self] point, edges in self?.resizePanel(to: point, edges: edges) }
        surface.endDrag = { [weak self] in
            self?.dragging = false
            self?.resizeOrigin = nil
            self?.placePanel()
        }
        panel.contentView = surface
        let stack = NSStackView()
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 5
        stack.translatesAutoresizingMaskIntoConstraints = false
        surface.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: surface.leadingAnchor, constant: 10),
            stack.trailingAnchor.constraint(equalTo: surface.trailingAnchor, constant: -10),
            stack.topAnchor.constraint(equalTo: surface.topAnchor, constant: 8)
        ])
        heading.font = .systemFont(ofSize: 10, weight: .semibold)
        heading.lineBreakMode = .byTruncatingTail
        let minimize = button("−", "最小化到菜单栏", #selector(minimizePanel))
        let close = button("×", "收起到后台", #selector(closePanel))
        headerButtons = [minimize, close]
        let top = NSStackView(views: [heading, NSView(), minimize, close])
        top.orientation = .horizontal
        top.spacing = 4
        heading.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        for view in top.arrangedSubviews { top.setVisibilityPriority(.mustHold, for: view) }
        top.heightAnchor.constraint(equalToConstant: 18).isActive = true
        rows.orientation = .vertical
        rows.alignment = .leading
        rows.spacing = 4
        rows.translatesAutoresizingMaskIntoConstraints = false
        scroll.drawsBackground = false
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.documentView = rows
        rows.widthAnchor.constraint(equalTo: scroll.contentView.widthAnchor).isActive = true
        scrollHeight = scroll.heightAnchor.constraint(equalToConstant: 28)
        scrollHeight.isActive = true
        footer.font = .systemFont(ofSize: 9)
        footer.textColor = .secondaryLabelColor
        footer.lineBreakMode = .byTruncatingTail
        footer.isHidden = true
        startupRing.isHidden = true
        for view in [top, scroll, footer] {
            stack.addArrangedSubview(view)
            view.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true
        }
        // Center in the entire body, excluding the heading/buttons row, even
        // when a user retains a tall manual size or docks on a narrow side.
        startupRing.translatesAutoresizingMaskIntoConstraints = false
        surface.addSubview(startupRing)
        NSLayoutConstraint.activate([
            startupRing.leadingAnchor.constraint(equalTo: surface.leadingAnchor),
            startupRing.trailingAnchor.constraint(equalTo: surface.trailingAnchor),
            startupRing.topAnchor.constraint(equalTo: top.bottomAnchor),
            startupRing.bottomAnchor.constraint(equalTo: surface.bottomAnchor)
        ])
    }

    func beginStartup() {
        startupGeneration += 1
        startupPhase = .checking; startupProgress = 0; startupMessage = ""
        tasks = []; pendingStartupTasks = []; finishing.removeAll()
        startupRing.isHidden = false; scroll.isHidden = true
        startupRing.update(0)
        renderRows([])
    }

    func acceptVerifiedSnapshot(_ incoming: [TaskSnapshot], readiness: SourceReadiness) {
        if awaitingFreshSnapshot && startupPhase == .ready {
            if readiness.status == "ready" {
                tasks = incoming; finishing.removeAll()
                if hasVisiblePresentation { refresh() }
            }
            return
        }
        if readiness.status == "ready" {
            if startupPhase == .ready { acceptSnapshot(incoming); refresh(); return }
            pendingStartupTasks = incoming
            if startupPhase == .filling || startupPhase == .success { return }
            startupMessage = ""; startupPhase = .filling
            startupRing.isHidden = false; startupRing.update(1)
            let generation = startupGeneration
            // Finish the blue circle before changing to green and drawing the check.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { [weak self] in
                guard let self, self.startupGeneration == generation, self.startupPhase == .filling else { return }
                self.startupPhase = .success
                self.startupRing.update(1, complete: true)
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { [weak self] in
                    guard let self, self.startupGeneration == generation, self.startupPhase == .success else { return }
                    self.startupPhase = .ready
                    self.startupRing.suspend(); self.startupRing.isHidden = true
                    self.scroll.isHidden = false
                    self.tasks = []; self.finishing.removeAll()
                    self.acceptSnapshot(self.pendingStartupTasks)
                    self.pendingStartupTasks = []
                    self.refresh()
                }
            }
        } else {
            if startupPhase != .checking && startupPhase != .blocked { beginStartup() }
            pendingStartupTasks = []
            if readiness.status == "loading" {
                startupPhase = .checking; startupMessage = ""
                startupProgress = max(startupProgress, min(0.99, max(0, readiness.progress)))
                startupRing.isHidden = false; startupRing.update(startupProgress)
            } else {
                startupPhase = .blocked
                startupMessage = readiness.status == "disabled" ? "未开启任务共享" : "读取失败，正在重试…"
                startupRing.suspend(); startupRing.isHidden = true
            }
        }
        refresh()
    }

    func button(_ symbol: String, _ label: String, _ selector: Selector) -> NSButton {
        let button = NSButton(title: symbol, target: self, action: selector)
        button.font = .systemFont(ofSize: 15, weight: .medium)
        button.setAccessibilityLabel(L10n.t(label))
        button.setContentCompressionResistancePriority(.required, for: .horizontal)
        button.isBordered = false
        button.controlSize = .small
        button.toolTip = L10n.t(label)
        button.widthAnchor.constraint(equalToConstant: 20).isActive = true
        return button
    }

    func acceptSnapshot(_ incoming: [TaskSnapshot], now: Date = Date()) {
        for next in incoming {
            if shouldDisplayTask(next.status) { finishing.removeValue(forKey: next.key) }
            guard ["stopped", "completed", "failed"].contains(next.status),
                  let old = tasks.first(where: { $0.key == next.key }), old.roundIdentity == next.roundIdentity,
                  shouldDisplayTask(old.status), (next.status == "failed" || !old.progress.stale) else { continue }
            var ending = next
            let failed = next.status == "failed"
            ending.progress = failed ? old.progress : ProgressSnapshot(percent: 100, confidence: "reported", basis: "本轮已结束；不代表目标已独立验证", stale: false)
            // Failures retain their last progress, never masquerade as 100% completion.
            // Only observed active-to-terminal transitions get a hold; history stays hidden.
            let hold: TimeInterval = failed ? 5 : 6
            finishing[next.key] = (ending, now.addingTimeInterval(hold), failed)
            DispatchQueue.main.asyncAfter(deadline: .now() + hold + 0.05) { [weak self] in self?.refresh() }
        }
        finishing = finishing.filter { key, ending in
            guard ending.until > now else { return false }
            // A backend may omit a finished task before its visible five-second hold ends.
            guard let next = incoming.first(where: { $0.key == key }) else { return true }
            return next.roundIdentity == ending.task.roundIdentity && next.status == ending.task.status
        }
        tasks = incoming
        let displayed = displayableTasks(now: now)
        // Remember arrival order even across empty/partial refreshes; IDs never create rows.
        let known = Set(automaticTaskKeys)
        let newcomers = displayed.filter { !known.contains($0.key) }.sorted {
            if ($0.startedAt ?? 0) != ($1.startedAt ?? 0) { return ($0.startedAt ?? 0) < ($1.startedAt ?? 0) }
            return $0.key < $1.key
        }
        automaticTaskKeys.append(contentsOf: newcomers.map(\.key))
        // Keep current tasks regardless of age. A bounded recent history still
        // bridges empty/partial snapshots without retaining every past session.
        // Explicit user ordering is persisted separately and is never trimmed.
        if automaticTaskKeys.count > Self.inactiveOrderLimit + displayed.count {
            let active = Set(displayed.map(\.key))
            var remaining = Self.inactiveOrderLimit
            automaticTaskKeys = automaticTaskKeys.reversed().filter { key in
                if active.contains(key) { return true }
                guard remaining > 0 else { return false }
                remaining -= 1; return true
            }.reversed()
        }
        let rounds = Set(incoming.map(\.roundIdentity))
        if let draggedRound, !rounds.contains(draggedRound) { self.draggedRound = nil }
    }

    func completionDisplayed(_ task: TaskSnapshot, now: Date = Date()) {
        guard let ending = finishing[task.key], !ending.reachedFull,
              ending.task.roundIdentity == task.roundIdentity else { return }
        finishing[task.key] = (ending.task, now.addingTimeInterval(5), true)
        DispatchQueue.main.asyncAfter(deadline: .now() + 5.05) { [weak self] in self?.refresh() }
    }

    func displayableTasks(now: Date) -> [TaskSnapshot] {
        var visible = tasks.compactMap { task -> TaskSnapshot? in
            if shouldDisplayTask(task.status) { return task }
            if let ending = finishing[task.key], ending.until > now { return ending.task }
            return nil
        }
        let known = Set(tasks.map(\.key))
        visible.append(contentsOf: finishing.values.filter { $0.until > now && !known.contains($0.task.key) }.map(\.task))
        return visible
    }

    func visibleTasks(now: Date = Date()) -> [TaskSnapshot] {
        let displayed = displayableTasks(now: now)
        let visible = followedSource.map { source in displayed.filter { $0.source == source } } ?? displayed
        return visible.sorted { left, right in
            let leftPin = manualTaskKeys.firstIndex(of: left.key) ?? Int.max
            let rightPin = manualTaskKeys.firstIndex(of: right.key) ?? Int.max
            if leftPin != rightPin { return leftPin < rightPin }
            let leftArrival = automaticTaskKeys.firstIndex(of: left.key) ?? Int.max
            let rightArrival = automaticTaskKeys.firstIndex(of: right.key) ?? Int.max
            if leftArrival != rightArrival { return leftArrival < rightArrival }
            let leftStart = left.startedAt ?? 0
            let rightStart = right.startedAt ?? 0
            if leftStart != rightStart { return leftStart < rightStart }
            return left.key < right.key
        }
    }

    func showDragOutline(_ task: TaskSnapshot?) {
        draggedRound = task?.roundIdentity
        for row in rows.arrangedSubviews.compactMap({ $0 as? TaskRowView }) {
            row.setSelected(row.identifier?.rawValue == draggedRound)
        }
    }

    func pinTask(_ task: TaskSnapshot) {
        var order = visibleTasks().map(\.key)
        guard let index = order.firstIndex(of: task.key) else { return }
        order.remove(at: index); order.insert(task.key, at: 0)
        saveTaskOrder(order + manualTaskKeys.filter { !order.contains($0) })
        refresh()
        scroll.contentView.scroll(to: .zero)
        scroll.reflectScrolledClipView(scroll.contentView)
    }

    func beginTaskDrag(_ task: TaskSnapshot) {
        draggingTask = true
        showDragOutline(task)
        dragOriginalRows = rows.arrangedSubviews.compactMap { $0 as? TaskRowView }
    }

    func syncRenderedOrder() {
        lastRenderedKeys = rows.arrangedSubviews.compactMap { ($0 as? TaskRowView)?.taskKey }
        lastRows = "\(compactLayout)|" + lastRenderedKeys.joined(separator: "\n")
    }

    func moveTaskDrag(_ task: TaskSnapshot, to point: CGPoint) {
        guard draggingTask, scroll.bounds.contains(scroll.convert(point, from: nil)),
              let source = rows.arrangedSubviews.first(where: { $0.identifier?.rawValue == task.roundIdentity }),
              let oldIndex = rows.arrangedSubviews.firstIndex(of: source) else { return }
        let others = rows.arrangedSubviews.filter { $0 !== source }
        let y = rows.convert(point, from: nil).y
        let index = others.prefix { y > $0.frame.midY }.count
        guard oldIndex != index else { return }
        rows.layoutSubtreeIfNeeded()
        NSAnimationContext.runAnimationGroup { context in
            context.duration = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion ? 0 : 0.16
            context.allowsImplicitAnimation = true
            context.timingFunction = CAMediaTimingFunction(name: .easeOut)
            // Keep the grabbed view in the window so it continues receiving mouse events.
            rows.removeArrangedSubview(source)
            rows.insertArrangedSubview(source, at: index)
            rows.layoutSubtreeIfNeeded()
        }
        syncRenderedOrder()
    }

    func dropTask(_ task: TaskSnapshot, at point: CGPoint?) -> TaskRowView? {
        if draggingTask {
            if let point, scroll.bounds.contains(scroll.convert(point, from: nil)),
               visibleTasks().contains(where: { $0.roundIdentity == task.roundIdentity }) {
                moveTaskDrag(task, to: point)
                let order = rows.arrangedSubviews.compactMap { ($0 as? TaskRowView)?.taskKey }
                saveTaskOrder(order + manualTaskKeys.filter { !order.contains($0) })
            } else {
                // Outside the list is a cancelled move, including after autoscrolling.
                for row in dragOriginalRows { rows.removeArrangedSubview(row) }
                for row in dragOriginalRows { rows.addArrangedSubview(row) }
                syncRenderedOrder()
            }
        }
        draggingTask = false
        showDragOutline(nil)
        dragOriginalRows = []
        refresh()
        rows.layoutSubtreeIfNeeded()
        return rows.arrangedSubviews.compactMap { $0 as? TaskRowView }.first { $0.identifier?.rawValue == task.roundIdentity }
    }

    func configureInteraction(_ row: TaskRowView, task: TaskSnapshot) {
        row.taskKey = task.key
        row.identifier = NSUserInterfaceItemIdentifier(task.roundIdentity)
        row.setSelected(draggingTask && draggedRound == task.roundIdentity)
        row.onDragStart = { [weak self] in self?.beginTaskDrag(task) }
        row.onDragMove = { [weak self] point in self?.moveTaskDrag(task, to: point) }
        row.onDrop = { [weak self] point in self?.dropTask(task, at: point) }
        row.onPin = { [weak self] in self?.pinTask(task) }
    }

    func updateHeading(panelWidth: CGFloat) {
        let names = ["codex": "Codex", "claude": "Claude", "deepseek": "DeepSeek"]
        if startupPhase != .ready {
            heading.stringValue = followedSource.flatMap { names[$0] } ?? "OnTheWay"
            return
        }
        let nameRoom = panelWidth - 20 - 2 * TaskRowView.horizontalInset - 6 - TaskRowView.statusWidth
        let eightCharacters = ("设计任务进度工具..." as NSString).size(withAttributes: [.font: NSFont.systemFont(ofSize: 11)]).width
        let count = L10n.tasks(visibleTasks().count)
        heading.stringValue = compactLayout && nameRoom <= eightCharacters
            ? count : "\(followedSource.flatMap { names[$0] } ?? "OnTheWay") · \(count)"
    }

    func refresh() {
        for button in headerButtons {
            let label = L10n.t(button.title == "×" ? "收起到后台" : "最小化到菜单栏")
            button.toolTip = label; button.setAccessibilityLabel(label)
        }
        let visible = visibleTasks()
        updateHeading(panelWidth: panel.frame.width)
        guard !dragging && !draggingTask else { return }
        placePanel()
        guard hasVisiblePresentation else { return }
        if startupPhase != .ready {
            renderRows([])
            footer.stringValue = L10n.t(startupMessage)
            footer.isHidden = startupMessage.isEmpty
            return
        }
        renderRows(visible)
        footer.stringValue = ""
        footer.isHidden = true
    }

    func renderRows(_ visible: [TaskSnapshot], panelWidth: CGFloat? = nil) {
        guard !draggingTask, !tracksOcclusion || !occluded else { return }
        let width = panelWidth ?? panel.frame.width
        let needsResume = rows.arrangedSubviews.contains { ($0 as? TaskRowView)?.bar.animationSuspended == true }
        guard renderedWidth != width || renderedCompact != compactLayout || renderedLanguage != L10n.language || renderedTasks != visible || needsResume else { return }
        renderedWidth = width; renderedCompact = compactLayout; renderedLanguage = L10n.language; renderedTasks = visible
        rowUpdateCount += 1
        let measure: (String) -> CGFloat = { ($0 as NSString).size(withAttributes: [.font: NSFont.systemFont(ofSize: 11)]).width }
        let minimumNameWidth = visible.map { minimumTaskNameWidth($0.title, measure: measure) }.max() ?? 0
        let preferredNameWidth = visible.map { measure($0.title) }.max() ?? 0
        let signature = "\(compactLayout)|\(ProgressSkinCatalog.shared.current.laneHeight)|" + visible.map(\.key).joined(separator: "\n")
        if lastRows != signature || rows.arrangedSubviews.isEmpty {
            lastRows = signature
            let previousRows = Dictionary(uniqueKeysWithValues: zip(lastRenderedKeys, rows.arrangedSubviews.compactMap { $0 as? TaskRowView }))
            for view in rows.arrangedSubviews { rows.removeArrangedSubview(view); view.removeFromSuperview() }
            for task in visible { addRow(task, previous: previousRows[task.key], panelWidth: width) }
            lastRenderedKeys = visible.map(\.key)
            rows.layoutSubtreeIfNeeded()
        }
        for (view, task) in zip(rows.arrangedSubviews, visible) {
            guard let row = view as? TaskRowView else { continue }
            row.onCompletion = { [weak self] in self?.completionDisplayed(task) }
            configureInteraction(row, task: task)
            row.update(task, width: width - 20, minimumNameWidth: minimumNameWidth, preferredNameWidth: preferredNameWidth)
        }
    }

    func addRow(_ task: TaskSnapshot, previous: TaskRowView? = nil, panelWidth: CGFloat) {
        let row = TaskRowView(compact: compactLayout, previous: previous)
        rows.addArrangedSubview(row)
        row.widthAnchor.constraint(equalTo: rows.widthAnchor).isActive = true
        row.onCompletion = { [weak self] in self?.completionDisplayed(task) }
        configureInteraction(row, task: task)
        row.update(task, width: panelWidth - 20)
    }

    func minimumPanelWidth() -> CGFloat {
        let measure: (String) -> CGFloat = { ($0 as NSString).size(withAttributes: [.font: NSFont.systemFont(ofSize: 11)]).width }
        let countWidth = (L10n.tasks(visibleTasks().count) as NSString).size(withAttributes: [.font: NSFont.systemFont(ofSize: 10, weight: .semibold)]).width
        let headerMinimum = (20 + 3 * 4 + 2 * 20 + countWidth).rounded(.up)
        return max(headerMinimum, WindowPlacement.minimumCompactWidth, (visibleTasks().map { minimumTaskNameWidth($0.title, measure: measure) + TaskRowView.statusWidth + 26 + 2 * TaskRowView.horizontalInset }.max() ?? 96).rounded(.up))
    }

    func minimumPanelHeight(compact: Bool) -> CGFloat {
        if startupPhase != .ready { return 100 }
        return CGFloat(max(1, min(6, visibleTasks().count))) * TaskRowView.rowStride(compact: compact) + 40 + (footer.isHidden ? 0 : 16)
    }

    func resizePanel(to point: CGPoint, edges: ResizeEdges) {
        guard let original = resizeOrigin, let target = targetFrame,
              let screen = NSScreen.screens.map(\.visibleFrame).max(by: { $0.intersection(original.frame).width < $1.intersection(original.frame).width }),
              let placement = WindowPlacement.resized(original: original, delta: CGPoint(x: point.x - resizeStart.x, y: point.y - resizeStart.y), edges: edges, target: target, screen: screen, minimumWidth: minimumPanelWidth(), minimumHeight: { self.minimumPanelHeight(compact: $0) }, obstacles: agentFrames) else { return }
        manualSize = placement.frame.size
        preferredEdge = placement.edge
        restingPlacement = placement; restingTarget = target
        applyPlacement(placement)
    }

    func panelSize(compact: Bool) -> CGSize {
        if let manualSize {
            return CGSize(width: max(minimumPanelWidth(), manualSize.width), height: max(minimumPanelHeight(compact: compact), manualSize.height))
        }
        if startupPhase != .ready { return NSSize(width: 320, height: 100) }
        let height = CGFloat(max(1, min(6, visibleTasks().count))) * TaskRowView.rowStride(compact: compact)
        let titleWidth = visibleTasks().map { ($0.title as NSString).size(withAttributes: [.font: NSFont.systemFont(ofSize: 11)]).width + TaskRowView.statusWidth - 44 }.max() ?? 0
        return NSSize(width: max(320, titleWidth.rounded(.up) + 208 + 2 * TaskRowView.horizontalInset), height: height + 40 + (footer.isHidden ? 0 : 16))
    }

    func source(for app: NSRunningApplication) -> String? {
        DesktopAgent.source(bundleID: app.bundleIdentifier)
    }

    func followWindow(windows suppliedWindows: [[String: Any]]? = nil, apps suppliedApps: [NSRunningApplication]? = nil) {
        guard !choosingAgent, !dragging, !draggingTask, displayEnabled, !minimized else { return }
        let windows = suppliedWindows ?? (CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? [])
        if let panelSource {
            // Fixed platform, independent of whichever Agent happens to be frontmost.
            let apps = suppliedApps ?? NSWorkspace.shared.runningApplications
            let pids = Set(apps.filter { source(for: $0) == panelSource }.map { Int($0.processIdentifier) })
            let candidates = windows.filter {
                pids.contains($0[kCGWindowOwnerPID as String] as? Int ?? -1) &&
                ($0[kCGWindowLayer as String] as? Int) == 0 &&
                (($0[kCGWindowBounds as String] as? [String: Double])?["Width"] ?? 0) > 250 &&
                (($0[kCGWindowBounds as String] as? [String: Double])?["Height"] ?? 0) > 160
            }
            let chosen = candidates.first { ($0[kCGWindowNumber as String] as? Int) == selectedWindowNumber } ?? candidates.first
            followedPID = (chosen?[kCGWindowOwnerPID as String] as? Int).map { pid_t($0) }
            selectedWindowNumber = chosen?[kCGWindowNumber as String] as? Int
            agentSelectionLocked = true
        }
        if !agentSelectionLocked, let front = NSWorkspace.shared.frontmostApplication, let platform = source(for: front), followedPID != front.processIdentifier {
            followedPID = front.processIdentifier; followedSource = platform; preferredEdge = nil; edgeFraction = 0.5; restingPlacement = nil
            refresh()
        }
        if !agentSelectionLocked, followedPID == nil, let first = NSWorkspace.shared.runningApplications.first(where: { source(for: $0) != nil }) {
            followedPID = first.processIdentifier; followedSource = source(for: first)
        }
        guard let pid = followedPID,
              let window = windows.first(where: { ($0[kCGWindowOwnerPID as String] as? Int) == Int(pid) && (selectedWindowNumber == nil || ($0[kCGWindowNumber as String] as? Int) == selectedWindowNumber) && ($0[kCGWindowLayer as String] as? Int) == 0 && (($0[kCGWindowBounds as String] as? [String: Double])?["Width"] ?? 0) > 250 && (($0[kCGWindowBounds as String] as? [String: Double])?["Height"] ?? 0) > 160 }),
              let bounds = window[kCGWindowBounds as String] as? [String: Double],
              let x = bounds["X"], let y = bounds["Y"], let width = bounds["Width"], let height = bounds["Height"] else {
            targetFrame = nil; targetWindowNumber = nil; hidePanel(); return
        }
        targetWindowNumber = window[kCGWindowNumber as String] as? Int
        let top = NSScreen.screens.first?.frame.maxY ?? 0
        targetFrame = CGRect(x: x, y: top - y - height, width: width, height: height)
        // Other Agent windows behind this host must not block dragging around its perimeter.
        // The normal window level handles occlusion by foreground apps.
        agentFrames = [targetFrame!]
        placePanel()
        reconcileOcclusion(windows: windows)
    }

    // Reuse the already-read window list. Some desktop/capture configurations
    // report a fully covered window as visible. Only full interior coverage by
    // an ordinary, fully opaque window is used as a conservative fallback.
    func reconcileOcclusion(windows: [[String: Any]]) {
        guard tracksOcclusion, let panel, panel.isVisible,
              let index = windows.firstIndex(where: { ($0[kCGWindowNumber as String] as? Int) == panel.windowNumber }) else { return }
        let top = NSScreen.screens.first?.frame.maxY ?? 0
        let frame = CGRect(x: panel.frame.minX, y: top - panel.frame.maxY, width: panel.frame.width, height: panel.frame.height)
        fullyCoveredByWindow = windows.prefix(index).contains { entry in
            guard (entry[kCGWindowLayer as String] as? Int) == 0,
                  (entry[kCGWindowAlpha as String] as? Double ?? 0) >= 0.99,
                  let b = entry[kCGWindowBounds as String] as? [String: Double],
                  let x = b["X"], let y = b["Y"], let w = b["Width"], let h = b["Height"], w > 16, h > 48 else { return false }
            // Exclude rounded borders and titlebar areas from the cover region.
            return CGRect(x: x + 8, y: y + 40, width: w - 16, height: h - 48).contains(frame)
        }
        setOccluded(fullyCoveredByWindow || !panel.occlusionState.contains(.visible))
    }

    func hidePanel() {
        if tracksOcclusion { requireFreshSnapshot() }
        panel.orderOut(nil)
        suspendPresentation()
    }

    func suspendPresentation() {
        renderedWidth = nil
        renderedTasks.removeAll(keepingCapacity: false)
        startupRing.suspend()
        for row in rows.arrangedSubviews { (row as? TaskRowView)?.bar.suspendAnimation() }
    }

    func requireFreshSnapshot(invalidate: Bool = false) {
        guard !awaitingFreshSnapshot else { if invalidate { resumeGeneration += 1 }; return }
        awaitingFreshSnapshot = true; resumeGeneration += 1
        finishing.removeAll()
        scroll.isHidden = true
        suspendPresentation()
    }

    func setOccluded(_ value: Bool) {
        guard occluded != value else { return }
        occluded = value
        if value { requireFreshSnapshot(invalidate: true); suspendPresentation() }
        else if displayEnabled && !minimized {
            // Hidden state is kept current by the local stream. Resume immediately;
            // reconciliation is asynchronous and never shows a loading screen.
            requireFreshSnapshot()
            resumePresentation()
        }
        presentationChanged?()
    }

    func resumePresentation() {
        if startupPhase == .ready {
            finishing.removeAll()
            startupRing.suspend(); startupRing.isHidden = true; scroll.isHidden = false
            refresh()
        }
    }

    func completeResume(generation: Int) {
        guard awaitingFreshSnapshot, generation == resumeGeneration, hasVisiblePresentation else { return }
        awaitingFreshSnapshot = false
        tasks = []; finishing.removeAll()
        if startupPhase == .ready {
            startupRing.suspend(); startupRing.isHidden = true; scroll.isHidden = false
        }
    }

    func placePanel() {
        guard !choosingAgent, !dragging, !draggingTask else { return }
        guard displayEnabled && !minimized else {
            hidePanel()
            return
        }
        guard let target = targetFrame else { hidePanel(); return }
        let placement: DockPlacement?
        if let edge = preferredEdge {
            let horizontal = edge == .top || edge == .bottom
            let offset = restingPlacement.flatMap { resting in restingTarget.map { old in horizontal ? resting.frame.minX - old.minX : resting.frame.minY - old.minY } }
            placement = WindowPlacement.pinned(target: target, screens: NSScreen.screens.map(\.visibleFrame), size: panelSize(compact: false), compactHeight: panelSize(compact: true).height, edge: edge, fraction: edgeFraction, alongOffset: offset, obstacles: agentFrames, minimumWidth: minimumPanelWidth(), limitBottomWidth: manualSize == nil)
        } else {
            placement = WindowPlacement.resolve(target: target, screens: NSScreen.screens.map(\.visibleFrame), size: panelSize(compact: false), compactHeight: panelSize(compact: true).height, obstacles: agentFrames, minimumWidth: minimumPanelWidth(), limitBottomWidth: manualSize == nil)
        }
        guard let placement else {
            hidePanel()
            return
        }
        applyPlacement(placement)
    }

    func applyPlacement(_ placement: DockPlacement) {
        currentPlacement = placement
        // Once shown beside the host, retain that side even if space below later opens up.
        if preferredEdge == nil && (placement.edge == .left || placement.edge == .right) {
            preferredEdge = placement.edge
            restingPlacement = placement
            restingTarget = targetFrame
        }
        if let target = targetFrame {
            let horizontal = placement.edge == .top || placement.edge == .bottom
            edgeFraction = min(1, max(0, horizontal
                ? (placement.frame.minX - target.minX) / max(1, target.width - placement.frame.width)
                : (placement.frame.minY - target.minY) / max(1, target.height - placement.frame.height)))
        }
        compactLayout = placement.compact
        updateHeading(panelWidth: placement.frame.width)
        scrollHeight.constant = min(CGFloat(max(1, min(6, visibleTasks().count))) * TaskRowView.rowStride(compact: compactLayout), max(28, placement.frame.height - 40 - (footer.isHidden ? 0 : 16)))
        // Update fixed text widths before resizing: AppKit otherwise derives a minimum
        // window width from the previous layout and refuses the requested shrink.
        renderRows(visibleTasks(), panelWidth: placement.frame.width)
        if panel.frame != placement.frame { panel.setFrame(placement.frame, display: true); panel.invalidateCursorRects(for: panel.contentView!) }
        // Normal-level ordering keeps the companion beside its host in the window stack.
        // Do not raise it above unrelated windows when polling or restoring it.
        if let targetWindowNumber { panel.order(.above, relativeTo: targetWindowNumber) }
        else if !panel.isVisible { panel.orderBack(nil) }
    }

    func showError(_ message: String) {
        if startupPhase != .ready {
            startupGeneration += 1; startupPhase = .blocked; startupMessage = message
            startupRing.suspend(); startupRing.isHidden = true
        }
        footer.stringValue = L10n.t(message); footer.toolTip = L10n.t(message); footer.isHidden = false; placePanel()
    }
    @objc func minimizePanel() { minimized = true; refresh(); presentationChanged?() }
    @objc func closePanel() { minimizePanel() }
    @objc func showPanel() {
        if tracksOcclusion { requireFreshSnapshot() }
        displayEnabled = true; minimized = false; followWindow(); resumePresentation(); refresh(); presentationChanged?()
    }
    @objc func quit() { terminateApplication() }

}

// NSMenu's standard action closes tracking. A menu item view receives clicks
// directly, so toggles can update in place while AppKit still handles outside clicks.
final class PersistentMenuItemView: NSView {
    private weak var item: NSMenuItem?
    private let checkable: Bool
    private var hovering = false
    private var hoverArea: NSTrackingArea?

    // AppKit positions custom views inside an inset container. Native menu-cell
    // metrics are in menu coordinates, not this view's coordinates.
    var titleInset: CGFloat {
        guard let item else { return 0 }
        let cell = NSMenuItemCell(textCell: item.title)
        cell.menuItem = item
        cell.font = item.menu?.font ?? NSFont.menuFont(ofSize: 0)
        cell.calcSize()
        let container = window?.contentView
        let menuBounds = container?.bounds ?? bounds
        var titleRect = cell.titleRect(forBounds: menuBounds)
        // Current AppKit omits the unused state gutter in menus without checkmarks.
        // NSMenuItemCell still reports the legacy 26pt origin; the real menu uses
        // 16pt (verified against the native rows in the Retina menu screenshot).
        // Menus with checked skin/agent rows retain the state gutter for every row.
        let hasStateColumn = item.menu?.items.contains { ($0.view as? PersistentMenuItemView)?.checkable == true || $0.state != .off } ?? checkable
        if !hasStateColumn { titleRect.origin.x -= 10 }
        guard let container else { return titleRect.minX - bounds.minX }
        return convert(titleRect.origin, from: container).x - bounds.minX
    }

    init(item: NSMenuItem, checkable: Bool) {
        self.item = item
        self.checkable = checkable
        let title = item.title
        let width = (title as NSString).size(withAttributes: [.font: NSFont.menuFont(ofSize: 0)]).width + 48
        super.init(frame: CGRect(x: 0, y: 0, width: max(150, width.rounded(.up)), height: 26))
        autoresizingMask = [.width]
        setAccessibilityElement(true)
        setAccessibilityRole(checkable ? .checkBox : .button)
        setAccessibilityLabel(title)
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let hoverArea { removeTrackingArea(hoverArea) }
        let area = NSTrackingArea(rect: bounds, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self)
        addTrackingArea(area); hoverArea = area
    }
    override func viewDidMoveToWindow() { super.viewDidMoveToWindow(); hovering = false; synchronize() }
    override func mouseEntered(with event: NSEvent) { hovering = true; needsDisplay = true }
    override func mouseExited(with event: NSEvent) { hovering = false; needsDisplay = true }
    override func mouseDown(with event: NSEvent) { }
    override func mouseUp(with event: NSEvent) {
        if bounds.contains(convert(event.locationInWindow, from: nil)) { _ = activate() }
    }
    override func accessibilityPerformPress() -> Bool { activate() }
    @discardableResult func activate() -> Bool {
        guard let item, item.isEnabled, let action = item.action else { return false }
        let result = NSApp.sendAction(action, to: item.target, from: item)
        synchronize()
        return result
    }
    func synchronize() {
        guard let item else { return }
        setAccessibilityLabel(item.title)
        setAccessibilityEnabled(item.isEnabled)
        if checkable { setAccessibilityValue(item.state == .on ? 1 : 0) }
        toolTip = item.toolTip
        needsDisplay = true
    }
    override func draw(_ dirtyRect: NSRect) {
        guard let item else { return }
        let selected = hovering && item.isEnabled
        if selected {
            NSColor.selectedContentBackgroundColor.setFill()
            NSBezierPath(roundedRect: bounds.insetBy(dx: 4, dy: 1), xRadius: 4, yRadius: 4).fill()
        }
        let color = item.isEnabled ? (selected ? NSColor.selectedMenuItemTextColor : .labelColor) : .disabledControlTextColor
        if item.state == .on {
            color.setStroke()
            let tick = NSBezierPath()
            tick.lineWidth = 1.6; tick.lineCapStyle = .round; tick.lineJoinStyle = .round
            tick.move(to: CGPoint(x: 10, y: bounds.midY))
            tick.line(to: CGPoint(x: 13, y: bounds.midY - 3))
            tick.line(to: CGPoint(x: 19, y: bounds.midY + 4))
            tick.stroke()
        }
        let attributes: [NSAttributedString.Key: Any] = [.font: NSFont.menuFont(ofSize: 0), .foregroundColor: color]
        let size = (item.title as NSString).size(withAttributes: attributes)
        (item.title as NSString).draw(at: CGPoint(x: titleInset, y: (bounds.height - size.height) / 2), withAttributes: attributes)
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    static let workAgents = DesktopAgent.choices
    static let enabledAgentsKey = "enabledAgents.v1"
    static let floatingWindowsKey = "floatingWindows.v1"
    let preferences: UserDefaults?
    var enabledSources: Set<String>
    private(set) var floatingWindowsEnabled: Bool
    var consentReader: (() -> SharingConsent?)?
    var authorizedSources: Set<String> { sharingConsent()?.allowedSources ?? [] }
    var autoLaunchIssue: String?
    private(set) var snapshotUpdateCount = 0
    var panels: [String: AgentPanelController] = [:]
    var latestTasks: [TaskSnapshot] = []
    var latestSources: [String: SourceReadiness] = [:]
    var mainWindow: DashboardWindowController?
    private var wantsMainWindow = false
    var observesStartup = false
    var statusItem: NSStatusItem!
    var menu: NSMenu!
    var workAgentMenu: NSMenu!
    var autoLaunchItem: NSMenuItem!
    var autoLaunchMenu: NSMenu!
    var skinMenu: NSMenu!
    var languageMenu: NSMenu!
    var service: Process?
    var timer: Timer?
    var followTimer: Timer?
    var config: Configuration?
    var loading = false
    private var needsImmediatePoll = false
    let taskStream = TaskStream()
    private var latestSnapshotTime: Double = 0
    private var workspaceObservers: [NSObjectProtocol] = []
    private var languageObserver: NSObjectProtocol?
    private var orderObserver: NSObjectProtocol?
    var pollInterval: TimeInterval { mainWindow?.isPresenting == true || panels.values.contains(where: { $0.hasVisiblePresentation }) ? 1 : 3 }
    static func opensMainWindow(arguments: [String]) -> Bool { !arguments.contains("--background") }
    var terminateApplication: () -> Void = { NSApp.terminate(nil) }
    // Injected in tests; production uses one shared, event-driven login helper.
    var initializeAutoLaunchSources: (Set<String>) throws -> Void = { try AgentAutoLaunch.initializeDefaults(authorizedSources: $0) }
    var readAutoLaunchSources: () -> Set<String> = { AgentAutoLaunch.selectedSources }
    var writeAutoLaunchSources: (Set<String>) throws -> Void = { try AgentAutoLaunch.setSources($0) }

    init(preferences: UserDefaults? = .standard, defaultSources: Set<String> = []) {
        self.preferences = preferences
        enabledSources = Set(preferences?.stringArray(forKey: Self.enabledAgentsKey) ?? Array(defaultSources)).intersection(DesktopAgent.sources)
        floatingWindowsEnabled = preferences?.object(forKey: Self.floatingWindowsKey) as? Bool ?? true
        super.init()
        languageObserver = NotificationCenter.default.addObserver(forName: .onTheWayLanguageChanged, object: nil, queue: .main) { [weak self] _ in self?.languageDidChange() }
        orderObserver = NotificationCenter.default.addObserver(forName: .onTheWayOrderChanged, object: nil, queue: .main) { [weak self] _ in self?.mainWindow?.updateFromOwner() }
    }

    deinit {
        if let languageObserver { NotificationCenter.default.removeObserver(languageObserver) }
        if let orderObserver { NotificationCenter.default.removeObserver(orderObserver) }
    }
    func languageDidChange() {
        if menu != nil {
            for item in menu.items {
                if let key = item.identifier?.rawValue { item.title = L10n.t(key); item.submenu?.title = item.title }
            }
            statusItem.button?.setAccessibilityLabel(L10n.t("OnTheWay 菜单"))
            statusItem.button?.toolTip = L10n.t("OnTheWay · 显示或隐藏悬浮窗")
            rebuildSkinMenu()
            for item in skinMenu.items {
                if item.action == #selector(openSkinFolder) { item.title = L10n.t("打开自定义Mode文件夹") }
                if item.action == #selector(reloadSkins) {
                    item.title = L10n.t("刷新Mode列表")
                    item.toolTip = L10n.t("重新读取本地皮肤配置，更新新增或修改的皮肤，无需重启应用。")
                    item.view?.toolTip = item.toolTip
                }
            }
            menuNeedsUpdate(menu)
        }
        for controller in panels.values { controller.refresh() }
        mainWindow?.languageDidChange()
    }
    func taskOrder(for source: String) -> [String] {
        panels[source]?.manualTaskKeys ?? preferences?.stringArray(forKey: AgentPanelController.taskOrderKey + "." + source) ?? []
    }
    func saveTaskOrder(_ order: [String], source: String) {
        preferences?.set(order, forKey: AgentPanelController.taskOrderKey + "." + source)
        if let panel = panels[source] { panel.saveTaskOrder(order); panel.refresh() }
        mainWindow?.updateFromOwner()
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.regular)
        observesStartup = true
        // Resolve consent before creating panels or registering any login item.
        config = try? Configuration.load(applicationURL: Bundle.main.bundleURL)
        reconcileAuthorizationOnLaunch()
        taskStream.onSnapshot = { [weak self] snapshot in self?.receive(snapshot) }
        makeMenu()
        restorePanels()
        followPanels()
        scheduleFollow()
        for name in [NSWorkspace.didActivateApplicationNotification, NSWorkspace.activeSpaceDidChangeNotification, NSWorkspace.didWakeNotification] {
            workspaceObservers.append(NSWorkspace.shared.notificationCenter.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                guard let self else { return }
                if name == NSWorkspace.didWakeNotification {
                    for panel in self.panels.values { panel.requireFreshSnapshot(invalidate: true) }
                }
                self.followPanels(); self.presentationDidChange()
            })
        }
        do {
            config = try Configuration.load(applicationURL: Bundle.main.bundleURL)
            try startService()
            poll()
            if shouldRequestSharing(background: CommandLine.arguments.contains("--background")) {
                DispatchQueue.main.async { [weak self] in self?.configureSharing() }
            }
        } catch { showError(L10n.t("本地服务启动失败，请检查应用是否完整及文件访问权限。", "The local service could not start. Check the app installation and file access permissions.")) }
        if wantsMainWindow || Self.opensMainWindow(arguments: CommandLine.arguments) { showMainWindow() }
    }

    @discardableResult func ensurePanel(for source: String) -> AgentPanelController {
        if let controller = panels[source] { return controller }
        let controller = AgentPanelController(source: source, orderDefaults: preferences)
        controller.terminateApplication = { [weak self] in self?.quit() }
        controller.makePanel()
        controller.minimized = !floatingWindowsEnabled
        controller.tracksOcclusion = observesStartup
        controller.presentationChanged = { [weak self] in
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                let active = self.enabledSources.compactMap { self.panels[$0] }
                if !active.isEmpty {
                    self.floatingWindowsEnabled = active.contains { !$0.minimized }
                    self.preferences?.set(self.floatingWindowsEnabled, forKey: Self.floatingWindowsKey)
                }
                self.mainWindow?.synchronizeNavigation()
                self.presentationDidChange()
            }
        }
        controller.panel.contentView?.menu = menu
        if observesStartup {
            controller.beginStartup()
            if let state = latestSources[source] { controller.acceptVerifiedSnapshot(latestTasks.filter { $0.source == source }, readiness: state) }
        } else { controller.acceptSnapshot(latestTasks.filter { $0.source == source }) }
        panels[source] = controller
        return controller
    }

    func restorePanels() {
        for source in enabledSources { ensurePanel(for: source).displayEnabled = true }
    }

    func setAgentEnabled(_ source: String, enabled: Bool) {
        guard DesktopAgent.sources.contains(source) else { return }
        if enabled && !authorizedSources.contains(source) { return }
        if enabled {
            enabledSources.insert(source)
            let controller = ensurePanel(for: source)
            controller.displayEnabled = true
            if floatingWindowsEnabled { controller.showPanel() }
            else { controller.minimizePanel() }
        } else {
            enabledSources.remove(source)
            if let controller = panels[source] {
                controller.displayEnabled = false
                controller.refresh()
            }
        }
        preferences?.set(enabledSources.sorted(), forKey: Self.enabledAgentsKey)
        if menu != nil { menuNeedsUpdate(menu) }
    }

    func followPanels() {
        guard enabledSources.contains(where: { panels[$0]?.displayEnabled == true && panels[$0]?.minimized == false }) else { return }
        let windows = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []
        let apps = NSWorkspace.shared.runningApplications
        for source in enabledSources { panels[source]?.followWindow(windows: windows, apps: apps) }
    }

    func scheduleFollow() {
        guard observesStartup else { return }
        followTimer?.invalidate()
        // A deliberate hide needs no window enumeration timer. Restoring or a
        // workspace event re-arms following; task streaming remains connected.
        guard enabledSources.contains(where: { panels[$0]?.minimized == false }) else { return }
        followTimer = Timer.scheduledTimer(withTimeInterval: pollInterval == 1 ? 0.5 : 2, repeats: false) { [weak self] _ in
            self?.followPanels(); self?.scheduleFollow()
        }
    }

    func schedulePoll() {
        guard observesStartup else { return }
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: pollInterval, repeats: false) { [weak self] _ in self?.poll() }
    }

    func presentationDidChange() {
        guard observesStartup else { return }
        scheduleFollow()
        if mainWindow?.isPresenting == true || panels.values.contains(where: { $0.hasVisiblePresentation && $0.awaitingFreshSnapshot }) {
            needsImmediatePoll = true
            if !loading { poll() }
        } else { schedulePoll() }
    }

    func distributeSnapshot(_ tasks: [TaskSnapshot], now: Date = Date(), sources: [String: SourceReadiness]? = nil, resumeGenerations: [String: Int] = [:]) {
        snapshotUpdateCount += 1
        latestTasks = tasks
        if let sources { latestSources = sources }
        for (source, controller) in panels {
            if observesStartup {
                if latestSources[source]?.status == "ready", let generation = resumeGenerations[source] {
                    controller.completeResume(generation: generation)
                }
                controller.acceptVerifiedSnapshot(tasks.filter { $0.source == source }, readiness: latestSources[source] ?? SourceReadiness(status: "loading", progress: 0))
            } else {
                controller.acceptSnapshot(tasks.filter { $0.source == source }, now: now)
                controller.refresh()
            }
        }
        mainWindow?.updateFromOwner()
    }

    func makeMenu() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        statusItem.autosaveName = "OnTheWay.status"
        statusItem.button?.image = BrandLogo.menuImage()
        statusItem.button?.title = ""
        statusItem.button?.setAccessibilityLabel(L10n.t("OnTheWay 菜单"))
        statusItem.button?.toolTip = L10n.t("OnTheWay · 显示或隐藏悬浮窗")
        menu = NSMenu()
        menu.autoenablesItems = false
        menu.delegate = self
        let visibilityItem = localizedMenuItem(withTitle: "显示悬浮窗", action: #selector(showPanel), keyEquivalent: "")
        visibilityItem.view = PersistentMenuItemView(item: visibilityItem, checkable: false)
        let switchAgent = localizedMenuItem(withTitle: "选择工作Agent", action: nil, keyEquivalent: "")
        workAgentMenu = agentSubmenu(title: L10n.t("选择工作Agent"), action: #selector(chooseWorkAgent(_:)))
        switchAgent.submenu = workAgentMenu
        autoLaunchItem = localizedMenuItem(withTitle: "伴随工作Agent自启动", action: nil, keyEquivalent: "")
        autoLaunchMenu = agentSubmenu(title: L10n.t("伴随工作Agent自启动"), action: #selector(toggleAutoLaunch(_:)))
        autoLaunchItem.submenu = autoLaunchMenu
        let skinItem = localizedMenuItem(withTitle: "选择进度条Mode", action: nil, keyEquivalent: "")
        skinMenu = NSMenu(title: L10n.t("选择进度条Mode"))
        skinMenu.delegate = self
        skinItem.submenu = skinMenu
        localizedMenuItem(withTitle: "本机任务共享与授权", action: #selector(configureSharing), keyEquivalent: "")
        let languageItem = localizedMenuItem(withTitle: "语言设置（Language Settings）", action: nil, keyEquivalent: "")
        languageMenu = NSMenu(title: languageItem.title); languageMenu.delegate = self; languageItem.submenu = languageMenu
        for (code, title) in [("zh-Hans", "简体中文"), ("en", "English")] {
            let item = languageMenu.addItem(withTitle: title, action: #selector(chooseLanguage(_:)), keyEquivalent: "")
            item.representedObject = code; item.target = self
            item.view = PersistentMenuItemView(item: item, checkable: true)
        }
        rebuildSkinMenu()
        menu.addItem(NSMenuItem.separator())
        localizedMenuItem(withTitle: "退出 OnTheWay", action: #selector(quit), keyEquivalent: "q")
        for item in menu.items where item.submenu == nil { item.target = self }
        statusItem.menu = menu
        statusItem.isVisible = true
        for controller in panels.values { controller.panel.contentView?.menu = menu }
        menuNeedsUpdate(menu)
    }

    @discardableResult private func localizedMenuItem(withTitle title: String, action: Selector?, keyEquivalent: String) -> NSMenuItem {
        let item = menu.addItem(withTitle: L10n.t(title), action: action, keyEquivalent: keyEquivalent)
        item.identifier = NSUserInterfaceItemIdentifier(title)
        return item
    }
    @objc func chooseLanguage(_ sender: NSMenuItem) {
        guard let code = sender.representedObject as? String else { return }
        L10n.setLanguage(code)
    }

    func agentSubmenu(title: String, action: Selector) -> NSMenu {
        let submenu = NSMenu(title: title)
        submenu.delegate = self
        for (source, name) in Self.workAgents {
            let item = submenu.addItem(withTitle: name, action: action, keyEquivalent: "")
            item.representedObject = source
            item.target = self
            item.view = PersistentMenuItemView(item: item, checkable: true)
        }
        return submenu
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        for item in languageMenu.items { item.state = item.representedObject as? String == L10n.language ? .on : .off }
        for item in workAgentMenu.items { item.state = enabledSources.contains(item.representedObject as? String ?? "") ? .on : .off }
        let autoSources = readAutoLaunchSources().intersection(authorizedSources)
        for item in autoLaunchMenu.items { item.state = autoSources.contains(item.representedObject as? String ?? "") ? .on : .off }
        for item in workAgentMenu.items + autoLaunchMenu.items {
            item.isEnabled = authorizedSources.contains(item.representedObject as? String ?? "")
        }
        for item in skinMenu.items where item.representedObject is String {
            item.state = item.representedObject as? String == ProgressSkinCatalog.shared.current.id ? .on : .off
        }
        autoLaunchItem.toolTip = L10n.t(AgentAutoLaunch.needsApproval ? "已选择，等待系统登录项允许" : "勾选可伴随启动的 Agent；再次点击取消")
        guard let item = self.menu.items.first else { return }
        let active = enabledSources.compactMap { panels[$0] }
        // If one window was minimized, offer restoration without hiding the other windows.
        let canHide = !active.isEmpty && active.allSatisfy { !$0.minimized } && active.contains { $0.panel.isVisible }
        item.title = L10n.t(canHide ? "隐藏悬浮窗" : "显示悬浮窗")
        item.action = canHide ? #selector(minimizePanel) : #selector(showPanel)
        item.isEnabled = !enabledSources.isEmpty
        for entry in self.menu.items + workAgentMenu.items + autoLaunchMenu.items + skinMenu.items + languageMenu.items {
            (entry.view as? PersistentMenuItemView)?.synchronize()
        }
        mainWindow?.synchronizeNavigation()
    }

    func rebuildSkinMenu() {
        let definitions = ProgressSkinCatalog.shared.skins
        let ids = Set(definitions.map(\.id))
        for item in skinMenu.items {
            if let id = item.representedObject as? String, !ids.contains(id) { skinMenu.removeItem(item) }
        }
        for (index, skin) in definitions.enumerated() {
            if let existing = skinMenu.items.first(where: { $0.representedObject as? String == skin.id }) {
                if skinMenu.index(of: existing) != index { skinMenu.removeItem(existing); skinMenu.insertItem(existing, at: index) }
                if existing.title != L10n.modeName(id: skin.id, name: skin.name) {
                    existing.title = L10n.modeName(id: skin.id, name: skin.name)
                    existing.view = PersistentMenuItemView(item: existing, checkable: true)
                }
            } else {
                let item = NSMenuItem(title: L10n.modeName(id: skin.id, name: skin.name), action: #selector(chooseSkin(_:)), keyEquivalent: "")
                item.target = self; item.representedObject = skin.id
                item.view = PersistentMenuItemView(item: item, checkable: true)
                skinMenu.insertItem(item, at: index)
            }
        }
        if !skinMenu.items.contains(where: { $0.action == #selector(reloadSkins) }) {
            skinMenu.addItem(.separator())
            let folder = skinMenu.addItem(withTitle: L10n.t("打开自定义Mode文件夹"), action: #selector(openSkinFolder), keyEquivalent: "")
            folder.target = self
            let reload = skinMenu.addItem(withTitle: L10n.t("刷新Mode列表"), action: #selector(reloadSkins), keyEquivalent: "")
            reload.target = self
            reload.toolTip = L10n.t("重新读取本地皮肤配置，更新新增或修改的皮肤，无需重启应用。")
            reload.view = PersistentMenuItemView(item: reload, checkable: false)
            reload.view?.toolTip = reload.toolTip
        }
    }
    @objc func chooseSkin(_ sender: NSMenuItem) {
        guard let id = sender.representedObject as? String else { return }
        _ = ProgressSkinCatalog.shared.select(id)
        menuNeedsUpdate(menu)
    }
    @objc func openSkinFolder() {
        do {
            let folder = ProgressSkinCatalog.shared.customDirectory
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            NSWorkspace.shared.open(folder)
        } catch { showSkinIssue("无法打开自定义Mode文件夹，请检查本机目录权限。") }
    }
    @objc func reloadSkins() {
        ProgressSkinCatalog.shared.reload()
        rebuildSkinMenu(); menuNeedsUpdate(menu); mainWindow?.modesDidReload()
        if !ProgressSkinCatalog.shared.issues.isEmpty { showSkinIssue(ProgressSkinCatalog.shared.issues.joined(separator: "\n")) }
    }
    private func showSkinIssue(_ message: String) {
        menu.cancelTracking()
        let alert = BrandLogo.alert()
        alert.messageText = L10n.t("部分皮肤未能加载")
        alert.informativeText = L10n.t(message)
        alert.addButton(withTitle: L10n.t("知道了"))
        alert.runModal()
    }

    @objc func chooseWorkAgent(_ sender: NSMenuItem) {
        guard let source = sender.representedObject as? String else { return }
        setAgentEnabled(source, enabled: !enabledSources.contains(source))
    }
    @objc func minimizePanel() {
        setFloatingWindowsEnabled(false)
    }
    @objc func showPanel() {
        setFloatingWindowsEnabled(true)
    }
    func setFloatingWindowsEnabled(_ enabled: Bool) {
        floatingWindowsEnabled = enabled
        preferences?.set(enabled, forKey: Self.floatingWindowsKey)
        for source in enabledSources {
            let controller = ensurePanel(for: source)
            if enabled { controller.showPanel() } else { controller.minimizePanel() }
        }
        if menu != nil { menuNeedsUpdate(menu) }
        mainWindow?.synchronizeNavigation()
        presentationDidChange()
    }
    @objc func quit() { terminateApplication() }
    func showError(_ message: String) {
        for source in enabledSources { panels[source]?.showError(message) }
        mainWindow?.summary.stringValue = L10n.t(message)
    }

    @objc func toggleAutoLaunch(_ sender: NSMenuItem) {
        guard let source = sender.representedObject as? String, DesktopAgent.sources.contains(source) else { return }
        var selected = readAutoLaunchSources().intersection(authorizedSources)
        guard selected.contains(source) || authorizedSources.contains(source) else { return }
        if !selected.insert(source).inserted { selected.remove(source) }
        do {
            try writeAutoLaunchSources(selected)
            autoLaunchIssue = nil
            menuNeedsUpdate(menu)
            if !selected.isEmpty && AgentAutoLaunch.needsApproval {
                menu.cancelTracking()
                let alert = BrandLogo.alert()
                alert.messageText = L10n.t("请允许 OnTheWay 后台启动监听")
                alert.informativeText = L10n.t("在系统设置的登录项中允许后，打开勾选的工作 Agent 才能自动启动 OnTheWay。此监听不读取任务内容。")
                alert.addButton(withTitle: L10n.t("打开系统设置"))
                alert.addButton(withTitle: L10n.t("稍后"))
                if alert.runModal() == .alertFirstButtonReturn { AgentAutoLaunch.openSettings() }
            }
        } catch {
            menu.cancelTracking()
            let alert = BrandLogo.alert()
            alert.messageText = L10n.t("无法更改伴随启动设置")
            alert.informativeText = L10n.t("设置未保存。请确认应用位置未移动，并检查本地文件权限和系统登录项。")
            alert.runModal()
        }
    }

    func startService() throws {
        guard let config else { return }
        let process = Process()
        process.executableURL = URL(fileURLWithPath: config.node)
        // Bound short-lived JSON allocation space without capping live task data.
        var arguments = ["--max-semi-space-size=4", config.server]
        if let file = config.sessionFile { arguments += ["--codex-session", file] }
        if let root = config.codexRoot { arguments += ["--codex-root", root] }
        if let index = config.codexIndex { arguments += ["--codex-index", index] }
        #if APPSTORE
        AppStoreSandbox.restoreAccess()
        arguments += AppStoreSandbox.serviceArguments
        #endif
        process.arguments = arguments
        var environment = ProcessInfo.processInfo.environment
        environment["ONTHEWAY_PORT"] = config.deployment == "bundled" ? "0" : "4318"
        environment["ONTHEWAY_CONNECTION_FILE"] = config.connectionFile
        if config.deployment == "bundled" {
            for key in ["NODE_OPTIONS", "NODE_PATH", "NODE_V8_COVERAGE"] { environment.removeValue(forKey: key) }
            process.currentDirectoryURL = URL(fileURLWithPath: config.server).deletingLastPathComponent()
        }
        process.environment = environment
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        process.terminationHandler = { [weak self] _ in DispatchQueue.main.async {
            self?.timer?.invalidate()
            self?.showError("本地服务已停止，请检查端口或重新打开应用")
        } }
        try process.run()
        service = process
    }

    func sharingURL() -> URL? {
        config.map { URL(fileURLWithPath: $0.connectionFile).deletingLastPathComponent().appendingPathComponent("sharing.json") }
    }
    func sharingConsent() -> SharingConsent? {
        if let consentReader { return consentReader() }
        guard let url = sharingURL(), let data = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode(SharingConsent.self, from: data)
    }
    func shouldRequestSharing(background: Bool) -> Bool {
        sharingConsent()?.decided != true || (background && authorizedSources.isEmpty)
    }

    func reconcileAuthorizationOnLaunch() {
        let allowed = authorizedSources
        let selected = preferences?.stringArray(forKey: Self.enabledAgentsKey).map(Set.init) ?? allowed
        enabledSources = selected.intersection(allowed)
        preferences?.set(enabledSources.sorted(), forKey: Self.enabledAgentsKey)
        do {
            if allowed.isEmpty { try writeAutoLaunchSources([]) }
            else {
                try initializeAutoLaunchSources(allowed)
                let current = readAutoLaunchSources()
                if !current.isSubset(of: allowed) { try writeAutoLaunchSources(current.intersection(allowed)) }
            }
        } catch { reportAutoLaunchIssue() }
    }

    func reportAutoLaunchIssue() {
        autoLaunchIssue = L10n.t("伴随启动设置未完成，请检查系统登录项。未授权的 Agent 不会触发启动。", "Automatic launch settings could not be updated. Check Login Items. Unauthorized Agents cannot trigger launch.")
    }

    func applyAuthorization(previous: Set<String>, allowed: Set<String>) {
        let granted = allowed.subtracting(previous)
        let desired = enabledSources.intersection(allowed).union(granted)
        for source in DesktopAgent.sources { setAgentEnabled(source, enabled: desired.contains(source)) }
        do {
            let selected = readAutoLaunchSources().intersection(allowed).union(granted)
            try writeAutoLaunchSources(selected)
            autoLaunchIssue = nil
        } catch { reportAutoLaunchIssue() }
        if menu != nil { menuNeedsUpdate(menu) }
        mainWindow?.synchronizeNavigation()
        scheduleFollow()
    }

    @discardableResult func saveSharingSources(_ sources: [String]) -> Bool {
        guard let url = sharingURL() else { return false }
        #if APPSTORE
        let sources = AppStoreSandbox.grantAccess(for: sources)
        #endif
        let previous = authorizedSources
        let allowed = Array(Set(sources).intersection(DesktopAgent.sources)).sorted()
        do {
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try JSONEncoder().encode(SharingConsent(version: 1, sources: allowed, decided: true)).write(to: url, options: .atomic)
            try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
            applyAuthorization(previous: previous, allowed: Set(allowed))
            latestTasks.removeAll { !allowed.contains($0.source) }
            for source in DesktopAgent.sources {
                if !allowed.contains(source) { latestSources[source] = SourceReadiness(status: "disabled", progress: 0); panels[source]?.finishing.removeAll() }
                else if latestSources[source]?.status == "disabled" { latestSources[source] = SourceReadiness(status: "loading", progress: 0) }
            }
            distributeSnapshot(latestTasks)
            return true
        } catch { showError("无法保存共享设置，请检查本地目录权限"); return false }
    }
    @objc func configureSharing() {
        let alert = BrandLogo.alert()
        alert.messageText = L10n.t("允许与本机 OnTheWay 共享任务进度？")
        alert.informativeText = L10n.t("允许读取所选平台中其他对话的任务名称、计划、完成状态与工具活动。Codex 和 Claude 桌面 Code 会读取本地会话日志，只保留进度字段。数据不上传；不保存对话正文、命令输出或密钥，也不替你批准操作。可随时在菜单栏撤回。")
        alert.informativeText += "\n\n" + L10n.t("确认授权后，将为新授权的 Agent 默认开启浮窗与伴随启动，可随时在设置中关闭。选择不授权则保持关闭。", "Allowing access also enables floating windows and automatic launch for newly authorized Agents. You can turn these off in Settings. Choosing Don’t allow keeps them off.")
        let selected = sharingConsent()?.sources ?? DesktopAgent.sources.sorted()
        let platforms = [("codex", "Codex"), ("claude", "Claude Code"), ("deepseek", "DeepSeek Harness")]
        let checks = platforms.map { source, name -> NSButton in
            let check = NSButton(checkboxWithTitle: name, target: nil, action: nil)
            check.state = selected.contains(source) ? .on : .off
            return check
        }
        let options = NSStackView(views: checks)
        options.orientation = .vertical
        options.alignment = .leading
        options.frame = NSRect(x: 0, y: 0, width: 280, height: 80)
        alert.accessoryView = options
        alert.addButton(withTitle: L10n.t("允许所选平台"))
        alert.addButton(withTitle: authorizedSources.isEmpty ? L10n.t("不授权", "Don’t allow") : L10n.t("暂不更改"))
        alert.addButton(withTitle: L10n.t("全部停止共享"))
        NSApp.activate(ignoringOtherApps: true)
        resolveSharingRequest(alert.runModal(), selected: zip(platforms, checks).filter { $0.1.state == .on }.map { $0.0.0 })
    }

    func resolveSharingRequest(_ result: NSApplication.ModalResponse, selected: [String]) {
        if result == .alertSecondButtonReturn {
            if authorizedSources.isEmpty { saveSharingSources([]); mainWindow?.synchronizeNavigation() }
            return
        }
        let allowed = result == .alertFirstButtonReturn ? selected : []
        saveSharingSources(allowed)
        mainWindow?.synchronizeNavigation()
    }

    func poll() {
        guard !loading else { return }
        timer?.invalidate(); needsImmediatePoll = false
        guard let config, service?.isRunning == true else { schedulePoll(); return }
        let generations = Dictionary(uniqueKeysWithValues: panels.filter { $0.value.hasVisiblePresentation && $0.value.awaitingFreshSnapshot }.map { ($0.key, $0.value.resumeGeneration) })
        guard let data = try? Data(contentsOf: URL(fileURLWithPath: config.connectionFile)),
              let connection = try? JSONDecoder().decode(Connection.self, from: data),
              let url = URL(string: connection.url + "/api/tasks" + (generations.isEmpty ? "" : "?refresh=1")), url.scheme == "http", url.host == "127.0.0.1" else { schedulePoll(); return }
        if let streamURL = URL(string: connection.url + "/api/stream") { taskStream.connect(streamURL) }
        loading = true
        var request = URLRequest(url: url)
        request.timeoutInterval = generations.isEmpty ? 2 : 8
        request.cachePolicy = .reloadIgnoringLocalCacheData
        URLSession.shared.dataTask(with: request) { [weak self] data, response, error in DispatchQueue.main.async {
            guard let self else { return }
            self.loading = false
            defer {
                if self.needsImmediatePoll { self.poll() } else { self.schedulePoll() }
            }
            guard error == nil, (response as? HTTPURLResponse)?.statusCode == 200, let data,
                  let snapshot = try? JSONDecoder().decode(Snapshot.self, from: data) else {
                self.showError("连接暂时中断，正在重试…"); return
            }
            self.receive(snapshot, resumeGenerations: generations)
        } }.resume()
    }

    func receive(_ snapshot: Snapshot, resumeGenerations: [String: Int] = [:]) {
        if let timestamp = snapshot.now {
            guard timestamp >= latestSnapshotTime else { return }
            latestSnapshotTime = timestamp
        }
        let tasks = snapshot.tasks.filter { $0.source != "demo" }
        // Timestamps still advance above; an older response can never resurrect
        // tasks. Reconciliation generations must be acknowledged even unchanged.
        guard tasks != latestTasks || (snapshot.sources ?? latestSources) != latestSources || !resumeGenerations.isEmpty else { return }
        distributeSnapshot(tasks, sources: snapshot.sources, resumeGenerations: resumeGenerations)
    }

    @objc func showMainWindow() {
        guard menu != nil else { wantsMainWindow = true; return }
        menuNeedsUpdate(menu)
        if mainWindow == nil { mainWindow = DashboardWindowController(owner: self) }
        mainWindow?.present()
    }
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool { showMainWindow(); return true }
    func applicationWillTerminate(_ notification: Notification) {
        timer?.invalidate(); followTimer?.invalidate(); service?.terminationHandler = nil
        taskStream.stop()
        for observer in workspaceObservers { NSWorkspace.shared.notificationCenter.removeObserver(observer) }
        if service?.isRunning == true { service?.terminate() }
    }
}

#if !UI_TEST
@main struct OnTheWayApp {
    static func main() {
        let app = NSApplication.shared
        app.applicationIconImage = BrandLogo.appImage()
        let delegate = AppDelegate()
        app.delegate = delegate
        app.run()
    }
}
#endif
