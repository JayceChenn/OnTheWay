import Foundation
import CoreGraphics

enum DockEdge: String, CaseIterable { case bottom, right, top, left }
struct ResizeEdges: OptionSet {
    let rawValue: Int
    static let left = ResizeEdges(rawValue: 1)
    static let right = ResizeEdges(rawValue: 2)
    static let bottom = ResizeEdges(rawValue: 4)
    static let top = ResizeEdges(rawValue: 8)
    static func hit(_ point: CGPoint, in bounds: CGRect, inset: CGFloat = 5) -> ResizeEdges {
        guard bounds.contains(point) else { return [] }
        var edges: ResizeEdges = []
        if point.x < bounds.minX + inset { edges.insert(.left) }
        if point.x > bounds.maxX - inset { edges.insert(.right) }
        if point.y < bounds.minY + inset { edges.insert(.bottom) }
        if point.y > bounds.maxY - inset { edges.insert(.top) }
        return edges
    }
}
struct DockPlacement { let frame: CGRect; let edge: DockEdge; let compact: Bool }

enum WindowPlacement {
    static let bottomWidth: CGFloat = 320
    static let gap: CGFloat = 6
    static let minimumCompactWidth: CGFloat = 96
    // Project the actual grab point onto the outside perimeter, including its corners.
    // Choose the nearest edge before checking obstacles: an unavailable edge must not
    // teleport the panel to an unrelated side of the window.
    static func dragPlacement(point: CGPoint, anchor: CGPoint, originalSize: CGSize, target: CGRect, screens: [CGRect], compactHeight: CGFloat, previous: DockEdge?, obstacles: [CGRect] = [], minimumWidth: CGFloat = minimumCompactWidth, limitBottomWidth: Bool = true) -> DockPlacement? {
        guard let screen = screens.first(where: { $0.contains(point) }) else { return nil }
        let topInset = originalSize.height - anchor.y
        let candidates = DockEdge.allCases.map { edge -> (DockPlacement, CGFloat) in
            var width = edge == .bottom && limitBottomWidth ? min(originalSize.width, bottomWidth) : originalSize.width
            var x = point.x - anchor.x
            switch edge {
            case .right:
                x = target.maxX + gap
                width = min(width, screen.maxX - x)
            case .left:
                width = min(width, target.minX - gap - screen.minX)
                x = target.minX - gap - width
            case .bottom, .top:
                x = min(max(x, max(screen.minX, target.minX - width - gap)), target.maxX + gap)
                width = min(width, screen.maxX - x)
            }
            // Keep invalid candidates in the distance comparison, then reject them.
            width = max(minimumWidth, width)
            if edge == .left { x = target.minX - gap - width }
            let compact = width < 320
            let height = compact ? compactHeight : originalSize.height
            let grabX = min(anchor.x, width - 12)
            var y = point.y - height + topInset
            if edge == .bottom { y = target.minY - gap - height }
            else if edge == .top { y = target.maxY + gap }
            else { y = min(max(y, target.minY - gap - height), target.maxY + gap) }
            let frame = CGRect(x: x, y: y, width: width, height: height)
            let dx = x + grabX - point.x
            let dy = y + height - topInset - point.y
            let distance = hypot(dx, dy) + (edge == previous ? 0 : 4)
            return (DockPlacement(frame: frame, edge: edge, compact: compact), distance)
        }
        guard let placement = candidates.min(by: { $0.1 < $1.1 })?.0,
              (placement.edge == .top || placement.edge == .bottom || (placement.frame.minX >= screen.minX && placement.frame.maxX <= screen.maxX)),
              !target.intersects(placement.frame),
              !obstacles.contains(where: { $0.intersects(placement.frame) }) else { return nil }
        return placement
    }
    // A selected side is sticky. Shrink to the readable minimum, then hide entirely;
    // lack of screen space must never choose a different edge or overlap the host.
    static func pinned(target: CGRect, screens: [CGRect], size: CGSize, compactHeight: CGFloat, edge: DockEdge, fraction: CGFloat, alongOffset: CGFloat? = nil, obstacles: [CGRect] = [], minimumWidth: CGFloat = minimumCompactWidth, limitBottomWidth: Bool = true) -> DockPlacement? {
        let size = CGSize(width: edge == .bottom && limitBottomWidth ? min(size.width, bottomWidth) : size.width, height: size.height)
        let horizontal = edge == .bottom || edge == .top
        let ratio = min(1, max(0, fraction))
        let along = alongOffset ?? ((horizontal ? target.width - size.width : target.height - size.height) * ratio)
        let point = CGPoint(x: horizontal ? target.minX + along + size.width / 2 : (edge == .right ? target.maxX + gap : target.minX - gap),
                            y: horizontal ? (edge == .top ? target.maxY + gap : target.minY - gap) : target.minY + along + size.height / 2)
        guard let screen = screens.first(where: { $0.contains(point) }) ?? screens.max(by: { $0.intersection(target).area < $1.intersection(target).area }) else { return nil }
        let availableWidth = horizontal ? screen.width : (edge == .right ? screen.maxX - target.maxX - gap : target.minX - gap - screen.minX)
        guard horizontal || availableWidth >= minimumWidth else { return nil }
        let width = max(minimumWidth, min(size.width, availableWidth))
        let compact = width < 320
        var height = compact ? compactHeight : size.height
        if horizontal {
            let availableHeight = edge == .top ? screen.maxY - target.maxY - gap : target.minY - gap - screen.minY
            height = max(compact ? 84 : 68, min(height, availableHeight))
        }
        let x = horizontal ? target.minX + along : (edge == .right ? target.maxX + gap : target.minX - gap - width)
        let y = horizontal ? (edge == .top ? target.maxY + gap : target.minY - gap - height) : target.minY + along
        let frame = CGRect(x: x, y: y, width: width, height: height)
        guard !frame.intersects(target), !obstacles.contains(where: { $0.intersects(frame) }) else { return nil }
        return DockPlacement(frame: frame, edge: edge, compact: compact)
    }

