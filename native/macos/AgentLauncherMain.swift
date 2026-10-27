import AppKit

@main struct AgentLauncherMain {
    static func main() {
        let app = NSApplication.shared
        app.applicationIconImage = BrandLogo.appImage()
        app.setActivationPolicy(.prohibited)
        // Contents/Library/LoginItems/OnTheWayLauncher.app -> containing OnTheWay.app
        var applicationURL = Bundle.main.bundleURL
        for _ in 0..<4 { applicationURL.deleteLastPathComponent() }
        #if APPSTORE
        let mainBundleID = AppIdentity.main
        #else
        let mainBundleID = "dev.ontheway.local"
        #endif
        guard applicationURL.pathExtension == "app",
              Bundle(url: applicationURL)?.bundleIdentifier == mainBundleID else { return }
        let watcher = AgentLaunchObserver(applicationURL: applicationURL)
        watcher.start()
        withExtendedLifetime(watcher) { app.run() }
    }
}
