import AppKit
import QuartzCore

// One 32-point tile is replicated across the track. Its bounded path frames are
// built only when height changes, never for each progress update or screen frame.
final class DNAProgressSkin: LayerProgressSkin {
    let completed = CALayer()
    let repeats = CAReplicatorLayer()
    let placeholder = CAShapeLayer()
    private let tile = CALayer()
    private let strokes = (0..<5).map { _ in CAShapeLayer() }
    private var frames: [[CGPath]] = []
    // Shared by all task rows. Height is the only geometry input; palette, width
    // and progress are applied by layers. At most three heights stay resident.
    private static var geometryCache: [CGFloat: [[CGPath]]] = [:]
    private static var cacheOrder: [CGFloat] = []
    static var cachedHeightCount: Int { geometryCache.count }
    private(set) static var totalGeometryBuilds = 0
    private var cachedHeight: CGFloat = -1
    private(set) var geometryBuilds = 0
    private let pitch: CGFloat = 32
    override init(_ definition: ProgressSkinDefinition) {
        super.init(definition)
        completed.masksToBounds = true
        layer.addSublayer(placeholder); layer.addSublayer(completed)
        completed.addSublayer(repeats); repeats.addSublayer(tile)
        for stroke in strokes {
            stroke.fillColor = nil; stroke.lineCap = .round; stroke.lineJoin = .round
            tile.addSublayer(stroke)
        }
        placeholder.fillColor = nil; placeholder.lineWidth = 0.9
        placeholder.lineDashPattern = [1, 4]; placeholder.lineCap = .round
    }
    private func paths(height: CGFloat, phase: CGFloat) -> [CGPath] {
        let result = (0..<5).map { _ in CGMutablePath() }
        func helix(_ x: CGFloat, _ strand: Int) -> CGFloat {
            height / 2 + sin(x / pitch * 2 * .pi - phase) * height * 0.28 * (strand == 0 ? 1 : -1)
        }
        for index in 0..<7 {
            let x = CGFloat(index) * pitch / 7
            let depth = cos(x / pitch * 2 * .pi - phase), tilt = depth * height * 0.11
            let ax = x - tilt, bx = x + tilt, a = helix(ax, 0), b = helix(bx, 1)
            result[0].move(to: CGPoint(x: ax, y: a))
            result[0].addQuadCurve(to: CGPoint(x: bx, y: b), control: CGPoint(x: x + depth * 1.4, y: (a + b) / 2 + depth * 2))
        }
        for strand in 0..<2 {
            for index in 0..<64 {
                let x = CGFloat(index) * pitch / 64, nx = CGFloat(index + 1) * pitch / 64
                let near = cos((x + nx) / 2 / pitch * 2 * .pi - phase) * (strand == 0 ? 1 : -1) >= 0
                let path = result[(near ? 3 : 1) + strand]
                path.move(to: CGPoint(x: x, y: helix(x, strand)))
                path.addLine(to: CGPoint(x: nx, y: helix(nx, strand)))
            }
        }
        return result.map { $0.copy()! }
    }
    override func render(in bounds: CGRect, state: ProgressSkinState) {
        let lane = prepare(bounds, state, height: bounds.height)
        track.isHidden = true; ink.isHidden = true
        let end = progressHeadX
        let dash = CGMutablePath(); dash.move(to: CGPoint(x: end, y: bounds.midY)); dash.addLine(to: CGPoint(x: lane.maxX, y: bounds.midY))
        placeholder.path = dash; placeholder.strokeColor = state.dark ? darkTrack : lightTrack
        completed.frame = CGRect(x: 0, y: 0, width: end, height: bounds.height)
        repeats.frame = bounds; tile.frame = CGRect(x: 0, y: 0, width: pitch, height: bounds.height)
        repeats.instanceCount = max(1, Int(ceil(bounds.width / pitch)) + 1)
        repeats.instanceTransform = CATransform3DMakeTranslation(pitch, 0, 0)
        if cachedHeight != bounds.height {
            stopAnimations(); cachedHeight = bounds.height; geometryBuilds += 1
            if let cached = Self.geometryCache[bounds.height] { frames = cached }
            else {
                frames = (0..<90).map { paths(height: bounds.height, phase: CGFloat($0) / 90 * 2 * .pi) }
                if Self.cacheOrder.count >= 3 { Self.geometryCache.removeValue(forKey: Self.cacheOrder.removeFirst()) }
                Self.geometryCache[bounds.height] = frames; Self.cacheOrder.append(bounds.height)
                Self.totalGeometryBuilds += 1
            }
        }
        let colors = [palette[0].blended(withFraction: 0.5, of: palette[1])!.withAlphaComponent(0.55),
                      palette[0].withAlphaComponent(0.5), palette[1].withAlphaComponent(0.5), palette[0], palette[1]]
        for (index, stroke) in strokes.enumerated() {
            stroke.strokeColor = colors[index].cgColor
            stroke.lineWidth = index == 0 ? 1.3 : index < 3 ? 1.8 : 2.5
            stroke.path = frames[0][index]
            if state.active && !state.reducedMotion && bounds.width > 0 && bounds.height > 0 {
                if stroke.animation(forKey: "helix") == nil {
                    let animation = CAKeyframeAnimation(keyPath: "path")
                    animation.values = frames.map { $0[index] }
                    animation.calculationMode = .discrete
                    animation.duration = (2 * Double.pi / 2.2) / definition.speed
                    animation.repeatCount = .infinity
                    stroke.add(animation, forKey: "helix")
                }
            } else { stroke.removeAllAnimations() }
        }
    }
}
