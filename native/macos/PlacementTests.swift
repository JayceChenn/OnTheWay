import Foundation
import CoreGraphics

@main struct PlacementTests {
    static func main() {
        let screen = CGRect(x: 0, y: 0, width: 1200, height: 800)
        let size = CGSize(width: 320, height: 112)
        let middle = CGRect(x: 200, y: 200, width: 600, height: 500)
        let bottom = WindowPlacement.resolve(target: middle, screens: [screen], size: size)!
        precondition(bottom.edge == .bottom && bottom.frame.maxY == middle.minY - 6)
        precondition(!bottom.frame.intersects(middle))
        let longSize = CGSize(width: 560, height: 112)
        let shorterBottom = WindowPlacement.resolve(target: middle, screens: [screen], size: longSize)!
        precondition(shorterBottom.edge == .bottom && shorterBottom.frame.width == 320)
        let pinnedBottom = WindowPlacement.pinned(target: middle, screens: [screen], size: longSize, compactHeight: 160, edge: .bottom, fraction: 0.5)!
        precondition(pinnedBottom.frame.width == 320 && !pinnedBottom.compact)
        let draggedBottom = WindowPlacement.dragPlacement(point: CGPoint(x: 400, y: 182), anchor: CGPoint(x: 24, y: 100), originalSize: longSize, target: middle, screens: [screen], compactHeight: 160, previous: .bottom)!
        precondition(draggedBottom.edge == .bottom && draggedBottom.frame.width == 320)
        let obstruction = CGRect(x: 0, y: 0, width: 850, height: 190)
        let avoided = WindowPlacement.resolve(target: middle, screens: [screen], size: size, obstacles: [obstruction])!
        precondition(avoided.edge == .right && !avoided.frame.intersects(obstruction))
        let low = CGRect(x: 100, y: 0, width: 600, height: 700)
        let right = WindowPlacement.resolve(target: low, screens: [screen], size: size)!
        precondition(right.edge == .right && right.frame.minX == low.maxX + 6)
        precondition(WindowPlacement.resolve(target: screen, screens: [screen], size: size) == nil)
        let narrowRight = CGRect(x: 0, y: 0, width: 1000, height: 700)
        precondition(WindowPlacement.resolve(target: narrowRight, screens: [screen], size: size) == nil)
        let compact = WindowPlacement.resolve(target: narrowRight, screens: [screen], size: size, compactHeight: 160, preferred: .right)!
        precondition(compact.edge == .right && compact.compact)
        precondition(compact.frame.width == 194 && compact.frame.height == 160)
        precondition(screen.contains(compact.frame) && !compact.frame.intersects(narrowRight))
        let roomBelow = CGRect(x: 0, y: 200, width: 1000, height: 500)
        let dragged = WindowPlacement.resolve(target: roomBelow, screens: [screen], size: size, compactHeight: 160, preferred: .right)!
        precondition(dragged.edge == .right && dragged.compact)
        let restored = WindowPlacement.resolve(target: middle, screens: [screen], size: size, compactHeight: 160, preferred: .right)!
        precondition(!restored.compact && restored.frame.width == 320)
        let tooNarrow = CGRect(x: 0, y: 0, width: 1120, height: 800)
        precondition(WindowPlacement.resolve(target: tooNarrow, screens: [screen], size: size, compactHeight: 160, preferred: .right) == nil)
        let second = CGRect(x: 1200, y: 0, width: 1200, height: 800)
        let adjacent = WindowPlacement.resolve(target: screen, screens: [screen, second], size: size)!
        precondition(adjacent.edge == .right && second.contains(adjacent.frame))
        for edge in DockEdge.allCases {
            if let position = WindowPlacement.resolve(target: middle, screens: [screen], size: size, preferred: edge, fraction: 0.8) {
                precondition(!position.frame.intersects(middle) && screen.contains(position.frame))
            }
        }
        let wide = WindowPlacement.resolve(target: middle, screens: [screen], size: CGSize(width: 500, height: 112), compactHeight: 160, preferred: .right)!
        precondition(wide.frame.width == 394 && !wide.compact)
        let measure: (String) -> CGFloat = { CGFloat($0.count * 10) }
        precondition(fittedTaskName("整理长期投资美股代码", width: 200, measure: measure) == "整理长期投资美股代码")
        precondition(fittedTaskName("一二三四五六七八九十", width: 90, measure: measure) == "一二三四五六...")
        precondition(fittedTaskName("👨‍👩‍👧‍👦一二三四五六", width: 60, measure: measure) == "👨‍👩‍👧‍👦一二...")
        precondition(fittedTaskName("一二三", width: 20, measure: measure) == "")
        precondition(minimumTaskNameWidth("设计任务工具", measure: measure) == 60)
        precondition(minimumTaskNameWidth("短名", measure: measure) == 20)
        precondition(fittedTaskName("设计任务工具测试", width: minimumTaskNameWidth("设计任务工具测试", measure: measure), measure: measure) == "设计任...")
        precondition(WindowPlacement.resolve(target: narrowRight, screens: [screen], size: size, compactHeight: 160, minimumWidth: 210) == nil)
        for status in ["running", "waiting", "paused"] { precondition(shouldDisplayTask(status)) }
        for status in ["stopped", "completed", "closed", "interrupted", "failed"] { precondition(!shouldDisplayTask(status)) }
        precondition(progressText(28) == "28%" && progressText(nil) == "—%")
        let dragScreen = CGRect(x: 0, y: 0, width: 1600, height: 1000)
        let dragTarget = CGRect(x: 300, y: 300, width: 600, height: 500)
        let anchor = CGPoint(x: 24, y: size.height - 12)
        var previous: DockEdge? = .bottom
        var last: CGRect?
        // Follow the bottom edge around the lower right corner, then upwards.
        let route = stride(from: 400, through: 930, by: 2).map { CGPoint(x: $0, y: 282) }
            + stride(from: 284, through: 650, by: 2).map { CGPoint(x: 930, y: $0) }
        for point in route {
            guard let placement = WindowPlacement.dragPlacement(point: point, anchor: anchor, originalSize: size, target: dragTarget, screens: [dragScreen], compactHeight: 160, previous: previous) else { preconditionFailure("Drag unexpectedly lost placement") }
            precondition(placement.edge == .bottom || placement.edge == .right)
            precondition(!dragTarget.intersects(placement.frame) && dragScreen.contains(placement.frame))
            if let last { precondition(hypot(placement.frame.minX - last.minX, placement.frame.minY - last.minY) <= 8, "Corner drag jumped") }
            last = placement.frame
            previous = placement.edge
        }
        precondition(previous == .right)
        let blocked = CGRect(x: 900, y: 0, width: 700, height: 1000)
        precondition(WindowPlacement.dragPlacement(point: CGPoint(x: 930, y: 600), anchor: anchor, originalSize: size, target: dragTarget, screens: [dragScreen], compactHeight: 160, previous: .right, obstacles: [blocked]) == nil)
        // A right side below the readable minimum is unavailable, without changing edge.
        let tightScreen = CGRect(x: 0, y: 0, width: 990, height: 1000)
        precondition(WindowPlacement.dragPlacement(point: CGPoint(x: 930, y: 600), anchor: anchor, originalSize: size, target: dragTarget, screens: [tightScreen], compactHeight: 160, previous: .bottom) == nil)
        let narrowScreen = CGRect(x: 0, y: 0, width: 1100, height: 1000)
        let narrowDrag = WindowPlacement.dragPlacement(point: CGPoint(x: 930, y: 600), anchor: anchor, originalSize: size, target: dragTarget, screens: [narrowScreen], compactHeight: 160, previous: .bottom)!
        precondition(narrowDrag.compact && narrowDrag.frame.width == 194 && narrowDrag.edge == .right)
        for edge in DockEdge.allCases {
            let target = CGRect(x: edge == .left ? 0 : 600, y: edge == .bottom ? 0 : 500, width: 600, height: 300)
            if edge == .left || edge == .right {
                precondition(WindowPlacement.pinned(target: target, screens: [screen], size: size, compactHeight: 160, edge: edge, fraction: 0.5) == nil)
                continue
            }
            let placement = WindowPlacement.pinned(target: target, screens: [screen], size: size, compactHeight: 160, edge: edge, fraction: 0.5)!
            precondition(placement.edge == edge && !placement.frame.intersects(target))
            precondition(!screen.contains(placement.frame), "Pinned edge must overflow instead of moving")
        }
        var previousWidth: CGFloat = 320
        for x in stride(from: 600, through: 1200, by: 20) {
            let target = CGRect(x: x, y: 200, width: 400, height: 400)
            guard let placement = WindowPlacement.pinned(target: target, screens: [screen], size: size, compactHeight: 160, edge: .right, fraction: 0.5, alongOffset: 50) else {
                precondition(screen.maxX - target.maxX - 6 < WindowPlacement.minimumCompactWidth)
                continue
            }
            precondition(placement.edge == .right && placement.frame.minX == target.maxX + 6)
            precondition(placement.frame.minY == target.minY + 50)
            precondition(placement.frame.width <= previousWidth && placement.frame.width >= WindowPlacement.minimumCompactWidth)
            previousWidth = placement.frame.width
        }
        // Exact one-point threshold on both sides; space below must not cause fallback.
        let minimum: CGFloat = 111
        for edge in [DockEdge.left, .right] {
            for available in [minimum - 1, minimum, minimum + 1, 250] {
                let x = edge == .right ? screen.maxX - 400 - 6 - available : screen.minX + 6 + available
                let target = CGRect(x: x, y: 200, width: 400, height: 400)
                let placed = WindowPlacement.resolve(target: target, screens: [screen], size: size, compactHeight: 160, preferred: edge, minimumWidth: minimum)
                if available < minimum { precondition(placed == nil) }
                else { precondition(placed?.edge == edge && placed?.frame.width == available && screen.contains(placed!.frame)) }
            }
        }
        let recovered = WindowPlacement.pinned(target: middle, screens: [screen], size: size, compactHeight: 160, edge: .right, fraction: 0.5)!
        precondition(recovered.frame.width == 320)
        let resizeTarget = CGRect(x: 450, y: 300, width: 300, height: 300)
        let resizeScreen = CGRect(x: 0, y: 0, width: 1400, height: 1000)
        precondition(ResizeEdges.hit(CGPoint(x: 2, y: 2), in: CGRect(x: 0, y: 0, width: 320, height: 100)) == [.left, .bottom])
        precondition(ResizeEdges.hit(CGPoint(x: 150, y: 50), in: CGRect(x: 0, y: 0, width: 320, height: 100)).isEmpty)
        for edge in DockEdge.allCases {
            let original = WindowPlacement.pinned(target: resizeTarget, screens: [resizeScreen], size: size, compactHeight: 160, edge: edge, fraction: 0.5)!
            for handle: ResizeEdges in [[.left], [.right], [.top], [.bottom], [.left, .bottom], [.right, .top]] {
                let delta = CGPoint(x: handle.contains(.left) ? 2000 : -2000, y: handle.contains(.bottom) ? 2000 : -2000)
                let smaller = WindowPlacement.resized(original: original, delta: delta, edges: handle, target: resizeTarget, screen: resizeScreen, minimumWidth: 111, minimumHeight: { $0 ? 84 : 68 })!
                precondition(smaller.frame.width >= 111 && smaller.frame.height >= (smaller.compact ? 84 : 68))
                precondition(!resizeTarget.intersects(smaller.frame) && smaller.edge == edge)
                if handle.contains(.left) || handle.contains(.right) { precondition(smaller.frame.width == 111) }
            }
        }
        let userWideBottom = WindowPlacement.pinned(target: resizeTarget, screens: [resizeScreen], size: CGSize(width: 450, height: 100), compactHeight: 100, edge: .bottom, fraction: 0.5, limitBottomWidth: false)!
        precondition(userWideBottom.frame.width == 450)
        print("Native placement and adaptive title tests passed.")
    }
}
