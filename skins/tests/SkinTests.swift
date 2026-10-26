import AppKit
import QuartzCore
import ImageIO

enum SkinTests {
    static func run() {
        let root = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
        let builtin = root.appendingPathComponent("skins/builtin")
        let custom = FileManager.default.temporaryDirectory.appendingPathComponent("ontheway-skins-\(UUID().uuidString)")
        try! FileManager.default.createDirectory(at: custom, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: custom) }
        let catalog = ProgressSkinCatalog(builtinDirectory: builtin, customDirectory: custom, preferences: nil)
        ProgressSkinCatalog.shared = catalog
        precondition(catalog.skins.map(\.id) == ["classic", "pacman", "dj", "flow", "milkfrog", "dna", "ecg"] && catalog.issues.isEmpty)
        precondition(catalog.skins.map(\.name) == ["经典", "吃豆", "律动", "流光", "奶蛙", "螺旋", "心电"])
        precondition(ProgressSkinDefinition.classic.name == "经典")
        precondition(catalog.current.id == "classic" && !catalog.select("unknown"))
        let example = try! Data(contentsOf: root.appendingPathComponent("skins/examples/sunset-flow.json"))
        let exampleURL = custom.appendingPathComponent("sunset.json")
        try! example.write(to: exampleURL)
        catalog.reload()
        precondition(catalog.skins.count == 8 && catalog.select("sunset-flow"))
        let suite = "dev.ontheway.test-skins.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let persisted = ProgressSkinCatalog(builtinDirectory: builtin, customDirectory: custom, preferences: defaults)
        precondition(persisted.select("sunset-flow"))
        precondition(ProgressSkinCatalog(builtinDirectory: builtin, customDirectory: custom, preferences: defaults).current.id == "sunset-flow")
        try! FileManager.default.removeItem(at: exampleURL)
        persisted.reload()
        precondition(persisted.current.id == "classic", "A missing skin must safely fall back")
        try! example.write(to: exampleURL); persisted.reload()
        precondition(persisted.current.id == "sunset-flow", "Restored user skin should restore the saved choice")

        let object = try! JSONSerialization.jsonObject(with: example) as! [String: Any]
        for (key, value) in [("schemaVersion", 2), ("renderer", "script"), ("speed", 8), ("colors", ["bad", "#000000"]), ("id", "../file"), ("script", "ignored?"), ("name", "bad\nname")] as [(String, Any)] {
            var invalid = object; invalid[key] = value
            let data = try! JSONSerialization.data(withJSONObject: invalid)
            do { _ = try ProgressSkinDefinition.decode(data); fatalError("Invalid skin accepted: \(key)") } catch { }
        }
        try! Data(repeating: 32, count: 17_000).write(to: custom.appendingPathComponent("large.json"))
        var duplicate = object; duplicate["id"] = "pacman"
        try! JSONSerialization.data(withJSONObject: duplicate).write(to: custom.appendingPathComponent("duplicate.json"))
        catalog.reload()
        precondition(catalog.issues.count == 2 && catalog.skins.first { $0.id == "pacman" }?.renderer == "pacman")
        try! FileManager.default.removeItem(at: custom.appendingPathComponent("large.json"))
        try! FileManager.default.removeItem(at: custom.appendingPathComponent("duplicate.json"))
        catalog.reload()

