import AppKit

/// The Diet logo: a picture file with a waist like an hourglass. The app icon has a face; the menu bar has a plain file that
/// squeezes itself while Diet compresses. Drawn on grids with y going down, like the SVG it was designed in.
enum Logo {
    enum Mood { case ready, working, done }

    /// The flat colour of superdone.co.
    static let lime = NSColor(srgbRed: 208 / 255, green: 1, blue: 0, alpha: 1)

    /// The sizes of the app icon on an 824 grid.
    private struct Style {
        var grid: CGFloat
        var left, top, right, bottom, corner, outline, cornerLine: CGFloat
        var waist: [Mood: CGFloat]
        var eyeY, eyeX, eyeGap, eye, eyeLine: CGFloat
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

    /// The menu bar mark: no face, which would be a blur at 16 points. A plump picture file while Diet waits; it slims
    /// down to the hourglass of the logo while it compresses, and shows a check mark on a plain file when it is done.
    /// `squeeze` goes from 0, the plump file, to 1, the hourglass.
    static func menuBarImage(squeeze: CGFloat, done: Bool) -> NSImage {
        // About as big as the system icons next to it: the file is about 14 points high in an 18 point image, so the plump
        // file does not look larger than they do.
        let image = NSImage(size: NSSize(width: 18, height: 18), flipped: false) { bounds in
            drawMenuBar(squeeze: min(max(squeeze, 0), 1), done: done, in: bounds)
            return true
        }
        image.isTemplate = true
        return image
    }

    /// Slims down within 0.6 seconds, then breathes a little, staying thin, once a second.
    static func squeeze(after seconds: TimeInterval) -> CGFloat {
        let first = 0.6
        if seconds < first {
            let t = seconds / first
            return t * t * (3 - 2 * t)
        }
        return 0.88 + 0.12 * cos(2 * .pi * (seconds - first) / 1.0)
    }

    /// On a 160 grid with y going down, black, with the corner, the mountain and the check cleared out.
    private static func drawMenuBar(squeeze: CGFloat, done: Bool, in rect: CGRect) {
        guard let context = NSGraphicsContext.current?.cgContext else { return }
        let grid: CGFloat = 160, scale = min(rect.width, rect.height) * 0.88 / grid
        context.saveGState()
        defer { context.restoreGState() }
        context.translateBy(x: rect.midX - grid * scale / 2, y: rect.midY + grid * scale / 2)
        context.scaleBy(x: scale, y: -scale)
        context.setLineCap(.round)
        context.setLineJoin(.round)
        context.setFillColor(NSColor.black.cgColor)
        context.setStrokeColor(NSColor.black.cgColor)

        let left: CGFloat = 24, top: CGFloat = 10, right: CGFloat = 136, bottom: CGFloat = 150, corner: CGFloat = 34
        // From a belly (sides bowed out) to the waist of the logo; plain sides when done, to give the check room.
        let shape = done ? 0 : -1 + 2 * squeeze
        let waist = shape < 0 ? 30 * shape : 46 * shape, middle = (top + bottom) / 2 + 6
        // A plump file has softer bottom corners.
        let round = 16 * max(0, -shape)
        let body = CGMutablePath()
        body.move(to: CGPoint(x: left, y: top))
        body.addLine(to: CGPoint(x: right - corner, y: top))
        body.addLine(to: CGPoint(x: right, y: top + corner))
        body.addQuadCurve(to: CGPoint(x: right, y: bottom - round), control: CGPoint(x: right - waist, y: middle))
        body.addQuadCurve(to: CGPoint(x: right - round, y: bottom), control: CGPoint(x: right, y: bottom))
        body.addLine(to: CGPoint(x: left + round, y: bottom))
        body.addQuadCurve(to: CGPoint(x: left, y: bottom - round), control: CGPoint(x: left, y: bottom))
        body.addQuadCurve(to: CGPoint(x: left, y: top), control: CGPoint(x: left + waist, y: middle))
        body.closeSubpath()
        context.setLineWidth(8)
        context.addPath(body)
        context.drawPath(using: .fillStroke)

        context.setBlendMode(.clear)
        // The folded corner.
        let fold = CGMutablePath()
        fold.addLines(between: [CGPoint(x: right - corner, y: top), CGPoint(x: right - corner, y: top + corner), CGPoint(x: right, y: top + corner)])
        context.setLineWidth(10)
        context.addPath(fold)
        context.strokePath()

        if done {
            let check = CGMutablePath()
            // Well inside the file, not touching its edges.
            check.addLines(between: [CGPoint(x: 55, y: 99), CGPoint(x: 72, y: 116), CGPoint(x: 103, y: 85)])
            context.setLineWidth(14)
            context.addPath(check)
            context.strokePath()
        } else {
            // A picture: a mountain, a little narrower as the waist comes in.
            let width = 92 - 26 * squeeze, x: CGFloat = 80, base: CGFloat = 142, height: CGFloat = 36
            let mountain = CGMutablePath()
            mountain.addLines(between: [
                CGPoint(x: x - width / 2, y: base), CGPoint(x: x - width / 8, y: base - height),
                CGPoint(x: x + width / 10, y: base - height * 0.55), CGPoint(x: x + width / 4, y: base - height * 0.8),
                CGPoint(x: x + width / 2, y: base),
            ])
            mountain.closeSubpath()
            context.setLineWidth(4)
            context.addPath(mountain)
            context.drawPath(using: .fillStroke)
            // And a sun, while there is room for it.
            context.fillEllipse(in: CGRect(x: 92 - 6 * squeeze, y: 54, width: 20, height: 20))
        }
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
