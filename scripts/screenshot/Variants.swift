// Drafts of the line that asks to connect Claude, for the person to choose from. Only for pictures: the app does not
// use them. Each draws the whole window as PanelView does, with Claude access just turned on.
import DietCore
import SwiftUI

enum ConnectVariant: String { case a = "variantA", b = "variantB", c = "variantC" }

struct ConnectDraft: View {
    let variant: ConnectVariant

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            area
            if variant == .b { strip }
            footer
        }
        .padding(14)
        .frame(width: 290)
        .background(Color(nsColor: .windowBackgroundColor))
    }

    // MARK: - The drop area

    @ViewBuilder private var area: some View {
        Group {
            if variant == .a {
                HStack(spacing: 14) {
                    sharpRobot
                        .frame(width: 40, height: 40)
                        .foregroundStyle(Color.accentColor)
                        .frame(width: 44, height: 52)
                    VStack(alignment: .leading, spacing: 3) {
                        Text("Connect Claude").font(.system(size: 15, weight: .semibold))
                        Text("Add Diet to Claude once.").font(.callout).foregroundStyle(.secondary)
                        Button("Show How") {}.buttonStyle(.borderedProminent).controlSize(.small).padding(.top, 6)
                    }
                    Spacer(minLength: 0)
                }
            } else {
                // The area as always, ready for images.
                HStack(spacing: 14) {
                    DietFile().opacity(0.85).frame(width: 44, height: 52)
                    VStack(alignment: .leading, spacing: 3) {
                        Text("Drop PNGs here").font(.system(size: 15, weight: .semibold))
                        Text("or click to pick them.\nThey come out lighter.").font(.callout).foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 0)
                }
            }
        }
        .padding(.horizontal, 14)
        .frame(maxWidth: .infinity)
        .frame(height: 124)
        .background { RoundedRectangle(cornerRadius: 14).fill(.primary.opacity(0.04)) }
        .overlay { RoundedRectangle(cornerRadius: 14).strokeBorder(.primary.opacity(0.22), style: StrokeStyle(lineWidth: 1.5, dash: [6, 5])) }
    }

    /// B: a narrow line of its own above the icons.
    private var strip: some View {
        HStack(spacing: 8) {
            Text("Now connect Claude.").font(.callout)
            Spacer(minLength: 0)
            Button("Show How") {}.buttonStyle(.borderedProminent).controlSize(.small)
        }
        .padding(.leading, 12)
        .padding(.trailing, 6)
        .padding(.vertical, 6)
        .background { RoundedRectangle(cornerRadius: 9).fill(Color.accentColor.opacity(0.10)) }
    }

    // MARK: - The icons, as in PanelView

    private var footer: some View {
        HStack(spacing: 14) {
            Image(systemName: "folder").frame(width: 28, height: 28).foregroundStyle(.primary.opacity(0.68)).padding(-5)
            FooterIcon.keys.image.frame(width: 28, height: 28).foregroundStyle(.primary.opacity(0.68)).padding(-5)
            Spacer()
            HStack(spacing: 6) {
                FooterIcon.claudeOn.image.frame(width: 28, height: 28).foregroundStyle(Color.accentColor)
                    .anchorPreference(key: RobotPlace.self, value: .bounds) { $0 }
                FooterIcon.launchOn.image.frame(width: 28, height: 28).foregroundStyle(Color.accentColor)
                FooterIcon.updateOn.image.frame(width: 28, height: 28).foregroundStyle(Color.accentColor)
                FooterIcon.quit.image.frame(width: 28, height: 28).foregroundStyle(.primary.opacity(0.68))
            }
            .padding(.horizontal, -5)
        }
        .padding(.vertical, -6.5)
        .font(.system(size: 13, weight: .medium))
    }
}

/// The robot drawn large from its lines, not scaled up from the small icon.
@MainActor var sharpRobot: some View {
    let svg = #"<svg xmlns="http://www.w3.org/2000/svg" width="40" height="40" viewBox="0 0 24 24" fill="none" stroke="black" stroke-width="1.6" stroke-linecap="round" stroke-linejoin="round">"# + FooterIcon.claudeOn.rawValue + "</svg>"
    let image = NSImage(data: Data(svg.utf8)) ?? NSImage()
    image.isTemplate = true
    return Image(nsImage: image)
}

struct RobotPlace: PreferenceKey {
    static let defaultValue: Anchor<CGRect>? = nil
    static func reduce(value: inout Anchor<CGRect>?, nextValue: () -> Anchor<CGRect>?) { value = value ?? nextValue() }
}

/// C: a small bubble from the robot itself, below the window, as macOS shows a popover from a menu bar window.
struct ConnectBubble: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text("Connect Claude").font(.system(size: 15, weight: .semibold))
            Text("Add Diet to Claude once.").font(.callout).foregroundStyle(.secondary)
            HStack {
                Spacer()
                Button("Show How") {}.buttonStyle(.borderedProminent).controlSize(.small)
            }
            .padding(.top, 8)
        }
        .padding(14)
        .frame(width: 220)
        .background(Color(nsColor: .windowBackgroundColor), in: BubbleShape())
        .overlay(BubbleShape().stroke(.primary.opacity(0.12)))
    }
}

/// A rounded box with a small arrow at the top, pointing up to the robot near its right side.
struct BubbleShape: Shape {
    static let arrow: CGFloat = 8
    /// From the right edge to the arrow's tip.
    static let tipFromRight: CGFloat = 62

    func path(in rect: CGRect) -> Path {
        let box = CGRect(x: rect.minX, y: rect.minY + Self.arrow, width: rect.width, height: rect.height - Self.arrow)
        var path = Path(roundedRect: box, cornerRadius: 10)
        let tip = rect.maxX - Self.tipFromRight
        path.move(to: CGPoint(x: tip - Self.arrow, y: box.minY))
        path.addLine(to: CGPoint(x: tip, y: rect.minY))
        path.addLine(to: CGPoint(x: tip + Self.arrow, y: box.minY))
        return path
    }
}
