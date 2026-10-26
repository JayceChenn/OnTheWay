import AppKit
import QuartzCore

// Immutable cycle + compositor translation. Neither elapsed time nor progress
// creates more geometry. All visible rows share at most three cached heights.
final class ECGProgressSkin: LayerProgressSkin {
    let completed = CALayer()
    let repeats = CAReplicatorLayer()
    private let tile = CALayer()
    private let wave = CAShapeLayer()
    private let glow = CAShapeLayer()
    private let baseline = CAShapeLayer()
    private let period: CGFloat = 87
    private static var cache: [CGFloat: CGPath] = [:]
    private static var cacheOrder: [CGFloat] = []
    static var cachedHeightCount: Int { cache.count }
    private(set) static var geometryBuilds = 0
    private var cachedHeight: CGFloat = -1
    static let knots: [[CGPoint]] = [
        [CGPoint(x:-1,y:0), CGPoint(x:-0.45,y:-0.23), CGPoint(x:0,y:1), CGPoint(x:0.22,y:-0.45), CGPoint(x:0.5,y:0.15), CGPoint(x:1,y:0)],
        [CGPoint(x:-1,y:0), CGPoint(x:-0.6,y:0.16), CGPoint(x:-0.24,y:0.88), CGPoint(x:0,y:0.22), CGPoint(x:0.28,y:0.75), CGPoint(x:0.55,y:-0.3), CGPoint(x:1,y:0)],
        [CGPoint(x:-1,y:0), CGPoint(x:-0.55,y:0.2), CGPoint(x:-0.15,y:0.7), CGPoint(x:0.3,y:0.62), CGPoint(x:0.65,y:-0.22), CGPoint(x:1,y:0)],
        [CGPoint(x:-1,y:0), CGPoint(x:-0.5,y:0.28), CGPoint(x:-0.1,y:-0.88), CGPoint(x:0.18,y:0.5), CGPoint(x:0.5,y:-0.16), CGPoint(x:1,y:0)],
        [CGPoint(x:-1,y:0), CGPoint(x:-0.5,y:0.35), CGPoint(x:-0.15,y:0.48), CGPoint(x:0.4,y:0.24), CGPoint(x:1,y:0)],
        [CGPoint(x:-1,y:0), CGPoint(x:-0.6,y:-0.18), CGPoint(x:-0.2,y:0.95), CGPoint(x:0.02,y:-0.48), CGPoint(x:0.35,y:0.45), CGPoint(x:0.65,y:-0.12), CGPoint(x:1,y:0)]
    ]
    static func path(height: CGFloat) -> CGPath {
        if let cached = cache[height] { return cached }
        let centers: [CGFloat] = [13,35,55,78,123,151]
        let widths: [CGFloat] = [7,8,9,8,10,9]
        let amplitudes: [CGFloat] = [1.10,0.64,0.30,1.02,0.12,0.78]
        let result = CGMutablePath()
        result.move(to: CGPoint(x: 0, y: height / 2))
        // Smoothstep interpolation is exactly representable by cubic Beziers.
        // Sign matches the preview after AppKit's upward-y coordinate conversion.
        for index in centers.indices {
            let points = knots[index].map { CGPoint(x: (centers[index] + $0.x * widths[index]) / 2,
                                                   y: height / 2 + $0.y * amplitudes[index] * height * 0.43) }
            result.addLine(to: points[0])
            for j in 1..<points.count {
                let a = points[j-1], b = points[j], dx = (b.x-a.x)/3
                result.addCurve(to: b, control1: CGPoint(x: a.x+dx, y:a.y), control2: CGPoint(x:b.x-dx,y:b.y))
            }
        }
        result.addLine(to: CGPoint(x: 87, y: height / 2))
        let immutable = result.copy()!
        if cacheOrder.count >= 3 { cache.removeValue(forKey: cacheOrder.removeFirst()) }
        cache[height] = immutable; cacheOrder.append(height); geometryBuilds += 1
        return immutable
    }
    override init(_ definition: ProgressSkinDefinition) {
        super.init(definition)
        completed.masksToBounds = true
        layer.addSublayer(baseline); layer.addSublayer(completed)
        completed.addSublayer(repeats); repeats.addSublayer(tile)
        for stroke in [glow, wave] {
            stroke.fillColor = nil; stroke.lineCap = .round; stroke.lineJoin = .round
            tile.addSublayer(stroke)
        }
        wave.lineWidth = 1.35; glow.lineWidth = 3.6
        baseline.fillColor = nil; baseline.lineWidth = 1
    }
    override func render(in bounds: CGRect, state: ProgressSkinState) {
        _ = prepare(bounds, state, height: bounds.height)
        track.isHidden = true; ink.isHidden = true
        let end = progressHeadX
        let line = CGMutablePath(); line.move(to: CGPoint(x:end,y:bounds.midY)); line.addLine(to: CGPoint(x:bounds.width,y:bounds.midY))
        baseline.path = line; baseline.strokeColor = state.dark ? darkTrack : lightTrack
        completed.frame = CGRect(x:0,y:0,width:end,height:bounds.height)
        repeats.frame = bounds; repeats.instanceCount = max(1,Int(ceil(bounds.width/period))+2)
        repeats.instanceTransform = CATransform3DMakeTranslation(period,0,0)
        tile.frame = CGRect(x:0,y:0,width:period,height:bounds.height)
        if cachedHeight != bounds.height {
            cachedHeight = bounds.height
            let path = Self.path(height: bounds.height); wave.path = path; glow.path = path
        }
        wave.strokeColor = palette[0].cgColor; glow.strokeColor = palette[0].withAlphaComponent(0.12).cgColor
        if state.active && !state.reducedMotion && bounds.width > 0 && bounds.height > 0 {
            if repeats.animation(forKey: "pulse-left") == nil {
                let motion = CABasicAnimation(keyPath: "transform.translation.x")
                motion.fromValue = 0; motion.toValue = -period
                motion.duration = Double(period) / 13 / definition.speed
                motion.timingFunction = CAMediaTimingFunction(name: .linear)
                motion.repeatCount = .infinity
                repeats.add(motion, forKey: "pulse-left")
            }
        } else { stopAnimations() }
    }
}
