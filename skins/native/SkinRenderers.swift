import AppKit
import QuartzCore

// Decoration stays inside each skin's lane. Animation is Core Animation,
// not a second display timer; the app owns interpolation and the completion clock.
class LayerProgressSkin: ProgressSkinRendering {
    let definition: ProgressSkinDefinition
    let palette: [NSColor]
    let lightTrack: CGColor
    let darkTrack: CGColor
    let layer = CALayer()
    let track = CALayer()
    let ink = CALayer()
    var filledExtent: CGFloat { ink.bounds.width }
    var progressHeadX: CGFloat { track.frame.minX + filledExtent }
    init(_ definition: ProgressSkinDefinition) {
        self.definition = definition
        palette = definition.palette
        lightTrack = ProgressSkinDefinition.color(definition.trackLight)!.cgColor
        darkTrack = ProgressSkinDefinition.color(definition.trackDark)!.cgColor
        layer.masksToBounds = true
        layer.addSublayer(track); layer.addSublayer(ink)
        ink.masksToBounds = true
    }
    func render(in bounds: CGRect, state: ProgressSkinState) { }
    func stopAnimations() { ProgressSkinRenderers.stop(layer) }
    func prepare(_ bounds: CGRect, _ state: ProgressSkinState, height: CGFloat, horizontalInset: CGFloat = 0) -> CGRect {
        layer.frame = bounds
        let inset = min(max(0, horizontalInset), bounds.width / 2)
        let lane = CGRect(x: inset, y: (bounds.height - height) / 2, width: max(0, bounds.width - 2 * inset), height: height)
        track.frame = lane; track.cornerRadius = height / 2
        track.backgroundColor = state.dark ? darkTrack : lightTrack
        ink.frame = CGRect(x: lane.minX, y: lane.minY, width: lane.width * min(1, max(0, state.fraction)), height: height)
        ink.cornerRadius = height / 2
        return lane
    }
    func loop(_ target: CALayer, key: String, path: String, from: Any, to: Any, duration: Double, autoreverses: Bool = false) {
        guard target.animation(forKey: key) == nil else { return }
        let animation = CABasicAnimation(keyPath: path)
        animation.fromValue = from; animation.toValue = to
        animation.duration = duration / definition.speed
        animation.autoreverses = autoreverses
        animation.repeatCount = .infinity
        target.add(animation, forKey: key)
    }
    func tint(at value: CGFloat) -> NSColor {
        let colors = palette
        let index = min(CGFloat(colors.count - 1), max(0, value) * CGFloat(colors.count - 1))
        let lower = Int(index)
        return colors[lower].blended(withFraction: index - CGFloat(lower), of: colors[min(lower + 1, colors.count - 1)]) ?? colors[lower]
    }
}

final class ClassicProgressSkin: LayerProgressSkin {
    private let sheen = CAGradientLayer()
    private var sweepDistance: CGFloat = -1
    override init(_ definition: ProgressSkinDefinition) {
        super.init(definition)
        sheen.colors = [NSColor.clear.cgColor, NSColor.white.withAlphaComponent(0.45).cgColor, NSColor.clear.cgColor]
        sheen.startPoint = CGPoint(x: 0, y: 0.5); sheen.endPoint = CGPoint(x: 1, y: 0.5)
        ink.addSublayer(sheen)
    }
    override func render(in bounds: CGRect, state: ProgressSkinState) {
        _ = prepare(bounds, state, height: min(6, bounds.height))
        ink.backgroundColor = palette[0].cgColor
        let parent = state.indeterminate ? track : ink
        if sheen.superlayer !== parent { sheen.removeFromSuperlayer(); parent.addSublayer(sheen) }
        sheen.frame = CGRect(x: -60, y: 0, width: 60, height: ink.bounds.height)
        if state.active && !state.reducedMotion {
            let distance = max(400, bounds.width + 60)
            if sweepDistance != distance { sheen.removeAnimation(forKey: "activity"); sweepDistance = distance }
            loop(sheen, key: "activity", path: "transform.translation.x", from: 0, to: distance, duration: 2.4)
        } else { stopAnimations() }
    }
}

