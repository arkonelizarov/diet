import Foundation

/// Where the app lies.
public enum Place {
    /// Whether the app runs from the disk image it came in, or from the read-only place where macOS opens a fresh download.
    /// Asks about the volume and not the folder: not everybody may write in Applications, and there the app is in the right place.
    public static func isPassing(_ app: URL) -> Bool {
        (try? app.resourceValues(forKeys: [.volumeIsReadOnlyKey]))?.volumeIsReadOnly ?? false
    }
}
