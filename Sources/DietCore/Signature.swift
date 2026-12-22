import Foundation

/// What macOS must confirm about a downloaded app before it may replace this one.
public enum Signature {
    /// Signed with the team's Developer ID, notarized by Apple, and with this bundle identifier.
    public static func requirement(identifier: String, team: String) -> String {
        "anchor apple generic and identifier \"\(identifier)\" and certificate leaf[subject.OU] = \"\(team)\""
            + " and certificate 1[field.1.2.840.113635.100.6.2.6] exists and notarized"
    }
}