    static func resolve(target: CGRect, screens: [CGRect], size: CGSize, compactHeight: CGFloat? = nil, preferred: DockEdge? = nil, fraction: CGFloat = 0.5, obstacles: [CGRect] = [], minimumWidth: CGFloat = minimumCompactWidth, limitBottomWidth: Bool = true) -> DockPlacement? {
        if let preferred {
            return pinned(target: target, screens: screens, size: size, compactHeight: compactHeight ?? size.height, edge: preferred, fraction: fraction, obstacles: obstacles, minimumWidth: minimumWidth, limitBottomWidth: limitBottomWidth)
        }
        let edges: [DockEdge] = [.bottom, .right]
        let ratio = min(1, max(0, fraction))
        for edge in edges {
            for screen in screens {
                var size = CGSize(width: edge == .bottom && limitBottomWidth ? min(size.width, bottomWidth) : size.width, height: size.height)
                var compact = false
                if let compactHeight {
                    let available: CGFloat
                    switch edge {
                    case .right: available = screen.maxX - max(screen.minX, target.maxX + gap)
                    case .left: available = min(screen.maxX, target.minX - gap) - screen.minX
                    case .bottom, .top: available = screen.width
                    }
                    if available < size.width {
                        guard available >= minimumWidth else { continue }
                        compact = available < 320
                        size = CGSize(width: available, height: compact ? compactHeight : size.height)
                    }
                }
                guard size.width <= screen.width, size.height <= screen.height else { continue }
                var x: CGFloat = 0
                var y: CGFloat = 0
                switch edge {
                case .bottom, .top:
                    x = target.minX + (target.width - size.width) * ratio
                    x = min(max(x, screen.minX), screen.maxX - size.width)
                    y = edge == .bottom ? target.minY - size.height - gap : target.maxY + gap
                    guard x < target.maxX && x + size.width > target.minX else { continue }
                case .right, .left:
                    x = edge == .right ? target.maxX + gap : target.minX - size.width - gap
                    y = target.minY + (target.height - size.height) * ratio
                    y = min(max(y, screen.minY), screen.maxY - size.height)
                    guard y < target.maxY && y + size.height > target.minY else { continue }
                }
                let frame = CGRect(x: x, y: y, width: size.width, height: size.height)
                if screen.contains(frame) && !target.intersects(frame) && !obstacles.contains(where: { $0.intersects(frame) }) { return DockPlacement(frame: frame, edge: edge, compact: compact) }
            }
        }
        return nil
    }

