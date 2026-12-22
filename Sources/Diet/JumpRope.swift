import AppKit
import SwiftUI

/// While Diet compresses, the file of the logo skips rope. It starts plump and gets slimmer as the images are done, and every
/// landing shakes a few coloured pixels off it: the colours Diet leaves out. With Reduce Motion it stands still, already slim.
struct JumpRope: View {
    /// How much of the drop is done, from 0 to 1.
    var share: Double
    /// False with Reduce Motion and in pictures of the window.
    var isMoving: Bool
    /// The moment shown when nothing moves; nil shows the file standing.
    var moment: Double?
    @Environment(\.colorScheme) private var colorScheme
    @State private var start = Date.now

    var body: some View {
        TimelineView(.animation(paused: !isMoving)) { timeline in
            Canvas { context, size in
                let time = isMoving ? timeline.date.timeIntervalSince(start) : moment
                context.withCGContext { cg in
                    JumpRopeDrawing(share: share, time: time, isDark: colorScheme == .dark).draw(in: cg, size: size)
                }
            }
        }
        .accessibilityHidden(true)
    }
}

/// One moment of the skipping file, drawn into a box of 96 by 110 with y going down.
struct JumpRopeDrawing {
    var share: Double
    /// Seconds since the start; nil when nothing moves.
    var time: Double?
    var isDark: Bool

    static let box = CGSize(width: 96, height: 110)
    private static let middle: CGFloat = 48, floor: CGFloat = 104, reach: CGFloat = 36

    private var ink: CGColor { isDark ? CGColor(gray: 0.96, alpha: 1) : CGColor(srgbRed: 0.11, green: 0.11, blue: 0.12, alpha: 1) }
    private static let lime = CGColor(srgbRed: 208 / 255, green: 1, blue: 0, alpha: 1)
    private static let pixels = [0xFF5A5F, 0x2AA8FF, 0xFFC400, 0x8E5BFF, 0x00C389, 0xFF8A00, 0xFF4FA3, 0x00B8D9].map {
        CGColor(srgbRed: CGFloat($0 >> 16) / 255, green: CGFloat($0 >> 8 & 255) / 255, blue: CGFloat($0 & 255) / 255, alpha: 1)
    }

    func draw(in context: CGContext, size: CGSize) {
        let scale = min(size.width / Self.box.width, size.height / Self.box.height)
        context.translateBy(x: (size.width - Self.box.width * scale) / 2, y: (size.height - Self.box.height * scale) / 2)
        context.scaleBy(x: scale, y: scale)
        context.setLineCap(.round)
        context.setLineJoin(.round)

        let fat = 1 - min(max(share, 0), 1)
        guard let time else {
            // Still: slim, the rope lying at its feet.
            drawRope(in: context, hands: Self.floor - 32, bottom: Self.floor + 3, top: Self.floor + 3)
            drawFile(in: context, lift: 0, fat: 0, squash: 1, isJumping: false)
            return
        }
        let phase = time * 6.5
        // One jump for each turn of the rope; the file is in the air while the rope passes under it.
        let jump = max(0, sin(phase * 2)) * 12
        let hands = Self.floor - 34 - jump
        // The rope goes over the head and under the feet; behind the file while it is high, in front while it is low.
        let low = (1 + sin(phase)) / 2, isInFront = cos(phase) > 0
        let ropeY = (Self.floor - 86 - jump) + (Self.floor + 2 - (Self.floor - 86 - jump)) * low
        if !isInFront { drawRope(in: context, hands: hands, bottom: ropeY, top: ropeY) }
        // A shadow that shrinks as the file goes up.
        context.setFillColor(ink.copy(alpha: 0.10)!)
        context.fillEllipse(in: CGRect(x: Self.middle - 20 + jump / 2, y: Self.floor - 1.5, width: 40 - jump, height: 4))
        drawFile(in: context, lift: jump, fat: fat, squash: jump < 1 ? 0.94 : 1, isJumping: jump > 2, hands: hands)
        if isInFront { drawRope(in: context, hands: hands, bottom: ropeY, top: ropeY) }
        drawShakenPixels(in: context, phase: phase)
    }

    private func drawRope(in context: CGContext, hands: CGFloat, bottom: CGFloat, top: CGFloat) {
        let path = CGMutablePath()
        path.move(to: CGPoint(x: Self.middle - Self.reach, y: hands))
        path.addQuadCurve(to: CGPoint(x: Self.middle + Self.reach, y: hands), control: CGPoint(x: Self.middle, y: bottom * 2 - hands))
        if !isDark {
            context.addPath(path)
            context.setStrokeColor(ink)
            context.setLineWidth(5)
            context.strokePath()
        }
        context.addPath(path)
        context.setStrokeColor(Self.lime)
        context.setLineWidth(2.6)
        context.strokePath()
    }