final class PacmanProgressSkin: LayerProgressSkin {
    let dots = CAShapeLayer()
    let dotClip = CALayer()
    let character = CAShapeLayer()
    let completionHalo = CAGradientLayer()
    private let eye = CAShapeLayer()
    private var mouthRadius: CGFloat = -1
    private var dotGeometry = CGSize.zero
    override init(_ definition: ProgressSkinDefinition) {
        super.init(definition)
        dotClip.masksToBounds = true
        layer.addSublayer(dotClip); dotClip.addSublayer(dots)
        completionHalo.type = .radial
        completionHalo.startPoint = CGPoint(x: 0.5, y: 0.5)
        completionHalo.endPoint = CGPoint(x: 1, y: 1)
        let yellow = NSColor(srgbRed: 1, green: 0.79, blue: 0.15, alpha: 1)
        completionHalo.colors = [yellow.withAlphaComponent(0.7).cgColor, yellow.withAlphaComponent(0.35).cgColor, yellow.withAlphaComponent(0).cgColor]
        completionHalo.locations = [0, 0.48, 1]
        completionHalo.opacity = 0
        layer.addSublayer(completionHalo)
        layer.addSublayer(character); character.addSublayer(eye)
    }
    private func mouth(radius: CGFloat, opening: CGFloat) -> CGPath {
        let path = CGMutablePath(), center = CGPoint(x: radius, y: radius)
        path.move(to: center)
        // Fixed curve topology lets Core Animation interpolate the mouth smoothly.
        // addArc may emit a different number of curves for wide and narrow mouths.
        let step = (2 * .pi - 2 * opening) / 4
        func point(_ angle: CGFloat) -> CGPoint { CGPoint(x: radius + radius * cos(angle), y: radius + radius * sin(angle)) }
        path.addLine(to: point(opening))
        for index in 0..<4 {
            let a = opening + CGFloat(index) * step, b = a + step
            let start = point(a), end = point(b), k = 4 / CGFloat(3) * tan(step / 4) * radius
            path.addCurve(to: end, control1: CGPoint(x: start.x - k * sin(a), y: start.y + k * cos(a)),
                          control2: CGPoint(x: end.x + k * sin(b), y: end.y - k * cos(b)))
        }
        path.closeSubpath(); return path
    }
    override func render(in bounds: CGRect, state: ProgressSkinState) {
        let r = min(7, bounds.height / 2, bounds.width / 2)
        let haloRadius = min(12, bounds.height / 2, bounds.width / 2)
        let lane = prepare(bounds, state, height: min(3, bounds.height), horizontalInset: haloRadius)
        track.isHidden = true
        ink.backgroundColor = (palette.count > 2 ? palette[2] : palette[0].blended(withFraction: 0.35, of: .gray)!).cgColor
        let center = progressHeadX
        completionHalo.frame = CGRect(x: center - haloRadius, y: bounds.midY - haloRadius, width: haloRadius * 2, height: haloRadius * 2)
        completionHalo.isHidden = state.fraction < 1
        let spacing = max(4, definition.spacing)
        // Keep the pattern anchored to the lane, not to the moving progress head.
        // Extra dots beyond the right edge make the one-spacing loop seamless.
        if dotGeometry != bounds.size || mouthRadius != r {
            let path = CGMutablePath()
            for x in stride(from: lane.minX, through: lane.maxX + 2 * spacing, by: spacing) {
                path.addEllipse(in: CGRect(x: x - 1.2, y: bounds.midY - 1.2, width: 2.4, height: 2.4))
            }
            dots.path = path
            dotGeometry = bounds.size
        }
        dotClip.frame = CGRect(x: center, y: 0, width: max(0, lane.maxX - center), height: bounds.height)
        dots.frame = CGRect(x: -center, y: 0, width: bounds.width + 2 * spacing, height: bounds.height)
        dots.fillColor = palette[1].cgColor
        character.frame = CGRect(x: center - r, y: bounds.midY - r, width: 2 * r, height: 2 * r)
        character.fillColor = palette[0].cgColor
        character.path = mouth(radius: r, opening: state.fraction >= 1 ? 0.02 : .pi / 5)
        if mouthRadius != r {
            character.removeAnimation(forKey: "chomp")
            mouthRadius = r
        }
        eye.path = CGPath(ellipseIn: CGRect(x: r, y: r * 1.4, width: 1.4, height: 1.4), transform: nil)
        eye.fillColor = NSColor(srgbRed: 0.20, green: 0.13, blue: 0.06, alpha: 1).cgColor
        if state.active && !state.reducedMotion && state.fraction < 1 && r > 0 && lane.width > 0 {
            completionHalo.removeAllAnimations()
            loop(character, key: "chomp", path: "path", from: mouth(radius: r, opening: .pi / 18), to: mouth(radius: r, opening: .pi / 4), duration: 0.28, autoreverses: true)
            loop(dots, key: "march", path: "transform.translation.x", from: 0, to: -spacing, duration: 0.55)
        } else if state.active && !state.reducedMotion && state.fraction >= 1 && lane.width > 0 {
            character.removeAllAnimations(); dots.removeAllAnimations()
            if completionHalo.animation(forKey: "completion-pulse") == nil {
                let scale = CAKeyframeAnimation(keyPath: "transform.scale")
                scale.values = [0.55, 1, 1]; scale.keyTimes = [0, 0.7, 1]
                let fade = CAKeyframeAnimation(keyPath: "opacity")
                fade.values = [0, 0.65, 0, 0]; fade.keyTimes = [0, 0.22, 0.72, 1]
                let pulse = CAAnimationGroup()
                scale.duration = 1; fade.duration = 1
                pulse.animations = [scale, fade]; pulse.duration = 1; pulse.repeatCount = .infinity
                completionHalo.add(pulse, forKey: "completion-pulse")
            }
        } else { stopAnimations() }
    }
}

