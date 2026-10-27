import AppKit

// Mac App Store build only (compiled with -D APPSTORE). The sandbox hides the real
// home folder: each Agent's record folder is granted once in an open panel and kept
// as a security-scoped bookmark. Access started here is inherited by the Node service.
// A separate app from the direct download, so both can be installed side by side.
enum AppIdentity {
    static let main = "dev.ontheway.mac"
    static let launcher = "dev.ontheway.mac.launcher"
}

enum AppStoreSandbox {
    static let realHome = URL(fileURLWithPath: String(cString: getpwuid(getuid())!.pointee.pw_dir), isDirectory: true)
    static var codexHome: URL {
        if let custom = ProcessInfo.processInfo.environment["CODEX_HOME"], custom.hasPrefix("/") { return URL(fileURLWithPath: custom, isDirectory: true) }
        return realHome.appendingPathComponent(".codex", isDirectory: true)
    }
    static let claudeRoot = realHome.appendingPathComponent("Library/Application Support/Claude/claude-code-sessions", isDirectory: true)
    static let claudeProjects = realHome.appendingPathComponent(".claude/projects", isDirectory: true)
    static let deepSeekRoot = realHome.appendingPathComponent(".dsh/sessions", isDirectory: true)

    static func folders(for source: String) -> [URL] {
        switch source {
        case "codex": return [codexHome]
        case "claude": return [claudeProjects, claudeRoot]
        case "deepseek": return [deepSeekRoot]
        default: return []
        }
    }

    // Shared with the login helper through the App Group container.
    static var supportDirectory: URL {
        if let group = Bundle.main.object(forInfoDictionaryKey: "OnTheWayAppGroup") as? String,
           let container = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: group) {
            return container.appendingPathComponent("Library/Application Support/OnTheWay", isDirectory: true)
        }
        return FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("OnTheWay", isDirectory: true)
    }

    static func configuration(resources: URL) -> Configuration {
        Configuration(node: resources.appendingPathComponent("runtime/node").path,
                      server: resources.appendingPathComponent("service/appstore/service.mjs").path,
                      connectionFile: supportDirectory.appendingPathComponent("runtime/connection.json").path,
                      sessionFile: nil, codexRoot: codexHome.appendingPathComponent("sessions").path,
                      codexIndex: codexHome.appendingPathComponent("session_index.jsonl").path,
                      deployment: "bundled")
    }
    static var serviceArguments: [String] {
        ["--claude-root", claudeRoot.path, "--claude-projects", claudeProjects.path, "--deepseek-root", deepSeekRoot.path]
    }

    private static let bookmarksKey = "appstore.folderBookmarks.v1"
    private static var accessing: Set<String> = []
    private static var bookmarks: [String: Data] {
        get { UserDefaults.standard.dictionary(forKey: bookmarksKey) as? [String: Data] ?? [:] }
        set { UserDefaults.standard.set(newValue, forKey: bookmarksKey) }
    }

    // Resolving a bookmark is not enough: access must be started before the service reads.
    static func restoreAccess() {
        var stored = bookmarks
        for (path, data) in stored where !accessing.contains(path) {
            var stale = false
            guard let url = try? URL(resolvingBookmarkData: data, options: [.withSecurityScope, .withoutUI], relativeTo: nil, bookmarkDataIsStale: &stale) else {
                stored[path] = nil; continue
            }
            if url.startAccessingSecurityScopedResource() { accessing.insert(path) }
            if stale, let fresh = try? bookmark(for: url) { stored[path] = fresh }
        }
        bookmarks = stored
    }

    /// Requests each folder the selected Agents still need. Agents whose folders
    /// were not granted are dropped, so consent is only saved for readable sources.
    static func grantAccess(for sources: [String]) -> [String] {
        sources.filter { source in folders(for: source).allSatisfy { accessing.contains($0.path) || request($0) } }
    }

    private static func bookmark(for url: URL) throws -> Data {
        try url.bookmarkData(options: [.withSecurityScope, .securityScopeAllowOnlyReadAccess], includingResourceValuesForKeys: nil, relativeTo: nil)
    }

    private static func request(_ folder: URL) -> Bool {
        let display = "~" + folder.path.dropFirst(realHome.path.count)
        NSApp.activate(ignoringOtherApps: true)
        while true {
            let panel = NSOpenPanel()
            panel.canChooseDirectories = true
            panel.canChooseFiles = false
            panel.allowsMultipleSelection = false
            panel.canCreateDirectories = false
            panel.showsHiddenFiles = true
            panel.directoryURL = folder
            panel.prompt = L10n.t("授权读取", "Allow Access")
            panel.message = L10n.t("App Store 版在系统沙盒中运行，需要你授权读取 \(display)。请确认已选中该文件夹，然后点击「授权读取」。OnTheWay 只读取进度字段，不会修改这些文件。如果没有安装对应的 Agent，请点「取消」。",
                                   "The App Store version runs in the macOS sandbox and needs your permission to read \(display). Make sure that folder is selected, then click Allow Access. OnTheWay reads progress fields only and never changes these files. If you don't use this Agent, click Cancel.")
            guard panel.runModal() == .OK, let url = panel.url else { return false }
            guard url.standardizedFileURL.path == folder.standardizedFileURL.path else {
                let alert = BrandLogo.alert()
                alert.messageText = L10n.t("请选择 \(display)", "Please choose \(display)")
                alert.informativeText = L10n.t("所选文件夹不是该 Agent 的记录位置。", "The selected folder is not where this Agent keeps its records.")
                alert.runModal()
                continue
            }
            guard let data = try? bookmark(for: url) else { return false }
            var stored = bookmarks
            stored[folder.path] = data
            bookmarks = stored
            if url.startAccessingSecurityScopedResource() { accessing.insert(folder.path) }
            return true
        }
    }
}
