import Foundation

/// Something that went wrong, in words for the log.
public struct DietError: LocalizedError {
    public let errorDescription: String?
    public init(_ text: String) { errorDescription = text }
}
