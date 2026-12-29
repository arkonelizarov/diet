import Foundation

/// Something the window says in its drop area: a short title and, if needed, a line under it. A file it is about has a line of
/// its own above them: only that line is ever shortened, so a long name never hides what is said about it.
public struct Notice: Equatable, Sendable {
    /// The name of the file, or nil.
    public var file: String?
    /// Empty when the file and the line under it say everything.
    public var title: String
    public var detail: String?
    /// News, not a problem, such as a setting that was turned on.
    public var isGood = false
    /// A button under the line, such as "Show How".
    public var button: String?

    public init(_ title: String, detail: String? = nil, isGood: Bool = false, button: String? = nil) {
        self.title = title
        self.detail = detail
        self.isGood = isGood
        self.button = button
    }

    public init(file: String, title: String = "", detail: String? = nil) {
        self.file = file
        self.title = title
        self.detail = detail
    }

    /// Everything, for VoiceOver: "icon.png is already small. Nothing to slim down."
    public var spoken: String {
        let first = [file, title.isEmpty ? nil : title].compactMap { $0 }.joined(separator: " ")
        return [first.isEmpty ? nil : first, detail].compactMap { $0 }.joined(separator: ". ")
    }
}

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
    public private(set) var lastProblem: Notice?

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
            lastProblem = Notice(file: name, title: "is already small", detail: "Nothing to slim down.")
        case .failed(let failure):
            skipped += 1
            lastProblem = Notice(file: name, detail: failure.message)
        }
    }

    /// "3 of 10" for more files, the name for one.
    public func progress(of file: URL) -> String {
        total > 1 ? "\(min(finished + 1, total)) of \(total)" : Output.displayName(of: file)
    }

    /// How far the drop is, from 0 to 1.
    public var share: Double { total > 0 ? Double(finished) / Double(total) : 0 }

    /// What came out, or nil when nothing was saved.
    public var summary: Summary? {
        guard !saved.isEmpty else { return nil }
        let what = saved.count == 1 ? Output.displayName(of: saved[0]) : "\(saved.count) images"
        return Summary(what: what, before: Self.size(before), after: Self.size(after), percent: Self.saving(before: before, after: after),
                       lighter: "\(Self.size(before - after)) lighter", skipped: skipped)
    }

    /// The result of a drop, in the words and numbers the window shows.
    public struct Summary: Equatable, Sendable {
        /// The name of the one image, or "8 images".
        public var what: String
        public var before: String
        public var after: String
        /// "−61%"
        public var percent: String
        /// "11 KB lighter"
        public var lighter: String
        public var skipped: Int

        public init(what: String, before: String, after: String, percent: String, lighter: String, skipped: Int) {
            (self.what, self.before, self.after, self.percent, self.lighter, self.skipped) = (what, before, after, percent, lighter, skipped)
        }

        /// "zoyk-t.png · 11 KB lighter", or "8 images · 2.4 MB lighter · 2 skipped".
        public var caption: String { what + rest }

        /// " · 11 KB lighter · 2 skipped": the part after the name, which the window never shortens.
        public var rest: String { ([""] + [lighter] + (skipped > 0 ? ["\(skipped) skipped"] : [])).joined(separator: " · ") }

        public var spoken: String {
            let share = percent.replacingOccurrences(of: "−", with: "").replacingOccurrences(of: "%", with: " percent")
            return "\(what): \(share) lighter, from \(before) to \(after)." + (skipped > 0 ? " \(skipped) skipped." : "")
        }
    }

    /// When nothing was saved: why, for one file, and how many, for more.
    public var nothingSaved: Notice? {
        guard saved.isEmpty, skipped > 0 else { return nil }
        if total == 1 { return lastProblem }
        return Notice("All \(skipped) files were skipped", detail: "Not PNG, or already small.")
    }

    /// English, like the rest of the window, with the decimal mark of the Mac's region.
    static var locale: Locale { Locale(languageCode: .english, languageRegion: Locale.current.region) }

    /// "−72%", without a space before the sign in any region.
    public static func saving(before: Int, after: Int) -> String {
        guard before > 0 else { return "" }
        let share = Double(before - after) / Double(before) * 100
        return "−\(Int(share.rounded()))%"
    }

    /// "7 KB", "820 KB", "1.4 MB", as Finder writes sizes: 1000 bytes to a kilobyte.
    public static func size(_ bytes: Int) -> String {
        let bytes = Double(max(bytes, 0))
        func number(_ value: Double, _ digits: Int) -> String { value.formatted(.number.precision(.fractionLength(0...digits)).locale(locale)) }
        switch bytes {
        case ..<1000: return "\(Int(bytes)) bytes"
        case ..<999_500: return "\(number((bytes / 1000).rounded(), 0)) KB"
        case ..<999_950_000: return "\(number(bytes / 1_000_000, 1)) MB"
        default: return "\(number(bytes / 1_000_000_000, 1)) GB"
        }
    }
}

/// What is being dragged over the window, judged by the names of the files only: nothing is read from them while they are
/// dragged. Every file is checked again when it is compressed.
public enum DropCheck: Equatable, Sendable {
    /// All of them look like PNG.
    case all(Int)
    /// Some do.
    case some(Int, of: Int)
    /// None does. The kind of the first file, such as "JPG", if it has a short one.
    case none(kind: String?)

    public init(_ files: [URL]) {
        let pngs = files.filter(Self.looksLikePNG).count
        if pngs == 0 {
            // Cleaned like names, so no invisible mark turns the text around.
            let ending = files.first?.pathExtension ?? ""
            let kind = ending.isEmpty ? "" : Output.displayName(of: URL(filePath: ending)).uppercased()
            self = .none(kind: (1...5).contains(kind.count) ? kind : nil)
        } else if pngs == files.count {
            self = .all(pngs)
        } else {
            self = .some(pngs, of: files.count)
        }
    }

    public static func looksLikePNG(_ file: URL) -> Bool { file.pathExtension.lowercased() == "png" }

    public var accepts: Bool { if case .none = self { false } else { true } }

    public var notice: Notice {
        switch self {
        case .all(1): Notice("Let go", detail: "This PNG is ready for its diet.")
        case .all(let count): Notice("Let go", detail: "These \(count) PNGs are ready for their diet.")
        case .some(let pngs, let count): Notice("\(pngs) of \(count) will do", detail: "Only PNGs go on this diet. The rest stay as they are.")
        case .none(let kind?): Notice("\(kind)? Not on this diet", detail: "Diet takes PNG images only.")
        case .none(nil): Notice("Not on this diet", detail: "Diet takes PNG images only.")
        }
    }
}
