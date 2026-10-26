import AppKit
import QuartzCore

@main struct UITests {
    static func testPortableConfiguration() {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("portable-config-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: root) }
        let app = root.appendingPathComponent("Moved Apps/OnTheWay.app")
        let resources = app.appendingPathComponent("Contents/Resources")
        let home = root.appendingPathComponent("Fresh User")
        try! FileManager.default.createDirectory(at: resources, withIntermediateDirectories: true)
        try! Data(#"{"deployment":"bundled","schemaVersion":1}"#.utf8).write(to: resources.appendingPathComponent("Configuration.json"))
        let config = try! Configuration.load(applicationURL: app, home: home, environment: [:])
        precondition(config.node == resources.appendingPathComponent("runtime/node").path)
        precondition(config.server == resources.appendingPathComponent("service/src/server.mjs").path)
        precondition(config.connectionFile == home.appendingPathComponent("Library/Application Support/OnTheWay/runtime/connection.json").path)
        precondition(config.codexRoot == home.appendingPathComponent(".codex/sessions").path && config.sessionFile == nil)
        let custom = try! Configuration.load(applicationURL: app, home: home, environment: ["CODEX_HOME": "/custom/codex"])
        precondition(custom.codexRoot == "/custom/codex/sessions")
        precondition(AgentAutoLaunch.launchSources(applicationURL: app, settingsURL: root.appendingPathComponent("missing-launch.json")).isEmpty)
        let legacy = ["node": "/dev/node", "server": "/dev/src/server.mjs", "connectionFile": "/dev/connection.json"]
        try! JSONEncoder().encode(legacy).write(to: resources.appendingPathComponent("Configuration.json"))
        precondition(try! Configuration.load(applicationURL: app).node == "/dev/node", "Development configuration remains supported")
        print("Portable native configuration and development compatibility tests passed.")
    }

    static func testConsentGate() {
        let suite = "dev.ontheway.consent-test.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(suite)
        defer { defaults.removePersistentDomain(forName: suite); try? FileManager.default.removeItem(at: directory) }
        let owner = AppDelegate(preferences: defaults)
        owner.config = Configuration(node: "", server: "", connectionFile: directory.appendingPathComponent("connection.json").path, sessionFile: nil, codexRoot: nil, codexIndex: nil)
        var launches = DesktopAgent.sources, writes: [Set<String>] = []
        owner.readAutoLaunchSources = { launches }
        owner.writeAutoLaunchSources = { launches = $0; writes.append($0) }
        owner.initializeAutoLaunchSources = { _ in preconditionFailure("Existing selections must be preserved") }
        precondition(owner.enabledSources.isEmpty && owner.shouldRequestSharing(background: false))
        owner.reconcileAuthorizationOnLaunch()
        precondition(launches.isEmpty && writes.last == [] && owner.enabledSources.isEmpty)
        owner.setAgentEnabled("codex", enabled: true)
        let launchItem = NSMenuItem(); launchItem.representedObject = "codex"
        owner.toggleAutoLaunch(launchItem)
        precondition(launches.isEmpty && owner.enabledSources.isEmpty, "No toggle may bypass consent")
        owner.resolveSharingRequest(.alertSecondButtonReturn, selected: Array(DesktopAgent.sources))
        precondition(owner.sharingConsent()?.decided == true && owner.authorizedSources.isEmpty)
        precondition(!owner.shouldRequestSharing(background: false) && owner.shouldRequestSharing(background: true), "A legacy background launch must ask again")
        owner.resolveSharingRequest(.alertSecondButtonReturn, selected: [])
        precondition(launches.isEmpty && owner.enabledSources.isEmpty)
        owner.resolveSharingRequest(.alertFirstButtonReturn, selected: Array(DesktopAgent.sources))
        precondition(owner.enabledSources == DesktopAgent.sources && launches == DesktopAgent.sources)
        precondition(!owner.shouldRequestSharing(background: true))
        owner.setAgentEnabled("claude", enabled: false)
        launches.remove("claude")
        owner.initializeAutoLaunchSources = { _ in }
        owner.reconcileAuthorizationOnLaunch()
        precondition(!owner.enabledSources.contains("claude") && !launches.contains("claude"), "Restart preserves explicit off")
        precondition(owner.saveSharingSources(["codex"]))
        precondition(owner.enabledSources == ["codex"] && launches == ["codex"], "Revocation disables both features for that Agent")
        owner.resolveSharingRequest(.alertThirdButtonReturn, selected: [])
        precondition(owner.enabledSources.isEmpty && launches.isEmpty)
        precondition(defaults.stringArray(forKey: AppDelegate.enabledAgentsKey) == [])
        owner.resolveSharingRequest(.alertFirstButtonReturn, selected: ["claude"])
        precondition(owner.enabledSources == ["claude"] && launches == ["claude"], "Partial consent enables only approved platforms")
        owner.writeAutoLaunchSources = { _ in throw CocoaError(.fileWriteNoPermission) }
        precondition(owner.saveSharingSources([]))
        precondition(owner.authorizedSources.isEmpty && owner.enabledSources.isEmpty && owner.autoLaunchIssue != nil)
        for panel in owner.panels.values { panel.panel.orderOut(nil) }

        let settings = directory.appendingPathComponent("launch.json")
        try! AgentAutoLaunch.initializeDefaults(authorizedSources: [], at: settings) { _ in preconditionFailure("No consent must not register") }
        precondition(!FileManager.default.fileExists(atPath: settings.path))
        try! AgentAutoLaunch.updateSources(DesktopAgent.sources, at: settings) { _ in }
        let bundle = directory.appendingPathComponent("Test.app")
        let resources = bundle.appendingPathComponent("Contents/Resources")
        try! FileManager.default.createDirectory(at: resources, withIntermediateDirectories: true)
        let config = ["connectionFile": directory.appendingPathComponent("connection.json").path, "node": "unused", "server": "unused"]
        try! JSONEncoder().encode(config).write(to: resources.appendingPathComponent("Configuration.json"))
        let consent = directory.appendingPathComponent("sharing.json")
        for decision in [false, true] {
            try! JSONEncoder().encode(SharingConsent(version: 1, sources: ["codex"], decided: decision)).write(to: consent)
            precondition(AgentAutoLaunch.launchSources(applicationURL: bundle, settingsURL: settings) == (decision ? ["codex"] : []))
        }
        try! Data("invalid".utf8).write(to: consent)
        precondition(AgentAutoLaunch.launchSources(applicationURL: bundle, settingsURL: settings).isEmpty)
        try! FileManager.default.removeItem(at: consent)
        precondition(AgentAutoLaunch.launchSources(applicationURL: bundle, settingsURL: settings).isEmpty)
        do {
            try AgentAutoLaunch.updateSources([], at: settings) { _ in throw CocoaError(.fileWriteNoPermission) }
            preconditionFailure("Unregister error must propagate")
        } catch { precondition(AgentAutoLaunch.readSources(at: settings).isEmpty, "Failed unregister cannot restore enabled settings") }
        print("First-use consent, denial, revocation and legacy auto-launch gate tests passed.")
    }

    static func main() {
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        if CommandLine.arguments.count == 3, CommandLine.arguments[1] == "--read-task-order" {
            let loaded = AgentPanelController(orderDefaults: UserDefaults(suiteName: CommandLine.arguments[2])!)
            print(loaded.manualTaskKeys.joined(separator: ","))
            return
        }
        if CommandLine.arguments.count == 6, CommandLine.arguments[1] == "--occlusion-cover" {
            let numbers = CommandLine.arguments.dropFirst(2).map { Double($0)! }
            app.setActivationPolicy(.regular)
            let cover = NSWindow(contentRect: CGRect(x: numbers[0], y: numbers[1], width: numbers[2], height: numbers[3]), styleMask: [.titled], backing: .buffered, defer: false)
            cover.title = "OnTheWay · 遮挡验收"
            cover.isOpaque = true; cover.backgroundColor = .white
            cover.contentView!.wantsLayer = true; cover.contentView!.layer!.backgroundColor = NSColor.white.cgColor
            app.activate(ignoringOtherApps: true)
            cover.makeKeyAndOrderFront(nil); cover.orderFrontRegardless(); cover.display()
            print(cover.windowNumber); fflush(stdout)
            _ = Timer.scheduledTimer(withTimeInterval: 10, repeats: false) { _ in app.terminate(nil) }
            app.run(); return
        }
        if CommandLine.arguments.contains("--layer-host") {
            let host = NSWindow(contentRect: CGRect(x: 100, y: 100, width: 400, height: 300), styleMask: [.borderless], backing: .buffered, defer: false)
            host.contentView = NSTextField(labelWithString: "Layer host fixture")
            host.orderFrontRegardless(); host.display()
            RunLoop.current.run(until: Date(timeIntervalSinceNow: 0.1))
            print(host.windowNumber); fflush(stdout)
            _ = Timer.scheduledTimer(withTimeInterval: 10, repeats: false) { _ in app.terminate(nil) }
            app.run()
            return
        }
        if CommandLine.arguments.contains("--occlusion-only") {
            testRealOcclusion()
            print("Native real occlusion tests passed.")
            return
        }
        L10n.preferences = nil
        testPortableConfiguration()
        testConsentGate()
        SkinTests.run()
        if CommandLine.arguments.contains("--dashboard-only") {
            DashboardTests.run()
            return
        }
        let delegate = AgentPanelController(orderDefaults: nil)
        delegate.makePanel()
        precondition(!delegate.panel.styleMask.contains(.nonactivatingPanel))
        precondition(delegate.panel.canBecomeKey && !delegate.panel.canBecomeMain)
        precondition(delegate.panel.contentView!.needsPanelToBecomeKey)
        let application = AppDelegate(preferences: nil, defaultSources: ["codex"])
        application.consentReader = { SharingConsent(version: 1, sources: Array(DesktopAgent.sources), decided: true) }
        application.panels["codex"] = delegate
        application.makeMenu()
        let measuredMenuRow = application.menu.items.first!.view as! PersistentMenuItemView
        let nativeCell = NSMenuItemCell(textCell: application.menu.items[1].title)
        nativeCell.menuItem = application.menu.items[1]
        nativeCell.font = application.menu.font
        nativeCell.calcSize()
        let measurementWindow = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 280, height: 100), styleMask: [], backing: .buffered, defer: false)
        let originalFrame = measuredMenuRow.frame
        for inset: CGFloat in [6, 10, 14] {
            measuredMenuRow.frame = NSRect(x: inset, y: 10, width: 240, height: 26)
            measurementWindow.contentView!.addSubview(measuredMenuRow)
            let actual = measuredMenuRow.convert(NSPoint(x: measuredMenuRow.titleInset, y: 0), to: measurementWindow.contentView).x
            precondition(actual == 16, "Uncheckable main menu matches the observed native 16pt text origin, independent of the custom-view container inset")
            measuredMenuRow.removeFromSuperview()
        }
        measuredMenuRow.frame = originalFrame
        let checkedMenuRow = application.workAgentMenu.items.first!.view as! PersistentMenuItemView
        precondition(checkedMenuRow.titleInset == 26, "Agent checkmarks retain their native state gutter")
        precondition(BrandLogo.appImage().representations.count == 3, "Runtime Dock icon uses the branded image at multiple scales")
        precondition(BrandLogo.alert().icon.representations.count == 3, "Authorization and error dialogs explicitly use the branded app icon")
        let panelHeader = delegate.heading.superview as! NSStackView
        precondition(!panelHeader.arrangedSubviews.contains { $0 is NSImageView }, "Floating header contains no logo or reserved image slot")
        let logo = application.statusItem.button!.image!
        precondition(!logo.isTemplate && logo.size == NSSize(width: 18, height: 18))
        precondition(logo.representations.count == 2, "Menu logo supports standard and Retina displays")
        for rep in logo.representations.compactMap({ $0 as? NSBitmapImageRep }) {
            var opaquePixels = 0
            for y in 0..<rep.pixelsHigh {
                for x in 0..<rep.pixelsWide {
                    let color = rep.colorAt(x: x, y: y)!.usingColorSpace(.deviceRGB)!
                    if color.alphaComponent > 0.95 {
                        opaquePixels += 1
                        precondition(color.redComponent > 0.98 && color.greenComponent > 0.98 && color.blueComponent > 0.98, "Menu logo must remain white")
                    }
                }
            }
            precondition(opaquePixels > 20, "Logo must contain visible strokes")
            precondition(rep.colorAt(x: 0, y: 0)!.alphaComponent == 0, "Menu logo has no background tile")
            precondition(rep.colorAt(x: rep.pixelsWide / 2, y: rep.pixelsHigh / 2)!.alphaComponent == 0, "Logo center remains open")
        }
        let appIcon = BrandLogo.bitmap(pixels: 128, appIcon: true)
        let background = appIcon.colorAt(x: 64, y: 64)!.usingColorSpace(.deviceRGB)!
        precondition(background.alphaComponent == 1 && background.redComponent > 0.98 && background.greenComponent > 0.98 && background.blueComponent > 0.98, "Application icon has a white background")
        precondition(appIcon.colorAt(x: 0, y: 0)!.alphaComponent == 0, "Application tile has transparent outer corners")
        precondition(appIcon.colorAt(x: 10, y: 64)!.alphaComponent == 0, "Dock tile keeps a transparent outer margin")
        precondition(appIcon.colorAt(x: 12, y: 64)!.alphaComponent > 0.95, "Dock tile occupies about 82 percent of its canvas")
        var blackPixels = 0
        for y in 0..<128 {
            for x in 0..<128 {
                let color = appIcon.colorAt(x: x, y: y)!.usingColorSpace(.deviceRGB)!
                if color.alphaComponent > 0.95 && color.redComponent < 0.02 && color.greenComponent < 0.02 && color.blueComponent < 0.02 { blackPixels += 1 }
            }
        }
        precondition(blackPixels > 1000, "Application logo must have solid black strokes")
        guard let screen = NSScreen.main?.visibleFrame else { fatalError("A screen is required") }
        delegate.displayEnabled = true
        delegate.targetFrame = CGRect(x: screen.minX + 160, y: screen.minY + 160, width: 500, height: 400)
        delegate.agentFrames = [delegate.targetFrame!]
        delegate.placePanel()
        precondition(delegate.panel.isVisible)
        application.menuNeedsUpdate(application.menu)
        precondition(application.menu.items.first!.title == "隐藏悬浮窗")
        precondition(application.menu.items.first!.action == #selector(AppDelegate.minimizePanel))
        precondition(app.sendAction(application.menu.items.first!.action!, to: application.menu.items.first!.target, from: application.menu.items.first))
        precondition(!delegate.panel.isVisible && app.windows.filter { $0 is NSPanel }.allSatisfy { !$0.isVisible })
        precondition(application.statusItem.length == NSStatusItem.squareLength && application.statusItem.button!.image != nil)
        RunLoop.current.run(until: Date(timeIntervalSinceNow: 0.3))
        precondition(application.statusItem.isVisible && application.statusItem.menu === application.menu)
        precondition(application.statusItem.autosaveName == "OnTheWay.status")
        application.menuNeedsUpdate(application.menu)
        precondition(application.menu.items.first!.title == "显示悬浮窗")
        precondition(application.menu.items.first!.action == #selector(AppDelegate.showPanel))
        precondition(app.sendAction(application.menu.items.first!.action!, to: application.menu.items.first!.target, from: application.menu.items.first))
        // Restore follows the real frontmost app; use a controlled host rectangle for this test.
        delegate.targetFrame = CGRect(x: screen.minX + 160, y: screen.minY + 160, width: 500, height: 400)
        delegate.agentFrames = [delegate.targetFrame!]
        delegate.preferredEdge = nil; delegate.restingPlacement = nil; delegate.restingTarget = nil
        delegate.placePanel()
        precondition(delegate.panel.isVisible && !delegate.minimized && delegate.displayEnabled)
        application.menuNeedsUpdate(application.menu)
        precondition(application.menu.items.first!.title == "隐藏悬浮窗")
        delegate.panel.orderOut(nil)
        application.menuNeedsUpdate(application.menu)
        precondition(application.menu.items.first!.title == "显示悬浮窗", "Actual visibility must include automatic hiding")
        precondition(!delegate.minimized && delegate.displayEnabled)
        delegate.placePanel()
        precondition(delegate.footer.isHidden)
        delegate.renderRows([])
        precondition(delegate.rows.arrangedSubviews.isEmpty, "Idle task list must not show placeholder text")

        delegate.followedSource = "codex"
        delegate.targetWindowNumber = nil
        for (source, name) in [("codex", "Codex"), ("claude", "Claude"), ("deepseek", "DeepSeek")] {
            delegate.followedSource = source
            for width: CGFloat in [240, 194, 240] {
                delegate.applyPlacement(DockPlacement(frame: CGRect(x: screen.minX, y: screen.minY, width: width, height: 94), edge: .right, compact: true))
                precondition(delegate.heading.stringValue == (width == 194 ? "0 项任务" : "\(name) · 0 项任务"), "Header must respond to width changes within the same compact layout")
            }
        }
        delegate.followedSource = "codex"

        // Exercise actual AppKit layout at the minimum width and at the layout boundary.
        func task(_ percent: Int, title: String = "设计人工智能任务进度工具", key: String = "test") -> TaskSnapshot {
            TaskSnapshot(key: key, source: "codex", title: title, status: "running", detail: "", updatedAt: 0, toolsDone: 1,
                         progress: ProgressSnapshot(percent: percent, confidence: "low", basis: "", stale: false))
        }
        // Loading owns the full body below the header, independent of dock side or size.
        let loading = AgentPanelController(orderDefaults: nil)
        loading.makePanel(); loading.followedSource = "codex"
        loading.beginStartup()
        loading.acceptVerifiedSnapshot([task(20)], readiness: SourceReadiness(status: "loading", progress: 0.4))
        precondition(loading.visibleTasks().isEmpty && loading.rows.arrangedSubviews.isEmpty)
        precondition(loading.startupRing.progress == 0.4 && !loading.startupRing.completed)
        for edge in [DockEdge.left, .right, .top, .bottom] {
            for size in [NSSize(width: loading.minimumPanelWidth(), height: 100), NSSize(width: 320, height: 100), NSSize(width: 580, height: 300)] {
                loading.applyPlacement(DockPlacement(frame: CGRect(origin: screen.origin, size: size), edge: edge, compact: edge == .left || edge == .right))
                let surface = loading.panel.contentView!
                surface.layoutSubtreeIfNeeded(); loading.startupRing.layoutSubtreeIfNeeded()
                let header = loading.heading.superview!
                let headerFrame = header.convert(header.bounds, to: surface)
                let body = loading.startupRing.convert(loading.startupRing.bounds, to: surface)
                precondition(abs(body.maxY - headerFrame.minY) < 0.01 && abs(body.minY) < 0.01)
                let circle = loading.startupRing.ring.path!.boundingBoxOfPath
                let center = loading.startupRing.convert(CGPoint(x: circle.midX, y: circle.midY), to: surface)
                precondition(abs(center.x - surface.bounds.midX) < 0.01)
                precondition(abs(center.y - headerFrame.minY / 2) < 0.01, "Loading must center below the title and controls")
                precondition(loading.startupRing.hitTest(.zero) == nil)
            }
        }
        var oldTask = task(100, key: "old"); oldTask.status = "stopped"
        loading.acceptVerifiedSnapshot([oldTask, task(25)], readiness: SourceReadiness(status: "ready", progress: 1))
        precondition(loading.startupPhase == .filling && !loading.startupRing.completed && loading.visibleTasks().isEmpty)
        RunLoop.current.run(until: Date(timeIntervalSinceNow: 0.4))
        precondition(loading.startupPhase == .success && loading.startupRing.completed && !loading.startupRing.check.isHidden)
        precondition(loading.visibleTasks().isEmpty, "Rows must not appear during the success check")
        loading.acceptVerifiedSnapshot([oldTask, task(65)], readiness: SourceReadiness(status: "ready", progress: 1))
        RunLoop.current.run(until: Date(timeIntervalSinceNow: 0.65))
        precondition(loading.startupPhase == .ready && loading.startupRing.isHidden)
        precondition(loading.visibleTasks().map(\.key) == ["test"] && loading.visibleTasks()[0].progress.percent == 65)
        loading.beginStartup()
        loading.acceptVerifiedSnapshot([], readiness: SourceReadiness(status: "ready", progress: 1))
        loading.acceptVerifiedSnapshot([], readiness: SourceReadiness(status: "error", progress: 0))
        RunLoop.current.run(until: Date(timeIntervalSinceNow: 0.4))
        precondition(loading.startupPhase == .blocked && !loading.startupRing.completed && loading.startupRing.isHidden)
        loading.panel.orderOut(nil)

        let switchItem = application.menu.items.first { $0.title == "选择工作Agent" }!
        precondition(switchItem.action != #selector(AppDelegate.chooseWorkAgent(_:)) && switchItem.submenu === application.workAgentMenu)
        precondition(application.workAgentMenu.items.map(\.title) == AppDelegate.workAgents.map { $0.1 })
        for (item, agent) in zip(application.workAgentMenu.items, AppDelegate.workAgents) {
            precondition(item.action == #selector(AppDelegate.chooseWorkAgent(_:)) && item.target === application)
            precondition(item.representedObject as? String == agent.0)
            precondition(item.view is PersistentMenuItemView)
        }
        application.menuNeedsUpdate(application.workAgentMenu)
        precondition(application.workAgentMenu.items.filter { $0.state == .on }.compactMap { $0.representedObject as? String } == ["codex"])
        precondition(!application.menu.items.contains { $0.title.contains("贴靠当前应用") })
        precondition(!application.menu.items.contains { $0.title.contains("恢复自动贴靠") })
        for id in ["com.apple.Terminal", "com.microsoft.VSCode", "com.google.Chrome", "dev.ontheway.launcher"] {
            precondition(DesktopAgent.source(bundleID: id) == nil)
        }
        precondition(DesktopAgent.source(bundleID: "com.anthropic.claudefordesktop") == "claude")
        precondition(DesktopAgent.source(bundleID: "com.openai.codex") == "codex")
        precondition(DesktopAgent.source(bundleID: "com.deepseek.dsh") == "deepseek")
        precondition(!application.menu.items.contains { $0.title.contains("贴靠窗口") || $0.title.contains("等待 agent") })
        precondition(application.autoLaunchItem.title == "伴随工作Agent自启动")
        precondition(application.autoLaunchItem.action != #selector(AppDelegate.toggleAutoLaunch(_:)) && application.autoLaunchItem.submenu === application.autoLaunchMenu)
        precondition(application.autoLaunchMenu.items.map(\.title) == ["Codex", "Claude", "DeepSeek Harness"])
        var autoSelection = Set<String>()
        application.readAutoLaunchSources = { autoSelection }
        application.writeAutoLaunchSources = { autoSelection = $0 }
        for index in [0, 1, 2, 1] {
            let view = application.autoLaunchMenu.items[index].view as! PersistentMenuItemView
            precondition(view.accessibilityPerformPress())
        }
        precondition(autoSelection == ["codex", "deepseek"])
        precondition(application.autoLaunchMenu.items.filter { $0.state == .on }.compactMap { $0.representedObject as? String } == ["codex", "deepseek"])
        precondition(application.enabledSources == ["codex"], "Auto-start choices must not change service selections")
        for index in [0, 2] { application.toggleAutoLaunch(application.autoLaunchMenu.items[index]) }
        precondition(autoSelection.isEmpty)

        var launcher = AgentLaunchPolicy()
        let enabled: Set<String> = ["codex", "deepseek"]
        precondition(!launcher.shouldLaunch(bundleID: "com.apple.Terminal", pid: 1, companionRunning: false, enabledSources: enabled))
        precondition(launcher.shouldLaunch(bundleID: "com.deepseek.dsh", pid: 2, companionRunning: false, enabledSources: enabled))
        precondition(!launcher.shouldLaunch(bundleID: "com.deepseek.dsh", pid: 2, companionRunning: false, enabledSources: enabled), "Closing the companion must not relaunch it for an existing host")
        launcher.terminated(pid: 2)
        precondition(launcher.shouldLaunch(bundleID: "com.deepseek.dsh", pid: 2, companionRunning: false, enabledSources: enabled))
        precondition(!launcher.shouldLaunch(bundleID: "com.anthropic.claudefordesktop", pid: 3, companionRunning: false, enabledSources: enabled), "Unchecked desktop Agents must not launch the companion")
        precondition(!launcher.shouldLaunch(bundleID: "com.anthropic.claudefordesktop", pid: 3, companionRunning: false, enabledSources: DesktopAgent.sources), "Changing preferences must not replay an old launch")
        launcher.terminated(pid: 3)
        precondition(launcher.shouldLaunch(bundleID: "com.anthropic.claudefordesktop", pid: 3, companionRunning: false, enabledSources: DesktopAgent.sources))
        precondition(!launcher.shouldLaunch(bundleID: "com.openai.codex", pid: 4, companionRunning: true, enabledSources: enabled))
        precondition(!launcher.shouldLaunch(bundleID: "com.deepseek.dsh", pid: 5, companionRunning: false, enabledSources: []))
        let autoURL = FileManager.default.temporaryDirectory.appendingPathComponent("ontheway-launch-tests-\(UUID().uuidString)/settings.json")
        defer { try? FileManager.default.removeItem(at: autoURL.deletingLastPathComponent()) }
        precondition(AgentAutoLaunch.readSources(at: autoURL).isEmpty)
        precondition(AgentAutoLaunch.readSources(at: autoURL, legacyEnabled: true).isEmpty)
        var registrations: [Bool] = []
        try! AgentAutoLaunch.updateSources(["codex", "claude", "invalid"], at: autoURL) { registrations.append($0) }
        precondition(AgentAutoLaunch.readSources(at: autoURL) == ["codex", "claude"])
        do {
            try AgentAutoLaunch.updateSources(["deepseek"], at: autoURL) { _ in throw CocoaError(.fileWriteNoPermission) }
            fatalError("Registration failure must propagate")
        } catch { precondition(AgentAutoLaunch.readSources(at: autoURL) == ["codex", "claude"], "Failure must restore persisted selection") }
        try! AgentAutoLaunch.updateSources([], at: autoURL) { registrations.append($0) }
        precondition(registrations == [true, false] && AgentAutoLaunch.readSources(at: autoURL, legacyEnabled: true).isEmpty)
        try! AgentAutoLaunch.initializeDefaults(authorizedSources: DesktopAgent.sources, at: autoURL) { _ in preconditionFailure("Explicit off must not register again") }
        try! FileManager.default.removeItem(at: autoURL)
        try! AgentAutoLaunch.initializeDefaults(authorizedSources: DesktopAgent.sources, at: autoURL) { registrations.append($0) }
        precondition(AgentAutoLaunch.readSources(at: autoURL) == DesktopAgent.sources && registrations.last == true)
        precondition(AppDelegate(preferences: nil).enabledSources.isEmpty)
        precondition(AppDelegate(preferences: nil).floatingWindowsEnabled)
        var quitCalls = 0
        delegate.terminateApplication = { quitCalls += 1 }
        delegate.closePanel()
        precondition(quitCalls == 0 && delegate.minimized, "Close hides the panel and keeps the app running")
        delegate.minimizePanel()
        precondition(quitCalls == 0 && delegate.minimized, "Both header buttons keep the application alive")
        delegate.quit(); precondition(quitCalls == 1, "Explicit Quit still terminates the application")
        delegate.minimized = false
        let multiSuite = "dev.ontheway.test-multi.\(UUID().uuidString)"
        let multiDefaults = UserDefaults(suiteName: multiSuite)!
        defer { multiDefaults.removePersistentDomain(forName: multiSuite) }
        let multi = AppDelegate(preferences: multiDefaults, defaultSources: [])
        multi.consentReader = { SharingConsent(version: 1, sources: Array(DesktopAgent.sources), decided: true) }
        multi.readAutoLaunchSources = { [] }
        multi.makeMenu()
        for item in multi.workAgentMenu.items {
            precondition((item.view as! PersistentMenuItemView).accessibilityPerformPress())
        }
        precondition(multi.enabledSources == DesktopAgent.sources && multi.panels.count == 3)
        precondition(multi.workAgentMenu.items.allSatisfy { $0.state == .on })
        precondition(Set(multi.panels.values.map { ObjectIdentifier($0.panel) }).count == 3)
        let fixtures = AppDelegate.workAgents.map { source, name in
            TaskSnapshot(key: source, source: source, title: name, status: "running", detail: "", updatedAt: 0, toolsDone: 1,
                         progress: ProgressSnapshot(percent: 40, confidence: "low", basis: "", stale: false), inputVersion: 1, startedAt: 1)
        }
        multi.distributeSnapshot(fixtures)
        for (source, controller) in multi.panels {
            precondition(controller.visibleTasks().map(\.source) == [source], "Each window must contain only its own Agent's tasks")
            controller.targetFrame = CGRect(x: screen.midX - 150, y: screen.midY - 100, width: 300, height: 200)
            controller.targetWindowNumber = nil
            controller.agentFrames = [controller.targetFrame!]
            controller.preferredEdge = .bottom; controller.restingPlacement = nil; controller.restingTarget = nil
            controller.placePanel()
            precondition(controller.panel.isVisible)
        }
        let codexPanel = multi.panels["codex"]!, claudePanel = multi.panels["claude"]!, dshPanel = multi.panels["deepseek"]!
        codexPanel.manualSize = CGSize(width: 300, height: 100)
        codexPanel.preferredEdge = .left
        precondition(claudePanel.manualSize == nil && claudePanel.preferredEdge == .bottom)
        codexPanel.saveTaskOrder(["codex-b", "codex-a"])
        claudePanel.saveTaskOrder(["claude-b", "claude-a"])
        precondition(AgentPanelController(source: "codex", orderDefaults: multiDefaults).manualTaskKeys == ["codex-b", "codex-a"])
        precondition(AgentPanelController(source: "claude", orderDefaults: multiDefaults).manualTaskKeys == ["claude-b", "claude-a"])
        codexPanel.minimizePanel()
        precondition(!codexPanel.panel.isVisible && claudePanel.panel.isVisible && dshPanel.panel.isVisible)
        multi.menuNeedsUpdate(multi.menu)
        precondition(multi.menu.items.first!.title == "显示悬浮窗", "One minimized window must be restorable without hiding others")
        multi.chooseWorkAgent(multi.workAgentMenu.items[1])
        precondition(multi.enabledSources == ["codex", "deepseek"] && !claudePanel.panel.isVisible && dshPanel.panel.isVisible)
        precondition(!claudePanel.displayEnabled)
        multi.distributeSnapshot(fixtures.reversed())
        precondition(!claudePanel.panel.isVisible, "Polling must not reopen a deselected panel")
        precondition(AppDelegate(preferences: multiDefaults).enabledSources == ["codex", "deepseek"], "Selections survive relaunch")
        multi.chooseWorkAgent(multi.workAgentMenu.items[1])
        precondition(multi.panels["claude"] === claudePanel && claudePanel.displayEnabled && !claudePanel.minimized)
        precondition(codexPanel.manualSize?.width == 300 && codexPanel.preferredEdge == .left, "Toggling another platform must preserve geometry")
        for controller in multi.panels.values {
            controller.followWindow(windows: [], apps: [])
            precondition(!controller.panel.isVisible && controller.followedSource == controller.panelSource, "A missing host must not attach to another Agent")
            if !controller.minimized { precondition(controller.targetFrame == nil) }
        }
        var multiQuitCalls = 0
        multi.terminateApplication = { multiQuitCalls += 1 }
        claudePanel.closePanel()
        precondition(multiQuitCalls == 0 && claudePanel.minimized, "Closing one panel must not quit other Agents")
        for item in multi.workAgentMenu.items { multi.chooseWorkAgent(item) }
        precondition(multi.enabledSources.isEmpty && multi.panels.values.allSatisfy { !$0.displayEnabled && !$0.panel.isVisible })
        precondition(AppDelegate(preferences: multiDefaults).enabledSources.isEmpty, "Explicit empty selection must not re-enable defaults")
        for controller in multi.panels.values { controller.panel.close() }
        NSStatusBar.system.removeStatusItem(multi.statusItem)
        // Exercise the actual header-drag callbacks for every desktop source and side.
        let edgeTest = AgentPanelController(orderDefaults: nil)
        edgeTest.makePanel(); edgeTest.displayEnabled = true
        let hostFrame = CGRect(x: screen.midX - 150, y: screen.midY - 100, width: 300, height: 200)
        edgeTest.targetFrame = hostFrame; edgeTest.agentFrames = [hostFrame]
        edgeTest.tasks = [task(40)]
        for (source, _) in AppDelegate.workAgents {
            edgeTest.followedSource = source
            edgeTest.preferredEdge = .right; edgeTest.restingPlacement = nil; edgeTest.restingTarget = nil
            edgeTest.placePanel()
            for edge in [DockEdge.bottom, .left, .top, .right] {
                let surface = edgeTest.panel.contentView as! DockSurface
                let size = edgeTest.panelSize(compact: false)
                let point: CGPoint
                switch edge {
                case .bottom: point = CGPoint(x: hostFrame.minX + 24, y: hostFrame.minY - 18)
                case .top: point = CGPoint(x: hostFrame.minX + 24, y: hostFrame.maxY + 6 + size.height - 12)
                case .left: point = CGPoint(x: hostFrame.minX - 6 - size.width + 24, y: hostFrame.midY)
                case .right: point = CGPoint(x: hostFrame.maxX + 30, y: hostFrame.midY)
                }
                surface.beginDrag?(CGPoint(x: edgeTest.panel.frame.minX + 24, y: edgeTest.panel.frame.maxY - 12))
                surface.drag?(point)
                surface.endDrag?()
                precondition(edgeTest.currentPlacement?.edge == edge && edgeTest.panel.isVisible, "\(source) must move to \(edge)")
                precondition(!edgeTest.panel.frame.intersects(hostFrame))
            }
        }
        edgeTest.panel.close()
        let orderSuite = "dev.ontheway.test-order.\(UUID().uuidString)"
        let orderDefaults = UserDefaults(suiteName: orderSuite)!
        defer { orderDefaults.removePersistentDomain(forName: orderSuite) }
        let ordering = AgentPanelController(orderDefaults: orderDefaults)
        ordering.makePanel(); ordering.displayEnabled = false
        func orderedTask(_ key: String, _ start: Double, version: Int = 1, status: String = "running") -> TaskSnapshot {
            TaskSnapshot(key: key, source: "codex", title: "设计AI任务进度工具", status: status, detail: "", updatedAt: start + 100,
                         toolsDone: 1, progress: ProgressSnapshot(percent: 40, confidence: "reported", basis: "", stale: false),
                         inputVersion: version, startedAt: start)
        }
        let early = orderedTask("a", 100), late = orderedTask("b", 200), last = orderedTask("c", 300)
        ordering.acceptSnapshot([last, early, late])
        precondition(ordering.visibleTasks().map(\.key) == ["a", "b", "c"])
        ordering.acceptSnapshot([late, last, early])
        precondition(ordering.visibleTasks().map(\.key) == ["a", "b", "c"], "Snapshot order must not move rows")
        ordering.panel.setFrame(CGRect(x: screen.minX + 100, y: screen.minY + 100, width: 500, height: 220), display: true)
        ordering.renderRows(ordering.visibleTasks(), panelWidth: 500)
        ordering.scrollHeight.constant = 3 * TaskRowView.rowStride(compact: ordering.compactLayout)
        ordering.panel.contentView!.layoutSubtreeIfNeeded()
        let selectedRow = ordering.rows.arrangedSubviews[2] as! TaskRowView
        selectedRow.bar.advance(at: CACurrentMediaTime() + 1)
        func rowEvent(_ type: NSEvent.EventType, _ row: NSView) -> NSEvent {
            let point = row.convert(CGPoint(x: row.bounds.midX, y: row.bounds.midY), to: nil)
            return NSEvent.mouseEvent(with: type, location: point, modifierFlags: [], timestamp: 0,
                                     windowNumber: ordering.panel.windowNumber, context: nil,
                                     eventNumber: 0, clickCount: 1, pressure: 1)!
        }
        selectedRow.mouseDown(with: rowEvent(.leftMouseDown, selectedRow))
        precondition(ordering.draggedRound == nil && selectedRow.layer!.borderWidth == 0, "Clicking alone must not show an outline")
        precondition(selectedRow.hitTest(CGPoint(x: selectedRow.frame.midX, y: selectedRow.frame.midY)) === selectedRow)
        let targetRow = ordering.rows.arrangedSubviews[0] as! TaskRowView
        let dragEvent = rowEvent(.leftMouseDragged, targetRow)
        selectedRow.mouseDragged(with: dragEvent)
        precondition(ordering.lastRenderedKeys == ["c", "a", "b"], "Other cards must make room before mouse-up")
        precondition(ordering.draggingTask && ordering.draggedRound == last.roundIdentity && selectedRow.layer!.borderWidth == 1)
        let lifted = selectedRow.dragPreview!
        precondition(lifted.ignoresMouseEvents && lifted.hasShadow && lifted.parent === ordering.panel)
        precondition(lifted.frame.size == selectedRow.bounds.size && selectedRow.alphaValue == 0.18)
        let targetCenter = ordering.panel.convertPoint(toScreen: dragEvent.locationInWindow)
        precondition(abs(lifted.frame.midX - targetCenter.x) < 1 && abs(lifted.frame.midY - targetCenter.y) < 1, "Lifted card must follow the mouse: frame=\(lifted.frame), expectedCenter=\(targetCenter)")
        precondition((lifted.contentView as? NSImageView)?.image != nil, "Preview contains the entire task card")
        ordering.acceptSnapshot([early, last, late])
        ordering.renderRows(ordering.visibleTasks(), panelWidth: 500)
        precondition(ordering.rows.arrangedSubviews[0] === selectedRow, "Polling must not replace the dragged row")
        selectedRow.mouseUp(with: rowEvent(.leftMouseUp, selectedRow))
        precondition(selectedRow.dragPreview == nil && selectedRow.layer!.borderWidth == 0 && lifted.contentView!.layer!.borderWidth == 0, "Mouse-up clears both row and landing-preview outlines immediately")
        RunLoop.current.run(until: Date(timeIntervalSinceNow: 0.25))
        precondition(lifted.parent == nil && !lifted.isVisible && selectedRow.alphaValue == 1, "Landing must remove the preview and restore the row")
        precondition(!ordering.draggingTask && ordering.visibleTasks().map(\.key) == ["c", "a", "b"], "Drop inserts without reversing the remaining cards")
        ordering.renderRows(ordering.visibleTasks(), panelWidth: 500)
        let movedRow = ordering.rows.arrangedSubviews[0] as! TaskRowView
        precondition(movedRow.bar === selectedRow.bar && movedRow.bar.displayedPercent == 40)
        precondition(movedRow.layer!.borderWidth == 0)
        let color = NSColor(cgColor: movedRow.layer!.borderColor!)!.usingColorSpace(.deviceRGB)!
        precondition(abs(color.redComponent - color.blueComponent) < 0.01, "Selection outline must be neutral gray")
        ordering.beginTaskDrag(last)
        ordering.moveTaskDrag(last, to: rowEvent(.leftMouseDragged, ordering.rows.arrangedSubviews[2]).locationInWindow)
        precondition(ordering.lastRenderedKeys == ["a", "c", "b"], "Dragging between two cards must create an insertion gap")
        _ = ordering.dropTask(last, at: CGPoint(x: -1000, y: -1000))
        precondition(ordering.lastRenderedKeys == ["c", "a", "b"] && ordering.visibleTasks().map(\.key) == ["c", "a", "b"], "Outside release restores the original order")
        precondition(ordering.draggedRound == nil && movedRow.layer!.borderWidth == 0, "Cancelled drag clears the outline")
        ordering.beginTaskDrag(last)
        _ = ordering.dropTask(last, at: rowEvent(.leftMouseUp, movedRow).locationInWindow)
        precondition(ordering.draggedRound == nil && movedRow.layer!.borderWidth == 0 && ordering.lastRenderedKeys == ["c", "a", "b"], "Unchanged drop also clears the outline")
        // A fresh process must read the saved IDs, not the original delegate's in-memory order.
        orderDefaults.synchronize()
        let reader = Process()
        reader.executableURL = URL(fileURLWithPath: CommandLine.arguments[0])
        reader.arguments = ["--read-task-order", orderSuite]
        let readerOutput = Pipe(); reader.standardOutput = readerOutput
        try! reader.run()
        let persisted = String(data: readerOutput.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8)!.trimmingCharacters(in: .whitespacesAndNewlines)
        reader.waitUntilExit()
        precondition(reader.terminationStatus == 0 && persisted == "c,a,b", "Order must survive a process restart")
        let restored = AgentPanelController(orderDefaults: UserDefaults(suiteName: orderSuite)!)
        restored.acceptSnapshot([])
        restored.acceptSnapshot([late])
        restored.acceptSnapshot([early, late, last])
        precondition(restored.visibleTasks().map(\.key) == ["c", "a", "b"], "Empty and partial startup snapshots must not erase saved positions")
        let historical = AgentPanelController(orderDefaults: UserDefaults(suiteName: orderSuite)!)
        historical.acceptSnapshot([orderedTask("c", 300, status: "completed"), orderedTask("a", 100, status: "closed"), late])
        precondition(historical.visibleTasks().map(\.key) == ["b"], "Saved order must never revive completed or closed tasks")
        let menuRow = ordering.rows.arrangedSubviews[1] as! TaskRowView
        let contextMenu = menuRow.menu(for: rowEvent(.rightMouseDown, menuRow))!
        precondition(contextMenu.items.count == 1 && contextMenu.items[0].title == "置顶" && contextMenu.items[0].image != nil)
        precondition(ordering.draggedRound == nil && movedRow.layer!.borderWidth == 0 && menuRow.layer!.borderWidth == 0, "Context menu must not leave an outline")
        NSApp.sendAction(contextMenu.items[0].action!, to: contextMenu.items[0].target, from: contextMenu.items[0])
        precondition(ordering.visibleTasks().map(\.key) == ["a", "c", "b"])
        ordering.acceptSnapshot([late, early, last])
        precondition(ordering.visibleTasks().map(\.key) == ["a", "c", "b"], "Manual order survives polling")
        ordering.acceptSnapshot([orderedTask("a", 400, version: 2), late, last])
        precondition(ordering.draggedRound == nil && ordering.visibleTasks().map(\.key) == ["a", "c", "b"], "A new input keeps the saved conversation position")
        ordering.pinTask(late)
        ordering.acceptSnapshot([orderedTask("b", 200, status: "closed"), last])
        precondition(ordering.visibleTasks().map(\.key) == ["c"], "Manually ordered closed tasks must still disappear")
        let stable = AgentPanelController(orderDefaults: nil)
        stable.makePanel(); stable.displayEnabled = false
        stable.acceptSnapshot([last, early, late])
        stable.acceptSnapshot([orderedTask("c", 1, status: "waiting"), orderedTask("a", 999), orderedTask("b", 3, status: "failed")])
        precondition(stable.visibleTasks().map(\.key) == ["a", "b", "c"], "Timestamp and status updates must not reorder existing tasks")
        stable.acceptSnapshot([])
        stable.acceptSnapshot([orderedTask("c", 1), orderedTask("b", 3), orderedTask("a", 999)])
        precondition(stable.visibleTasks().map(\.key) == ["a", "b", "c"], "Transient empty snapshots must preserve arrival order")
        // A retained progress view used to acquire another width constraint on
        // every compact/inline rebuild. Stress the actual row reuse path.
        let endurance = AgentPanelController(orderDefaults: nil)
        endurance.makePanel(); endurance.displayEnabled = false
        endurance.acceptSnapshot([early, late, last])
        endurance.renderRows(endurance.visibleTasks(), panelWidth: 520)
        let enduringBars = endurance.rows.arrangedSubviews.compactMap { ($0 as? TaskRowView)?.bar }
        let initialConstraints = enduringBars.map { $0.constraints.count }
        let initialUpdates = endurance.rowUpdateCount
        for _ in 0..<1000 { endurance.renderRows(endurance.visibleTasks(), panelWidth: 520) }
        precondition(endurance.rowUpdateCount == initialUpdates, "Unchanged window-follow polls must not rewrite rows")
        endurance.suspendPresentation()
        endurance.renderRows(endurance.visibleTasks(), panelWidth: 520)
        precondition(endurance.rowUpdateCount == initialUpdates + 1, "Restore must render immediately even without a new task event")
        precondition(enduringBars.allSatisfy { !$0.animationSuspended }, "Restore must immediately resume existing animations")
        for iteration in 0..<1000 {
            autoreleasepool {
                endurance.compactLayout = iteration.isMultiple(of: 2)
                endurance.renderRows(endurance.visibleTasks(), panelWidth: endurance.compactLayout ? 220 : 520)
            }
        }
        precondition(enduringBars.map { $0.constraints.count } == initialConstraints, "Resizing must not accumulate width constraints on reused progress views")
        precondition(endurance.rows.arrangedSubviews.count == 3)
        for (old, row) in zip(enduringBars, endurance.rows.arrangedSubviews.compactMap({ $0 as? TaskRowView })) {
            precondition(old === row.bar, "Layout changes should retain the three existing progress views")
        }
        let retainedOrder = AgentPanelController(orderDefaults: nil)
        retainedOrder.acceptSnapshot([early, late, last])
        retainedOrder.saveTaskOrder(["c", "a", "b", "old-manual-task"])
        for index in 0..<10000 {
            retainedOrder.acceptSnapshot([early, late, last, orderedTask("past-\(index)", Double(index + 1000))])
        }
        precondition(retainedOrder.automaticTaskKeys.count <= AgentPanelController.inactiveOrderLimit + 4, "Expired automatic ordering IDs must not grow forever")
        precondition(Array(retainedOrder.automaticTaskKeys.prefix(3)) == ["a", "b", "c"], "Long-running tasks keep their original arrival positions")
        precondition(retainedOrder.manualTaskKeys == ["c", "a", "b", "old-manual-task"], "Resource cleanup must preserve explicit manual order")
        retainedOrder.acceptSnapshot([last, late, early])
        precondition(retainedOrder.visibleTasks().map(\.key) == ["c", "a", "b"])
        endurance.panel.orderOut(nil)
        let newcomer = orderedTask("d", 0)
        stable.acceptSnapshot([newcomer, last, late, early])
        precondition(stable.visibleTasks().map(\.key) == ["a", "b", "c", "d"], "New arrivals append without displacing existing rows")
        let finishTime = Date()
        var firstEnded = early; firstEnded.status = "completed"
        stable.acceptSnapshot([newcomer, last, late, firstEnded], now: finishTime)
        stable.renderRows(stable.visibleTasks(now: finishTime), panelWidth: 500)
        let fullRow = stable.rows.arrangedSubviews.first as! TaskRowView
        fullRow.bar.advance(at: CACurrentMediaTime() + 1)
        precondition(fullRow.valueLabel.stringValue == "100%")
        let holdUntil = stable.finishing[early.key]!.until
        // Even if the backend omits the completed row, the visible row owns its hold.
        stable.acceptSnapshot([late, last, newcomer], now: holdUntil.addingTimeInterval(-1))
        precondition(stable.visibleTasks(now: holdUntil.addingTimeInterval(-0.01)).map(\.key) == ["a", "b", "c", "d"])
        stable.renderRows(stable.visibleTasks(now: holdUntil), panelWidth: 500)
        precondition(stable.lastRenderedKeys == ["b", "c", "d"], "Only the finished row leaves; following rows fill the gap in order")
        stable.panel.close()
        ordering.panel.close()
        delegate.tasks = [task(20)]
        for width: CGFloat in [180, 194, 319, 320, 500] {
            let compact = width < 320
            delegate.applyPlacement(DockPlacement(frame: CGRect(x: screen.minX, y: screen.minY, width: width, height: delegate.minimumPanelHeight(compact: compact)), edge: .right, compact: compact))
            delegate.panel.contentView!.layoutSubtreeIfNeeded()
            let row = delegate.rows.arrangedSubviews.first as! TaskRowView
            row.layoutSubtreeIfNeeded()
            precondition(row.titleLabel.stringValue.hasPrefix("设计人"))
            if width == 180 { precondition(row.valueLabel.stringValue == (NSWorkspace.shared.accessibilityDisplayShouldReduceMotion ? "≈20%" : "0%")) }
            row.bar.advance(at: CACurrentMediaTime() + 1)
            precondition(row.valueLabel.stringValue == "≈20%")
            if compact {
                let titleX = row.titleLabel.convert(CGPoint(x: row.titleLabel.alignmentRectInsets.left, y: 0), to: row).x
                let barX = row.bar.convert(.zero, to: row).x
                precondition(abs(titleX - barX) < 0.01, "Compact progress must align with the title")
                let percentageRight = row.valueLabel.convert(CGPoint(x: row.valueLabel.bounds.maxX - row.valueLabel.alignmentRectInsets.right, y: 0), to: row).x
                let trackRight = row.bar.convert(CGPoint(x: row.bar.bounds.maxX, y: 0), to: row).x
                precondition(abs(trackRight - percentageRight) < 0.01, "Compact track must end at the percentage's right edge")
            }
            precondition(!row.valueLabel.isHidden && row.valueLabel.frame.width >= 44)
            precondition(row.bar.frame.width >= 32)
            let nameFrame = row.titleLabel.convert(row.titleLabel.bounds, to: row)
            let valueFrame = row.valueSlot.convert(row.valueSlot.bounds, to: row)
            precondition(nameFrame.minX >= TaskRowView.horizontalInset - 2, "Name needs space inside the border")
            precondition(row.bounds.maxX - valueFrame.maxX >= TaskRowView.horizontalInset - 1, "Percentage needs space inside the border")
            precondition(nameFrame.minY >= TaskRowView.verticalInset - 2 && row.bounds.maxY - nameFrame.maxY >= TaskRowView.verticalInset - 2)
            let percentageFrame = row.valueLabel.convert(row.valueLabel.bounds, to: delegate.panel.contentView!)
            precondition(delegate.panel.contentView!.bounds.contains(percentageFrame), "Percentage clipped at width \(width)")
            func buttons(_ view: NSView) -> [NSButton] { (view as? NSButton).map { [$0] } ?? view.subviews.flatMap(buttons) }
            let controls = buttons(delegate.panel.contentView!)
            precondition(controls.count == 2)
            for button in controls {
                precondition(!button.isHidden && button.frame.width >= 20)
                precondition(delegate.panel.contentView!.bounds.contains(button.convert(button.bounds, to: delegate.panel.contentView!)))
            }
            delegate.renderRows([task(70)])
            precondition(delegate.rows.arrangedSubviews.first === row, "Updates must reuse the visible row")
            row.bar.advance(at: CACurrentMediaTime() + 1)
            precondition(row.valueLabel.stringValue == "≈70%")
            precondition(abs(row.bar.renderedProgressWidth - row.bar.bounds.width * 0.7) < 0.01)
        }

        // The exact user example must reach three visible characters before disappearing.
        let example = task(20, title: "设计AI任务进度工具")
        // Hidden/occluded views pause all decoration and cannot reveal cached tasks
        // until a fresh response for the current visibility generation arrives.
        let sleeping = AgentPanelController(orderDefaults: nil)
        sleeping.makePanel(); sleeping.followedSource = "codex"
        sleeping.targetFrame = CGRect(x: screen.midX - 200, y: screen.midY - 150, width: 400, height: 300)
        sleeping.agentFrames = [sleeping.targetFrame!]; sleeping.preferredEdge = .bottom
        sleeping.acceptSnapshot([example])
        sleeping.applyPlacement(DockPlacement(frame: CGRect(x: screen.minX, y: screen.minY, width: 320, height: 100), edge: .bottom, compact: false))
        let sleepingRow = sleeping.rows.arrangedSubviews.first as! TaskRowView
        sleepingRow.bar.advance(at: CACurrentMediaTime() + 1)
        sleeping.tracksOcclusion = true
        sleeping.setOccluded(true)
        precondition(sleeping.awaitingFreshSnapshot && sleeping.scroll.isHidden && !sleepingRow.bar.hasDecorativeAnimations)
        let obsolete = sleeping.resumeGeneration
        sleeping.setOccluded(false); sleeping.setOccluded(true); sleeping.setOccluded(false)
        sleeping.completeResume(generation: obsolete)
        precondition(sleeping.awaitingFreshSnapshot, "A response from an earlier cover/uncover cycle must not reveal rows")
        var finishedWhileHidden = example; finishedWhileHidden.status = "stopped"
        sleeping.acceptVerifiedSnapshot([finishedWhileHidden], readiness: SourceReadiness(status: "ready", progress: 1))
        precondition(!sleeping.scroll.isHidden && sleeping.visibleTasks().isEmpty && sleeping.finishing.isEmpty)
        sleeping.completeResume(generation: sleeping.resumeGeneration)
        sleeping.acceptVerifiedSnapshot([finishedWhileHidden], readiness: SourceReadiness(status: "ready", progress: 1))
        precondition(!sleeping.awaitingFreshSnapshot && sleeping.visibleTasks().isEmpty && sleeping.finishing.isEmpty)
        sleeping.minimizePanel()
        let energyApp = AppDelegate(preferences: nil)
        energyApp.panels["codex"] = sleeping
        precondition(energyApp.pollInterval == 3)
        let streamed = AppDelegate(preferences: nil)
        streamed.panels["codex"] = sleeping
        streamed.receive(Snapshot(tasks: [finishedWhileHidden], sources: nil, now: 200))
        let updates = streamed.snapshotUpdateCount
        for tick in 201...210 { streamed.receive(Snapshot(tasks: [finishedWhileHidden], sources: nil, now: Double(tick))) }
        precondition(streamed.snapshotUpdateCount == updates, "Identical SSE/poll snapshots must not rebuild hidden or visible UI")
        streamed.receive(Snapshot(tasks: [finishedWhileHidden], sources: nil, now: 211), resumeGenerations: ["codex": sleeping.resumeGeneration])
        precondition(streamed.snapshotUpdateCount == updates + 1, "A restore acknowledgement is never deduplicated")
        streamed.receive(Snapshot(tasks: [example], sources: nil, now: 100))
        precondition(streamed.latestTasks[0].status == "stopped", "An older poll cannot resurrect a task after a newer streamed stop")
        let stream = TaskStream()
        var received = 0
        stream.onSnapshot = { _ in received += 1 }
        stream.consume(Data("data: {\"tasks\":[],\"sources\":{},\"now\":1}".utf8))
        precondition(received == 0)
        stream.consume(Data("\n\n: keepalive\n\ndata: {\"tasks\":[],\"now\":2}\n\n".utf8))
        precondition(received == 2, "The stream must handle partial frames and ignore heartbeat comments")
        sleeping.tracksOcclusion = false; sleeping.panel.orderOut(nil)
        delegate.tasks = [example]
        let measure: (String) -> CGFloat = { ($0 as NSString).size(withAttributes: [.font: NSFont.systemFont(ofSize: 11)]).width }
        let minimum = delegate.minimumPanelWidth()
        precondition(minimum < 190)
        var truncatedNames = Set<String>()
        for width in stride(from: (measure(example.title) + 120).rounded(.up), through: minimum, by: -1) {
            delegate.applyPlacement(DockPlacement(frame: CGRect(x: screen.minX, y: screen.minY, width: width, height: delegate.minimumPanelHeight(compact: true)), edge: .right, compact: true))
            delegate.panel.contentView!.layoutSubtreeIfNeeded()
            let row = delegate.rows.arrangedSubviews.first as! TaskRowView
            row.layoutSubtreeIfNeeded()
            row.bar.advance(at: CACurrentMediaTime() + 1)
            let title = row.titleLabel.stringValue
            precondition(title.hasPrefix("设计A"))
            if title.hasSuffix("...") { truncatedNames.insert(title) }
            precondition(row.valueLabel.stringValue == "≈20%")
            let percentageFrame = row.valueLabel.convert(row.valueLabel.bounds, to: delegate.panel.contentView!)
            let barFrame = row.bar.convert(row.bar.bounds, to: delegate.panel.contentView!)
            precondition(delegate.panel.contentView!.bounds.contains(percentageFrame))
            precondition(delegate.panel.contentView!.bounds.contains(barFrame) && barFrame.width >= 32)
            func buttons(_ view: NSView) -> [NSButton] { (view as? NSButton).map { [$0] } ?? view.subviews.flatMap(buttons) }
            let controls = buttons(delegate.panel.contentView!)
            precondition(controls.count == 2)
            for button in controls {
                precondition(!button.isHidden && button.frame.width >= 20)
                precondition(delegate.panel.contentView!.bounds.contains(button.convert(button.bounds, to: delegate.panel.contentView!)))
            }
            precondition(abs(delegate.panel.frame.width - width) < 0.01, "AppKit must honor the requested width")
            if width == minimum { precondition(title == "设计A...", "Minimum should preserve exactly three visible characters: \(title)") }
        }
        precondition(truncatedNames.count >= 5, "Title must progressively shorten, not jump to one fixed abbreviation")
        precondition(minimumTaskNameWidth("设计 AI任务", measure: measure) > minimumTaskNameWidth("设计AI任务", measure: measure))
        for edge in [DockEdge.left, .right] {
            delegate.preferredEdge = edge
            delegate.restingPlacement = nil; delegate.restingTarget = nil
            for available in [minimum + 1, minimum, minimum - 1, 0, minimum, 350] {
                let x = edge == .right ? screen.maxX - 400 - 6 - available : screen.minX + 6 + available
                delegate.targetFrame = CGRect(x: x, y: screen.minY + 200, width: 400, height: 400)
                delegate.agentFrames = [delegate.targetFrame!]
                delegate.placePanel()
                precondition(delegate.preferredEdge == edge)
                precondition(delegate.panel.isVisible == (available >= minimum))
                if delegate.panel.isVisible { precondition(screen.contains(delegate.panel.frame)) }
            }
        }

        // Waiting replaces the percentage with an unscaled badge and freezes the visible fill.
        var waiting = example; waiting.status = "waiting"
        waiting.progress = ProgressSnapshot(percent: 80, confidence: "low", basis: "", stale: false)
        delegate.tasks = [waiting]
        let waitingMinimum = delegate.minimumPanelWidth()
        precondition(waitingMinimum == minimum, "Running rows must reserve the full waiting-label width")
        for edge in [DockEdge.left, .right] {
            for width in [waitingMinimum, 194, 320, 500] as [CGFloat] {
                delegate.tasks = [example]
                delegate.applyPlacement(DockPlacement(frame: CGRect(x: screen.minX, y: screen.minY, width: width, height: delegate.minimumPanelHeight(compact: width < 320)), edge: edge, compact: width < 320))
                let row = delegate.rows.arrangedSubviews.first as! TaskRowView
                row.bar.advance(at: CACurrentMediaTime() + 1)
                let frozen = row.bar.displayedPercent
                delegate.tasks = [waiting]
                delegate.renderRows([waiting])
                delegate.panel.contentView!.layoutSubtreeIfNeeded()
                let header = delegate.heading.superview as! NSStackView
                for button in header.arrangedSubviews.compactMap({ $0 as? NSButton }) {
                    precondition(button.frame.width == 20 && button.frame.maxX <= header.bounds.maxX + 0.5, "Header must not clip minimize or close at minimum width")
                }
                precondition(row.bar.displayedPercent == frozen)
                row.bar.advance(at: CACurrentMediaTime() + 1)
                precondition(row.bar.displayedPercent == frozen, "Waiting must stop an active tween")
                precondition(row.valueLabel.isHidden && !row.waitingBadge.isHidden)
                let shortened = row.compact && row.titleLabel.stringValue != waiting.title
                precondition(row.waitingLabel.stringValue == (shortened ? "↵" : "等待输入"))
                precondition(row.waitingBadge.frame.size == CGSize(width: shortened ? 20 : 68, height: shortened ? 16 : 22))
                precondition(row.waitingLabel.font?.pointSize == 11)
                precondition(row.waitingLabel.font == NSFont.systemFont(ofSize: 11, weight: shortened ? .regular : .medium))
                precondition(abs(row.waitingLabel.frame.midY - row.waitingBadge.bounds.midY - (shortened ? -1 : 0)) < 0.01,
                             "Return glyph needs optical centering: label=\(row.waitingLabel.frame), badge=\(row.waitingBadge.bounds), shortened=\(shortened)")
                precondition(row.waitingBadge.layer?.cornerRadius == (shortened ? 7 : 5))
                precondition(row.waitingBadge.layer?.cornerCurve == .continuous)
                precondition(row.waitingBadge.bounds.contains(row.waitingLabel.convert(row.waitingLabel.bounds, to: row.waitingBadge)), "Smaller badge must still contain the return glyph")
                precondition(row.titleLabel.stringValue.hasPrefix("设计A"))
                let content = delegate.panel.contentView!
                precondition(content.bounds.contains(row.waitingBadge.convert(row.waitingBadge.bounds, to: content)))
                precondition(content.bounds.contains(row.bar.convert(row.bar.bounds, to: content)))
                func buttons(_ view: NSView) -> [NSButton] { (view as? NSButton).map { [$0] } ?? view.subviews.flatMap(buttons) }
                for button in buttons(content) { precondition(content.bounds.contains(button.convert(button.bounds, to: content))) }
                if width == waitingMinimum { precondition(row.titleLabel.stringValue == "设计A...") }
                // Resume on the same round; the retained fill animates toward the new evidence.
                var resumed = waiting; resumed.status = "running"
                delegate.renderRows([resumed])
                row.bar.advance(at: CACurrentMediaTime() + 1)
                precondition(row.valueLabel.stringValue == "≈80%" && row.waitingBadge.isHidden)
            }
            delegate.preferredEdge = edge
            delegate.restingPlacement = nil; delegate.restingTarget = nil
            delegate.tasks = [waiting]
            for available in [waitingMinimum - 1, waitingMinimum] {
                let x = edge == .right ? screen.maxX - 400 - 6 - available : screen.minX + 6 + available
                delegate.targetFrame = CGRect(x: x, y: screen.minY + 200, width: 400, height: 400)
                delegate.agentFrames = [delegate.targetFrame!]
                delegate.placePanel()
                precondition(delegate.panel.isVisible == (available >= waitingMinimum))
            }
        }
        // Mixed states and different names share track endpoints and status-column geometry.
        var mixed = [task(40, title: "短名", key: "aligned-running"),
                     task(65, title: example.title, key: "aligned-waiting"),
                     task(80, title: "另一个正在运行的很长任务", key: "aligned-long")]
        mixed[1].status = "waiting"
        delegate.tasks = mixed
        let mixedMinimum = delegate.minimumPanelWidth()
        for edge in [DockEdge.left, .right, .bottom] {
            for width in [mixedMinimum, 194, 319, 320, 500] as [CGFloat] {
                if edge == .bottom && width < 320 { continue }
                delegate.tasks = mixed
                delegate.applyPlacement(DockPlacement(frame: CGRect(x: screen.minX, y: screen.minY, width: width,
                    height: delegate.minimumPanelHeight(compact: width < 320)), edge: edge, compact: width < 320))
                delegate.panel.contentView!.layoutSubtreeIfNeeded()
                let alignedRows = delegate.rows.arrangedSubviews.compactMap { $0 as? TaskRowView }
                let content = delegate.panel.contentView!
                let tracks = alignedRows.map { $0.bar.convert($0.bar.bounds, to: content) }
                for (index, row) in alignedRows.enumerated() {
                    precondition(abs(tracks[index].minX - tracks[0].minX) < 0.01 && abs(tracks[index].maxX - tracks[0].maxX) < 0.01, "Waiting must not change track alignment at width \(width)")
                    precondition(content.bounds.contains(tracks[index]) && tracks[index].width >= 32)
                    precondition(row.valueSlot.frame.width == TaskRowView.statusWidth)
                    precondition(content.bounds.contains(row.valueSlot.convert(row.valueSlot.bounds, to: content)))
                }
                let waitingRow = alignedRows.first { $0.taskKey == mixed[1].key }!
                precondition(!waitingRow.waitingBadge.isHidden)
                let shortened = waitingRow.compact && waitingRow.titleLabel.stringValue != mixed[1].title
                precondition(waitingRow.waitingBadge.frame.size == CGSize(width: shortened ? 20 : 68, height: shortened ? 16 : 22))
                if width < 320 {
                    for (row, track) in zip(alignedRows, tracks) {
                        let slot = row.valueSlot.convert(row.valueSlot.bounds, to: content)
                        precondition(abs(track.maxX - slot.maxX) < 0.01, "Compact waiting and percentage columns share the track end")
                    }
                }
                var resumedMixed = mixed; resumedMixed[1].status = "running"
                delegate.renderRows(resumedMixed)
                delegate.panel.contentView!.layoutSubtreeIfNeeded()
                for (row, oldTrack) in zip(alignedRows, tracks) {
                    let track = row.bar.convert(row.bar.bounds, to: content)
                    precondition(abs(track.minX - oldTrack.minX) < 0.01 && abs(track.maxX - oldTrack.maxX) < 0.01, "Status changes must leave the track in place")
                }
            }
        }
        // Inline tracks grow and shrink with the window instead of staying near 92 pt.
        delegate.tasks = mixed
        var inlineWidths: [CGFloat] = []
        for width: CGFloat in [320, 400, 600, 320] {
            delegate.applyPlacement(DockPlacement(frame: CGRect(x: screen.minX, y: screen.minY, width: width,
                height: delegate.minimumPanelHeight(compact: false)), edge: .bottom, compact: false))
            delegate.panel.contentView!.layoutSubtreeIfNeeded()
            let inlineRows = delegate.rows.arrangedSubviews.compactMap { $0 as? TaskRowView }
            let barWidth = inlineRows[0].bar.frame.width
            inlineWidths.append(barWidth)
            precondition(barWidth >= 118, "Default inline track should be visibly longer")
            for row in inlineRows {
                precondition(abs(row.bar.frame.width - barWidth) < 0.01, "All statuses share the same growing track")
                precondition(row.bar.frame.maxX + 7 <= row.valueSlot.frame.minX)
                let titleAlignment = row.titleLabel.alignmentRect(forFrame: row.titleLabel.frame)
                precondition(titleAlignment.maxX + 7 <= row.bar.frame.minX, "Inline title and track need visible spacing")
                precondition(row.valueSlot.frame.maxX <= row.bounds.maxX - TaskRowView.horizontalInset + 0.01)
            }
        }
        precondition(inlineWidths[0] < inlineWidths[1] && inlineWidths[1] < inlineWidths[2])
        precondition(abs(inlineWidths[0] - inlineWidths[3]) < 0.01, "Shrinking must reverse the responsive layout")
        // Reuse the same waiting row across shrink/expand, including a naturally literal ellipsis.
        for compact in [true, false] {
            let row = TaskRowView(compact: compact)
            for width: CGFloat in [600, 160, 600] {
                row.update(waiting, width: width)
                precondition(row.waitingLabel.stringValue == (compact && width == 160 ? "↵" : "等待输入"))
            }
            var literal = task(40, title: "任务..."); literal.status = "waiting"
            row.update(literal, width: 600)
            precondition(row.waitingLabel.stringValue == "等待输入", "Literal ellipses are not layout truncation")
        }
        // Expanding across the stacked/inline boundary must never re-abbreviate
        // the waiting label just because inline titles use a proportional column.
        delegate.tasks = [waiting]
        for width: CGFloat in [194, 240, 300, 319, 320, 321, 400, 600, 320, 319, 240, 194, 600] {
            delegate.applyPlacement(DockPlacement(frame: CGRect(x: screen.minX, y: screen.minY, width: width,
                height: delegate.minimumPanelHeight(compact: width < 320)), edge: .right, compact: width < 320))
            let row = delegate.rows.arrangedSubviews.first as! TaskRowView
            let expected = width < 320 && row.titleLabel.stringValue != waiting.title ? "↵" : "等待输入"
            for _ in 0..<3 {
                delegate.renderRows([waiting])
                delegate.panel.contentView!.layoutSubtreeIfNeeded()
                precondition(row.waitingLabel.stringValue == expected, "Repeated snapshots must retain the width-derived waiting label")
                precondition(delegate.panel.contentView!.bounds.contains(row.waitingBadge.convert(row.waitingBadge.bounds, to: delegate.panel.contentView!)))
            }
            if width >= 240 { precondition(expected == "等待输入", "An expanded window must keep the full waiting label across layout transitions") }
        }
        for edge in [DockEdge.left, .right] {
            delegate.tasks = mixed
            delegate.preferredEdge = edge; delegate.restingPlacement = nil; delegate.restingTarget = nil
            for available in [mixedMinimum, mixedMinimum - 1, mixedMinimum] {
                let x = edge == .right ? screen.maxX - 400 - 6 - available : screen.minX + 6 + available
                delegate.targetFrame = CGRect(x: x, y: screen.minY + 200, width: 400, height: 400)
                delegate.agentFrames = [delegate.targetFrame!]
                delegate.placePanel()
                precondition(delegate.panel.isVisible == (available >= mixedMinimum), "Mixed-state minimum governs external-space hiding")
                precondition(delegate.preferredEdge == edge)
            }
        }
        delegate.tasks = [waiting]
        delegate.renderRows([waiting])
        let movingRow = TaskRowView(compact: true)
        // A stale/rechecking snapshot preserves visible progress until fresh evidence arrives.
        for compact in [false, true] {
            let staleRow = TaskRowView(compact: compact)
            staleRow.update(task(40), width: 320)
            staleRow.bar.advance(at: CACurrentMediaTime() + 1)
            var stale = task(80)
            stale.progress = ProgressSnapshot(percent: 80, confidence: "low", basis: "", stale: true)
            staleRow.update(stale, width: 320)
            staleRow.bar.advance(at: CACurrentMediaTime() + 1)
            precondition(staleRow.bar.displayedPercent == 40 && staleRow.valueLabel.stringValue == "≈40%")
            precondition(staleRow.stateLabel.stringValue.isEmpty && staleRow.waitingBadge.isHidden)
            staleRow.update(task(80), width: 320)
            staleRow.bar.advance(at: CACurrentMediaTime() + 1)
            precondition(staleRow.bar.displayedPercent == 80)
        }
        // Exercise hover/down/drag/exit/up handlers without synthesizing desktop input.
        let cursorWindow = DockPanel(contentRect: CGRect(x: 0, y: 0, width: 200, height: 100), styleMask: [.borderless], backing: .buffered, defer: false)
        cursorWindow.isReleasedWhenClosed = false
        let cursorSurface = DockSurface(frame: CGRect(x: 0, y: 0, width: 200, height: 100))
        cursorWindow.contentView = cursorSurface
        cursorSurface.updateTrackingAreas()
        precondition(cursorSurface.trackingAreas.contains { $0.options.contains([.activeAlways, .mouseMoved, .mouseEnteredAndExited]) })
        precondition(cursorSurface.trackingAreas.contains { $0.options.contains([.activeInKeyWindow, .cursorUpdate]) })
        precondition(!cursorSurface.trackingAreas.contains { $0.options.contains([.activeAlways, .cursorUpdate]) }, "AppKit does not support cursorUpdate with activeAlways")
        let edgePoints: [(CGPoint, ResizeEdges)] = [
            (CGPoint(x: 1, y: 50), .left), (CGPoint(x: 199, y: 50), .right),
            (CGPoint(x: 100, y: 1), .bottom), (CGPoint(x: 100, y: 99), .top),
            (CGPoint(x: 1, y: 1), [.left, .bottom]), (CGPoint(x: 199, y: 1), [.right, .bottom]),
            (CGPoint(x: 1, y: 99), [.left, .top]), (CGPoint(x: 199, y: 99), [.right, .top])]
        func mouseEvent(_ type: NSEvent.EventType, _ point: CGPoint) -> NSEvent {
            NSEvent.mouseEvent(with: type, location: point, modifierFlags: [], timestamp: 0,
                              windowNumber: cursorWindow.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)!
        }
        for (point, edges) in edgePoints {
            let expected = DockSurface.resizeCursor(for: edges).image.tiffRepresentation
            precondition(expected != NSCursor.arrow.image.tiffRepresentation)
            cursorSurface.mouseMoved(with: mouseEvent(.mouseMoved, point))
            precondition(NSCursor.current.image.tiffRepresentation == expected)
            cursorSurface.mouseDown(with: mouseEvent(.leftMouseDown, point))
            cursorSurface.mouseDragged(with: mouseEvent(.leftMouseDragged, CGPoint(x: -20, y: -20)))
            cursorSurface.mouseExited(with: mouseEvent(.mouseMoved, CGPoint(x: -20, y: -20)))
            precondition(NSCursor.current.image.tiffRepresentation == expected, "Resize cursor must survive dragging outside the panel")
            cursorSurface.mouseUp(with: mouseEvent(.leftMouseUp, CGPoint(x: 100, y: 50)))
            precondition(NSCursor.current == NSCursor.arrow)
        }
        cursorWindow.close()
        movingRow.update(task(70), width: 200)
        movingRow.bar.advance(at: CACurrentMediaTime() + 0.2)
        let midAnimation = movingRow.bar.displayedPercent
        if !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion { precondition(midAnimation > 0 && midAnimation < 70) }
        movingRow.update(waiting, width: 200)
        movingRow.bar.advance(at: CACurrentMediaTime() + 1)
        precondition(movingRow.bar.displayedPercent == midAnimation)
        precondition(movingRow.waitingLabel.stringValue == "等待输入")
        // A layout rebuild while waiting reuses the frozen progress view.
        let waitingRow = delegate.rows.arrangedSubviews.first as! TaskRowView
        let frozenPercent = waitingRow.bar.displayedPercent
        delegate.applyPlacement(DockPlacement(frame: CGRect(x: screen.minX, y: screen.minY, width: 320, height: delegate.minimumPanelHeight(compact: false)), edge: .bottom, compact: false))
        let rebuilt = delegate.rows.arrangedSubviews.first as! TaskRowView
        precondition(rebuilt.bar === waitingRow.bar && rebuilt.bar.displayedPercent == frozenPercent)

        // Manual shrinking stops at the readable minimum, unlike automatic space loss.
        let surface = delegate.panel.contentView as! DockSurface
        for edge in DockEdge.allCases {
            delegate.tasks = [example]
            delegate.manualSize = nil
            delegate.preferredEdge = edge
            delegate.restingPlacement = nil; delegate.restingTarget = nil
            delegate.targetFrame = CGRect(x: screen.midX - 200, y: screen.midY - 150, width: 400, height: 300)
            delegate.agentFrames = [delegate.targetFrame!]
            delegate.placePanel()
            surface.beginResize?(.zero, .right)
            for delta in [-500.0, -1000, -2000] {
                surface.resize?(CGPoint(x: delta, y: 0), .right)
                delegate.panel.contentView!.layoutSubtreeIfNeeded()
                precondition(delegate.panel.isVisible && delegate.panel.frame.width == minimum)
                let resizedRow = delegate.rows.arrangedSubviews.first as! TaskRowView
                precondition(resizedRow.titleLabel.stringValue == "设计A...")
                precondition(!resizedRow.valueLabel.isHidden)
            }
            surface.endDrag?()
            delegate.refresh()
            precondition(delegate.panel.isVisible && delegate.panel.frame.width == minimum, "Polling must preserve manual size")
            delegate.tasks = [waiting]
            delegate.refresh()
            precondition(delegate.panel.frame.width == waitingMinimum && delegate.panel.isVisible)
            let waitingRow = delegate.rows.arrangedSubviews.first as! TaskRowView
            delegate.panel.contentView!.layoutSubtreeIfNeeded()
            precondition(!waitingRow.waitingBadge.isHidden && waitingRow.waitingBadge.frame.width == 20)
            precondition(waitingRow.waitingLabel.stringValue == "↵")
            surface.beginResize?(.zero, .right)
            surface.resize?(CGPoint(x: 180, y: 0), .right)
            surface.endDrag?()
            precondition(delegate.panel.frame.width > waitingMinimum)
            let wantedWidth = delegate.manualSize!.width
            if edge == .right || edge == .left {
                var target = delegate.targetFrame!
                target.origin.x = edge == .right ? screen.maxX - target.width - 6 - waitingMinimum + 1 : screen.minX + 6 + waitingMinimum - 1
                delegate.targetFrame = target; delegate.agentFrames = [target]
                delegate.placePanel()
                precondition(!delegate.panel.isVisible, "Actual space loss still hides the panel")
                target.origin.x = screen.midX - 200
                delegate.targetFrame = target; delegate.agentFrames = [target]
                delegate.placePanel()
                precondition(delegate.panel.isVisible && delegate.panel.frame.width == wantedWidth)
            }
        }
        delegate.manualSize = nil

        let progress = AnimatedProgressView(frame: CGRect(x: 0, y: 0, width: 200, height: 6))
        progress.update(percent: 20, running: true)
        if !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
            precondition(progress.displayedPercent == 0)
            progress.advance(at: CACurrentMediaTime() + 0.45)
            precondition((9...11).contains(progress.displayedPercent))
        }
        progress.advance(at: CACurrentMediaTime() + 1)
        precondition(abs(progress.renderedProgressWidth - 40) < 0.01)
        progress.update(percent: 70, running: true)
        progress.advance(at: CACurrentMediaTime() + 1)
        precondition(abs(progress.renderedProgressWidth - 140) < 0.01)
        progress.update(percent: 30, running: true)
        progress.advance(at: CACurrentMediaTime() + 1)
        precondition(abs(progress.renderedProgressWidth - 60) < 0.01, "Scope increase must shrink the bar")
        if !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
            precondition(progress.hasDecorativeAnimations)
        }
        let settledRenders = progress.skinRenderCount
        for _ in 0..<20 { progress.update(percent: 30, running: true) }
        precondition(progress.skinRenderCount == settledRenders, "Identical polling must not rebuild skin layers")
        progress.setFrameSize(NSSize(width: 240, height: 6)); progress.layout()
        precondition(abs(progress.renderedProgressWidth - 72) < 0.01, "Resizing must invalidate the skin cache")
        let resizedRenders = progress.skinRenderCount
        progress.suspendAnimation()
        precondition(!progress.hasDecorativeAnimations)
        progress.update(percent: 30, running: true)
        precondition(progress.skinRenderCount > resizedRenders, "Restoring must reattach decorative animations")
        if !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion { precondition(progress.hasDecorativeAnimations) }
        progress.update(percent: 30, running: false)
        precondition(!progress.hasDecorativeAnimations)
        let row = delegate.rows.arrangedSubviews.first as! TaskRowView
        var newInput = task(60); newInput.inputVersion = 2
        row.update(newInput, width: 300)
        if !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion { precondition(row.valueLabel.stringValue == "0%") }
        row.bar.advance(at: CACurrentMediaTime() + 1)
        precondition(row.valueLabel.stringValue == "≈60%")
        let now = Date()
        delegate.tasks = [newInput]
        var ended = newInput; ended.status = "stopped"
        delegate.acceptSnapshot([ended], now: now)
        precondition(delegate.visibleTasks(now: now).first?.progress.percent == 100)
        // The five-second hold starts when the fill reaches 100%, not at receipt.
        delegate.renderRows(delegate.visibleTasks(now: now))
        let endingRow = delegate.rows.arrangedSubviews.first as! TaskRowView
        endingRow.bar.advance(at: CACurrentMediaTime() + 1)
        precondition(endingRow.valueLabel.stringValue == "100%")
        precondition(delegate.finishing[ended.key]!.reachedFull)
        let expiry = delegate.finishing[ended.key]!.until
        precondition(expiry.timeIntervalSinceNow > 4.9)
        delegate.completionDisplayed(ended, now: now.addingTimeInterval(3))
        precondition(delegate.finishing[ended.key]!.until == expiry, "Polling must not restart the hold")
        precondition(delegate.visibleTasks(now: expiry.addingTimeInterval(-0.01)).count == 1)
        precondition(delegate.visibleTasks(now: expiry).isEmpty)
        delegate.acceptSnapshot([ended], now: expiry.addingTimeInterval(1))
        precondition(delegate.visibleTasks(now: expiry.addingTimeInterval(1)).isEmpty)
        delegate.acceptSnapshot([newInput], now: now)
        precondition(delegate.finishing.isEmpty)
        delegate.acceptSnapshot([ended], now: now)
        newInput.inputVersion = 3
        delegate.acceptSnapshot([newInput], now: now)
        precondition(delegate.finishing.isEmpty)

        // A normal-level covering window must stay above the companion and its host.
        let host = NSWindow(contentRect: CGRect(x: screen.minX + 100, y: screen.minY + 100, width: 400, height: 300), styleMask: [.borderless], backing: .buffered, defer: false)
        let cover = NSWindow(contentRect: CGRect(x: screen.minX + 100, y: screen.minY + 100, width: 500, height: 400), styleMask: [.borderless], backing: .buffered, defer: false)
        // Materialize backing surfaces: empty windows can be omitted from the compositor list.
        host.contentView = NSTextField(labelWithString: "Layer host fixture")
        cover.contentView = NSTextField(labelWithString: "Layer cover fixture")
        host.orderFrontRegardless(); host.display()
        cover.orderFrontRegardless(); cover.display()
        // Layer ordering must not depend on geometry left by the preceding resize scenarios.
        delegate.panel.setFrame(CGRect(x: screen.minX + 510, y: screen.minY + 100, width: 180, height: 90), display: true)
        delegate.targetWindowNumber = host.windowNumber
        delegate.panel.order(.above, relativeTo: host.windowNumber)
        precondition(delegate.panel.level == .normal && !delegate.panel.isFloatingPanel)
        RunLoop.current.run(until: Date(timeIntervalSinceNow: 0.1))
        let windows = CGWindowListCopyWindowInfo(.optionOnScreenOnly, kCGNullWindowID) as! [[String: Any]]
        let ids = windows.compactMap { $0[kCGWindowNumber as String] as? Int }
        guard let coverIndex = ids.firstIndex(of: cover.windowNumber), let panelIndex = ids.firstIndex(of: delegate.panel.windowNumber), let hostIndex = ids.firstIndex(of: host.windowNumber) else {
            fatalError("Layer setup: cover=\(ids.contains(cover.windowNumber)), panel=\(ids.contains(delegate.panel.windowNumber)), host=\(ids.contains(host.windowNumber)), hostNumber=\(host.windowNumber), coverNumber=\(cover.windowNumber), hostVisible=\(host.isVisible), coverVisible=\(cover.isVisible), hostFrame=\(host.frame), panelVisible=\(delegate.panel.isVisible), frame=\(delegate.panel.frame), appHidden=\(app.isHidden)")
        }
        precondition(coverIndex < panelIndex)
        precondition(panelIndex < hostIndex)
        host.orderOut(nil); cover.orderOut(nil)
        let externalHost = Process()
        externalHost.executableURL = URL(fileURLWithPath: CommandLine.arguments[0])
        externalHost.arguments = ["--layer-host"]
        let output = Pipe(); externalHost.standardOutput = output; externalHost.standardError = FileHandle.nullDevice
        try! externalHost.run()
        let externalNumber = Int(String(data: output.fileHandleForReading.availableData, encoding: .utf8)!.trimmingCharacters(in: .whitespacesAndNewlines))!
        cover.orderFrontRegardless()
        delegate.panel.order(.above, relativeTo: externalNumber)
        RunLoop.current.run(until: Date(timeIntervalSinceNow: 0.1))
        let externalOrder = (CGWindowListCopyWindowInfo(.optionOnScreenOnly, kCGNullWindowID) as! [[String: Any]]).compactMap { $0[kCGWindowNumber as String] as? Int }
        externalHost.terminate(); externalHost.waitUntilExit()
        precondition(externalOrder.firstIndex(of: cover.windowNumber)! < externalOrder.firstIndex(of: delegate.panel.windowNumber)!)
        precondition(externalOrder.firstIndex(of: delegate.panel.windowNumber)! < externalOrder.firstIndex(of: externalNumber)!)
        cover.orderOut(nil)
        delegate.panel.orderOut(nil)
        testRealOcclusion()
        NSStatusBar.system.removeStatusItem(application.statusItem)
        DashboardTests.run()
        print("Native minimize/restore, footer and bidirectional progress animation tests passed.")
    }
    static func testRealOcclusion() {
        let app = NSApplication.shared
        let screen = NSScreen.main!.visibleFrame
        let actualOcclusion = AgentPanelController(orderDefaults: nil)
        actualOcclusion.makePanel()
        actualOcclusion.targetFrame = CGRect(x: screen.midX - 160, y: screen.midY + 106, width: 320, height: 200)
        actualOcclusion.agentFrames = [actualOcclusion.targetFrame!]; actualOcclusion.preferredEdge = .bottom
        actualOcclusion.manualSize = NSSize(width: 320, height: 100)
        actualOcclusion.acceptSnapshot([TaskSnapshot(key: "occlusion", source: "codex", title: "遮挡测试", status: "running", detail: "", updatedAt: 0, toolsDone: 1, progress: ProgressSnapshot(percent: 50, confidence: "low", basis: "", stale: false))])
        actualOcclusion.applyPlacement(DockPlacement(frame: CGRect(x: screen.midX - 160, y: screen.midY, width: 320, height: 100), edge: .bottom, compact: false))
        actualOcclusion.tracksOcclusion = true
        func pumpWindowEvents() {
            let deadline = Date(timeIntervalSinceNow: 0.6)
            while Date() < deadline {
                if let event = app.nextEvent(matching: .any, until: Date(timeIntervalSinceNow: 0.01), inMode: .default, dequeue: true) { app.sendEvent(event) }
                app.updateWindows()
            }
        }
        NSApp.activate(ignoringOtherApps: true)
        actualOcclusion.panel.makeKeyAndOrderFront(nil); actualOcclusion.panel.display()
        pumpWindowEvents()
        precondition(actualOcclusion.panel.occlusionState.contains(.visible), "The compositor fixture must start visible")
        // Use a separate app process: macOS may keep same-app windows marked
        // visible even beneath a sibling. This matches switching to another app.
        let coverFrame = actualOcclusion.panel.frame.insetBy(dx: -80, dy: -80)
        let coveringApp = Process()
        coveringApp.executableURL = URL(fileURLWithPath: CommandLine.arguments[0])
        coveringApp.arguments = ["--occlusion-cover", String(Double(coverFrame.minX)), String(Double(coverFrame.minY)), String(Double(coverFrame.width)), String(Double(coverFrame.height))]
        let output = Pipe(); coveringApp.standardOutput = output; coveringApp.standardError = FileHandle.nullDevice
        try! coveringApp.run()
        defer { if coveringApp.isRunning { coveringApp.terminate(); coveringApp.waitUntilExit() } }
        let coverNumber = Int(String(data: output.fileHandleForReading.availableData, encoding: .utf8)!.trimmingCharacters(in: .whitespacesAndNewlines))!
        pumpWindowEvents()
        let occlusionOrder = (CGWindowListCopyWindowInfo(.optionOnScreenOnly, kCGNullWindowID) as! [[String: Any]]).compactMap { $0[kCGWindowNumber as String] as? Int }
        precondition(occlusionOrder.firstIndex(of: coverNumber)! < occlusionOrder.firstIndex(of: actualOcclusion.panel.windowNumber)!, "External fixture must actually cover the panel")
        actualOcclusion.reconcileOcclusion(windows: CGWindowListCopyWindowInfo(.optionOnScreenOnly, kCGNullWindowID) as! [[String: Any]])
        precondition(actualOcclusion.occluded && actualOcclusion.awaitingFreshSnapshot, "Real external occlusion must suspend presentation: compositorVisible=\(actualOcclusion.panel.occlusionState.contains(.visible))")
        for row in actualOcclusion.rows.arrangedSubviews.compactMap({ $0 as? TaskRowView }) { precondition(!row.bar.hasDecorativeAnimations) }
        coveringApp.terminate(); coveringApp.waitUntilExit()
        NSApp.activate(ignoringOtherApps: true)
        actualOcclusion.panel.makeKeyAndOrderFront(nil)
        pumpWindowEvents()
        actualOcclusion.reconcileOcclusion(windows: CGWindowListCopyWindowInfo(.optionOnScreenOnly, kCGNullWindowID) as! [[String: Any]])
        precondition(!actualOcclusion.occluded && !actualOcclusion.scroll.isHidden && actualOcclusion.startupRing.isHidden, "Uncover must resume the current streamed state without a loading screen: occluded=\(actualOcclusion.occluded), hidden=\(actualOcclusion.scroll.isHidden), ring=\(actualOcclusion.startupRing.isHidden)")
        let panelEntry = (CGWindowListCopyWindowInfo(.optionOnScreenOnly, kCGNullWindowID) as! [[String: Any]]).first { ($0[kCGWindowNumber as String] as? Int) == actualOcclusion.panel.windowNumber }!
        var translucent = panelEntry
        translucent[kCGWindowNumber as String] = -1
        translucent[kCGWindowAlpha as String] = 0.5
        actualOcclusion.reconcileOcclusion(windows: [translucent, panelEntry])
        precondition(!actualOcclusion.occluded, "Translucent window records cannot suspend visible content")
        translucent[kCGWindowAlpha as String] = 1.0
        actualOcclusion.reconcileOcclusion(windows: [panelEntry, translucent])
        precondition(!actualOcclusion.occluded, "Windows behind the panel cannot suspend it")
        actualOcclusion.tracksOcclusion = false; actualOcclusion.panel.orderOut(nil)
    }
}
