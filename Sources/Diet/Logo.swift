import AppKit

/// The Diet logo: a picture file with a waist like an hourglass. It squeezes harder while it compresses and beams when it is done.
/// Shared by the app icon and the menu bar. Drawn on a grid with y going down, like the SVG it was designed in.
enum Logo {
    enum Mood { case ready, working, done }

    /// The flat colour of superdone.co.
    static let lime = NSColor(srgbRed: 208 / 255, green: 1, blue: 0, alpha: 1)

    /// The sizes of one drawing: the app icon on an 824 grid, the menu bar on its own simpler 160 grid.
    private struct Style {
        var grid: CGFloat
        var left, top, right, bottom, corner, outline, cornerLine: CGFloat
        var waist: [Mood: CGFloat]
        var eyeY, eyeX, eyeGap, eye, eyeLine: CGFloat
        /// No mouth in the menu bar: it would be a blur.
        var mouth: (y: CGFloat, half: CGFloat, line: CGFloat)?
        var mountain: (x: CGFloat, base: CGFloat, width: CGFloat, height: CGFloat, outline: CGFloat)
        /// The mountain is a little narrower while the waist is pulled in.
        var squeezedMountain: CGFloat
    }

    private static let icon = Style(
        grid: 824, left: 262, top: 206, right: 562, bottom: 618, corner: 64, outline: 30, cornerLine: 22,
        waist: [.ready: 128, .working: 158, .done: 128],
        eyeY: 330, eyeX: 402, eyeGap: 50, eye: 26, eyeLine: 22,
        mouth: (y: 382, half: 50, line: 22),
        mountain: (x: 412, base: 586, width: 200, height: 80, outline: 10), squeezedMountain: 180)

    private static let menuBar = Style(
        grid: 160, left: 16, top: 8, right: 144, bottom: 152, corner: 34, outline: 10, cornerLine: 11,
        waist: [.ready: 50, .working: 66, .done: 50],
        eyeY: 50, eyeX: 74, eyeGap: 24, eye: 13, eyeLine: 11,
        mouth: nil,
        mountain: (x: 80, base: 144, width: 76, height: 30, outline: 4), squeezedMountain: 66)

