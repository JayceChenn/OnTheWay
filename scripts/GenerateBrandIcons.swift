import AppKit

@main struct GenerateBrandIcons {
    static func main() throws {
        let root = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        for size in [16, 32, 128, 256, 512] {
            for scale in [1, 2] {
                let suffix = scale == 2 ? "@2x" : ""
                let bitmap = BrandLogo.bitmap(pixels: size * scale, appIcon: true)
                guard let png = bitmap.representation(using: .png, properties: [:]) else {
                    throw CocoaError(.fileWriteUnknown)
                }
                try png.write(to: root.appendingPathComponent("icon_\(size)x\(size)\(suffix).png"))
            }
        }
        let menu = BrandLogo.bitmap(pixels: 144, appIcon: false)
        try menu.representation(using: .png, properties: [:])!.write(to: root.deletingLastPathComponent().appendingPathComponent("menu-logo-preview.png"))
    }
}
