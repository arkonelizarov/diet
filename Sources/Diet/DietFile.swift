import SwiftUI

/// The Diet mark in the window: a picture file that pulls its waist in, like the one in the menu bar. Drawn in the colour of
/// the text, with the corner, the picture, the check mark or the cross cut out.
struct DietFile: View {
    enum Mark { case picture, check, cross }

    /// From 0, a plain file, to 1, the hourglass of the logo.
    var squeeze: CGFloat = 0
    var mark = Mark.picture
    /// Width against a plain file: more than 1 is a heavier file.
    var width: CGFloat = 1

    var body: some View {
        Canvas { context, size in
            // A 160 grid with y going down, like the logo.
            let unit = min(size.width, size.height) / 160
            let origin = CGPoint(x: (size.width - 160 * unit) / 2, y: (size.height - 160 * unit) / 2)
            func at(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: origin.x + (80 + (x - 80) * width) * unit, y: origin.y + y * unit) }
            let left: CGFloat = 24, top: CGFloat = 10, right: CGFloat = 136, bottom: CGFloat = 150, corner: CGFloat = 34
            let waist = 46 * squeeze, middle = (top + bottom) / 2

            var body = Path()
            body.move(to: at(left, top))
            body.addLine(to: at(right - corner, top))
            body.addLine(to: at(right, top + corner))
            body.addQuadCurve(to: at(right, bottom), control: at(right - waist, middle))
            body.addLine(to: at(left, bottom))
            body.addQuadCurve(to: at(left, top), control: at(left + waist, middle))
            body.closeSubpath()
            context.fill(body, with: .foreground)
            context.stroke(body, with: .foreground, style: StrokeStyle(lineWidth: 8 * unit, lineJoin: .round))

            context.blendMode = .destinationOut
            func cut(_ points: [CGPoint], _ lineWidth: CGFloat) {
                var path = Path()
                path.addLines(points)
                context.stroke(path, with: .color(.black), style: StrokeStyle(lineWidth: lineWidth * unit, lineCap: .round, lineJoin: .round))
            }
            cut([at(right - corner, top), at(right - corner, top + corner), at(right, top + corner)], 10)
            switch mark {
            case .check:
                cut([at(52, 100), at(72, 120), at(108, 82)], 16)
            case .cross:
                cut([at(56, 70), at(104, 118)], 16)
                cut([at(104, 70), at(56, 118)], 16)
            case .picture:
                let wide = 84 - 18 * squeeze, x: CGFloat = 80, base: CGFloat = 142, high: CGFloat = 36
                var mountain = Path()
                mountain.addLines([at(x - wide / 2, base), at(x - wide / 8, base - high), at(x + wide / 10, base - high * 0.55),
                                   at(x + wide / 4, base - high * 0.8), at(x + wide / 2, base)])
                mountain.closeSubpath()
                context.fill(mountain, with: .color(.black))
                context.stroke(mountain, with: .color(.black), style: StrokeStyle(lineWidth: 4 * unit, lineJoin: .round))
                let sun = at(92 - 6 * squeeze, 54)
                context.fill(Path(ellipseIn: CGRect(x: sun.x, y: sun.y, width: 20 * unit * width, height: 20 * unit)), with: .color(.black))
            }
        }
        // The cut-outs clear only the file, not what lies under it.
        .compositingGroup()
        .accessibilityHidden(true)
    }
}