    /// Pixels fly off at every landing and fall.
    private func drawShakenPixels(in context: CGContext, phase: Double) {
        let landing = (phase * 2 / .pi).truncatingRemainder(dividingBy: 2) / 2, age = min(1, landing * 1.4)
        let round = Int(phase * 2 / .pi / 2)
        for i in 0..<6 {
            let side: CGFloat = i % 2 == 0 ? -1 : 1
            let spread = 20 + Self.random(i + round * 7, 5) * 20
            let point = CGPoint(x: Self.middle + side * (26 + age * spread), y: Self.floor - 8 - age * 18 + age * age * 24)
            context.saveGState()
            context.translateBy(x: point.x, y: point.y)
            context.rotate(by: age * 4 * side)
            context.setFillColor(Self.pixels[(i + round) % Self.pixels.count].copy(alpha: 1 - age)!)
            context.fill(CGRect(x: -2.2, y: -2.2, width: 4.4, height: 4.4))
            context.restoreGState()
        }
    }

    private static func random(_ i: Int, _ k: Double) -> CGFloat {
        let v = sin((Double(i) + k) * 127.1 + 3.7) * 43758.5453
        return CGFloat(v - v.rounded(.down))
    }

    /// The file of the logo with a face, standing on the floor or `lift` above it. `fat` 1 has a belly, 0 the waist of the logo.
    private func drawFile(in context: CGContext, lift: CGFloat, fat: CGFloat, squash: CGFloat, isJumping: Bool, hands: CGFloat? = nil) {
        let unit: CGFloat = 54 / 140, width = 1 + 0.25 * fat, waist = 46 + (-30 - 46) * fat
        context.saveGState()
        defer { context.restoreGState() }
        context.translateBy(x: Self.middle, y: Self.floor - lift)
        context.scaleBy(x: 1 / squash.squareRoot(), y: squash)
        let legs: CGFloat = 6
        func at(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: (x - 80) * width * unit, y: (y - 150) * unit - legs) }

        // Legs, tucked in while in the air.
        context.setStrokeColor(ink)
        context.setLineWidth(2.8)
        for side: CGFloat in [-1, 1] {
            let x = side * 10 * width
            context.move(to: CGPoint(x: x, y: -legs))
            context.addLine(to: CGPoint(x: x + (isJumping ? side * 1.5 : 0), y: isJumping ? -2 : 0))
            context.addLine(to: CGPoint(x: x + side * 3 + (isJumping ? side * 1.5 : 0), y: isJumping ? -2 : 0))
        }
        context.strokePath()

        // The face and the picture are cut out of the body, so it works on any background.
        context.beginTransparencyLayer(auxiliaryInfo: nil)
        let top: CGFloat = 10, bottom: CGFloat = 150, left: CGFloat = 24, right: CGFloat = 136, corner: CGFloat = 34, middle: CGFloat = 88
        let body = CGMutablePath()
        body.move(to: at(left, top))
        body.addLine(to: at(right - corner, top))
        body.addLine(to: at(right, top + corner))
        body.addQuadCurve(to: at(right, bottom), control: at(right - waist, middle))
        body.addLine(to: at(left, bottom))
        body.addQuadCurve(to: at(left, top), control: at(left + waist, middle))
        body.closeSubpath()
        context.setFillColor(ink)
        context.setLineWidth(8 * unit)
        context.addPath(body)
        context.drawPath(using: .fillStroke)

        // Arms to the handles of the rope.
        if let hands {
            context.setLineWidth(2.6)
            for (shoulder, side) in [(at(left + waist * 0.5, 84), CGFloat(-1)), (at(right - waist * 0.5, 84), 1)] {
                // The handle, in the coordinates of the file.
                let hand = CGPoint(x: side * Self.reach * squash.squareRoot(), y: (hands - (Self.floor - lift)) / squash)
                context.move(to: shoulder)
                context.addLine(to: hand)
            }
            context.strokePath()
        }

        context.setBlendMode(.clear)
        context.setLineWidth(10 * unit)
        context.move(to: at(right - corner, top))
        context.addLine(to: at(right - corner, top + corner))
        context.addLine(to: at(right, top + corner))
        context.strokePath()
        // Eyes squeezed shut while it works, and a straight mouth.
        context.setLineWidth(7.5 * unit)
        for side: CGFloat in [-1, 1] {
            let x = 76 + side * 18.7
            context.move(to: at(x + side * 8, 42))
            context.addLine(to: at(x - side * 8, 50))
            context.addLine(to: at(x + side * 8, 58))
        }
        context.move(to: at(64, 72))
        context.addLine(to: at(88, 72))
        context.strokePath()
        let mountain = CGMutablePath(), wide = 66 + 18 * fat, high: CGFloat = 30
        mountain.addLines(between: [at(80 - wide / 2, 142), at(80 - wide / 8, 142 - high), at(80 + wide / 10, 142 - high * 0.55),
                                    at(80 + wide / 4, 142 - high * 0.8), at(80 + wide / 2, 142)])
        mountain.closeSubpath()
        context.addPath(mountain)
        context.fillPath()
        context.endTransparencyLayer()
    }
}
