import AppKit

// Isolated acceptance app: real renderer + local Codex adapter stream, synthetic
// records only. No production defaults, account data or model requests.
@main struct CodexAcceptanceApp {
    static func main() {
        let app = NSApplication.shared
        app.setActivationPolicy(.regular)
        app.applicationIconImage = BrandLogo.appImage()
        let controller = CodexAcceptanceController()
        app.delegate = controller
        withExtendedLifetime(controller) { app.run() }
    }
}

final class CodexAcceptanceController: NSObject, NSApplicationDelegate {
    let model = AppDelegate(preferences: nil)
    let stream = TaskStream()
    var host: NSWindow!
    var panel: AgentPanelController!
    var timer: Timer?
    var output: FileHandle!
    var baseURL: URL!
    var start = Date()
    var nextPoll = Date.distantPast
    var loading = false
    var pollCount = 0
    var streamCount = 0
    var mode = ""
    var finishSeen: Date?
    var nextSample = Date.distantPast

    func applicationDidFinishLaunching(_ notification: Notification) {
        guard CommandLine.arguments.count == 3,
              let url = URL(string: CommandLine.arguments[1]), url.host == "127.0.0.1" else { NSApp.terminate(nil); return }
        baseURL = url
        FileManager.default.createFile(atPath: CommandLine.arguments[2], contents: nil)
        output = FileHandle(forWritingAtPath: CommandLine.arguments[2])!
        let screen = NSScreen.main!.visibleFrame
        host = NSWindow(contentRect: CGRect(x: screen.midX - 260, y: screen.midY, width: 520, height: 150), styleMask: [.titled, .closable], backing: .buffered, defer: false)
        host.title = "Codex 并行短测 · 模拟任务 · 20 / 30 / 45 秒"
        host.isReleasedWhenClosed = false
        let label = NSTextField(wrappingLabelWithString: "只使用隔离的模拟 Codex 记录，不执行翻译、项目分析或交易。\n第三项在第 10–24 秒等待输入；测试结束后自动关闭。\n第 12–17 秒隐藏；第 22–34 秒切换窄版。")
        label.frame = NSRect(x: 20, y: 20, width: 480, height: 110)
        host.contentView!.addSubview(label)
        host.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        model.observesStartup = true
        panel = model.ensurePanel(for: "codex")
        // The production callback starts window discovery; this host supplies its
        // own target, while using the same renderer, stream and polling interval.
        panel.presentationChanged = { [weak self] in self?.nextPoll = .distantPast }
        panel.targetWindowNumber = host.windowNumber
        panel.terminateApplication = { NSApp.terminate(nil) }
        setMode("wide")
        stream.onSnapshot = { [weak self] snapshot in
            self?.streamCount += 1
            self?.receive(snapshot)
        }
        stream.connect(baseURL.appendingPathComponent("api/stream"))
        start = Date()
        timer = Timer.scheduledTimer(withTimeInterval: 0.25, repeats: true) { [weak self] _ in self?.tick() }
        tick()
    }

    func receive(_ snapshot: Snapshot) {
        let generation = panel.resumeGeneration
        model.receive(snapshot, resumeGenerations: ["codex": generation])
        if snapshot.tasks.filter({ $0.status == "stopped" && ($0.inputVersion ?? 0) >= 2 }).count == 3, finishSeen == nil { finishSeen = Date() }
    }

    func setMode(_ value: String) {
        guard value != mode else { return }
        let wasHidden = mode == "hidden"
        mode = value
        if value == "hidden" { panel.minimizePanel(); return }
        panel.minimized = false
        panel.preferredEdge = value == "compact" ? .right : .bottom
        panel.manualSize = NSSize(width: value == "compact" ? 220 : 520, height: value == "compact" ? 220 : 160)
        panel.restingPlacement = nil; panel.restingTarget = nil
        panel.targetFrame = host.frame; panel.agentFrames = [host.frame]
        // Resizing a visible panel is not a restore. Calling resumePresentation
        // here would intentionally discard completion holds and invalidate QA.
        if wasHidden { panel.resumePresentation() }
        panel.refresh()
        nextPoll = .distantPast
    }

    func tick() {
        let elapsed = Date().timeIntervalSince(start)
        setMode(elapsed >= 12 && elapsed < 17 ? "hidden" : elapsed >= 22 && elapsed < 34 ? "compact" : "wide")
        if Date() >= nextPoll && !loading {
            nextPoll = Date(timeIntervalSinceNow: model.pollInterval)
            loading = true; pollCount += 1
            stream.connect(baseURL.appendingPathComponent("api/stream"))
            let generation = panel.resumeGeneration
            let suffix = panel.awaitingFreshSnapshot ? "api/tasks?refresh=1" : "api/tasks"
            var request = URLRequest(url: URL(string: suffix, relativeTo: baseURL)!)
            request.timeoutInterval = 3
            URLSession.shared.dataTask(with: request) { [weak self] data, _, _ in
                DispatchQueue.main.async {
                    guard let self else { return }; self.loading = false
                    guard let data, let snapshot = try? JSONDecoder().decode(Snapshot.self, from: data) else { return }
                    self.model.receive(snapshot, resumeGenerations: ["codex": generation])
                }
            }.resume()
        }
        if Date() >= nextSample {
            nextSample = Date(timeIntervalSinceNow: 0.5)
            let rows = panel.rows.arrangedSubviews.compactMap { $0 as? TaskRowView }
            let record: [String: Any] = ["at": Date().timeIntervalSince1970 * 1000, "elapsed": elapsed, "mode": mode,
                "visible": panel.hasVisiblePresentation, "loadingRing": !panel.startupRing.isHidden,
                "pollInterval": model.pollInterval, "polls": pollCount, "pushes": streamCount,
                "rows": rows.map { ["key": $0.taskKey, "name": $0.titleLabel.stringValue, "percent": $0.bar.displayedPercent,
                    "value": $0.valueLabel.stringValue, "waiting": !$0.waitingBadge.isHidden,
                    "badge": $0.waitingLabel.stringValue, "animated": $0.bar.hasDecorativeAnimations] as [String: Any] },
                "tasks": panel.tasks.map { ["key": $0.key, "status": $0.status, "percent": $0.progress.percent ?? -1, "updatedAt": $0.updatedAt] as [String: Any] }]
            if var data = try? JSONSerialization.data(withJSONObject: record) { data.append(10); output.write(data) }
        }
        if let ended = finishSeen, Date().timeIntervalSince(ended) > 7 { NSApp.terminate(nil) }
        if elapsed > 70 { NSApp.terminate(nil) }
    }

    func applicationWillTerminate(_ notification: Notification) {
        timer?.invalidate(); stream.stop(); try? output?.close()
    }
}
