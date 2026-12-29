import Darwin
import Foundation

/// What Diet compressed lately, for Claude. Kept only while Claude access is on, and erased when it is turned off.
///
/// Each entry holds the time, the original's name without its folder, where the copy went, the sizes and the result. Never
/// the folder of the original or anything from inside a file. At most 200 entries and 30 days.
public struct History: Sendable {
    public struct Entry: Codable, Equatable, Sendable {
        public enum Result: String, Codable, Sendable { case saved, alreadySmall = "already_small", failed }

        public var when: Date
        public var name: String
        public var result: Result
        /// The full path of the copy.
        public var copy: String?
        public var before: Int?
        public var after: Int?
        /// Why it failed, as the window says it.
        public var reason: String?

        public init(when: Date, name: String, result: Result, copy: String? = nil, before: Int? = nil, after: Int? = nil, reason: String? = nil) {
            (self.when, self.name, self.result, self.copy, self.before, self.after, self.reason) = (when, name, result, copy, before, after, reason)
        }

        /// One finished file.
        public init(_ result: Job.Result, for file: URL, when: Date = Date()) {
            let name = Output.displayName(of: file)
            switch result {
            case .saved(let copy, let before, let after): self.init(when: when, name: name, result: .saved, copy: copy.path, before: before, after: after)
            case .alreadySmall: self.init(when: when, name: name, result: .alreadySmall)
            case .failed(let failure): self.init(when: when, name: name, result: .failed, reason: failure.message)
            }
        }
    }

    public static let most = 200
    public static let days = 30
    /// A larger file is not read: it was not written by Diet.
    static let maxBytes = 256 * 1024

    public let folder: URL
    var file: URL { folder.appending(path: "history.json") }
    var lock: URL { folder.appending(path: "history.lock") }

    public init(folder: URL) { self.folder = folder }

    /// `~/Library/Application Support/co.superdone.diet`.
    public static func standard(bundleID: String) -> History {
        History(folder: URL.homeDirectory.appending(path: "Library/Application Support").appending(path: bundleID))
    }

    /// Newest first, without what is too old.
    public func entries(now: Date = Date()) -> [Entry] { Self.fresh(read(), now: now).reversed() }

    /// Adds one under the lock, reading the list again first: the app or another program may have added one meanwhile.
    /// `isAllowed` is asked under the lock, right before writing: access may have been turned off, and the list erased,
    /// while the image was compressed.
    @discardableResult
    public func add(_ entry: Entry, now: Date = Date(), isAllowed: () -> Bool = { true }) -> Bool {
        guard isFolder || isAllowed(), makeFolder(), let held = FileLock(lock) else { return false }
        defer { withExtendedLifetime(held) {} }
        guard isAllowed() else { return false }
        let list = Self.fresh(read() + [entry], now: now)
        return write(list)
    }

    /// When Claude access is turned off.
    @discardableResult
    public func erase() -> Bool {
        guard isFolder else { return true }
        guard let held = FileLock(lock) else { return false }
        defer { withExtendedLifetime(held) {} }
        return unlink(file.path) == 0 || errno == ENOENT
    }

    /// The last 200, of the last 30 days, oldest first. One from the future does not count either: the clock was wrong.
    static func fresh(_ list: [Entry], now: Date) -> [Entry] {
        let oldest = now.addingTimeInterval(-Double(days) * 86_400), newest = now.addingTimeInterval(86_400)
        return Array(list.filter { $0.when >= oldest && $0.when <= newest }.suffix(most))
    }

    // MARK: - The file

    private var isFolder: Bool {
        var info = stat()
        return lstat(folder.path, &info) == 0 && info.st_mode & S_IFMT == S_IFDIR
    }

    private func makeFolder() -> Bool {
        if mkdir(folder.path, 0o700) != 0, errno != EEXIST { return false }
        return isFolder
    }

    /// Nothing, a damaged file or one that is too large reads as an empty list, and the next entry replaces it.
    private func read() -> [Entry] {
        let handle = open(file.path, O_RDONLY | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC)
        guard handle >= 0 else { return [] }
        defer { close(handle) }
        var info = stat()
        guard fstat(handle, &info) == 0, info.st_mode & S_IFMT == S_IFREG, info.st_size <= Self.maxBytes,
              let data = try? FileHandle(fileDescriptor: handle, closeOnDealloc: false).read(upToCount: Self.maxBytes + 1),
              data.count <= Self.maxBytes else { return [] }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .secondsSince1970
        return (try? decoder.decode([Entry].self, from: data)) ?? []
    }

    /// Written whole beside the old one, then put in its place in one step.
    private func write(_ list: [Entry]) -> Bool {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .secondsSince1970
        guard let data = try? encoder.encode(list) else { return false }
        let temporary = folder.appending(path: ".history-" + UUID().uuidString)
        let handle = open(temporary.path, O_WRONLY | O_CREAT | O_EXCL | O_NOFOLLOW | O_CLOEXEC, 0o600)
        guard handle >= 0 else { return false }
        let written = (try? FileHandle(fileDescriptor: handle, closeOnDealloc: false).write(contentsOf: data)) != nil && fsync(handle) == 0
        close(handle)
        guard written, rename(temporary.path, file.path) == 0 else {
            unlink(temporary.path)
            return false
        }
        return true
    }
}
