import AppKit
import QuartzCore

// Versioned, data-only format. No paths, scripts, URLs or task data are accepted.
struct ProgressSkinDefinition: Codable, Equatable {
    let schemaVersion: Int
    let id: String
    let name: String
    let renderer: String
    let colors: [String]
    var trackLight: String = "#D9DCE3"
    var trackDark: String = "#363944"
    var speed: Double = 1
    var spacing: Double = 8

    static let classic = ProgressSkinDefinition(schemaVersion: 1, id: "classic", name: "经典", renderer: "classic", colors: ["#007AFF", "#70CFFF"])
    var palette: [NSColor] { colors.compactMap(Self.color) }
    // Character skins may request extra vertical room without changing the classic row.
    var laneHeight: CGFloat { renderer == "milkfrog" ? 30 : ["pacman", "dna", "ecg"].contains(renderer) ? 24 : 14 }
    static func color(_ hex: String) -> NSColor? {
        guard hex.range(of: "^#[0-9A-Fa-f]{6}$", options: .regularExpression) != nil,
              let value = UInt32(hex.dropFirst(), radix: 16) else { return nil }
        return NSColor(srgbRed: CGFloat((value >> 16) & 255) / 255,
                       green: CGFloat((value >> 8) & 255) / 255, blue: CGFloat(value & 255) / 255, alpha: 1)
    }
    static func decode(_ data: Data) throws -> Self {
        let allowed: Set<String> = ["schemaVersion", "id", "name", "renderer", "colors", "trackLight", "trackDark", "speed", "spacing"]
        guard data.count <= 16_384,
              let object = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              Set(object.keys).isSubset(of: allowed) else { throw SkinError.invalid("文件过大或包含未知字段") }
        // Merge defaults so omitted optional fields remain portable between releases.
        var merged: [String: Any] = ["trackLight": "#D9DCE3", "trackDark": "#363944", "speed": 1, "spacing": 8]
        merged.merge(object) { _, new in new }
        let skin = try JSONDecoder().decode(Self.self, from: JSONSerialization.data(withJSONObject: merged))
        guard skin.schemaVersion == 1,
              skin.id.range(of: "^[a-z][a-z0-9-]{0,47}$", options: .regularExpression) == skin.id.startIndex..<skin.id.endIndex,
              !skin.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, skin.name.count <= 32,
              !skin.name.unicodeScalars.contains(where: CharacterSet.controlCharacters.contains),
              ProgressSkinRenderers.factories[skin.renderer] != nil,
              (2...6).contains(skin.colors.count), skin.colors.allSatisfy({ color($0) != nil }),
              color(skin.trackLight) != nil, color(skin.trackDark) != nil,
              skin.speed.isFinite, (0.25...2).contains(skin.speed),
              skin.spacing.isFinite, (4...18).contains(skin.spacing) else { throw SkinError.invalid("皮肤字段不符合 v1 格式") }
        return skin
    }
}

enum SkinError: LocalizedError {
    case invalid(String)
    var errorDescription: String? { if case let .invalid(message) = self { return message }; return nil }
}

extension Notification.Name { static let progressSkinChanged = Notification.Name("OnTheWay.progressSkinChanged") }

final class ProgressSkinCatalog: NSObject {
    static let selectionKey = "progressSkin.v1"
    static var shared = ProgressSkinCatalog()
    let builtinDirectory: URL?
    let customDirectory: URL
    private let preferences: UserDefaults?
    private var requestedID: String
    private(set) var skins: [ProgressSkinDefinition] = []
    private(set) var issues: [String] = []
    var current: ProgressSkinDefinition { skins.first { $0.id == requestedID } ?? .classic }

