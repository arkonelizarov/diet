// Usage: screenshot OUTPUT.png [dark] [working] [done] [many] [long] [small] [error] [large] [off] [folder|update]
// Draws the window into a file. No window is shown, not even off screen.
import AppKit
import SwiftUI

MainActor.assumeIsolated {
    _ = NSApplication.shared
    let arguments = CommandLine.arguments
    let dark = arguments.contains("dark")
    let hovered: FooterItem? = arguments.contains("folder") ? .folder : arguments.contains("update") ? .update : nil
    let panel = PanelView(model: AppModel(), hovered: hovered)
        .environment(\.colorScheme, dark ? .dark : .light)
        .environment(\.isPicture, true)
        .clipShape(RoundedRectangle(cornerRadius: 12))
        .compositingGroup()
        .padding(60)
        .shadow(color: .black.opacity(0.35), radius: 20, y: 16)
    NSAppearance(named: dark ? .darkAqua : .aqua)!.performAsCurrentDrawingAppearance {
        let renderer = ImageRenderer(content: panel)
        renderer.scale = 2
        guard let image = renderer.nsImage, let tiff = image.tiffRepresentation, let bitmap = NSBitmapImageRep(data: tiff),
              let png = bitmap.representation(using: .png, properties: [:]) else { fatalError("Could not draw the window") }
        do { try png.write(to: URL(filePath: arguments[1])) } catch { fatalError("Could not write \(arguments[1])") }
    }
}
