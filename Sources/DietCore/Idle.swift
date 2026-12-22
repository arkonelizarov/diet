import Foundation

/// When an update may replace the app: not while someone uses it.
public enum Idle {
    /// An open window that nobody has touched for this long does not hold back an update.
    public static let patience: TimeInterval = 300

    /// `untouched` is how long ago the window was used, `isAsking` whether a question is open, and
    /// `isCompressing` whether images are being compressed: ending then would lose the ones still waiting.
    public static func mayRestart(isWindowOpen: Bool, untouched: TimeInterval, isAsking: Bool, isCompressing: Bool) -> Bool {
        !isAsking && !isCompressing && (!isWindowOpen || untouched >= patience)
    }
}