        let menuApp = AppDelegate(preferences: nil, defaultSources: [])
        menuApp.makeMenu()
        let reloadItem = menuApp.skinMenu.items.first { $0.action == #selector(AppDelegate.reloadSkins) }!
        let reloadView = reloadItem.view
        precondition(reloadItem.title == "刷新Mode列表")
        precondition(reloadItem.toolTip == "重新读取本地皮肤配置，更新新增或修改的皮肤，无需重启应用。")
        precondition(reloadView?.toolTip == reloadItem.toolTip, "The custom menu view must expose the hover explanation")
        for id in ["pacman", "dj", "flow", "milkfrog", "dna", "ecg", "classic"] {
            let item = menuApp.skinMenu.items.first { $0.representedObject as? String == id }!
            precondition((item.view as! PersistentMenuItemView).accessibilityPerformPress())
            precondition(catalog.current.id == id && menuApp.skinMenu.items.filter { $0.state == .on }.count == 1)
        }
        menuApp.reloadSkins()
        precondition(menuApp.skinMenu.items.contains { $0 === reloadItem } && reloadItem.view === reloadView, "Reload must preserve the clicked menu view")
        precondition(reloadView?.toolTip == reloadItem.toolTip)
        NSStatusBar.system.removeStatusItem(menuApp.statusItem)

        var motion = ProgressMotion()
        motion.record(40, at: 10)
        motion.record(40, at: 12.9)
        precondition(motion.isAdvancing(at: 12.99) && !motion.isAdvancing(at: 13), "Repeated snapshots must not postpone rest")
        motion.record(41, at: 14)
        precondition(motion.isAdvancing(at: 14), "Changed progress must resume running")
        _ = catalog.select("milkfrog")
        let missingAssets = ProgressSkinRenderers.makeMilkFrog(catalog.current, frames: nil)
        precondition(missingAssets is ClassicProgressSkin, "Missing 3D assets must use the original progress bar")
        missingAssets.render(in: CGRect(x: 0, y: 0, width: 100, height: 30), state: ProgressSkinState(fraction: 0.4, active: false, indeterminate: false, reducedMotion: true, dark: false))
        precondition(missingAssets.filledExtent == 40 && !ProgressSkinRenderers.hasAnimations(missingAssets.layer))
        if let frames = MilkFrogFrames.shared {
            let idleBar = AnimatedProgressView(frame: CGRect(x: 0, y: 0, width: 100, height: 24))
            let idleHost = NSWindow(contentRect: CGRect(x: 100, y: 100, width: 100, height: 24), styleMask: [.borderless], backing: .buffered, defer: false)
            idleHost.contentView = idleBar
            idleHost.orderFront(nil)
            idleBar.update(percent: 40, running: true)
            RunLoop.current.run(until: Date().addingTimeInterval(3.15))
            precondition(idleBar.displayedPercent == 40 && !idleBar.hasDecorativeAnimations, "A stationary bar must rest even without another snapshot")
            idleBar.update(percent: 40, running: true)
            precondition(!idleBar.hasDecorativeAnimations)
            idleBar.update(percent: 41, running: true)
            RunLoop.current.run(until: Date().addingTimeInterval(0.05))
            precondition(idleBar.hasDecorativeAnimations == !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion, "Visible progress must resume animation while respecting Reduce Motion")
            idleBar.freeze(percent: 41)
            precondition(!idleBar.hasDecorativeAnimations)
            idleHost.orderOut(nil)
            precondition(frames.running.count == 24 && frames.idle.width == 256)
            do {
                _ = try MilkFrogFrames(directory: custom)
                fatalError("Missing sprite assets must fail explicitly")
            } catch { }
            let sprite = ProgressSkinRenderers.make(catalog.current) as! MilkFrogSpriteSkin
            let anotherSprite = ProgressSkinRenderers.make(catalog.current) as! MilkFrogSpriteSkin
            precondition(sprite.frames === anotherSprite.frames, "Parallel tasks share decoded frames")
            for advancing in [true, false, true] {
                sprite.render(in: CGRect(x: 0, y: 0, width: 100, height: 24), state: ProgressSkinState(fraction: 0.4, active: true, indeterminate: false, reducedMotion: false, dark: false, advancing: advancing))
                precondition(sprite.isResting != advancing && ProgressSkinRenderers.hasAnimations(sprite.layer) == advancing)
            }
            let clip = sprite.runner.animation(forKey: "runFrames") as! CAKeyframeAnimation
            precondition(clip.calculationMode == .discrete && clip.values?.count == 25 && clip.duration == 0.8)
            sprite.stopAnimations()
            precondition(sprite.isResting && !ProgressSkinRenderers.hasAnimations(sprite.layer))
            // The enlarged character receives real layout space, never an overlay
            // extending into the title, percentage or waiting badge.
            precondition(catalog.current.laneHeight == 30)
            for (width, compact) in [(CGFloat(131), true), (194, true), (320, false), (480, false)] {
                for status in ["running", "waiting"] {
                    let row = TaskRowView(compact: compact)
                    let rowHeight = TaskRowView.rowHeight(compact: compact)
                    let host = NSWindow(contentRect: CGRect(x: 100, y: 100, width: width, height: rowHeight), styleMask: [.borderless], backing: .buffered, defer: false)
                    let content = host.contentView!
                    row.translatesAutoresizingMaskIntoConstraints = false
                    content.addSubview(row)
                    NSLayoutConstraint.activate([
                        row.leadingAnchor.constraint(equalTo: content.leadingAnchor),
                        row.trailingAnchor.constraint(equalTo: content.trailingAnchor),
                        row.topAnchor.constraint(equalTo: content.topAnchor)
                    ])
                    let task = TaskSnapshot(key: "large-frog", source: "codex", title: "设计AI任务进度工具", status: status, detail: "尺寸验收", updatedAt: 0, toolsDone: 1,
                        progress: ProgressSnapshot(percent: 50, confidence: "reported", basis: "尺寸验收", stale: false))
                    row.update(task, width: width)
                    content.layoutSubtreeIfNeeded()
                    let barRect = row.bar.convert(row.bar.bounds, to: content)
                    let titleRect = row.titleLabel.convert(row.titleLabel.bounds, to: content)
                    let valueRect = row.valueSlot.convert(row.valueSlot.bounds, to: content)
                    precondition(abs(barRect.height - 30) < 0.01)
                    precondition(content.bounds.contains(barRect) && content.bounds.contains(valueRect))
                    precondition(!barRect.intersects(titleRect) && !barRect.intersects(valueRect), "Large frog lane must never cover text or status")
                    if status == "waiting" {
                        precondition(content.bounds.contains(row.waitingBadge.convert(row.waitingBadge.bounds, to: content)))
                    }
                    sprite.render(in: row.bar.bounds, state: ProgressSkinState(fraction: 0.5, active: false, indeterminate: false, reducedMotion: false, dark: false))
                    precondition(sprite.runner.frame.height == 30, "Both inline and stacked rows must keep the larger character")
                    host.orderOut(nil)
                }
            }
        } else {
            precondition(ProgressSkinRenderers.make(catalog.current) is ClassicProgressSkin)
            print("Optional character assets absent: verified classic fallback; sprite-specific tests skipped.")
        }

        let running = AnimatedProgressView(frame: CGRect(x: 0, y: 0, width: 200, height: 14))
        running.update(percent: 62, running: true); running.advance(at: CACurrentMediaTime() + 1)
        let waiting = AnimatedProgressView(frame: CGRect(x: 0, y: 0, width: 80, height: 14))
        waiting.freeze(percent: 41)
        for skin in catalog.skins {
            precondition(catalog.select(skin.id))
            precondition(running.skinID == skin.id && running.displayedPercent == 62 && waiting.displayedPercent == 41)
            precondition(running.intrinsicContentSize.height == skin.laneHeight)
            precondition(TaskRowView.rowHeight(compact: true) >= 22 + 3 + skin.laneHeight + 2 * TaskRowView.verticalInset)
            precondition(waiting.hasDecorativeAnimations == (["dj", "ecg"].contains(skin.renderer) && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion), "Waiting freezes progress; DJ and ECG keep their decorative motion")
            let renderer = ProgressSkinRenderers.make(skin)
            for width: CGFloat in [32, 80, 200, 480] {
                for fraction: CGFloat in [0, 0.01, 0.25, 0.75, 1] {
                    CATransaction.begin(); CATransaction.setDisableActions(true)
                    let bounds = CGRect(x: 0, y: 0, width: width, height: skin.laneHeight)
                    renderer.render(in: bounds, state: ProgressSkinState(fraction: fraction, active: true, indeterminate: false, reducedMotion: false, dark: false))
                    CATransaction.commit()
                    let layers = renderer as! LayerProgressSkin
                    precondition(abs(renderer.filledExtent - layers.track.frame.width * fraction) < 0.001, "Fill must follow the actual visible track's fraction")
                    let endpoint = layers.track.frame.minX + layers.track.frame.width * fraction
                    precondition(abs(layers.ink.frame.maxX - endpoint) < 0.001)
                    if let pacman = renderer as? PacmanProgressSkin {
                        precondition(abs(pacman.character.frame.midX - endpoint) < 0.001, "Pacman must stay on the fill endpoint, including 0% and 100%")
                        precondition(bounds.contains(pacman.character.frame))
                        precondition(bounds.contains(pacman.completionHalo.frame), "Completion halo must not cover adjacent task text")
                        if fraction == 1 {
                            let pulse = pacman.completionHalo.animation(forKey: "completion-pulse") as! CAAnimationGroup
                            precondition(pulse.duration == 1 && pulse.repeatCount == .infinity)
                            let fade = pulse.animations!.last as! CAKeyframeAnimation
                            precondition((fade.values!.last as! NSNumber).doubleValue == 0 && fade.keyTimes![2].doubleValue < 1, "Each one-second pulse needs a quiet interval")
                        } else {
                            precondition(pacman.completionHalo.isHidden && pacman.completionHalo.animationKeys() == nil)
                        }
                    }
                    if let frog = renderer as? MilkFrogSpriteSkin {
                        precondition(abs(frog.runner.frame.midX - endpoint) < 0.001, "Frog must stay on the fill endpoint, including 0% and 100%")
                        precondition(bounds.insetBy(dx: -0.01, dy: -0.01).contains(frog.runner.frame), "3D sprite must fit at both ends of a narrow lane")
                    }
                }
            }
            for reduced in [false, true] {
                renderer.render(in: CGRect(x: 0, y: 0, width: 200, height: 14), state: ProgressSkinState(fraction: 0.75, active: true, indeterminate: false, reducedMotion: reduced, dark: true))
                precondition(ProgressSkinRenderers.hasAnimations(renderer.layer) != reduced)
                if skin.renderer == "pacman" && !reduced {
                    let character = renderer.layer.sublayers!.first { $0.animation(forKey: "chomp") != nil }!
                    let animation = character.animation(forKey: "chomp") as! CABasicAnimation
                    func topology(_ path: CGPath) -> [CGPathElementType] {
                        var types: [CGPathElementType] = []; path.applyWithBlock { types.append($0.pointee.type) }; return types
                    }
                    precondition(topology(animation.fromValue as! CGPath) == topology(animation.toValue as! CGPath))
                }
            }
            renderer.render(in: CGRect(x: 0, y: 0, width: 200, height: 14), state: ProgressSkinState(fraction: 0.75, active: false, indeterminate: false, reducedMotion: false, dark: false))
            precondition(!ProgressSkinRenderers.hasAnimations(renderer.layer))
            running.suspendAnimation()
            precondition(!running.hasDecorativeAnimations)
            _ = catalog.select(skin.id)
            precondition(!running.hasDecorativeAnimations, "Hidden views must stay suspended across skin changes")
            running.update(percent: 62, running: true)
        }
        let pacmanDefinition = catalog.skins.first { $0.id == "pacman" }!
        let pacman = PacmanProgressSkin(pacmanDefinition)
        precondition(pacmanDefinition.spacing == 6 && pacmanDefinition.colors[2] == "#B86A67")
        // Views can render at zero size before Auto Layout supplies their lane.
        // An animation created there must never leave an invisible character later.
        for height: CGFloat in [0, 14, 8, 14] {
            for fraction: CGFloat in [0, 0.4, 0.8, 1] {
                pacman.render(in: CGRect(x: 0, y: 0, width: height == 0 ? 0 : 200, height: height),
                    state: ProgressSkinState(fraction: fraction, active: true, indeterminate: false, reducedMotion: false, dark: false))
                precondition(pacman.track.isHidden && pacman.ink.backgroundColor == pacmanDefinition.palette[2].cgColor)
                precondition(pacman.dotClip.masksToBounds && abs(pacman.dotClip.frame.minX - pacman.progressHeadX) < 0.001,
                             "Moving beans must be clipped to the uncompleted part")
                if height > 0 && fraction < 1 {
                    let chomp = pacman.character.animation(forKey: "chomp") as! CABasicAnimation
                    let mouthBox = (chomp.fromValue as! CGPath).boundingBoxOfPath
                    precondition(mouthBox.height > height * 0.9 && mouthBox.height < height * 1.05,
                                 "Mouth animation must be rebuilt for the current character size")
                    let march = pacman.dots.animation(forKey: "march") as! CABasicAnimation
                    precondition((march.toValue as! NSNumber).doubleValue == -6 && march.repeatCount == .infinity)
                } else {
                    precondition(pacman.character.animationKeys() == nil && pacman.dots.animationKeys() == nil)
                    precondition(ProgressSkinRenderers.hasAnimations(pacman.layer) == (height > 0 && fraction == 1))
                    precondition(pacman.dotClip.frame.width == 0)
                }
            }
        }
        let djDefinition = catalog.skins.first { $0.id == "dj" }!
        let dna = DNAProgressSkin(catalog.skins.first { $0.id == "dna" }!)
        for index in 0..<200 {
            let fraction = CGFloat(index % 101) / 100
            dna.render(in: CGRect(x: 0, y: 0, width: 32 + index % 449, height: 24),
                       state: ProgressSkinState(fraction: fraction, active: true, indeterminate: false, reducedMotion: false, dark: false))
            precondition(dna.geometryBuilds == 1, "DNA geometry must be reused across snapshots and width changes")
            precondition(abs(dna.completed.frame.width - dna.progressHeadX) < 0.001)
            precondition(dna.repeats.instanceCount <= 16, "DNA tile count must remain bounded by current width")
        }
        dna.stopAnimations(); precondition(!ProgressSkinRenderers.hasAnimations(dna.layer))
        let buildCount = DNAProgressSkin.totalGeometryBuilds
        for _ in 0..<12 {
            let sibling = DNAProgressSkin(catalog.skins.first { $0.id == "dna" }!)
            sibling.render(in: CGRect(x: 0, y: 0, width: 200, height: 24), state: ProgressSkinState(fraction: 0.5, active: false, indeterminate: false, reducedMotion: true, dark: false))
        }
        precondition(DNAProgressSkin.totalGeometryBuilds == buildCount && DNAProgressSkin.cachedHeightCount <= 3,
                     "Parallel DNA tasks must share bounded geometry instead of rebuilding it")
        let dj = DJProgressSkin(djDefinition)
        let ecgDefinition = catalog.skins.first { $0.id == "ecg" }!
        let ecg = ECGProgressSkin(ecgDefinition)
        for index in 0..<300 {
            let width = CGFloat(32 + index % 449), fraction = CGFloat(index % 101) / 100
            ecg.render(in: CGRect(x: 0, y: 0, width: width, height: 24),
                       state: ProgressSkinState(fraction: fraction, active: true, indeterminate: false, reducedMotion: false, dark: false))
            precondition(abs(ecg.completed.frame.width - width * fraction) < 0.001)
            let movement = ecg.repeats.animation(forKey: "pulse-left") as! CABasicAnimation
            precondition((movement.toValue as! NSNumber).doubleValue == -87 && movement.repeatCount == .infinity)
        }
        let ecgBuilds = ECGProgressSkin.geometryBuilds
        for _ in 0..<12 { _ = ECGProgressSkin.path(height: 24) }
        precondition(ECGProgressSkin.geometryBuilds == ecgBuilds && ECGProgressSkin.cachedHeightCount <= 3)
        precondition(ECGProgressSkin.path(height: 24).boundingBoxOfPath.minY >= 0 && ECGProgressSkin.path(height: 24).boundingBoxOfPath.maxY <= 24)
        ecg.stopAnimations(); precondition(!ProgressSkinRenderers.hasAnimations(ecg.layer))
        precondition(djDefinition.spacing == 4 && djDefinition.trackLight == "#FFFFFF" && djDefinition.trackDark == "#FFFFFF")
        for width: CGFloat in [200, 32, 480, 80, 200] {
            for fraction: CGFloat in [0, 0.001, 0.25, 0.75, 1, 0] {
                dj.render(in: CGRect(x: 0, y: 0, width: width, height: 14), state: ProgressSkinState(fraction: fraction, active: true, indeterminate: false, reducedMotion: false, dark: false))
                precondition(dj.bars.count == Int(width / 4))
                precondition(dj.track.sublayers?.count == dj.bars.count && (dj.ink.sublayers ?? []).isEmpty,
                             "Each position must contain one column, never a white backing plus clipped colored overlay")
                for bar in dj.bars {
                    precondition(dj.track.bounds.contains(bar.frame))
                    let passed = bar.frame.maxX <= width * fraction
                    precondition(bar.bounds.size == CGSize(width: 1.5, height: passed ? 14 : 7))
                    precondition(bar.frame.midY == dj.track.bounds.midY, "Short and tall columns share the same centerline")
                    precondition((bar.animation(forKey: "beat") != nil) == passed)
                    if let beat = bar.animation(forKey: "beat") as? CABasicAnimation {
                        let minimumScale = (beat.fromValue as! NSNumber).doubleValue
                        precondition(abs(bar.bounds.height * minimumScale - 6.5) < 0.001, "Colored columns must reach 6.5 pt at the bottom of the beat")
                        precondition((beat.toValue as! NSNumber).doubleValue == 1)
                    }
                    precondition((bar.backgroundColor == dj.lightTrack) == !passed,
                                 "Unpassed columns stay white and still; passed columns change color completely")
                }
            }
        }
        precondition(dj.bars.allSatisfy { $0.borderWidth == 0 }, "Floating columns retain their original appearance")
        dj.outlinesIdleBars = true
        dj.render(in: CGRect(x: 0, y: 0, width: 200, height: 14), state: ProgressSkinState(fraction: 0.5, active: true, indeterminate: false, reducedMotion: false, dark: false))
        precondition(dj.bars.allSatisfy { $0.borderWidth == ($0.frame.maxX <= 100 ? 0 : 0.35) }, "Dashboard only outlines unfilled columns with a thin stroke")
        for (active, reduced) in [(false, false), (true, true)] {
            dj.render(in: CGRect(x: 0, y: 0, width: 200, height: 14), state: ProgressSkinState(fraction: 0.5, active: active, indeterminate: false, reducedMotion: reduced, dark: true))
            precondition(!ProgressSkinRenderers.hasAnimations(dj.layer), "Inactive rendering and reduced motion must stop DJ columns")
        }
        _ = catalog.select("dj")
        let stationaryRow = TaskRowView(compact: false)
        let stationaryHost = NSWindow(contentRect: CGRect(x: 100, y: 100, width: 400, height: TaskRowView.rowHeight(compact: false)), styleMask: [.borderless], backing: .buffered, defer: false)
        stationaryHost.contentView = stationaryRow
        stationaryHost.orderFront(nil)
        var stationaryTask = TaskSnapshot(key: "dj-stationary", source: "codex", title: "DJ停滞验收", status: "running", detail: "", updatedAt: 0, toolsDone: 1,
            progress: ProgressSnapshot(percent: 40, confidence: "reported", basis: "测试", stale: false))
        stationaryRow.update(stationaryTask, width: 400)
        stationaryRow.layoutSubtreeIfNeeded()
        stationaryRow.bar.advance(at: CACurrentMediaTime() + 1)
        RunLoop.current.run(until: Date().addingTimeInterval(3.15))
        let expectsBeat = !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        precondition(stationaryRow.bar.displayedPercent == 40 && stationaryRow.bar.hasDecorativeAnimations == expectsBeat,
                     "Unchanged running progress must keep the DJ beat after the idle grace period")
        stationaryTask.progress = ProgressSnapshot(percent: 80, confidence: "reported", basis: "重查中", stale: true)
        for status in ["running", "waiting", "waiting"] {
            stationaryTask.status = status
            stationaryRow.update(stationaryTask, width: 400)
            precondition(stationaryRow.bar.displayedPercent == 40 && stationaryRow.bar.hasDecorativeAnimations == expectsBeat,
                         "Stale and repeated waiting snapshots must freeze the fill but keep the DJ beat")
        }
        stationaryTask.status = "stopped"
        stationaryTask.progress = ProgressSnapshot(percent: 100, confidence: "reported", basis: "完成停留", stale: false)
        stationaryRow.update(stationaryTask, width: 400); stationaryRow.bar.advance(at: CACurrentMediaTime() + 1)
        let dashboardCell = DashboardTaskCell(frame: CGRect(x: 0, y: 0, width: 400, height: 90))
        let dashboardHost = NSWindow(contentRect: dashboardCell.frame, styleMask: [.borderless], backing: .buffered, defer: false)
        dashboardHost.contentView = dashboardCell; dashboardHost.orderFront(nil)
        dashboardCell.update(stationaryTask, animate: true); dashboardCell.layoutSubtreeIfNeeded(); dashboardCell.bar.advance(at: CACurrentMediaTime() + 1)
        for _ in 0..<5 {
            precondition(stationaryRow.bar.displayedPercent == 100 && stationaryRow.bar.hasDecorativeAnimations == expectsBeat, "Completed float DJ columns keep beating throughout the hold")
            precondition(dashboardCell.bar.displayedPercent == 100 && dashboardCell.bar.hasDecorativeAnimations == expectsBeat, "Completed dashboard DJ columns keep beating throughout the hold")
            RunLoop.current.run(until: Date().addingTimeInterval(1))
        }
        dashboardCell.suspend(); precondition(!dashboardCell.bar.hasDecorativeAnimations)
        dashboardHost.orderOut(nil)
        stationaryRow.bar.suspendAnimation()
        precondition(!stationaryRow.bar.hasDecorativeAnimations, "Hiding a frozen DJ view must stop its animation")
        stationaryHost.orderOut(nil)
        for id in ["classic", "flow", "pacman", "dna", "ecg"] {
            _ = catalog.select(id)
            stationaryHost.orderFront(nil); dashboardHost.orderFront(nil)
            stationaryRow.update(stationaryTask, width: 400)
            stationaryRow.bar.advance(at: CACurrentMediaTime() + 1)
            dashboardCell.update(stationaryTask, animate: true)
            dashboardCell.bar.advance(at: CACurrentMediaTime() + 1)
            for _ in 0..<5 {
                stationaryRow.update(stationaryTask, width: 400)
                dashboardCell.update(stationaryTask, animate: true)
                precondition(stationaryRow.bar.displayedPercent == 100 && stationaryRow.bar.hasDecorativeAnimations == expectsBeat, "Completed \(id) float must animate for the entire hold")
                precondition(dashboardCell.bar.displayedPercent == 100 && dashboardCell.bar.hasDecorativeAnimations == expectsBeat, "Completed \(id) dashboard must animate for the entire hold")
                RunLoop.current.run(until: Date().addingTimeInterval(1))
            }
            stationaryRow.bar.suspendAnimation(); dashboardCell.suspend()
            precondition(!stationaryRow.bar.hasDecorativeAnimations && !dashboardCell.bar.hasDecorativeAnimations, "Hidden completed skins must release animations")
            stationaryHost.orderOut(nil); dashboardHost.orderOut(nil)
        }
        let flow = FlowProgressSkin(catalog.skins.first { $0.id == "flow" }!)
        var previousColor: NSColor?
        for fraction: CGFloat in [0, 0.25, 0.50, 0.75, 1] {
            flow.render(in: CGRect(x: 0, y: 0, width: 200, height: 14), state: ProgressSkinState(fraction: fraction, active: false, indeterminate: false, reducedMotion: true, dark: false))
            let color = flow.frontColor.usingColorSpace(.sRGB)!
            if let previousColor {
                let distance = abs(color.redComponent - previousColor.redComponent) + abs(color.greenComponent - previousColor.greenComponent) + abs(color.blueComponent - previousColor.blueComponent)
                precondition(distance > 0.3, "Each quarter of the built-in flow must visibly change its leading color")
            }
            previousColor = color
        }
        var completionCallbacks = 0
        running.onDisplay = { if $0 == 100 { completionCallbacks += 1 } }
        running.update(percent: 100, running: false); running.advance(at: CACurrentMediaTime() + 1)
        let completed = completionCallbacks
        for skin in catalog.skins {
            _ = catalog.select(skin.id)
            precondition(running.displayedPercent == 100 && completionCallbacks == completed, "Skin changes must not restart the completion hold")
        }
        writePreview(catalog.skins.filter { $0.id != "sunset-flow" }, to: root.appendingPathComponent(".ontheway/skin-preview.png"))
        writeDesignReview(catalog, to: root.appendingPathComponent(".ontheway/skin-design-review.png"))
        writeFrogMotion(catalog.skins.first { $0.id == "milkfrog" }!, to: root.appendingPathComponent(".ontheway/milkfrog-motion.gif"))
        _ = catalog.select("classic")
        print("Skin configuration, persistence, renderer bounds, switching and reduced-motion tests passed.")
    }

