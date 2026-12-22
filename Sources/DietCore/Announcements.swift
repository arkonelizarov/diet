/// What VoiceOver says by itself when a message appears in the window.
public struct Announcements {
    private var last: String?

    public init() {}

    /// The message, if it is new. The same one is said again only after it was gone.
    public mutating func next(_ message: String?) -> String? {
        defer { last = message }
        return message == last ? nil : message
    }
}
