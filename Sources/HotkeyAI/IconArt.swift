import CoreGraphics
import Foundation

/// Vector artwork for the app icon and the menu bar glyph: a violet keycap with a cream AI sparkle,
/// as drawn in docs/icon.svg. Pure CoreGraphics, shared by the app (menu bar, drawn live at any
/// scale), scripts/icons (the Mac .icns, the PNG/PDF assets and the website's PNG) and
/// windows/packaging (the Windows icon and MSIX logos).
enum IconArt {

    // MARK: The keycap of docs/icon.svg

    /// Side of docs/icon.svg's square, in its own units. Its paths below use its coordinates,
    /// with the y axis pointing down.
    static let unit: CGFloat = 466

    static let faceColor: UInt32 = 0x5B3DF0
    static let edgeColor: UInt32 = 0x321D94
    static let sparkleColor: UInt32 = 0xFCF8F0

    private static func pt(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: x, y: y) }

    /// The front wall below the top (`hotkeyai-edge`).
    static let edge: CGPath = {
        let p = CGMutablePath()
        p.move(to: pt(0, 350))
        p.addLine(to: pt(466, 350))
        p.addLine(to: pt(466, 413))
        p.addCurve(to: pt(413, 466), control1: pt(466, 443), control2: pt(444, 466))
        p.addLine(to: pt(53, 466))
        p.addCurve(to: pt(0, 413), control1: pt(22, 466), control2: pt(0, 443))
        p.closeSubpath()
        return p
    }()

    /// The top of the key (`hotkeyai-face`).
    static let face: CGPath = {
        let p = CGMutablePath()
        p.move(to: pt(60, 0))
        p.addLine(to: pt(406, 0))
        p.addCurve(to: pt(466, 60), control1: pt(440, 0), control2: pt(466, 26))
        p.addLine(to: pt(466, 381))
        p.addCurve(to: pt(414, 434), control1: pt(466, 412), control2: pt(445, 434))
        p.addLine(to: pt(52, 434))
        p.addCurve(to: pt(0, 381), control1: pt(21, 434), control2: pt(0, 412))
        p.addLine(to: pt(0, 60))
        p.addCurve(to: pt(60, 0), control1: pt(0, 26), control2: pt(26, 0))
        p.closeSubpath()
        return p
    }()

    /// Four-point sparkle with concave sides (`hotkeyai-sparkle`).
    static let sparkle: CGPath = {
        let p = CGMutablePath()
        p.move(to: pt(232.5, 69.5))
        p.addCurve(to: pt(389.5, 225.7), control1: pt(247.7, 151.6), control2: pt(306.3, 212.4))
        p.addCurve(to: pt(232.5, 376), control1: pt(309.8, 237.8), control2: pt(248, 295.4))
        p.addCurve(to: pt(75, 225.7), control1: pt(218.5, 295.8), control2: pt(154.2, 237.7))
        p.addCurve(to: pt(232.5, 69.5), control1: pt(158, 213.7), control2: pt(218.3, 151.2))
        p.closeSubpath()
        return p
    }()

    /// Where the sparkle's four arms meet, and its height, in docs/icon.svg's units.
    static let sparkleCenter = pt(232.5, 225.7)
    static let sparkleHeight: CGFloat = 376 - 69.5

    /// Maps docs/icon.svg's square (y down) onto `rect` (y up).
    static func transform(into rect: CGRect) -> CGAffineTransform {
        let k = rect.width / unit
        return CGAffineTransform(a: k, b: 0, c: 0, d: -k, tx: rect.minX, ty: rect.maxY)
    }

    static func path(_ path: CGPath, _ transform: CGAffineTransform) -> CGPath {
        var t = transform
        return path.copy(using: &t)!
    }

    /// The sparkle at `height`, its arms meeting at `center` (y up).
    static func sparkle(center c: CGPoint, height: CGFloat) -> CGPath {
        let k = height / sparkleHeight
        let t = CGAffineTransform(a: k, b: 0, c: 0, d: -k,
                                  tx: c.x - sparkleCenter.x * k, ty: c.y + sparkleCenter.y * k)
        return path(sparkle, t)
    }

    /// docs/icon.svg as it is, filling the square `rect`: the Windows icon, the website.
    static func drawKeycap(in ctx: CGContext, rect: CGRect) {
        let t = transform(into: rect)
        ctx.saveGState()
        for (shape, hex) in [(edge, edgeColor), (face, faceColor), (sparkle, sparkleColor)] {
            ctx.addPath(path(shape, t))
            ctx.setFillColor(color(hex))
            ctx.fillPath()
        }
        ctx.restoreGState()
    }

    // MARK: Shapes

    static func roundedRect(_ rect: CGRect, radius: CGFloat) -> CGPath {
        let r = min(radius, rect.width / 2, rect.height / 2)
        return CGPath(roundedRect: rect, cornerWidth: r, cornerHeight: r, transform: nil)
    }

    /// Superellipse ("squircle") close to the macOS app icon shape.
    static func squircle(in rect: CGRect, exponent n: CGFloat = 5) -> CGPath {
        let path = CGMutablePath()
        let a = rect.width / 2, b = rect.height / 2
        let steps = 720
        for i in 0..<steps {
            let t = CGFloat(i) / CGFloat(steps) * 2 * .pi
            let ct = cos(t), st = sin(t)
            let x = pow(abs(ct), 2 / n) * a * (ct < 0 ? -1 : 1)
            let y = pow(abs(st), 2 / n) * b * (st < 0 ? -1 : 1)
            let p = CGPoint(x: rect.midX + x, y: rect.midY + y)
            i == 0 ? path.move(to: p) : path.addLine(to: p)
        }
        path.closeSubpath()
        return path
    }

    // MARK: Menu bar glyph (monochrome template)

    /// Draws the keycap in one color with the context's current fill color: the top with the
    /// sparkle cut out, and below it, past a thin gap, the front wall. `rect` is the full canvas;
    /// the y axis points up. `busy` swaps the sparkle for three dots.
    static func drawMenuGlyph(in ctx: CGContext, rect: CGRect, busy: Bool) {
        let s = min(rect.width, rect.height)
        // The measures Ambitype and ArrowKeys use too, so the three keycaps sit in the menu bar alike: a 15-point key on
        // the 18-point canvas (as tall as most menu bar icons), a 1-point gap and a 1.5-point wall.
        let key = CGRect(x: rect.midX - 7.5 / 18 * s, y: rect.midY - 7.5 / 18 * s, width: 15 / 18 * s, height: 15 / 18 * s)
        let radius = key.width * 60 / unit // the corners of docs/icon.svg
        // The wall is thicker than in the icon, so that it still shows at 18 points.
        let wall = 1.5 / 18 * s, gap = 1 / 18 * s
        let top = CGRect(x: key.minX, y: key.minY + wall + gap, width: key.width, height: key.height - wall - gap)
        let outline = roundedRect(key, radius: radius)

        ctx.saveGState()
        ctx.addPath(outline)
        ctx.clip()
        ctx.addPath(outline)
        ctx.addPath(roundedRect(top.insetBy(dx: -gap, dy: -gap), radius: radius + gap))
        ctx.fillPath(using: .evenOdd)
        ctx.restoreGState()

        ctx.addPath(roundedRect(top, radius: radius))
        let center = CGPoint(x: top.midX, y: top.midY)
        if busy {
            let d = 0.14 * s
            for dx in [-0.18 * s, 0, 0.18 * s] {
                ctx.addEllipse(in: CGRect(x: center.x + dx - d / 2, y: center.y - d / 2, width: d, height: d))
            }
        } else {
            ctx.addPath(sparkle(center: center, height: 0.8 * top.height))
        }
        ctx.fillPath(using: .evenOdd)
    }

    // MARK: App icon (Mac)

    static func color(_ hex: UInt32, _ alpha: CGFloat = 1) -> CGColor {
        CGColor(srgbRed: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255,
                blue: CGFloat(hex & 0xFF) / 255, alpha: alpha)
    }

    /// Draws the Mac icon on a square canvas of `size` points (1024-point grid, body inset per
    /// Apple's macOS icon template). It is docs/icon.svg with the macOS icon shape: the key fills
    /// the squircle, so macOS shows it as it is instead of putting it on a gray tile. The top is
    /// the same squircle raised by the wall's height, as in the SVG.
    static func drawAppIcon(in ctx: CGContext, size: CGFloat) {
        ctx.saveGState()
        ctx.scaleBy(x: size / 1024, y: size / 1024)

        let body = CGRect(x: 100, y: 100, width: 824, height: 824)
        let outline = squircle(in: body)
        let k = body.width / unit

        ctx.saveGState()
        ctx.setShadow(offset: CGSize(width: 0, height: -10), blur: 24, color: color(0x000000, 0.28))
        ctx.addPath(outline)
        ctx.setFillColor(color(edgeColor))
        ctx.fillPath()
        ctx.restoreGState()

        ctx.saveGState()
        ctx.addPath(outline)
        ctx.clip()
        ctx.addPath(path(outline, CGAffineTransform(translationX: 0, y: (unit - 434) * k)))
        ctx.setFillColor(color(faceColor))
        ctx.fillPath()
        ctx.restoreGState()

        ctx.addPath(path(sparkle, transform(into: body)))
        ctx.setFillColor(color(sparkleColor))
        ctx.fillPath()

        ctx.restoreGState()
    }
}
