import AppKit

enum DashboardTests {
    static func task(_ key: String, source: String = "codex", status: String = "running", percent: Int = 40, start: Double = 1) -> TaskSnapshot {
        TaskSnapshot(key: key, source: source, title: ["a": "翻译课件", "b": "GitHub开源项目分析", "c": "自动化交易策略终端构建"][key] ?? "并行对话任务 \(key)", status: status, detail: "主窗口验收", updatedAt: start, toolsDone: 2, progress: ProgressSnapshot(percent: percent, confidence: "medium", basis: "模拟步骤", stale: false), inputVersion: 1, startedAt: start)
    }
    static func run() {
        precondition(AppDelegate.opensMainWindow(arguments: ["OnTheWay"]))
        precondition(!AppDelegate.opensMainWindow(arguments: ["OnTheWay", "--background"]))
        let ready = Dictionary(uniqueKeysWithValues: DesktopAgent.choices.map { ($0.0, SourceReadiness(status: "ready", progress: 1)) })
        let model = DashboardTasks()
        let fixtures = [task("a"), task("b", source: "claude", status: "waiting", start: 2), task("c", source: "deepseek", start: 3)]
        let now = Date()
        model.update(fixtures + [task("old", status: "stopped")], sources: [:], presenting: true, now: now)
        precondition(model.rows.isEmpty, "Unverified startup records never become dashboard rows")
        model.update(fixtures + [task("old", status: "stopped")], sources: ready, presenting: true, now: now)
        precondition(model.rows.map(\.key) == ["a", "b", "c"])
        model.update(fixtures.reversed(), sources: ready, presenting: true, now: now)
        precondition(model.rows.map(\.key) == ["a", "b", "c"], "Activity cannot shuffle dashboard rows")
        var checking = ready; checking["codex"] = SourceReadiness(status: "loading", progress: 0.9)
        model.update(Array(fixtures.dropFirst()), sources: checking, presenting: true, now: now)
        precondition(model.rows.map(\.key) == ["a", "b", "c"] && model.rows[0].progress.stale, "Reconciliation freezes verified rows instead of flashing them away")
        model.update(fixtures, sources: ready, presenting: true, now: now)
        let ended = [task("a", status: "stopped"), fixtures[1], fixtures[2]]
        model.update(ended, sources: ready, presenting: true, now: now)
        precondition(model.rows.first?.progress.percent == 100)
        precondition(model.completionDisplayed(model.rows[0], now: now.addingTimeInterval(0.5)))
        model.rebuild(now: now.addingTimeInterval(5.49)); precondition(model.rows.count == 3)
        model.rebuild(now: now.addingTimeInterval(5.5)); precondition(model.rows.count == 2)
        model.update(ended, sources: ready, presenting: true, now: now.addingTimeInterval(6))
        precondition(model.rows.map(\.key) == ["b", "c"], "Ended records do not resurrect")
        model.update([task("b", source: "claude", status: "stopped"), fixtures[2]], sources: ready, presenting: false)
        precondition(model.finishing.isEmpty && model.rows.map(\.key) == ["c"], "Hidden completion is not replayed")
        model.update(fixtures, sources: ["codex": ready["codex"]!], presenting: true)
        precondition(model.rows.map(\.key) == ["a"], "Revoked or unverified platforms must disappear")

        let failureModel = DashboardTasks()
        let failed = task("failure", status: "failed", percent: 0)
        failureModel.update([failed], sources: ready, presenting: true, now: now)
        precondition(failureModel.rows.isEmpty, "Historical failures must never flash at startup")
        failureModel.update([task("failure", percent: 42)], sources: ready, presenting: true, now: now)
        failureModel.update([failed], sources: ready, presenting: true, now: now)
        precondition(failureModel.rows.first?.status == "failed" && failureModel.rows.first?.progress.percent == 42)
        failureModel.update([failed], sources: ready, presenting: true, now: now.addingTimeInterval(4.9))
        precondition(failureModel.rows.count == 1)
        failureModel.rebuild(now: now.addingTimeInterval(5)); precondition(failureModel.rows.isEmpty)
        failureModel.update([failed], sources: ready, presenting: true, now: now.addingTimeInterval(6))
        precondition(failureModel.rows.isEmpty, "Polling cannot extend or replay a failed turn")
        failureModel.update([], sources: ready, presenting: true, now: now.addingTimeInterval(7))
        failureModel.update([failed], sources: ready, presenting: true, now: now.addingTimeInterval(8))
        precondition(failureModel.rows.isEmpty, "Returning historical failed records stay hidden")
        failureModel.update([task("failure", percent: 20)], sources: ready, presenting: false)
        failureModel.update([failed], sources: ready, presenting: false)
        failureModel.update([failed], sources: ready, presenting: true)
        precondition(failureModel.rows.isEmpty, "Failures received while hidden do not replay on restoration")
        var staleActive = task("stale-failure", percent: 37)
        staleActive.progress = ProgressSnapshot(percent: 37, confidence: "low", basis: "等待新证据", stale: true)
        failureModel.update([staleActive], sources: ready, presenting: true, now: now)
        var staleFailure = staleActive; staleFailure.status = "failed"
        failureModel.update([staleFailure], sources: ready, presenting: true, now: now)
        precondition(failureModel.rows.first?.status == "failed", "An observed failure is shown even after a long quiet task")
        let panel = AgentPanelController(orderDefaults: nil); panel.makePanel()
        panel.acceptSnapshot([failed], now: now); precondition(panel.visibleTasks(now: now).isEmpty)
        panel.acceptSnapshot([task("failure", percent: 42)], now: now)
        panel.acceptSnapshot([failed], now: now)
        precondition(panel.visibleTasks(now: now).first?.progress.percent == 42)
        panel.acceptSnapshot([failed], now: now.addingTimeInterval(4.9))
        precondition(panel.visibleTasks(now: now.addingTimeInterval(4.9)).count == 1)
        precondition(panel.visibleTasks(now: now.addingTimeInterval(5)).isEmpty)
        panel.acceptSnapshot([failed], now: now.addingTimeInterval(6))
        precondition(panel.visibleTasks(now: now.addingTimeInterval(6)).isEmpty)
        panel.panel.close()

        let suite = "dev.ontheway.dashboard-test.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        let previousLanguageDefaults = L10n.preferences
        L10n.preferences = defaults
        defer { L10n.preferences = previousLanguageDefaults; defaults.removePersistentDomain(forName: suite) }
        // Exercise AppKit's actual text sizing in both languages and at narrow
        // and wide widths. Waiting must not shift either end of the progress bar.
        let badgeWindow = NSWindow(contentRect: NSRect(x: 100, y: 100, width: 340, height: 90), styleMask: [.borderless], backing: .buffered, defer: false)
        let badgeCell = DashboardTaskCell(frame: .zero)
        badgeWindow.contentView = badgeCell
        for language in ["zh-Hans", "en"] {
            defaults.set(language, forKey: "language.v1")
            for width: CGFloat in [340, 700] {
                badgeWindow.setContentSize(NSSize(width: width, height: 90))
                badgeCell.update(task("badge", status: "running", percent: 42), animate: false)
                badgeCell.layoutSubtreeIfNeeded()
                let runningBar = badgeCell.bar.frame
                badgeCell.update(task("badge", status: "waiting", percent: 42), animate: false)
                badgeCell.layoutSubtreeIfNeeded()
                let label = badgeCell.waitingLabel.frame
                let badge = badgeCell.waiting.bounds
                precondition(badgeCell.waitingLabel.stringValue == (language == "en" ? "Input needed" : "等待输入"))
                precondition(!badgeCell.waiting.isHidden && badgeCell.value.isHidden)
                precondition(abs(label.midX - badge.midX) < 0.5 && abs(label.midY - badge.midY) < 0.5, "Waiting text must be centered in both languages")
                precondition(badge.contains(label) && label.height < badge.height, "Text must fit with vertical padding: \(language), label \(label), badge \(badge)")
                precondition(label.minX >= 6 && badge.maxX - label.maxX >= 6, "Both languages need horizontal padding")
                precondition(badgeCell.bar.frame == runningBar, "Waiting labels must not change progress alignment")
                badgeCell.update(task("badge", status: "running", percent: 42), animate: false)
                precondition(badgeCell.waiting.isHidden && !badgeCell.value.isHidden)
            }
        }
        badgeWindow.close()
        defaults.set("zh-Hans", forKey: "language.v1")
        let owner = AppDelegate(preferences: defaults, defaultSources: ["codex"])
        owner.consentReader = { SharingConsent(version: 1, sources: Array(DesktopAgent.sources), decided: true) }
        owner.readAutoLaunchSources = { [] }
        owner.writeAutoLaunchSources = { _ in }
        owner.makeMenu()
        owner.latestSources = ready
        owner.latestTasks = (0..<80).map { task("task-\($0)", source: DesktopAgent.choices[$0 % 3].0, status: $0 == 1 ? "waiting" : "running", start: Double($0)) }
        owner.showMainWindow()
        let dashboard = owner.mainWindow!
        func pump() {
            let end = Date(timeIntervalSinceNow: 0.25)
            while Date() < end {
                if let event = NSApp.nextEvent(matching: .any, until: Date(timeIntervalSinceNow: 0.01), inMode: .default, dequeue: true) { NSApp.sendEvent(event) }
                NSApp.updateWindows()
            }
        }
        pump()
        dashboard.window!.contentView!.layoutSubtreeIfNeeded()
        precondition(dashboard.table.numberOfRows == 84)
        precondition(dashboard.scroll.contentView.bounds.minY == 0, "Initial verified tasks start at the first Agent")
        var visibleCells = [DashboardTaskCell]()
        dashboard.table.enumerateAvailableRowViews { _, row in
            if let cell = dashboard.table.view(atColumn: 0, row: row, makeIfNecessary: false) as? DashboardTaskCell { visibleCells.append(cell) }
        }
        precondition(!visibleCells.isEmpty && visibleCells.count < 25, "Large lists should instantiate a viewport, not every task's animation")
        precondition(owner.pollInterval == 1)
        dashboard.table.scrollRowToVisible(82); pump()
        precondition(dashboard.table.rows(in: dashboard.table.visibleRect).contains(82), "The last task must be reachable by scrolling")
        let cachedOffscreen = visibleCells.filter {
            let row = dashboard.table.row(for: $0)
            return row < 0 || !dashboard.table.rect(ofRow: row).intersects(dashboard.table.visibleRect)
        }
        precondition(cachedOffscreen.allSatisfy { !$0.bar.hasDecorativeAnimations }, "Offscreen rows must stop animation; cells reused as newly visible rows may animate")
        let shown = dashboard.table.view(atColumn: 0, row: 82, makeIfNecessary: false) as! DashboardTaskCell
        dashboard.window!.performClose(nil); pump()
        precondition(!dashboard.isPresenting && !shown.bar.hasDecorativeAnimations && owner.pollInterval == 3)
        let saved = dashboard.window!
        _ = owner.applicationShouldHandleReopen(NSApp, hasVisibleWindows: false); pump()
        precondition(dashboard.window === saved && dashboard.window!.isVisible, "Dock reopening reuses one main window")
        precondition(dashboard.navigation.count == 5)
        precondition(DashboardPage.allCases.map(\.title) == ["全部任务", "选择工作Agent", "选择进度条Mode", "设置 Settings", "关于OnTheWay"])
        precondition(owner.menu.items.filter { !$0.isSeparatorItem }.map(\.title).suffix(3) == ["本机任务共享与授权", "语言设置（Language Settings）", "退出 OnTheWay"])
        func descendants(_ view: NSView) -> [NSView] { view.subviews.flatMap { [$0] + descendants($0) } }
        let allViews = descendants(dashboard.window!.contentView!)
        let divider = allViews.first { $0.identifier?.rawValue == "sidebar-divider" }!
        let dividerFrame = divider.convert(divider.bounds, to: dashboard.window!.contentView)
        let allButton = dashboard.navigation[.tasks]!
        let buttonFrame = allButton.convert(allButton.bounds, to: dashboard.window!.contentView)
        precondition(dividerFrame.minY > buttonFrame.maxY, "The divider separates branding from all navigation items")
        let hoverButton = dashboard.navigation[.about]!
        let enter = NSEvent.enterExitEvent(with: .mouseEntered, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: dashboard.window!.windowNumber, context: nil, eventNumber: 0, trackingNumber: 0, userData: nil)!
        hoverButton.mouseEntered(with: enter)
        precondition(hoverButton.hovered && hoverButton.layer!.backgroundColor!.alpha > 0)
        hoverButton.mouseExited(with: enter)
        precondition(!hoverButton.hovered && hoverButton.layer!.backgroundColor!.alpha == 0)
        let originalFrame = dashboard.window!.frame
        for width: CGFloat in [800, 1120] {
            dashboard.window!.setContentSize(NSSize(width: width, height: 700)); pump(); dashboard.window!.contentView!.layoutSubtreeIfNeeded()
            let tabs = dashboard.sourceTabs.arrangedSubviews.compactMap { $0 as? NSButton }
            precondition(tabs.count == 3 && tabs.allSatisfy { !$0.isBordered })
            for case let tab as DashboardNavigationButton in tabs {
                tab.mouseEntered(with: enter)
                precondition(tab.hovered && tab.layer!.backgroundColor!.alpha > 0)
                tab.mouseExited(with: enter)
                precondition(!tab.hovered && tab.layer!.backgroundColor!.alpha == 0)
            }
            precondition(tabs.allSatisfy { $0 is DashboardNavigationButton }, "Agent tabs reuse sidebar hover feedback")
            let scroller = dashboard.scroll.verticalScroller!
            let track = scroller.convert(scroller.bounds, to: dashboard.taskPage)
            let tableEdge = dashboard.table.convert(CGPoint(x: dashboard.table.bounds.maxX, y: 0), to: dashboard.taskPage).x
            precondition(track.minX - tableEdge >= 10, "Task content must leave a gutter before the scrollbar")
            precondition(dashboard.sourceTabs.arrangedSubviews.compactMap { $0 as? NSBox }.count == 2)
            precondition(abs(tabs.reduce(0) { $0 + $1.frame.width } + 2 - dashboard.sourceTabs.bounds.width) < 2, "Navigation fills the available width")
            let ratio = tabs[2].frame.width / tabs[0].frame.width
            precondition(abs(ratio - CGFloat(tabs[2].title.count) / CGFloat(tabs[0].title.count)) < 0.02, "Tabs share width in proportion to text length")
        }
        dashboard.window!.setFrame(originalFrame, display: true)
        dashboard.selectPage(.agents); pump()
        precondition(dashboard.switches.count == 3 && dashboard.switches["agent:codex"]?.state == .on)
        let claudeSwitch = dashboard.switches["agent:claude"]!
        claudeSwitch.state = .on; dashboard.toggleSetting(claudeSwitch)
        precondition(owner.enabledSources == ["codex", "claude"])
        claudeSwitch.state = .off; dashboard.toggleSetting(claudeSwitch)
        precondition(owner.enabledSources == ["codex"])
        dashboard.selectPage(.modes)
        pump(); dashboard.window!.contentView!.layoutSubtreeIfNeeded()
        let modeViews = descendants(dashboard.detailPage.documentView!)
        let reload = modeViews.first { $0.identifier?.rawValue == "reload-modes" } as! NSButton
        let folder = modeViews.first { $0.identifier?.rawValue == "custom-modes-folder" } as! DashboardNavigationButton
        folder.mouseExited(with: enter)
        let folderRestingAlpha = folder.layer!.backgroundColor!.alpha
        folder.mouseEntered(with: enter)
        precondition(folder.hovered && folder.layer!.backgroundColor!.alpha > folderRestingAlpha, "Custom Mode folder darkens on hover")
        folder.mouseExited(with: enter)
        precondition(!folder.hovered && folder.layer!.backgroundColor!.alpha == folderRestingAlpha, "Folder restores its resting background")
        let firstMode = dashboard.switches["mode:classic"]!.superview!
        precondition(reload.image != nil && reload.imagePosition == .imageTrailing && reload.font?.pointSize == 12)
        precondition((folder.attributedTitle.attribute(.foregroundColor, at: 0, effectiveRange: nil) as? NSColor) == .labelColor, "Folder button uses the same primary text color as Mode names")
        precondition(folder.title.hasSuffix(" ↗") && abs(folder.frame.height - firstMode.frame.height) < 0.5)
        let reloadFrame = reload.convert(reload.bounds, to: dashboard.detailPage.documentView)
        let modeFrame = firstMode.convert(firstMode.bounds, to: dashboard.detailPage.documentView)
        precondition(abs(reloadFrame.maxX - modeFrame.maxX) < 1, "Refresh aligns with the Mode rows' trailing edge")
        let mode = dashboard.switches["mode:dj"]!
        mode.state = .on; dashboard.toggleSetting(mode)
        precondition(dashboard.switches.values.filter { $0.state == .on }.count == 1 && ProgressSkinCatalog.shared.current.id == "dj")
        mode.state = .off; dashboard.toggleSetting(mode)
        precondition(mode.state == .on, "The selected mode cannot leave all modes off")
        dashboard.selectPage(.settings); pump()
        precondition(dashboard.switches.count == 7 && dashboard.switches.keys.filter { $0.hasPrefix("sharing:") }.count == 3)
        precondition(descendants(dashboard.detailPage.documentView!).filter { $0.identifier?.rawValue == "settings-divider" }.count == 4, "Settings has a heading divider plus three section dividers")
        let settingsViews = descendants(dashboard.detailPage.documentView!)
        let settingRows = settingsViews.compactMap { $0 as? NSSwitch }.compactMap { $0.identifier?.rawValue }
        precondition(settingRows == ["sharing:codex", "sharing:claude", "sharing:deepseek", "launch:codex", "launch:claude", "launch:deepseek", "display:all"], "Display belongs after auto-launch, before language")
        let display = dashboard.switches["display:all"]!
        precondition(display.accessibilityLabel() == "浮窗显示/隐藏")
        precondition(settingsViews.compactMap { $0 as? NSTextField }.contains { $0.stringValue == "浮窗显示" && $0.font?.pointSize == 14 }, "Display has a section heading distinct from the switch label")
        let displayRow = display.superview!
        let displayEdge = displayRow.convert(CGPoint(x: displayRow.bounds.maxX, y: 0), to: dashboard.detailPage).x
        let settingsTrack = dashboard.detailPage.verticalScroller!.convert(dashboard.detailPage.verticalScroller!.bounds, to: dashboard.detailPage)
        precondition(settingsTrack.minX - displayEdge >= 10, "Settings controls must not touch the scrollbar")
        precondition(display.state == .on)
        display.state = .off; dashboard.toggleSetting(display)
        precondition(!owner.floatingWindowsEnabled && owner.panels.values.allSatisfy { !$0.displayEnabled || $0.minimized })
        precondition(!AppDelegate(preferences: defaults).floatingWindowsEnabled, "Explicit hide survives restart")
        owner.setAgentEnabled("deepseek", enabled: true)
        precondition(owner.panels["deepseek"]!.minimized, "Selecting an Agent does not override global hide")
        owner.showPanel()
        precondition(display.state == .on && owner.panels.values.allSatisfy { !$0.displayEnabled || !$0.minimized })
        precondition(AppDelegate(preferences: defaults).floatingWindowsEnabled)
        owner.setAgentEnabled("deepseek", enabled: false)
        let temporary = FileManager.default.temporaryDirectory.appendingPathComponent("dashboard-sharing-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: temporary) }
        owner.config = Configuration(node: "", server: "", connectionFile: temporary.appendingPathComponent("connection.json").path, sessionFile: nil, codexRoot: nil, codexIndex: nil)
        owner.consentReader = nil
        let share = dashboard.switches["sharing:claude"]!
        share.state = .on; dashboard.toggleSetting(share)
        precondition(owner.sharingConsent()?.sources == ["claude"])
        share.state = .off; dashboard.toggleSetting(share)
        precondition(owner.sharingConsent()?.sources.isEmpty == true && owner.latestTasks.isEmpty)
        owner.latestTasks = fixtures + [task("d", start: 4)]; owner.latestSources = ready
        let keptStatusItem = owner.statusItem, keptLanguageMenu = owner.languageMenu
        let english = owner.languageMenu.items.first { $0.representedObject as? String == "en" }!
        precondition((english.view as! PersistentMenuItemView).accessibilityPerformPress()); pump()
        precondition(owner.statusItem === keptStatusItem && owner.languageMenu === keptLanguageMenu, "Changing language keeps the open menu instance")
        precondition(english.state == .on && owner.languageMenu.items.filter { $0.state == .on }.count == 1)
        precondition(defaults.string(forKey: "language.v1") == "en" && dashboard.navigation[.tasks]?.title == "All tasks")
        precondition(owner.menu.items.contains { $0.title == "Select progress Mode" } && owner.menu.items.contains { $0.title == "Local task sharing" })
        dashboard.selectPage(.tasks); pump()
        precondition(dashboard.state.rows.first?.title == "翻译课件", "Language does not translate user task titles")
        let second = dashboard.state.rows.first { $0.key == "d" }!
        let inserted = dashboard.reorderedKeys(identity: second.roundIdentity, at: 1)!
        precondition(inserted.0 == "codex" && inserted.1.prefix(2) == ["d", "a"])
        precondition(dashboard.reorderedKeys(identity: second.roundIdentity, at: 4) == nil, "Dragging must not cross Agent sections")
        owner.saveTaskOrder(inserted.1, source: inserted.0); pump()
        precondition(dashboard.state.rows.prefix(2).map(\.key) == ["d", "a"])
        let restored = AppDelegate(preferences: defaults)
        precondition(restored.taskOrder(for: "codex").prefix(2) == ["d", "a"])
        owner.latestTasks = [task("d", status: "closed"), task("a", status: "closed"), fixtures[1], fixtures[2]]; dashboard.updateFromOwner()
        precondition(dashboard.state.rows.map(\.key) == ["b", "c"], "Saved order must never revive closed tasks")
        dashboard.scrollToAgent("deepseek"); pump()
        let section = dashboard.items.firstIndex { if case .header("deepseek") = $0 { return true }; return false }!
        precondition(abs(dashboard.scroll.contentView.bounds.minY - dashboard.table.rect(ofRow: section).minY) < 1, "Even the final Agent section can align with the top of the viewport")
        let beforeUpdate = dashboard.scroll.contentView.bounds.minY
        owner.latestTasks.append(task("new-last", source: "deepseek", start: 9)); dashboard.updateFromOwner(); pump()
        precondition(abs(dashboard.scroll.contentView.bounds.minY - beforeUpdate) < 1, "Incoming tasks preserve the section being viewed")
        owner.latestTasks = [task("only-codex")]; dashboard.updateFromOwner(); pump()
        precondition(dashboard.sourceTabs.arrangedSubviews.compactMap { ($0 as? NSButton)?.identifier?.rawValue } == ["codex", "claude", "deepseek"], "Agent navigation always remains available")
        precondition(dashboard.items.filter { if case .header = $0 { return true }; return false }.count == 1)
        dashboard.scrollToAgent("codex"); pump()
        let positionBeforeLeaving = dashboard.scroll.contentView.bounds.origin
        dashboard.selectPage(.modes)
        owner.latestTasks += [task("background-claude", source: "claude")]; dashboard.updateFromOwner(); pump()
        dashboard.selectPage(.tasks); pump()
        precondition(dashboard.scroll.contentView.bounds.origin == positionBeforeLeaving, "Returning from another page preserves the position despite background task arrivals")
        owner.latestTasks = []; dashboard.updateFromOwner(); pump()
        precondition(dashboard.sourceTabs.arrangedSubviews.compactMap { $0 as? NSButton }.count == 3 && dashboard.items.count == 1, "No empty sections remain when all tasks disappear")
        dashboard.selectPage(.about)
        precondition(!dashboard.detailPage.isHidden && dashboard.taskPage.isHidden && !dashboard.presentsTasks)
        for language in ["en", "zh-Hans"] {
            L10n.setLanguage(language); dashboard.languageDidChange()
            dashboard.window!.setContentSize(NSSize(width: 800, height: 480)); pump()
            let aboutViews = descendants(dashboard.detailPage.documentView!)
            let headings = aboutViews.compactMap { $0 as? NSTextField }.filter { $0.identifier?.rawValue.hasSuffix("-heading") == true }
            precondition(headings.count == 2 && headings.allSatisfy { $0.font?.pointSize == 18 })
            let pageHeading = descendants(dashboard.main).compactMap { $0 as? NSTextField }.first { $0.stringValue == DashboardPage.about.title }!
            precondition(pageHeading.font?.pointSize == 26 && !pageHeading.isHidden)
            let tagline = aboutViews.first { $0.identifier?.rawValue == "about-tagline" } as! NSTextField
            precondition(tagline.font?.pointSize == 13 && tagline.textColor == .secondaryLabelColor)
            precondition((tagline.attributedStringValue.attribute(.foregroundColor, at: 0, effectiveRange: nil) as? NSColor) == .secondaryLabelColor, "Attributed subtitle must actually render in the softer color")
            let policy = aboutViews.first { $0.identifier?.rawValue == "about-privacy-policy" } as! NSButton
            precondition(policy.title == (language == "en" ? "Read the privacy policy" : "阅读隐私政策") && policy.action != nil)
            let contact = aboutViews.first { $0.identifier?.rawValue == "about-contact" } as! NSTextField
            precondition(contact.stringValue == "Contact Me — 0xjaycechen@gmail.com" && contact.action == nil)
            precondition(contact.font?.pointSize == 13 && contact.textColor == .labelColor)
            precondition(contact.attributedStringValue.attribute(.link, at: 0, effectiveRange: nil) == nil)
            precondition(aboutViews.filter { $0 is NSBox }.count == 2)
            let copy = aboutViews.compactMap { ($0 as? NSTextField)?.stringValue }.joined(separator: "\n")
            precondition(copy.contains(language == "en" ? "percentages are estimates" : "百分比为估算值"))
            precondition(copy.contains(language == "en" ? "permission" : "授权") && !copy.contains("250 MB"))
            if language == "zh-Hans" {
                precondition(copy.contains("为 macOS 上 Codex、Claude 和 DeepSeek Harness 的任务处理实现进度可视化。无论对话任务持续几分钟、数小时甚至几天，用户都能随时直观地了解Agent的任务推进状态。"))
                precondition(copy.contains("且工具采用轻量动画与按需更新逻辑，实际资源占用极低。"))
            }
            for label in aboutViews.compactMap({ $0 as? NSTextField }) {
                let alignment = label.alignmentRect(forFrame: label.frame)
                precondition(alignment.minX >= -1 && alignment.maxX <= dashboard.detailPage.contentView.bounds.width + 1, "About text alignment stays inside the viewport; NSTextField has 2pt outer insets")
                precondition(label.frame.height + 1 >= label.cell!.cellSize(forBounds: NSRect(x: 0, y: 0, width: label.frame.width, height: 10000)).height, "About paragraphs must not be vertically clipped")
            }
            contact.scrollToVisible(contact.bounds); pump()
            precondition(contact.visibleRect.height > 0, "Contact remains reachable in the smallest window")
        }
        dashboard.window!.setFrame(originalFrame, display: true)
        L10n.setLanguage("zh-Hans")
        precondition(dashboard.navigation[.tasks]?.title == "全部任务")
        for controller in owner.panels.values { controller.panel.orderOut(nil) }
        dashboard.window!.performClose(nil)
        NSStatusBar.system.removeStatusItem(owner.statusItem)
        print("Dashboard startup, lifecycle, all-agent snapshots, completion and virtualized scrolling tests passed.")
    }
}