    // Manual resize clamps at a readable minimum. It never uses the auto-hide path.
    static func resized(original: DockPlacement, delta: CGPoint, edges: ResizeEdges, target: CGRect, screen: CGRect, minimumWidth: CGFloat, minimumHeight: (Bool) -> CGFloat, obstacles: [CGRect] = []) -> DockPlacement? {
        let frame = original.frame
        let side = original.edge == .left || original.edge == .right
        let dx = edges.contains(.left) ? -delta.x : (edges.contains(.right) ? delta.x : 0)
        let dy = edges.contains(.bottom) ? -delta.y : (edges.contains(.top) ? delta.y : 0)
        let maxWidth: CGFloat
        if side { maxWidth = original.edge == .right ? screen.maxX - target.maxX - gap : target.minX - gap - screen.minX }
        else { maxWidth = edges.contains(.left) ? frame.maxX - screen.minX : screen.maxX - frame.minX }
        let width = max(minimumWidth, min(frame.width + dx, maxWidth))
        let compact = width < 320
        let minHeight = minimumHeight(compact)
        let maxHeight: CGFloat
        if !side { maxHeight = original.edge == .bottom ? target.minY - gap - screen.minY : screen.maxY - target.maxY - gap }
        else { maxHeight = edges.contains(.bottom) ? frame.maxY - screen.minY : screen.maxY - frame.minY }
        let height = max(minHeight, min(frame.height + dy, maxHeight))
        var x = edges.contains(.left) ? frame.maxX - width : frame.minX
        var y = edges.contains(.bottom) ? frame.maxY - height : frame.minY
        switch original.edge {
        case .right: x = target.maxX + gap
        case .left: x = target.minX - gap - width
        case .bottom: y = target.minY - gap - height
        case .top: y = target.maxY + gap
        }
        let resized = CGRect(x: x, y: y, width: width, height: height)
        guard !target.intersects(resized), !obstacles.contains(where: { $0.intersects(resized) }) else { return nil }
        return DockPlacement(frame: resized, edge: original.edge, compact: compact)
    }

    static func dragPreference(point: CGPoint, target: CGRect) -> (DockEdge, CGFloat) {
        let distances: [(DockEdge, CGFloat)] = [(.bottom, abs(point.y - target.minY)), (.right, abs(point.x - target.maxX)), (.top, abs(point.y - target.maxY)), (.left, abs(point.x - target.minX))]
        let edge = distances.min { $0.1 < $1.1 }!.0
        let fraction = edge == .top || edge == .bottom ? (point.x - target.minX) / max(1, target.width) : (point.y - target.minY) / max(1, target.height)
        return (edge, min(1, max(0, fraction)))
    }
}

// Reserve three non-whitespace grapheme clusters (or the whole short name).
func minimumTaskNameWidth(_ name: String, measure: (String) -> CGFloat) -> CGFloat {
    var prefix = ""
    var visible = 0
    for character in name {
        prefix.append(character)
        if !character.isWhitespace { visible += 1 }
        if visible == 3 { break }
    }
    return measure(prefix == name ? name : prefix + "...")
}

func fittedTaskName(_ name: String, width: CGFloat, measure: (String) -> CGFloat) -> String {
    if measure(name) <= width { return name }
    let suffix = "..."
    guard measure(suffix) <= width else { return "" }
    let characters = Array(name)
    var low = 0
    var high = characters.count
    while low < high {
        let middle = (low + high + 1) / 2
        if measure(String(characters.prefix(middle)) + suffix) <= width { low = middle }
        else { high = middle - 1 }
    }
    return String(characters.prefix(low)) + suffix
}

func shouldDisplayTask(_ status: String) -> Bool { ["running", "waiting", "paused"].contains(status) }
func progressText(_ percent: Int?) -> String { percent.map { "\($0)%" } ?? "—%" }

private extension CGRect { var area: CGFloat { isNull ? 0 : width * height } }