    init(builtinDirectory: URL? = Bundle.main.resourceURL?.appendingPathComponent("Skins"),
         customDirectory: URL = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("OnTheWay/skins"),
         preferences: UserDefaults? = .standard) {
        self.builtinDirectory = builtinDirectory
        self.customDirectory = customDirectory
        self.preferences = preferences
        requestedID = preferences?.string(forKey: Self.selectionKey) ?? "classic"
        super.init()
        reload()
    }
    @discardableResult func select(_ id: String) -> Bool {
        guard skins.contains(where: { $0.id == id }) else { return false }
        requestedID = id
        preferences?.set(id, forKey: Self.selectionKey)
        NotificationCenter.default.post(name: .progressSkinChanged, object: self)
        return true
    }
    func reload() {
        skins = [.classic]; issues = []
        for (directory, builtin) in [(builtinDirectory, true), (Optional(customDirectory), false)] {
            guard let directory, FileManager.default.fileExists(atPath: directory.path) else { continue }
            do {
                let files = try FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: [.fileSizeKey, .isRegularFileKey], options: [.skipsHiddenFiles])
                    .filter { $0.pathExtension.lowercased() == "json" }.sorted { $0.lastPathComponent < $1.lastPathComponent }
                if files.count > 64 { issues.append("每个目录最多加载 64 款皮肤") }
                for file in files.prefix(64) {
                    do {
                        let info = try file.resourceValues(forKeys: [.fileSizeKey, .isRegularFileKey])
                        guard info.isRegularFile == true, (info.fileSize ?? Int.max) <= 16_384 else { throw SkinError.invalid("不是有效的小型 JSON 文件") }
                        let skin = try ProgressSkinDefinition.decode(Data(contentsOf: file))
                        if let index = skins.firstIndex(where: { $0.id == skin.id }) {
                            guard builtin && skin.id == "classic" else { throw SkinError.invalid("id 已被占用，请使用新的 id") }
                            skins[index] = skin
                        } else { skins.append(skin) }
                    } catch { issues.append("\(file.lastPathComponent)：\(error.localizedDescription)") }
                }
            } catch { issues.append("无法读取皮肤目录：\(directory.lastPathComponent)") }
        }
        NotificationCenter.default.post(name: .progressSkinChanged, object: self)
    }
}

// Custom renderers receive presentation state only, never task titles or messages.
struct ProgressSkinState: Equatable {
    let fraction: CGFloat
    let active: Bool
    let indeterminate: Bool
    let reducedMotion: Bool
    let dark: Bool
    var advancing: Bool = true
}

// Repeated snapshots are not progress. The short grace period bridges ordinary
// update intervals without making the character run indefinitely in place.
struct ProgressMotion {
    static let grace: CFTimeInterval = 3
    private(set) var changedAt: CFTimeInterval?
    private var value: Double?
    mutating func record(_ next: Double, at time: CFTimeInterval) {
        if value != next { value = next; changedAt = time }
    }
    func isAdvancing(at time: CFTimeInterval) -> Bool {
        changedAt.map { time < $0 + Self.grace } ?? false
    }
}

protocol ProgressSkinRendering: AnyObject {
    var layer: CALayer { get }
    // Actual colored clipping width, used to verify that art never invents progress.
    var filledExtent: CGFloat { get }
    func render(in bounds: CGRect, state: ProgressSkinState)
    func stopAnimations()
}

enum ProgressSkinRenderers {
    // Extension point: add a factory here and use its key as the JSON renderer value.
    static let factories: [String: (ProgressSkinDefinition) -> ProgressSkinRendering] = {
        var entries: [String: (ProgressSkinDefinition) -> ProgressSkinRendering] = [
        "classic": { ClassicProgressSkin($0) }, "pacman": { PacmanProgressSkin($0) },
        "dj": { DJProgressSkin($0) }, "flow": { FlowProgressSkin($0) },
        "dna": { DNAProgressSkin($0) }, "ecg": { ECGProgressSkin($0) }
        ]
        #if !APPSTORE
        entries["milkfrog"] = { makeMilkFrog($0, frames: MilkFrogFrames.shared) }
        #endif
        return entries
    }()
    #if !APPSTORE
    static func makeMilkFrog(_ definition: ProgressSkinDefinition, frames: MilkFrogFrames?) -> ProgressSkinRendering {
        guard let frames else { return ClassicProgressSkin(.classic) }
        return MilkFrogSpriteSkin(definition, frames: frames)
    }
    #endif
    static func make(_ skin: ProgressSkinDefinition) -> ProgressSkinRendering { (factories[skin.renderer] ?? factories["classic"]!)(skin) }
    static func hasAnimations(_ layer: CALayer) -> Bool {
        !(layer.animationKeys() ?? []).isEmpty || (layer.sublayers ?? []).contains(where: hasAnimations)
    }
    static func stop(_ layer: CALayer) { layer.removeAllAnimations(); for child in layer.sublayers ?? [] { stop(child) } }
}
