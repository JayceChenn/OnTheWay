import AppKit

@main struct AgentLauncherMain {
    static func main() {
        let app = NSApplication.shared
        app.applicationIconImage = BrandLogo.appImage()
        app.setActivationPolicy(.prohibited)
        // Contents/Library/LoginItems/OnTheWayLauncher.app -> containing OnTheWay.app
        var applicationURL = Bundle.main.bundleURL
        for _ in 0..<4 { applicationURL.deleteLastPathComponent() }
        guard applicationURL.pathExtension == "app",
              Bundle(url: applicationURL)?.bundleIdentifier == "dev.ontheway.local" else { return }
        let watcher = AgentLaunchObserver(applicationURL: applicationURL)
        watcher.start()
        withExtendedLifetime(watcher) { app.run() }
    }
}