final class DJProgressSkin: LayerProgressSkin {
    private(set) var bars: [CALayer] = []
    var outlinesIdleBars = false
    override func render(in bounds: CGRect, state: ProgressSkinState) {
        _ = prepare(bounds, state, height: min(14, bounds.height))
        track.backgroundColor = NSColor.clear.cgColor
        ink.cornerRadius = 0
        let count = min(192, max(1, Int(bounds.width / definition.spacing)))
        if count != bars.count {
            for bar in bars { bar.removeFromSuperlayer() }
            bars = (0..<count).map { _ in CALayer() }
            for bar in bars { track.addSublayer(bar) }
        }
        let step = bounds.width / CGFloat(count), height = ink.bounds.height
        let thickness = min(1.5, step * 0.4)
        for i in 0..<count {
            let bar = bars[i]
            let x = CGFloat(i) * step + (step - thickness) / 2
            let filled = x + thickness <= filledExtent
            let columnHeight = filled ? height : height * 0.5
            let frame = CGRect(x: x, y: (height - columnHeight) / 2, width: thickness, height: columnHeight)
            bar.frame = frame
            bar.cornerRadius = thickness / 2
            bar.borderWidth = outlinesIdleBars && !filled ? 0.35 : 0
            bar.borderColor = NSColor.black.withAlphaComponent(0.20).cgColor
            // A single column changes state once the progress front passes it.
            // No white backing or fill mask remains behind the animated column.
            bar.backgroundColor = filled
                ? tint(at: CGFloat(i) / CGFloat(max(1, count - 1))).cgColor
                : (state.dark ? darkTrack : lightTrack)
            if state.active && !state.reducedMotion && filled {
                loop(bar, key: "beat", path: "transform.scale.y", from: 6.5 / 14.0, to: 1, duration: 0.45 + Double(i % 5) * 0.12, autoreverses: true)
                let color = tint(at: min(1, CGFloat(i) / CGFloat(max(1, count - 1)) + 0.12))
                loop(bar, key: "color", path: "backgroundColor", from: bar.backgroundColor!, to: color.cgColor, duration: 1.6, autoreverses: true)
            } else { bar.removeAllAnimations() }
        }
        if !state.active || state.reducedMotion { stopAnimations() }
    }
}

