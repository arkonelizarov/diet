// Usage: screenshot OUTPUT.png [dark] [working] [done] [many] [long] [longname] [small] [error] [large] [move] [off] [folder|update|keys|robot] [claude] [variantA|variantB|variantC] [x4]
//        [png|some|jpg]: files dragged over the window
// Draws the window into a file. No window is shown, not even off screen.
import AppKit
import DietCore
import SwiftUI

MainActor.assumeIsolated {
    _ = NSApplication.shared
    let arguments = CommandLine.arguments
    let dark = arguments.contains("dark")
    let hovered: FooterItem? = arguments.contains("folder") ? .folder : arguments.contains("update") ? .update : arguments.contains("keys") ? .shortcut : arguments.contains("robot") ? .claude : nil
    let dragging: DropCheck? = arguments.contains("png") ? .all(3) : arguments.contains("some") ? .some(2, of: 5)
        : arguments.contains("jpg") ? .none(kind: "JPG") : nil
    let variant = arguments.lazy.compactMap(ConnectVariant.init(rawValue:)).first
    let window = Group {
        if let variant { ConnectDraft(variant: variant) } else { PanelView(model: AppModel(), hovered: hovered, dragging: dragging) }
    }
    let panel = window
        .environment(\.colorScheme, dark ? .dark : .light)
        .environment(\.isPicture, true)
        .clipShape(RoundedRectangle(cornerRadius: 12))
        .compositingGroup()
        .padding(60)
        .shadow(color: .black.opacity(0.35), radius: 20, y: 16)
        .overlayPreferenceValue(RobotPlace.self) { robot in
            // C: the bubble hangs from the robot, just below the window.
            if variant == .c, let robot {
                GeometryReader { space in
                    let place = space[robot]
                    ConnectBubble()
                        .environment(\.colorScheme, dark ? .dark : .light)
                        .compositingGroup()
                        .shadow(color: .black.opacity(0.3), radius: 12, y: 8)
                        .offset(x: place.midX + BubbleShape.tipFromRight - 220, y: place.maxY + 10)
                }
            }
        }
        .padding(.bottom, variant == .c ? 70 : 0)
    NSAppearance(named: dark ? .darkAqua : .aqua)!.performAsCurrentDrawingAppearance {
        let renderer = ImageRenderer(content: panel)
        // x4 for pictures to choose from: sharp on any screen and when zoomed.
        renderer.scale = arguments.contains("x4") ? 4 : 2
        guard let image = renderer.nsImage, let tiff = image.tiffRepresentation, let bitmap = NSBitmapImageRep(data: tiff),
              let png = bitmap.representation(using: .png, properties: [:]) else { fatalError("Could not draw the window") }
        do { try png.write(to: URL(filePath: arguments[1])) } catch { fatalError("Could not write \(arguments[1])") }
    }
}
