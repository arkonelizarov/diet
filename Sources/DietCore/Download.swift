import Foundation

/// Gets a new version from GitHub. Nothing here is trusted yet: the signature is checked afterwards.
public enum Download {
    /// Keeps no cache or cookies on the Mac.
    public static var settings: URLSessionConfiguration {
        let settings = URLSessionConfiguration.ephemeral
        // Ten minutes for a whole answer, so a slow download cannot keep an update waiting for days.
        settings.timeoutIntervalForResource = 600
        return settings
    }

    private static func request(_ url: URL) -> URLRequest {
        // Otherwise an answer up to a minute old may come from the cache.
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData)
        request.httpShouldHandleCookies = false
        // Packed on the way, a file would have another size than announced.
        request.setValue("identity", forHTTPHeaderField: "Accept-Encoding")
        return request
    }

    /// Asks github.com and not api.github.com, which allows 60 questions an hour to everybody behind one address together.
    public static func latest(of repository: String, session: URLSession) async throws -> Release {
        var request = request(try Release.latest(of: repository))
        request.httpMethod = "HEAD"
        let (bytes, response) = try await session.bytes(for: request, delegate: Redirects { _ in false })
        bytes.task.cancel()
        guard let response = response as? HTTPURLResponse, response.statusCode == 302,
              let location = response.value(forHTTPHeaderField: "Location") else { throw DietError("GitHub did not answer.") }
        return try Release(location: location, repository: repository)
    }

    static func file(_ url: URL, session: URLSession) async throws -> Data {
        let (bytes, response) = try await session.bytes(for: request(url), delegate: Redirects { $0.scheme == "https" })
        // Leaving early, for any reason, also ends the download.
        defer { bytes.task.cancel() }
        guard let response = response as? HTTPURLResponse, response.statusCode == 200 else { throw DietError("GitHub did not answer.") }
        guard let size = response.value(forHTTPHeaderField: "Content-Length").flatMap({ Int($0) }), (1...Release.maxSize).contains(size) else {
            throw DietError("The download has a wrong size.")
        }
        let data = try await Data(bytes, limit: size)
        guard data.count == size else { throw DietError("The download failed.") }
        return data
    }

    /// Returns the app inside `folder`.
    public static func app(_ release: Release, session: URLSession, to folder: URL) async throws -> URL {
        let zip = try await file(release.zip, session: session)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let file = folder.appending(path: "Diet.zip")
        try zip.write(to: file)
        let unpacked = folder.appending(path: "unpacked")
        try await Unpack.zip(file, to: unpacked, maxSize: Release.maxSize)
        return try onlyApp(in: unpacked)
    }

    /// The app itself and nothing next to it. A link could lead to another app on this Mac.
    static func onlyApp(in folder: URL) throws -> URL {
        guard try names(in: folder) == ["Diet.app"],
              let app = Unpack.app(named: "Diet.app", in: folder) else {
            throw DietError("The download is not a Diet app.")
        }
        return app
    }
}

/// Every name in a folder. Not `FileManager`: it does not tell about names that begin with "._".
private func names(in folder: URL) throws -> [String] {
    guard let stream = opendir(folder.path) else { throw DietError("Could not read the download.") }
    defer { closedir(stream) }
    var names: [String] = []
    while let entry = readdir(stream) {
        names.append(withUnsafePointer(to: &entry.pointee.d_name) { $0.withMemoryRebound(to: CChar.self, capacity: Int(entry.pointee.d_namlen) + 1) { String(cString: $0) } })
    }
    return names.filter { $0 != "." && $0 != ".." }
}

/// Decides whether to go where an answer sends us. If not, that answer is the last one.
final class Redirects: NSObject, URLSessionTaskDelegate {
    private let mayFollow: @Sendable (URL) -> Bool

    init(_ mayFollow: @escaping @Sendable (URL) -> Bool) { self.mayFollow = mayFollow }

    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest) async -> URLRequest? {
        request.url.map(mayFollow) == true ? request : nil
    }
}
