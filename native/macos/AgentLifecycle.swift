import AppKit
import ServiceManagement

enum DesktopAgent {
    static let choices = [("codex", "Codex"), ("claude", "Claude"), ("deepseek", "DeepSeek Harness")]
    static let sources = Set(choices.map { $0.0 })
    static func source(bundleID: String?) -> String? {
        switch bundleID?.lowercased() {
        case "com.openai.codex": return "codex"
        case "com.anthropic.claudefordesktop": return "claude"
        case "com.deepseek.dsh": return "deepseek"
        default: return nil
        }
    }
}

struct SharingConsent: Codable {
    let version: Int
    let sources: [String]
    let decided: Bool
    var allowedSources: Set<String> {
        guard version == 1, decided else { return [] }
        return Set(sources).intersection(DesktopAgent.sources)
    }
    static func read(at url: URL) -> SharingConsent? {
        guard let data = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode(Self.self, from: data)
    }
}

struct Configuration: Decodable {
    let node: String
    let server: String
    let connectionFile: String
    let sessionFile: String?
    let codexRoot: String?
    let codexIndex: String?
    var deployment: String? = nil

    static func load(applicationURL: URL,
                     home: URL = FileManager.default.homeDirectoryForCurrentUser,
                     environment: [String: String] = ProcessInfo.processInfo.environment) throws -> Configuration {
        let resources = applicationURL.appendingPathComponent("Contents/Resources")
        let data = try Data(contentsOf: resources.appendingPathComponent("Configuration.json"))
        struct Manifest: Decodable { let deployment: String? }
        let manifest = try JSONDecoder().decode(Manifest.self, from: data)
        #if APPSTORE
        if manifest.deployment == "appstore" { return AppStoreSandbox.configuration(resources: resources) }
        #endif
        if manifest.deployment == "bundled" {
            let codexHome: URL
            if let custom = environment["CODEX_HOME"], custom.hasPrefix("/") { codexHome = URL(fileURLWithPath: custom) }
            else { codexHome = home.appendingPathComponent(".codex") }
            return Configuration(node: resources.appendingPathComponent("runtime/node").path,
                                 server: resources.appendingPathComponent("service/src/server.mjs").path,
                                 connectionFile: home.appendingPathComponent("Library/Application Support/OnTheWay/runtime/connection.json").path,
                                 sessionFile: nil, codexRoot: codexHome.appendingPathComponent("sessions").path,
                                 codexIndex: codexHome.appendingPathComponent("session_index.jsonl").path,
                                 deployment: "bundled")
        }
        guard manifest.deployment == nil else { throw CocoaError(.fileReadCorruptFile) }
        return try JSONDecoder().decode(Configuration.self, from: data)
    }
}
// No polling: launch notifications are distinct from focus/window changes. Closing
// OnTheWay while a host stays open cannot trigger an immediate restart.
struct AgentLaunchPolicy {
    private var seen: Set<pid_t> = []
    mutating func shouldLaunch(bundleID: String?, pid: pid_t, companionRunning: Bool, enabledSources: Set<String>) -> Bool {
        guard let source = DesktopAgent.source(bundleID: bundleID), seen.insert(pid).inserted else { return false }
        return enabledSources.contains(source) && !companionRunning
    }
    mutating func terminated(pid: pid_t) { seen.remove(pid) }
}

enum AgentAutoLaunch {
    #if APPSTORE
    static let helperID = AppIdentity.launcher
    #else
    static let helperID = "dev.ontheway.launcher"
    #endif
    struct Settings: Codable { let sources: [String] }
    static var settingsURL: URL {
        #if APPSTORE
        return AppStoreSandbox.supportDirectory.appendingPathComponent("agent-launch.json")
        #else
        return FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("OnTheWay/agent-launch.json")
        #endif
    }
    static func readSources(at url: URL, legacyEnabled: Bool = false) -> Set<String> {
        guard FileManager.default.fileExists(atPath: url.path) else {
            return []
        }
        guard let data = try? Data(contentsOf: url), let settings = try? JSONDecoder().decode(Settings.self, from: data) else { return [] }
        return Set(settings.sources).intersection(DesktopAgent.sources)
    }
    static var selectedSources: Set<String> { readSources(at: settingsURL, legacyEnabled: isRegistered) }

