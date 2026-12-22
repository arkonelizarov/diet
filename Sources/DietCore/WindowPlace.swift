import CoreGraphics

/// Where the window opens. macOS counts from the bottom left, so the top edge of a screen has the highest number.
public enum WindowPlace {
    public struct Screen {
        public let frame: CGRect
        /// Without the menu bar and the Dock.
        public let visible: CGRect

        public init(frame: CGRect, visible: CGRect) {
            self.frame = frame
            self.visible = visible
        }
    }

    /// The screen that shows the icon, or nil if the icon cannot be seen: macOS puts a hidden one outside all screens, and a new one
    /// into the bottom corner for a moment.
    public static func screen(of icon: CGRect?, in screens: [Screen]) -> Screen? {
        guard let icon else { return nil }
        return screens.first(where: { $0.frame.contains(CGPoint(x: icon.midX, y: icon.midY)) && icon.midY > $0.frame.midY })
    }

    /// Centred under the icon, or without one in the top right corner of the main screen, which is the first. Always inside the screen.
    /// The top edge does not depend on the height.
    public static func frame(_ size: CGSize, under icon: CGRect?, on screens: [Screen]) -> CGRect? {
        let found = screen(of: icon, in: screens)
        guard let visible = (found ?? screens.first)?.visible else { return nil }
        var x = visible.maxX, top = visible.maxY - 6
        if found != nil, let icon {
            x = icon.midX - size.width / 2
            top = min(icon.minY - 6, visible.maxY)
        }
        x = max(min(x, visible.maxX - size.width - 8), visible.minX + 8)
        return CGRect(origin: CGPoint(x: x, y: max(top - size.height, visible.minY)), size: size)
    }
}