    // Offscreen artifact drawn by the shipping renderers, not a mockup or desktop capture.
    static func writePreview(_ skins: [ProgressSkinDefinition], to url: URL) {
        let width = 1060, height = 1460
        let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                                space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        context.scaleBy(x: 2, y: 2)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: false)
        func text(_ value: String, _ point: CGPoint, size: CGFloat, color: NSColor) {
            (value as NSString).draw(at: point, withAttributes: [.font: NSFont.systemFont(ofSize: size, weight: .medium), .foregroundColor: color])
        }
        NSColor(srgbRed: 0.96, green: 0.97, blue: 0.98, alpha: 1).setFill(); NSRect(x: 0, y: 0, width: 530, height: 730).fill()
        text("OnTheWay · 进度条皮肤", CGPoint(x: 24, y: 691), size: 19, color: .black)
        text("真实原生绘制 · 静态预览（动效在应用内查看）", CGPoint(x: 24, y: 668), size: 10, color: .darkGray)
        for (dark, base) in [(false, CGFloat(649)), (true, CGFloat(322))] {
            if dark { NSColor(srgbRed: 0.10, green: 0.11, blue: 0.15, alpha: 1).setFill(); NSRect(x: 12, y: 12, width: 506, height: 324).fill() }
            let color: NSColor = dark ? .white : .black
            text(dark ? "深色" : "浅色", CGPoint(x: 24, y: base - 6), size: 10, color: color)
            for (i, percentage) in [25, 75, 100].enumerated() { text("\(percentage)%", CGPoint(x: 132 + i * 128, y: Int(base - 6)), size: 10, color: color) }
            for (index, skin) in skins.enumerated() {
                let y = base - 38 - CGFloat(index) * 44
                text(skin.name, CGPoint(x: 24, y: y + 2), size: 11, color: color)
                for (column, fraction) in [CGFloat(0.25), 0.75, 1].enumerated() {
                    let renderer = ProgressSkinRenderers.make(skin)
                    CATransaction.begin(); CATransaction.setDisableActions(true)
                    renderer.render(in: CGRect(x: 0, y: 0, width: 110, height: skin.laneHeight), state: ProgressSkinState(fraction: fraction, active: false, indeterminate: false, reducedMotion: true, dark: dark))
                    CATransaction.commit()
                    context.saveGState(); context.translateBy(x: CGFloat(116 + column * 128), y: y)
                    renderer.layer.render(in: context); context.restoreGState()
                }
            }
        }
        NSGraphicsContext.restoreGraphicsState()
        let bitmap = NSBitmapImageRep(cgImage: context.makeImage()!)
        try! bitmap.representation(using: .png, properties: [:])!.write(to: url)
    }

    // Sample the shipping layer keyframes offscreen for a reviewable motion
    // artifact. This does not capture or synthesize input on the user's desktop.
    static func writeFrogMotion(_ definition: ProgressSkinDefinition, to url: URL) {
        guard let frames = MilkFrogFrames.shared else { return }
        let renderer = MilkFrogSpriteSkin(definition, frames: frames)
        CATransaction.begin(); CATransaction.setDisableActions(true)
        renderer.render(in: CGRect(x: 0, y: 0, width: 500, height: 126), state: ProgressSkinState(fraction: 0.5, active: true, indeterminate: false, reducedMotion: false, dark: false))
        CATransaction.commit()
        let clip = renderer.runner.animation(forKey: "runFrames") as! CAKeyframeAnimation
        let frameImages = clip.values as! [CGImage]
        precondition(frameImages.count == 25)
        renderer.stopAnimations()
        let resting = MilkFrogSpriteSkin(definition, frames: frames)
        resting.render(in: CGRect(x: 0, y: 0, width: 500, height: 126), state: ProgressSkinState(fraction: 0.5, active: true, indeterminate: false, reducedMotion: false, dark: false, advancing: false))
        let destination = CGImageDestinationCreateWithURL(url as CFURL, "com.compuserve.gif" as CFString, 24, nil)!
        CGImageDestinationSetProperties(destination, [kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFLoopCount: 0]] as CFDictionary)
        for frame in 0..<24 {
            CATransaction.begin(); CATransaction.setDisableActions(true)
            renderer.runner.contents = frameImages[frame]
            CATransaction.commit()
            let context = CGContext(data: nil, width: 1080, height: 760, bitsPerComponent: 8, bytesPerRow: 4320,
                                    space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
            context.scaleBy(x: 2, y: 2)
            context.setFillColor(NSColor(srgbRed: 0.96, green: 0.97, blue: 0.98, alpha: 1).cgColor)
            context.fill(CGRect(x: 0, y: 0, width: 540, height: 380))
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: false)
            ("进度推进 · 三维奶蛙跑步" as NSString).draw(at: CGPoint(x: 20, y: 350), withAttributes: [.font: NSFont.systemFont(ofSize: 18, weight: .semibold), .foregroundColor: NSColor.black])
            ("进度停滞 · 双手扶肚" as NSString).draw(at: CGPoint(x: 20, y: 170), withAttributes: [.font: NSFont.systemFont(ofSize: 18, weight: .semibold), .foregroundColor: NSColor.black])
            NSGraphicsContext.restoreGraphicsState()
            context.saveGState(); context.translateBy(x: 20, y: 200); renderer.layer.render(in: context); context.restoreGState()
            context.translateBy(x: 20, y: 20); resting.layer.render(in: context)
            CGImageDestinationAddImage(destination, context.makeImage()!, [kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFDelayTime: MilkFrogFrames.duration / 24, kCGImagePropertyGIFUnclampedDelayTime: MilkFrogFrames.duration / 24]] as CFDictionary)
        }
        precondition(CGImageDestinationFinalize(destination))
    }

    static func writeDesignReview(_ catalog: ProgressSkinCatalog, to url: URL) {
        let context = CGContext(data: nil, width: 1200, height: 1060, bitsPerComponent: 8, bytesPerRow: 4800,
                                space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        context.scaleBy(x: 2, y: 2)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: false)
        NSColor(srgbRed: 0.96, green: 0.97, blue: 0.98, alpha: 1).setFill(); NSRect(x: 0, y: 0, width: 600, height: 530).fill()
        func label(_ text: String, x: CGFloat = 26, y: CGFloat, size: CGFloat = 12) {
            (text as NSString).draw(at: CGPoint(x: x, y: y), withAttributes: [.font: NSFont.systemFont(ofSize: size, weight: .medium), .foregroundColor: NSColor.black])
        }
        func render(_ id: String, fraction: CGFloat, x: CGFloat, y: CGFloat, width: CGFloat, height: CGFloat) {
            let skin = ProgressSkinRenderers.make(catalog.skins.first { $0.id == id }!)
            CATransaction.begin(); CATransaction.setDisableActions(true)
            skin.render(in: CGRect(x: 0, y: 0, width: width, height: height), state: ProgressSkinState(fraction: fraction, active: false, indeterminate: false, reducedMotion: true, dark: false))
            CATransaction.commit()
            context.saveGState(); context.translateBy(x: x, y: y); skin.layer.render(in: context); context.restoreGState()
        }
        label("流光 · 全程渐变", y: 489, size: 20)
        label("原生绘制静态对照；光环与亮点随完成度增强", y: 465, size: 11)
        for (i, fraction) in [CGFloat(0), 0.10, 0.25, 0.50, 0.75, 0.95, 1].enumerated() {
            let y = CGFloat(429 - i * 30)
            label("\(Int((fraction * 100).rounded()))%", y: y)
            render("flow", fraction: fraction, x: 90, y: y, width: 475, height: 14)
        }
        label("奶蛙 · 角色与小尺寸", y: 205, size: 20)
        label("跑动时抬膝、摆臂、身体起伏；此图是静止姿态", y: 181, size: 11)
        render("milkfrog", fraction: 0.5, x: 28, y: 43, width: 210, height: 114)
        label("角色放大查看", x: 70, y: 22, size: 10)
        for (i, fraction) in [CGFloat(0), 0.50, 1].enumerated() {
            let y = CGFloat(136 - i * 44)
            label("\(Int(fraction * 100))%", x: 262, y: y + 6)
            render("milkfrog", fraction: fraction, x: 310, y: y, width: 255, height: catalog.skins.first { $0.id == "milkfrog" }!.laneHeight)
        }
        NSGraphicsContext.restoreGraphicsState()
        try! NSBitmapImageRep(cgImage: context.makeImage()!).representation(using: .png, properties: [:])!.write(to: url)
    }
}
