import Darwin
import Foundation

/// The one folder where Diet puts every smaller copy: ~/Diet. Nothing that is already there is ever replaced.
public struct Output: Sendable {
    public let folder: URL
    /// Names tried before giving up: "logo.png", "logo 2.png" … "logo 1000.png".
    static let maxTries = 1000
    /// Bytes of a name, below the 255 that macOS allows, with room for " 1000.png".
    static let maxNameBytes = 200
    /// Begins with a dot, so Finder does not show it while it is being written.
    static let temporaryPrefix = ".diet-"

    public static let standard = Output(folder: URL.homeDirectory.appending(path: "Diet"))

    public init(folder: URL) { self.folder = folder }

    /// The folder as people write it, "~/Diet": the same path that the copies are written to.
    public var shownPath: String { Self.shown(folder, home: URL.homeDirectory) }

    static func shown(_ folder: URL, home: URL) -> String {
        var path = folder.standardizedFileURL.path(percentEncoded: false)
        while path.count > 1, path.hasSuffix("/") { path.removeLast() }
        let base = home.standardizedFileURL.path(percentEncoded: false)
        let prefix = base.hasSuffix("/") ? base : base + "/"
        return path.hasPrefix(prefix) ? "~/" + path.dropFirst(prefix.count) : path
    }

    /// The name of a dropped file, made safe: only its last part, without slashes, colons, control or direction
    /// characters and leading dots, not too long, and ending in ".png".
    public static func safeStem(of file: URL) -> String {
        var name = file.lastPathComponent
        if name.lowercased().hasSuffix(".png") { name.removeLast(4) }
        return clean(name)
    }

    /// The name of a dropped file as the window shows it: cleaned like the copy's name, with its extension.
    public static func displayName(of file: URL) -> String { clean(file.lastPathComponent) }

    private static func clean(_ name: String) -> String {
        let unwanted = CharacterSet.controlCharacters.union(.illegalCharacters).union(CharacterSet(charactersIn: "/:"))
            // Bidirectional and invisible formatting characters can make a name look like another one.
            .union(CharacterSet(charactersIn: "\u{200B}"..."\u{200F}")).union(CharacterSet(charactersIn: "\u{202A}"..."\u{202E}"))
            .union(CharacterSet(charactersIn: "\u{2066}"..."\u{2069}")).union(CharacterSet(charactersIn: "\u{FEFF}"))
        var stem = String(String.UnicodeScalarView(name.unicodeScalars.filter { !unwanted.contains($0) }))
        stem = stem.trimmingCharacters(in: .whitespaces)
        while stem.hasPrefix(".") { stem.removeFirst() }
        // Cut at a whole character.
        while stem.utf8.count > maxNameBytes { stem.removeLast() }
        stem = stem.trimmingCharacters(in: .whitespaces)
        return stem.isEmpty ? "image" : stem
    }

    static func name(_ stem: String, number: Int) -> String { number == 1 ? "\(stem).png" : "\(stem) \(number).png" }

    /// Writes `data` under the first free name and returns where. The folder is made, private to this person, if it is not there.
    public func save(_ data: Data, as stem: String) throws(Failure) -> URL {
        let directory = try open()
        defer { close(directory) }
        let temporary = Self.temporaryPrefix + UUID().uuidString
        // Gone after a success too: then it has its real name.
        defer { unlinkat(directory, temporary, 0) }
        try write(data, to: temporary, in: directory)
        for number in 1...Self.maxTries {
            let name = Self.name(stem, number: number)
            // Fails if the name is taken, also by a file that appeared a moment ago: nothing is replaced.
            if renameatx_np(directory, temporary, directory, name, UInt32(RENAME_EXCL)) == 0 { return folder.appending(path: name) }
            guard errno == EEXIST else { break }
        }
        throw .cannotSave
    }

    /// The folder itself, never a link in its place: a link could send the files anywhere.
    private func open() throws(Failure) -> Int32 {
        if mkdir(folder.path, 0o700) != 0, errno != EEXIST { throw .cannotSave }
        let directory = Darwin.open(folder.path, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
        guard directory >= 0 else { throw .cannotSave }
        return directory
    }

    private func write(_ data: Data, to name: String, in directory: Int32) throws(Failure) {
        let file = openat(directory, name, O_WRONLY | O_CREAT | O_EXCL | O_NOFOLLOW | O_CLOEXEC, 0o644)
        guard file >= 0 else { throw .cannotSave }
        defer { close(file) }
        let written = data.withUnsafeBytes { bytes -> Bool in
            guard let start = bytes.baseAddress else { return false }
            var at = 0
            while at < bytes.count {
                let count = Darwin.write(file, start + at, bytes.count - at)
                if count < 0, errno == EINTR { continue }
                guard count > 0 else { return false }
                at += count
            }
            return true
        }
        guard written, fsync(file) == 0 else { throw .cannotSave }
    }

    /// Temporary files that a crash or a full disk left behind. Only old ones: a fresh one may be written right now by a
    /// program that Claude started, and it lives only while it is written.
    public func removeLeftovers(olderThan age: TimeInterval = 600, now: Date = Date()) {
        var info = stat()
        guard lstat(folder.path, &info) == 0, info.st_mode & S_IFMT == S_IFDIR, let names = try? FileManager.default.contentsOfDirectory(atPath: folder.path) else { return }
        for name in names where name.hasPrefix(Self.temporaryPrefix) {
            let path = folder.appending(path: name).path
            var file = stat()
            guard lstat(path, &file) == 0, Double(file.st_mtimespec.tv_sec) < now.timeIntervalSince1970 - age else { continue }
            unlink(path)
        }
    }
}
