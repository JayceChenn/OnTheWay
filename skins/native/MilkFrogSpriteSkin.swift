import AppKit
import ImageIO
import QuartzCore

// Immutable decoded frames are shared by every task and Agent window. No 3D
// engine, model service, video decoder or display timer runs in the application.
final class MilkFrogFrames {
    static let count = 24
    static let duration = 0.8
    let idle: CGImage
    let running: [CGImage]

    static let shared: MilkFrogFrames? = {
        if let resources = Bundle.main.resourceURL,
           let frames = try? MilkFrogFrames(directory: resources.appendingPathComponent("SkinAssets/milkfrog")) {
            return frames
        }
        #if UI_TEST
        let root = URL(fileURLWithPath: FileManager.default.currentDirectoryPath).appendingPathComponent("skins/assets/milkfrog")
        return try? MilkFrogFrames(directory: root)
        #else
        return nil
        #endif
    }()

    init(directory: URL) throws {
        func load(_ name: String) throws -> CGImage {
            let url = directory.appendingPathComponent(name)
            guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
                  let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
                  properties[kCGImagePropertyPixelWidth] as? Int == 256,
                  properties[kCGImagePropertyPixelHeight] as? Int == 256,
                  let image = CGImageSourceCreateImageAtIndex(source, 0,
                    [kCGImageSourceShouldCacheImmediately: true] as CFDictionary) else {
                throw SkinError.invalid("奶蛙动画帧缺失或尺寸不符：\(name)")
            }
            return image
        }
        idle = try load("idle.png")
        running = try (0..<Self.count).map { try load(String(format: "run-%02d.png", $0)) }
    }
}

final class MilkFrogSpriteSkin: LayerProgressSkin {
    let runner = CALayer()
    let frames: MilkFrogFrames
    private(set) var isResting = true
    private let shadow = CALayer()

    init(_ definition: ProgressSkinDefinition, frames: MilkFrogFrames) {
        self.frames = frames
        super.init(definition)
        layer.addSublayer(shadow)
        layer.addSublayer(runner)
        runner.contentsGravity = .resizeAspect
        runner.minificationFilter = .trilinear
        runner.magnificationFilter = .linear
        runner.contents = frames.idle
        shadow.cornerRadius = 1
    }

    override func render(in bounds: CGRect, state: ProgressSkinState) {
        let size = max(0, min(bounds.height, bounds.width))
        let lane = prepare(bounds, state, height: min(3, bounds.height), horizontalInset: size / 2)
        let height = min(3, bounds.height)
        track.frame = CGRect(x: lane.minX, y: 1, width: lane.width, height: height)
        ink.frame = CGRect(x: lane.minX, y: 1, width: filledExtent, height: height)
        ink.backgroundColor = palette[0].cgColor
        let center = progressHeadX
        runner.frame = CGRect(x: center - size / 2, y: bounds.midY - size / 2, width: size, height: size)
        shadow.frame = CGRect(x: center - size * 0.23, y: 1, width: size * 0.46, height: 1.5)
        shadow.backgroundColor = NSColor.black.withAlphaComponent(state.dark ? 0.3 : 0.12).cgColor
        let moving = state.active && state.advancing && !state.reducedMotion && state.fraction < 1
        isResting = !moving
        if moving {
            runner.contents = frames.running[0]
            if runner.animation(forKey: "runFrames") == nil {
                let animation = CAKeyframeAnimation(keyPath: "contents")
                animation.keyTimes = (0..<MilkFrogFrames.count).map { NSNumber(value: Double($0) / Double(MilkFrogFrames.count)) } + [1]
                animation.values = frames.running + [frames.running[0]]
                animation.calculationMode = .discrete
                animation.duration = MilkFrogFrames.duration / definition.speed
                animation.repeatCount = .infinity
                runner.add(animation, forKey: "runFrames")
            }
        } else {
            stopAnimations()
        }
    }

    override func stopAnimations() {
        super.stopAnimations()
        isResting = true
        runner.contents = frames.idle
    }
}
