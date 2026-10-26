import Foundation

extension Notification.Name {
    static let onTheWayLanguageChanged = Notification.Name("OnTheWay.languageChanged")
    static let onTheWayOrderChanged = Notification.Name("OnTheWay.orderChanged")
}

enum L10n {
    static var preferences: UserDefaults? = .standard
    static var language: String { preferences?.string(forKey: "language.v1") ?? "zh-Hans" }
    static var isEnglish: Bool { language == "en" }
    static func setLanguage(_ value: String) {
        guard ["zh-Hans", "en"].contains(value), value != language else { return }
        preferences?.set(value, forKey: "language.v1")
        NotificationCenter.default.post(name: .onTheWayLanguageChanged, object: nil)
    }
    static func t(_ chinese: String, _ english: String? = nil) -> String {
        isEnglish ? (english ?? translations[chinese] ?? chinese) : chinese
    }
    static func tasks(_ count: Int) -> String { isEnglish ? "\(count) \(count == 1 ? "task" : "tasks")" : "\(count) 项任务" }
    static func modeName(id: String, name: String) -> String {
        ["classic", "pacman", "dj", "flow", "milkfrog", "dna", "ecg"].contains(id) ? t(name) : name
    }
    static func status(_ value: String) -> String {
        t(["running": "进行中", "waiting": "等待输入", "failed": "失败", "paused": "已暂停", "stopped": "已结束", "completed": "已完成"][value] ?? value)
    }
    static func estimateHint(percent: Int?, confidence: String, stale: Bool, basis: String) -> String {
        guard isEnglish else { return basis }
        var text = confidence == "unknown" ? "Not enough evidence to estimate progress."
            : confidence == "reported" ? "Completion reported by the agent; the result has not been independently verified."
            : confidence == "medium" ? "Estimated from the agent's reported plan. In-progress steps without a partial completion value count as 25%."
            : "Approximate progress inferred from observed tool activity. Activity is not a direct measure of completion."
        if stale { text += " No recent evidence; keeping the last observed progress." }
        return text
    }
    static let translations: [String: String] = [
        "全部任务": "All tasks", "设置": "Settings", "设置 Settings": "Settings",
        "语言设置（Language Settings）": "Language Settings", "关于OnTheWay": "About OnTheWay",
        "选择工作Agent": "Select work Agent", "选择进度条Mode": "Select progress Mode",
        "本机任务共享与授权": "Local task sharing", "伴随工作Agent自启动": "Launch with work Agent",
        "语言设置": "Language", "显示悬浮窗": "Show floating windows", "隐藏悬浮窗": "Hide floating windows",
        "退出 OnTheWay": "Quit OnTheWay", "打开自定义Mode文件夹": "Open custom Mode folder", "刷新Mode列表": "Refresh Mode list",
        "重新读取本地皮肤配置，更新新增或修改的皮肤，无需重启应用。": "Reload added or edited local Modes without restarting the app.",
        "等待输入": "Input needed", "进行中": "Running", "失败": "Failed", "暂停": "Paused", "已暂停": "Paused", "已结束": "Ended", "已完成": "Completed",
        "经典": "Classic", "吃豆": "Pacman", "律动": "Rhythm", "流光": "Radiance", "奶蛙": "Milk Frog", "螺旋": "DNA", "心电": "ECG",
        "置顶": "Move to top", "最小化到菜单栏": "Minimize to menu bar", "收起到后台": "Hide to background",
        "正在连接本地服务…": "Connecting to the local service…", "正在核对当前任务": "Checking current tasks",
        "任务核对完成": "Task check complete", "完成": "Complete", "读取中": "Loading", "未共享": "Not shared", "读取失败": "Read failed",
        "未开启任务共享": "Task sharing is off", "读取失败，正在重试…": "Could not read tasks. Retrying…",
        "正在读取任务…": "Reading tasks…", "核对完成后显示正在进行的对话": "Active conversations will appear after verification",
        "暂时无法读取任务": "Tasks are temporarily unavailable", "正在重试，请检查本机访问授权": "Retrying. Check local access permissions.",
        "尚未共享任务进度": "Task sharing is off", "在设置中选择要共享的Agent": "Choose Agents to share in Settings",
        "暂无进行中的任务": "No active tasks", "Agent 开始任务后，进度会显示在这里": "Progress will appear when an Agent starts a task",
        "OnTheWay 菜单": "OnTheWay menu", "OnTheWay · 显示或隐藏悬浮窗": "OnTheWay · Show or hide floating windows",
        "已选择，等待系统登录项允许": "Selected; waiting for approval in Login Items",
        "勾选可伴随启动的 Agent；再次点击取消": "Choose which Agents can launch OnTheWay",
        "本地服务启动失败，请检查项目路径": "Could not start the local service. Check the project path.",
        "无法打开自定义Mode文件夹，请检查本机目录权限。": "Could not open the custom Mode folder. Check local folder permissions.",
        "部分皮肤未能加载": "Some Modes could not be loaded", "知道了": "OK",
        "请允许 OnTheWay 后台启动监听": "Allow OnTheWay to watch for app launches",
        "在系统设置的登录项中允许后，打开勾选的工作 Agent 才能自动启动 OnTheWay。此监听不读取任务内容。": "Allow OnTheWay in System Settings > Login Items to launch it with the selected Agents. This helper does not read task content.",
        "打开系统设置": "Open System Settings", "稍后": "Later", "无法更改伴随启动设置": "Could not change launch settings",
        "设置未保存。请确认应用位置未移动，并检查本地文件权限和系统登录项。": "Settings were not saved. Check the app location, file permissions and Login Items.",
        "本地服务已停止，请检查端口或重新打开应用": "The local service stopped. Check the port or reopen the app.",
        "允许与本机 OnTheWay 共享任务进度？": "Share task progress with local OnTheWay?",
        "允许读取所选平台中其他对话的任务名称、计划、完成状态与工具活动。Codex 和 Claude 桌面 Code 会读取本地会话日志，只保留进度字段。数据不上传；不保存对话正文、命令输出或密钥，也不替你批准操作。可随时在菜单栏撤回。": "Allow access to task names, plans, completion states and tool activity in the selected Agents' local sessions. Only progress fields are retained. Nothing is uploaded; conversation text, command output and secrets are not stored. OnTheWay never approves actions for you. You can withdraw access at any time.",
        "允许所选平台": "Allow selected Agents", "暂不更改": "Keep current settings", "全部停止共享": "Stop all sharing",
        "无法保存共享设置，请检查本地目录权限": "Could not save sharing settings. Check local folder permissions.",
        "连接暂时中断，正在重试…": "Connection interrupted. Retrying…"
    ]
}