    /// Draws into `rect` of the current context. `cut` is the colour of the eyes, the corner and the mountain; nil cuts them out.
    private static func draw(_ mood: Mood, _ style: Style, in rect: CGRect, color: NSColor, cut: NSColor?) {
        guard let context = NSGraphicsContext.current?.cgContext else { return }
        let scale = min(rect.width, rect.height) / style.grid
        context.saveGState()
        defer { context.restoreGState() }
        // y goes down, as in the design.
        context.translateBy(x: rect.midX - style.grid * scale / 2, y: rect.midY + style.grid * scale / 2)
        context.scaleBy(x: scale, y: -scale)
        context.setLineCap(.round)
        context.setLineJoin(.round)

        // The body: a file with a folded corner and both sides pulled in.
        let s = style, middle = (s.top + s.bottom) / 2, waist = s.waist[mood] ?? 0
        let body = CGMutablePath()
        body.move(to: CGPoint(x: s.left, y: s.top))
        body.addLine(to: CGPoint(x: s.right - s.corner, y: s.top))
        body.addLine(to: CGPoint(x: s.right, y: s.top + s.corner))
        body.addQuadCurve(to: CGPoint(x: s.right, y: s.bottom), control: CGPoint(x: s.right - waist, y: middle))
        body.addLine(to: CGPoint(x: s.left, y: s.bottom))
        body.addQuadCurve(to: CGPoint(x: s.left, y: s.top), control: CGPoint(x: s.left + waist, y: middle))
        body.closeSubpath()
        context.setFillColor(color.cgColor)
        context.setStrokeColor(color.cgColor)
        context.setLineWidth(s.outline)
        context.addPath(body)
        context.drawPath(using: .fillStroke)

        // Everything else is cut out of the body.
        if let cut {
            context.setFillColor(cut.cgColor)
            context.setStrokeColor(cut.cgColor)
        } else {
            context.setBlendMode(.clear)
        }
        func stroke(_ width: CGFloat, _ build: (CGMutablePath) -> Void) {
            let path = CGMutablePath()
            build(path)
            context.setLineWidth(width)
            context.addPath(path)
            context.strokePath()
        }

        stroke(s.cornerLine) {
            $0.move(to: CGPoint(x: s.right - s.corner, y: s.top))
            $0.addLine(to: CGPoint(x: s.right - s.corner, y: s.top + s.corner))
            $0.addLine(to: CGPoint(x: s.right, y: s.top + s.corner))
        }

        for side: CGFloat in [-1, 1] {
            let x = s.eyeX + side * s.eyeGap, y = s.eyeY
            switch mood {
            case .ready:
                context.fillEllipse(in: CGRect(x: x - s.eye, y: y - s.eye, width: 2 * s.eye, height: 2 * s.eye))
            case .working:
                // Squeezed shut: > <
                let size = s.eye * 0.9
                stroke(s.eyeLine) {
                    $0.move(to: CGPoint(x: x + side * size, y: y - size))
                    $0.addLine(to: CGPoint(x: x - side * size, y: y))
                    $0.addLine(to: CGPoint(x: x + side * size, y: y + size))
                }
            case .done:
                // Beaming: two arcs.
                let size = s.eye * 1.1
                stroke(s.eyeLine) {
                    $0.move(to: CGPoint(x: x - size, y: y + size * 0.4))
                    $0.addQuadCurve(to: CGPoint(x: x + size, y: y + size * 0.4), control: CGPoint(x: x, y: y - size * 1.1))
                }
            }
        }

        if let mouth = s.mouth {
            stroke(mouth.line) {
                if mood == .working {
                    $0.move(to: CGPoint(x: s.eyeX - mouth.half * 0.6, y: mouth.y + 8))
                    $0.addLine(to: CGPoint(x: s.eyeX + mouth.half * 0.6, y: mouth.y + 8))
                } else {
                    $0.move(to: CGPoint(x: s.eyeX - mouth.half, y: mouth.y))
                    $0.addQuadCurve(to: CGPoint(x: s.eyeX + mouth.half, y: mouth.y),
                                    control: CGPoint(x: s.eyeX, y: mouth.y + (mood == .done ? 56 : 40)))
                }
            }
        }

        let m = s.mountain, width = mood == .working ? s.squeezedMountain : m.width
        let mountain = CGMutablePath()
        mountain.addLines(between: [
            CGPoint(x: m.x - width / 2, y: m.base), CGPoint(x: m.x - width / 8, y: m.base - m.height),
            CGPoint(x: m.x + width / 10, y: m.base - m.height * 0.55), CGPoint(x: m.x + width / 4, y: m.base - m.height * 0.8),
            CGPoint(x: m.x + width / 2, y: m.base),
        ])
        mountain.closeSubpath()
        context.setLineWidth(m.outline)
        context.addPath(mountain)
        context.drawPath(using: .fillStroke)
    }

    /// A template image, so macOS tints it for light and dark menu bars. Its own simpler drawing for 16 points.
    static func menuBarImage(_ mood: Mood) -> NSImage {
        let image = NSImage(size: NSSize(width: 18, height: 18), flipped: false) { bounds in
            draw(mood, menuBar, in: bounds.insetBy(dx: 1, dy: 1), color: .black, cut: nil)
            return true
        }
        image.isTemplate = true
        return image
    }

    /// App icon on Apple's 1024 grid (824 pt body).
    static func drawAppIcon(in bounds: CGRect, mood: Mood = .ready) {
        let unit = bounds.width / 1024
        let body = bounds.insetBy(dx: 100 * unit, dy: 100 * unit)
        // One flat colour with a black logo, like superdone.co.
        lime.set()
        NSBezierPath(roundedRect: body, xRadius: 185 * unit, yRadius: 185 * unit).fill()
        draw(mood, icon, in: body, color: .black, cut: lime)
    }
}
