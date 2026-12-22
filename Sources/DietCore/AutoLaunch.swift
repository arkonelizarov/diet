/// Opening the app at login, as macOS sees it.
public protocol LoginItem {
    var state: LoginItemState { get }
    func turnOn() throws
    func turnOff() throws
}

public enum LoginItemState: Sendable {
    case on, off
    /// Turned off in System Settings. Only the user can turn it on again, and only there.
    case needsApproval
}

public enum AutoLaunch {
    private static let key = "autoLaunch"

    /// Turns it on at the very first start, and never again: after that the user decides, here or in System Settings.
    /// A start from a disk image does not count, because macOS would look for the app there at login.
    /// Returns what to tell the user, or nil.
    public static func firstStart(_ store: any SettingsStore, _ item: some LoginItem, app: String, isPassing: Bool) -> String? {
        guard !isPassing, store.object(forKey: key) == nil else { return nil }
        store.set(true, forKey: key)
        return set(true, item, app: app)
    }

    /// Keeps what the user chose in the window. Turned on from a disk image, it is turned on once more after the move.
    public static func remember(_ on: Bool, in store: any SettingsStore, isPassing: Bool) {
        if on, isPassing { store.removeObject(forKey: key) } else { store.set(on, forKey: key) }
    }

    /// Returns what to tell the user when macOS refuses, or nil.
    public static func set(_ on: Bool, _ item: some LoginItem, app: String) -> String? {
        var hasFailed = false
        do {
            // Also before turning it on: a login item that is there already may lead to a disk image that was ejected.
            if item.state == .on { try item.turnOff() }
            if on { try item.turnOn() }
        } catch {
            hasFailed = true
        }
        // macOS reports an error in this case too, but what to do about it helps more.
        if on, item.state == .needsApproval { return "Allow \(app) in System Settings → General → Login Items." }
        return hasFailed || (item.state == .on) != on ? "Could not change Auto-launch." : nil
    }
}
