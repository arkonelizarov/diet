import Foundation

/// The last step of an update.
public enum Install {
    /// Waits until replacing the app disturbs nobody, checks the new one again and calls `install`.
    /// Does nothing if auto-update is turned off meanwhile.
    @MainActor
    public static func whenAllowed(isEnabled: @MainActor () -> Bool, mayRestart: @MainActor () -> Bool, pause: Duration = .seconds(1),
                                   verify: @MainActor () async throws -> Void, install: @MainActor () throws -> Void) async throws {
        while isEnabled() {
            if mayRestart() {
                // Once more, because the wait may have been long.
                try await verify()
                // That took a moment too, and someone may have opened the window or turned auto-update off.
                if isEnabled(), mayRestart() { return try install() }
            }
            try await Task.sleep(for: pause)
        }
    }

    /// Swaps the app in one step. If that fails, the old one stays.
    public static func replace(_ installed: URL, with new: URL) throws {
        _ = try FileManager.default.replaceItemAt(installed, withItemAt: new)
    }
}