    static func initializeDefaults(authorizedSources: Set<String>, at url: URL, registration: (Bool) throws -> Void) throws {
        // An existing empty/partial selection is an explicit user choice.
        guard !authorizedSources.isEmpty, !FileManager.default.fileExists(atPath: url.path) else { return }
        try updateSources(authorizedSources, at: url, registration: registration)
    }
    static func initializeDefaults(authorizedSources: Set<String>) throws {
        try initializeDefaults(authorizedSources: authorizedSources, at: settingsURL) { enabled in
            if enabled && !isRegistered { try setEnabled(true) }
        }
    }

    // Publish the filter before registering: the helper may start immediately.
    // If registration fails, restore the previous filter and do not show a false checkmark.
    static func updateSources(_ sources: Set<String>, at url: URL, registration: (Bool) throws -> Void) throws {
        let previous = try? Data(contentsOf: url)
        let filtered = sources.intersection(DesktopAgent.sources)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try JSONEncoder().encode(Settings(sources: filtered.sorted())).write(to: url, options: .atomic)
        do { try registration(!filtered.isEmpty) }
        catch {
            if !filtered.isEmpty {
                if let previous { try previous.write(to: url, options: .atomic) }
                else { try FileManager.default.removeItem(at: url) }
            } // Never restore an enabled filter after a failed unregister.
            throw error
        }
    }
    static func setSources(_ sources: Set<String>) throws {
        try updateSources(sources, at: settingsURL) { enabled in
            if enabled != isRegistered { try setEnabled(enabled) }
        }
    }
    static func launchSources(applicationURL: URL, settingsURL: URL = settingsURL) -> Set<String> {
        guard let config = try? Configuration.load(applicationURL: applicationURL) else { return [] }
        let consentURL = URL(fileURLWithPath: config.connectionFile).deletingLastPathComponent().appendingPathComponent("sharing.json")
        let allowed = SharingConsent.read(at: consentURL)?.allowedSources ?? []
        return readSources(at: settingsURL).intersection(allowed)
    }

    static var isRegistered: Bool {
        if #available(macOS 13.0, *) {
            let status = SMAppService.loginItem(identifier: helperID).status
            return status == .enabled || status == .requiresApproval
        }
        return false
    }
    static var needsApproval: Bool {
        if #available(macOS 13.0, *) { return SMAppService.loginItem(identifier: helperID).status == .requiresApproval }
        return false
    }
    static func setEnabled(_ enabled: Bool) throws {
        guard #available(macOS 13.0, *) else { throw CocoaError(.featureUnsupported) }
        let service = SMAppService.loginItem(identifier: helperID)
        if enabled { try service.register() } else { try service.unregister() }
    }
    static func openSettings() {
        if #available(macOS 13.0, *) { SMAppService.openSystemSettingsLoginItems() }
    }
}

final class AgentLaunchObserver {
    private let applicationURL: URL
    private var policy = AgentLaunchPolicy()
    private var observers: [NSObjectProtocol] = []
    private var opening = false
    init(applicationURL: URL) { self.applicationURL = applicationURL }
    func start() {
        let center = NSWorkspace.shared.notificationCenter
        observers.append(center.addObserver(forName: NSWorkspace.didLaunchApplicationNotification, object: nil, queue: .main) { [weak self] note in
            if let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication { self?.launched(app) }
        })
        observers.append(center.addObserver(forName: NSWorkspace.didTerminateApplicationNotification, object: nil, queue: .main) { [weak self] note in
            if let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication { self?.policy.terminated(pid: app.processIdentifier) }
        })
        for app in NSWorkspace.shared.runningApplications { launched(app) }
    }
    private func launched(_ app: NSRunningApplication) {
        #if APPSTORE
        let running = NSRunningApplication.runningApplications(withBundleIdentifier: AppIdentity.main)
            .contains { $0.processIdentifier != getpid() }
        #else
        let running = NSRunningApplication.runningApplications(withBundleIdentifier: "dev.ontheway.local")
            .contains { $0.processIdentifier != getpid() }
        #endif
        guard policy.shouldLaunch(bundleID: app.bundleIdentifier, pid: app.processIdentifier,
                                  companionRunning: running || opening, enabledSources: AgentAutoLaunch.launchSources(applicationURL: applicationURL)) else { return }
        opening = true
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.activates = false
        configuration.arguments = ["--background"]
        NSWorkspace.shared.openApplication(at: applicationURL, configuration: configuration) { [weak self] _, _ in
            DispatchQueue.main.async { self?.opening = false }
        }
    }
    deinit { for observer in observers { NSWorkspace.shared.notificationCenter.removeObserver(observer) } }
}
