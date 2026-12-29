import Foundation

/// One dropped file, from reading it to the copy in ~/Diet.
public enum Job {
    public enum Result: Equatable, Sendable {
        case saved(URL, before: Int, after: Int)
        case alreadySmall
        case failed(Failure)
    }

    /// More files at once than this are left out.
    public static let maxWaiting = 100
    /// One image never takes longer.
    public static let timeout: Duration = .seconds(60)

    public static func run(_ file: URL, output: Output, timeout: Duration = timeout) async -> Result {
        do {
            let data = try read(file)
            let outcome = try await withLimit(timeout) { try Compressor.compress(data, check: { try Task.checkCancellation() }) }
            switch outcome {
            case .alreadySmall: return .alreadySmall
            case .smaller(let smaller):
                let saved = try output.save(smaller, as: Output.safeStem(of: file))
                return .saved(saved, before: data.count, after: smaller.count)
            }
        } catch let failure as Failure {
            return .failed(failure)
        } catch {
            // Only a failure to compress can be left: the writer's own checks.
            return .failed(.damaged)
        }
    }

    /// Only a file, and no more of it than an image may have. Opened once, without following a link in its last part, and
    /// checked and read through the same opening, so that nothing can be put in its place between the two.
    static func read(_ file: URL) throws(Failure) -> Data {
        // Not blocking, so that a pipe in its place cannot keep it waiting.
        let handle = open(file.path, O_RDONLY | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC)
        guard handle >= 0 else { throw errno == EACCES || errno == EPERM ? .damaged : .notPNG }
        defer { close(handle) }
        var info = stat()
        guard fstat(handle, &info) == 0, info.st_mode & S_IFMT == S_IFREG else { throw .notPNG }
        guard info.st_size <= Picture.maxBytes else { throw .tooLarge }
        guard let data = try? FileHandle(fileDescriptor: handle, closeOnDealloc: false).read(upToCount: Picture.maxBytes + 1) else { throw .damaged }
        // It may have grown since it was looked at.
        guard data.count <= Picture.maxBytes else { throw .tooLarge }
        return data
    }

    /// Runs `work` off the main thread and stops it after `limit`.
    static func withLimit<Value: Sendable>(_ limit: Duration, _ work: @escaping @Sendable () throws -> Value) async throws -> Value {
        try await withThrowingTaskGroup(of: Value?.self) { group in
            group.addTask { try work() }
            group.addTask {
                try await Task.sleep(for: limit)
                return nil
            }
            defer { group.cancelAll() }
            guard let first = try await group.next(), let value = first else { throw Failure.tooSlow }
            return value
        }
    }
}
