import AppKit

/// Vector master traced from the approved h-monogram-v4 concept (no wordmark).
enum BrandLogo {
    static func path() -> NSBezierPath {
        let p = NSBezierPath()
        p.move(to: NSPoint(x: 750, y: 421))
        p.line(to: NSPoint(x: 820, y: 421))
        func curve(_ x: CGFloat, _ y: CGFloat, _ a: CGFloat, _ b: CGFloat, _ c: CGFloat, _ d: CGFloat) {
            p.curve(to: NSPoint(x: x, y: y), controlPoint1: NSPoint(x: a, y: b), controlPoint2: NSPoint(x: c, y: d))
        }
        curve(883, 487, 865, 421, 883, 451)
        curve(743, 704, 883, 582, 824, 666)
        curve(690, 686, 721, 717, 703, 708)
        p.line(to: NSPoint(x: 649, y: 618))
        curve(606, 620, 637, 596, 618, 599)
        p.line(to: NSPoint(x: 572, y: 686))
        curve(524, 705, 558, 713, 544, 716)
        curve(370, 480, 431, 661, 370, 579)
        curve(626, 231, 370, 342, 484, 231)
        curve(801, 301, 695, 231, 756, 258)
        curve(802, 356, 817, 316, 818, 339)
        curve(752, 356, 788, 372, 767, 371)
        curve(626, 307, 717, 325, 674, 307)
        curve(447, 480, 526, 307, 447, 387)
        curve(493, 597, 447, 522, 466, 566)
        curve(534, 594, 504, 610, 522, 611)
        p.line(to: NSPoint(x: 593, y: 520))
        curve(654, 521, 610, 499, 637, 499)
        p.line(to: NSPoint(x: 714, y: 594))
        curve(757, 594, 727, 612, 744, 613)
        curve(805, 489, 788, 557, 805, 525)
        curve(795, 480, 805, 480, 803, 480)
        p.line(to: NSPoint(x: 750, y: 480))
        curve(750, 421, 709, 480, 709, 421)
        p.close()
        return p
    }

    static func draw(in rect: NSRect, color: NSColor) {
        let p = path()
        let bounds = p.bounds
        let scale = min(rect.width / bounds.width, rect.height / bounds.height)
        let transform = AffineTransform(m11: scale, m12: 0, m21: 0, m22: -scale,
            tX: rect.midX - bounds.midX * scale, tY: rect.midY + bounds.midY * scale)
        p.transform(using: transform)
        color.setFill()
        p.fill()
    }

    static func bitmap(pixels: Int, appIcon: Bool) -> NSBitmapImageRep {
        let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels,
            bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
            colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)
        let rect = NSRect(x: 0, y: 0, width: pixels, height: pixels)
        NSColor.clear.setFill()
        rect.fill(using: .copy)
        if appIcon {
            let tile = rect.insetBy(dx: rect.width * 0.09, dy: rect.height * 0.09)
            NSColor.white.setFill()
            NSBezierPath(roundedRect: tile, xRadius: rect.width * 0.184, yRadius: rect.height * 0.184).fill()
        }
        let inset = rect.width * (appIcon ? 0.205 : 0.055)
        draw(in: rect.insetBy(dx: inset, dy: inset), color: appIcon ? .black : .white)
        NSGraphicsContext.restoreGraphicsState()
        return bitmap
    }

    static func appImage() -> NSImage {
        let image = NSImage(size: NSSize(width: 128, height: 128))
        for pixels in [128, 256, 512] {
            let rep = bitmap(pixels: pixels, appIcon: true)
            rep.size = image.size
            image.addRepresentation(rep)
        }
        return image
    }

    static func sidebarImage() -> NSImage {
        NSImage(size: NSSize(width: 28, height: 28), flipped: false) { rect in
            draw(in: rect.insetBy(dx: 2, dy: 2), color: .black)
            return true
        }
    }

    static func alert() -> NSAlert {
        let alert = NSAlert()
        alert.icon = appImage()
        return alert
    }

    static func menuImage() -> NSImage {
        let image = NSImage(size: NSSize(width: 18, height: 18))
        for pixels in [18, 36] {
            let rep = bitmap(pixels: pixels, appIcon: false)
            rep.size = image.size
            image.addRepresentation(rep)
        }
        // Explicit white artwork, rather than a template recolored by macOS.
        image.isTemplate = false
        image.accessibilityDescription = "OnTheWay 任务进度"
        return image
    }
}