final class FlowProgressSkin: LayerProgressSkin {
    private let gradient = CAGradientLayer()
    private let ribbon = CAGradientLayer()
    private let constellation = CALayer()
    private let halo = CAShapeLayer()
    private let orbit = CALayer()
    private let satellites = [CALayer(), CALayer()]
    private var sweepDistance: CGFloat = -1
    private var orbitBounds = CGRect.zero
    private var stars: [CALayer] = []
    private(set) var energy: CGFloat = 0
    private(set) var frontColor: NSColor = .clear
    override init(_ definition: ProgressSkinDefinition) {
        super.init(definition)
        gradient.startPoint = CGPoint(x: 0, y: 0.5); gradient.endPoint = CGPoint(x: 1, y: 0.5)
        ribbon.startPoint = CGPoint(x: 0, y: 0.5); ribbon.endPoint = CGPoint(x: 1, y: 0.5)
        ink.addSublayer(gradient); ink.addSublayer(ribbon); ink.addSublayer(constellation)
        layer.addSublayer(halo); layer.addSublayer(orbit)
        halo.fillColor = nil; halo.lineWidth = 0.65
        halo.shadowOffset = .zero; halo.shadowRadius = 2
        for dot in satellites {
            dot.bounds = CGRect(x: 0, y: 0, width: 1.8, height: 1.8); dot.cornerRadius = 0.9
            dot.backgroundColor = NSColor.white.cgColor
            dot.shadowColor = NSColor.white.cgColor; dot.shadowRadius = 1.5; dot.shadowOpacity = 0.85
            orbit.addSublayer(dot)
        }
        stars = (0..<14).map { _ in CALayer() }
        for star in stars { constellation.addSublayer(star) }
    }
    override func render(in bounds: CGRect, state: ProgressSkinState) {
        let lane = prepare(bounds, state, height: min(10, bounds.height))
        energy = min(1, max(0, state.fraction))
        // Sample the palette by completion, not by absolute track x. Even a short
        // fill has a visible gradient; every stage gains a distinct leading color.
        frontColor = tint(at: energy)
        gradient.frame = ink.bounds
        gradient.colors = [tint(at: max(0, energy - 0.48)).cgColor,
                           tint(at: max(0, energy - 0.24)).cgColor, frontColor.cgColor]
        gradient.locations = [0, 0.52, 1]
        let ribbonWidth = max(36, bounds.width * 0.32)
        ribbon.frame = CGRect(x: -ribbonWidth, y: 0, width: ribbonWidth, height: ink.bounds.height)
        ribbon.colors = [NSColor.clear.cgColor, NSColor.white.withAlphaComponent(0.10 + energy * 0.48).cgColor, NSColor.clear.cgColor]
        constellation.frame = ink.bounds; constellation.opacity = Float(energy * energy)
        for (i, star) in stars.enumerated() {
            let x = bounds.width * CGFloat((i * 37 + 11) % 101) / 101
            let y = ink.bounds.height * CGFloat((i * 17 + 23) % 73 + 12) / 100
            let size: CGFloat = i % 3 == 0 ? 1.8 : 1.1
            star.frame = CGRect(x: x, y: y, width: size, height: size)
            star.cornerRadius = size / 2
            star.backgroundColor = NSColor.white.cgColor
            star.opacity = 0.72
            if state.active && !state.reducedMotion && energy > 0 && x < filledExtent {
                loop(star, key: "sparkle", path: "opacity", from: 0.12, to: 0.85, duration: 0.65 + Double(i % 4) * 0.2, autoreverses: true)
            } else { star.removeAllAnimations() }
        }
        halo.path = CGPath(roundedRect: CGRect(x: 0.6, y: lane.minY + 0.4, width: max(0, filledExtent - 1.2), height: max(0, lane.height - 0.8)), cornerWidth: 5, cornerHeight: 5, transform: nil)
        halo.strokeColor = frontColor.blended(withFraction: 0.5, of: .white)!.cgColor
        halo.shadowColor = frontColor.cgColor
        halo.shadowOpacity = Float(energy * 0.8); halo.opacity = Float(energy * 0.85)
        halo.isHidden = filledExtent < 2
        orbit.opacity = Float(max(0, (energy - 0.20) / 0.80))
        orbit.isHidden = filledExtent < 12
        let ring = CGRect(x: 1.2, y: lane.minY + 0.9, width: max(0, filledExtent - 2.4), height: max(0, lane.height - 1.8))
        if ring != orbitBounds {
            for dot in satellites { dot.removeAnimation(forKey: "orbit") }
            orbitBounds = ring
        }
        for (i, dot) in satellites.enumerated() {
            dot.position = CGPoint(x: i == 0 ? ring.maxX - 3 : ring.minX + 3, y: i == 0 ? ring.maxY : ring.minY)
            if state.active && !state.reducedMotion && energy > 0 && !orbit.isHidden && dot.animation(forKey: "orbit") == nil {
                let animation = CAKeyframeAnimation(keyPath: "position")
                animation.path = CGPath(roundedRect: ring, cornerWidth: 4, cornerHeight: 4, transform: nil)
                animation.calculationMode = .paced; animation.duration = 2.2 / definition.speed
                animation.timeOffset = Double(i) * animation.duration / 2
                animation.repeatCount = .infinity; dot.add(animation, forKey: "orbit")
            }
        }
        if state.active && !state.reducedMotion && energy > 0 {
            // Position uses the current lane's width, so resize also adapts the sweep.
            let distance = bounds.width + 2 * ribbonWidth
            if sweepDistance != distance { ribbon.removeAnimation(forKey: "flow"); sweepDistance = distance }
            loop(ribbon, key: "flow", path: "transform.translation.x", from: 0, to: distance, duration: 2.4)
        } else { stopAnimations() }
    }
}
