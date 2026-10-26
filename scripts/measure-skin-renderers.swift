import AppKit
import QuartzCore

// Isolated rendering fixture: no tasks, service, preferences or external I/O.
@main struct MeasureSkins {
    static func main() {
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        let window = NSWindow(contentRect: CGRect(x: 100, y: 150, width: 440, height: 280), styleMask: [.titled], backing: .buffered, defer: false)
        window.title = "OnTheWay · Mode 资源测量（自动关闭）"
        window.contentView!.wantsLayer = true
        var skins: [ProgressSkinRendering] = []
        func phase(_ name: String, renderer: String, seconds: Double, hidden: Bool = false) {
            for skin in skins { skin.stopAnimations(); skin.layer.removeFromSuperlayer() }
            skins = []
            let definition = ProgressSkinDefinition(schemaVersion: 1, id: renderer, name: renderer, renderer: renderer, colors: ["#2456D8", "#DE770F"])
            for i in 0..<6 {
                let skin = ProgressSkinRenderers.make(definition)
                window.contentView!.layer!.addSublayer(skin.layer)
                skin.render(in: CGRect(x: 0, y: 0, width: 400, height: 24), state: ProgressSkinState(fraction: CGFloat(i + 1) / 6, active: !hidden, indeterminate: false, reducedMotion: false, dark: false))
                skin.layer.position = CGPoint(x: 220, y: 30 + i * 40)
                skins.append(skin)
            }
            if hidden { window.orderOut(nil) } else { window.orderFrontRegardless() }
            print(name); fflush(stdout)
            RunLoop.current.run(until: Date(timeIntervalSinceNow: seconds))
        }
        phase("classic-visible", renderer: "classic", seconds: 15)
        phase("dna-visible", renderer: "dna", seconds: 20)
        phase("ecg-visible", renderer: "ecg", seconds: 20)
        phase("ecg-hidden", renderer: "ecg", seconds: 10, hidden: true)
        phase("dna-hidden", renderer: "dna", seconds: 10, hidden: true)
        phase("dna-restored", renderer: "dna", seconds: 15)
        for skin in skins { skin.stopAnimations() }
        window.orderOut(nil)
    }
}
