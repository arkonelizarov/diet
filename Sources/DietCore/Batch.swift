import Foundation

/// The files of one drop, and more dropped while they are compressed, until the queue is empty.
public struct Batch: Sendable, Equatable {
    /// How many files were dropped.
    public private(set) var total = 0
    /// How many are finished, whatever came out.
    public private(set) var finished = 0
    /// The new copies, in the order they were made.
    public private(set) var saved: [URL] = []
    public private(set) var before = 0
    public private(set) var after = 0
    /// Not PNG, already small, damaged or too large.
    public private(set) var skipped = 0
    /// Why the last skipped file was skipped, for a single file. Names are cleaned, so no invisible mark turns the text around.
    public private(set) var lastProblem: String?

    public init() {}

    public mutating func add(_ count: Int) { total += count }

    public mutating func record(_ result: Job.Result, for file: URL) {
        let name = Output.displayName(of: file)
        finished += 1
        switch result {
        case .saved(let url, let old, let new):
            saved.append(url)
            before += old
            after += new
        case .alreadySmall:
            skipped += 1
            lastProblem = "\(name) is already small."
        case .failed(let failure):
            skipped += 1
            lastProblem = "\(name): \(failure.message)"
        }
    }

    /// "Compressing logo.png…" for one file, "Compressing 3 of 10…" for more.
    public func progress(of file: URL) -> String {
        total > 1 ? "Compressing \(min(finished + 1, total)) of \(total)…" : "Compressing \(Output.displayName(of: file))…"
    }

    /// What came out, or nil when nothing was saved.
    public var summary: String? {
        guard !saved.isEmpty else { return nil }
        let what = saved.count == 1 ? Output.displayName(of: saved[0]) : "\(saved.count) images"
        var text = "\(what) \(Self.saving(before: before, after: after)), \(Self.size(before - after)) less"
        if skipped > 0 { text += "\n\(skipped) skipped" }
        return text
    }

    /// The message when nothing was saved: why, for one file, and how many, for more.
    public var nothingSaved: String? {
        guard saved.isEmpty, skipped > 0 else { return nil }
        if total == 1 { return lastProblem }
        return "All \(skipped) files were skipped: not PNG or already small."
    }

    /// English, like the rest of the window, with the numbers written as in the Mac's region.
    static var locale: Locale { Locale(languageCode: .english, languageRegion: Locale.current.region) }

    /// "−72%"
    public static func saving(before: Int, after: Int) -> String {
        guard before > 0 else { return "" }
        let share = Double(before - after) / Double(before)
        return "−" + share.formatted(.percent.precision(.fractionLength(0)).locale(locale))
    }

    /// "340 KB", as Finder writes sizes.
    public static func size(_ bytes: Int) -> String {
        Int64(max(bytes, 0)).formatted(.byteCount(style: .file).locale(locale))
    }
}
