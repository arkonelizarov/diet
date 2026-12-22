import XCTest
@testable import DietCore

/// Waits for the end, but not forever. `waitUntilExit` sometimes never returns after an `await`.
func finish(_ process: Process) -> Bool {
    for _ in 0..<6000 where process.isRunning { usleep(10_000) }
    return !process.isRunning
}

/// Answers instead of the network. An address without an answer does not exist.
private final class FakeGitHub: URLProtocol {
    struct Answer { var status = 200; var headers: [String: String] = [:]; var body = Data(); var breaks: URLError.Code? }
    // Safe: a test sets these before its request and reads them after the answer, and the tests of a class run one after another.
    nonisolated(unsafe) static var answers: [String: Answer] = [:]
    nonisolated(unsafe) static var asked: [URLRequest] = []

    static var session: URLSession {
        let settings = Download.settings
        settings.protocolClasses = [FakeGitHub.self]
        return URLSession(configuration: settings)
    }

    /// A file with the size that a server announces for it.
    static func file(_ body: Data, size: Int? = nil) -> Answer { Answer(headers: ["Content-Length": String(size ?? body.count)], body: body) }
    static func redirect(_ to: String, status: Int = 302) -> Answer { Answer(status: status, headers: ["Location": to]) }

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() {}
    override func startLoading() {
        Self.asked.append(request)
        let answer = Self.answers[request.url!.absoluteString] ?? Answer(status: 404)
        if answer.breaks == nil || !answer.body.isEmpty {
            let response = HTTPURLResponse(url: request.url!, statusCode: answer.status, httpVersion: nil, headerFields: answer.headers)!
            if (300..<400).contains(answer.status), let place = answer.headers["Location"], let url = URL(string: place, relativeTo: request.url) {
                var next = request
                next.url = url.absoluteURL
                client?.urlProtocol(self, wasRedirectedTo: next, redirectResponse: response)
                // What follows is only seen if nobody goes to the new address.
            }
            client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: answer.body)
        }
        if let code = answer.breaks { client?.urlProtocol(self, didFailWithError: URLError(code)) } else { client?.urlProtocolDidFinishLoading(self) }
    }
}

/// The same numbers again for the same seed, so that a failure can be repeated.
struct Dice: RandomNumberGenerator {
    var state: UInt64
    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }

    /// Changes, drops or repeats some bytes.
    mutating func damage(_ data: Data) -> Data {
        var bytes = [UInt8](data)
        for _ in 0..<Int.random(in: 1...6, using: &self) where !bytes.isEmpty {
            let place = Int.random(in: bytes.indices, using: &self)
            switch Int.random(in: 0...3, using: &self) {
            case 0: bytes[place] = .random(in: 0...255, using: &self)
            case 1: bytes.removeSubrange(place..<min(bytes.count, place + .random(in: 1...9, using: &self)))
            case 2: bytes.insert(contentsOf: bytes[place..<min(bytes.count, place + 9)], at: place)
            default: bytes.removeSubrange(place...)
            }
        }
        return Data(bytes)
    }
}

final class UpdateTests: XCTestCase {
    private let files = FileManager.default
    private var folder = URL(filePath: "/")

    override func setUpWithError() throws {
        folder = files.temporaryDirectory.appending(path: "DietTests-\(UUID().uuidString)")
        try files.createDirectory(at: folder, withIntermediateDirectories: true)
    }

    override func tearDown() {
        FakeGitHub.answers = [:]
        FakeGitHub.asked = []
        Unpack.remove(folder)
    }

    /// A folder that looks like an app.
    @discardableResult
    private func makeApp(_ path: String, _ content: Data = Data("new".utf8)) throws -> URL {
        let app = folder.appending(path: path)
        try files.createDirectory(at: app, withIntermediateDirectories: true)
        try content.write(to: app.appending(path: "content"))
        return app
    }

    private func pack(_ app: URL, keepParent: Bool = true) throws -> Data {
        let zip = folder.appending(path: UUID().uuidString + ".zip"), ditto = Process()
        ditto.executableURL = URL(filePath: "/usr/bin/ditto")
        ditto.arguments = ["-c", "-k", "--norsrc", "--noextattr"] + (keepParent ? ["--keepParent"] : []) + [app.path, zip.path]
        try ditto.run()
        XCTAssertTrue(finish(ditto))
        return try Data(contentsOf: zip)
    }

    private func content(_ app: URL) -> String? { try? String(contentsOf: app.appending(path: "content"), encoding: .utf8) }

    private func fails<T>(_ what: String, _ action: () async throws -> T) async {
        do {
            _ = try await action()
            XCTFail("\(what) must fail")
        } catch {}
    }

    // MARK: - Download

    private let latest = "https://github.com/a/b/releases/latest", tag = "https://github.com/a/b/releases/tag/v9.0.0"
    private let zipped = "https://github.com/a/b/releases/download/v9.0.0/Diet.zip", server = "https://files.example.com/1"

    private func find() async throws -> Release { try await Download.latest(of: "a/b", session: FakeGitHub.session) }

    private func download() async throws -> URL {
        try await Download.app(Release(location: tag, repository: "a/b"), session: FakeGitHub.session, to: folder.appending(path: "update"))
    }

    func testFindsTheLatestReleaseWithoutGoingThere() async throws {
        FakeGitHub.answers = [latest: FakeGitHub.redirect(tag), tag: .init()]
        let release = try await find()
        XCTAssertEqual(release.version, Version("9.0.0"))
        XCTAssertEqual(release.zip.absoluteString, zipped)
        XCTAssertEqual(FakeGitHub.asked.map { "\($0.httpMethod ?? "") \($0.url!.absoluteString)" }, ["HEAD " + latest])
    }

    func testRefusesAnyOtherAnswer() async {
        for (what, answer) in [
            ("No network", FakeGitHub.Answer(breaks: .notConnectedToInternet)),
            ("A limit", .init(status: 403)),
            ("A page", .init(status: 200, headers: ["Location": tag])),
            ("Another kind of redirect", FakeGitHub.redirect(tag, status: 301)),
            ("No address", .init(status: 302)),
            ("Another repository", FakeGitHub.redirect("https://github.com/a/c/releases/tag/v9.0.0")),
        ] {
            FakeGitHub.answers = [latest: answer, tag: .init()]
            await fails(what) { try await self.find() }
        }
    }

    func testDownloadsAndUnpacksTheApp() async throws {
        let zip = try pack(makeApp("source/Diet.app"))
        FakeGitHub.answers = [zipped: FakeGitHub.redirect(server), server: FakeGitHub.file(zip)]
        let app = try await download()
        XCTAssertEqual(content(app), "new")
    }

    func testRefusesABrokenDownload() async throws {
        let zip = try pack(makeApp("source/Diet.app")), size = zip.count, insecure = "http://files.example.com/1"
        for (what, answer) in [
            ("No network", FakeGitHub.Answer(breaks: .notConnectedToInternet)),
            ("A lost connection", .init(headers: ["Content-Length": "\(size)"], body: zip.prefix(size / 2), breaks: .networkConnectionLost)),
            ("A page that is not there", .init(status: 404, headers: ["Content-Length": "\(size)"], body: zip)),
            ("An insecure address", FakeGitHub.redirect(insecure)),
            ("No size", .init(body: zip)),
            ("No number", .init(headers: ["Content-Length": "many"], body: zip)),
            ("Size zero", FakeGitHub.file(zip, size: 0)),
            ("A size below zero", FakeGitHub.file(zip, size: -1)),
            ("A size above the limit", FakeGitHub.file(zip, size: Release.maxSize + 1)),
            ("Fewer bytes", FakeGitHub.file(zip, size: size + 1)),
            ("More bytes", FakeGitHub.file(zip + [0], size: size)),
            ("No zip", FakeGitHub.file(Data(count: size))),
        ] {
            FakeGitHub.answers = [zipped: answer, insecure: FakeGitHub.file(zip)]
            await fails(what) { try await self.download() }
        }
    }

    func testLeavesADownloadOfAWrongSizeUnread() async {
        // Unread, the lost connection is never noticed.
        FakeGitHub.answers = [zipped: .init(headers: ["Content-Length": "\(Release.maxSize + 1)"], body: Data(count: 1000), breaks: .networkConnectionLost)]
        do {
            _ = try await download()
            XCTFail("It must fail")
        } catch { XCTAssertEqual((error as? DietError)?.localizedDescription, "The download has a wrong size.") }
    }

    func testTakesOnlyTheAppAlone() throws {
        let alone = folder.appending(path: "alone"), more = folder.appending(path: "more"), link = folder.appending(path: "link"), file = folder.appending(path: "file")
        try makeApp("alone/Diet.app")
        XCTAssertNoThrow(try Download.onlyApp(in: alone))
        try makeApp("more/Diet.app")
        // Files with the last name are not shown by `FileManager`.
        for other in ["Other.app", ".hidden", "._hidden"] {
            let place = more.appending(path: other)
            try Data().write(to: place)
            XCTAssertThrowsError(try Download.onlyApp(in: more), other)
            try files.removeItem(at: place)
        }
        XCTAssertNoThrow(try Download.onlyApp(in: more))
        for empty in [link, file] { try files.createDirectory(at: empty, withIntermediateDirectories: true) }
        XCTAssertThrowsError(try Download.onlyApp(in: link))
        try files.createSymbolicLink(at: link.appending(path: "Diet.app"), withDestinationURL: alone.appending(path: "Diet.app"))
        XCTAssertThrowsError(try Download.onlyApp(in: link))
        try Data().write(to: file.appending(path: "Diet.app"))
        XCTAssertThrowsError(try Download.onlyApp(in: file))
    }

    // MARK: - Unpack

    private func unpack(_ zip: URL, _ name: String, maxSize: Int = 3_000_000, timeout: Duration = .seconds(60)) async -> Unpack.Failure? {
        let ended = XCTestExpectation(description: name), to = folder.appending(path: name)
        let work = Task.detached { () -> Unpack.Failure? in
            defer { ended.fulfill() }
            do { try await Unpack.zip(zip, to: to, maxSize: maxSize, timeout: timeout) } catch { return error as? Unpack.Failure }
            return nil
        }
        // A limit of its own: if unpacking ever hangs again, the test must fail and not hang too.
        guard await XCTWaiter().fulfillment(of: [ended], timeout: 30) == .completed else {
            XCTFail("Unpacking hangs")
            return nil
        }
        return await work.value
    }

    func testUnpacksOnlyWithinItsLimits() async throws {
        let data = try pack(makeApp("Some.app", Data(count: 3_000_000))), zip = folder.appending(path: "Some.zip")
        // The archive itself is tiny: only its contents are large.
        XCTAssertLessThan(data.count, 100_000)
        try data.write(to: zip)
        var failure = await unpack(zip, "good")
        XCTAssertNil(failure)
        XCTAssertTrue(files.fileExists(atPath: folder.appending(path: "good/Some.app/content").path))
        failure = await unpack(zip, "large", maxSize: 2_999_999)
        XCTAssertEqual(failure, .tooLarge)
        try Data("no zip".utf8).write(to: zip)
        failure = await unpack(zip, "bad")
        XCTAssertEqual(failure, .damaged)
        // Nobody ever writes to this pipe, so reading it never ends by itself.
        let pipe = folder.appending(path: "Never.zip")
        XCTAssertEqual(mkfifo(pipe.path, 0o600), 0)
        failure = await unpack(pipe, "slow", timeout: .milliseconds(200))
        XCTAssertEqual(failure, .tooSlow)
    }

    private func run(_ tool: String, _ arguments: String..., in place: URL? = nil) throws {
        let process = Process()
        process.executableURL = URL(filePath: tool)
        process.arguments = arguments
        process.currentDirectoryURL = place
        try process.run()
        guard finish(process) else { return XCTFail("\(tool) does not end") }
        XCTAssertEqual(process.terminationStatus, 0, tool)
    }

    func testCountsHiddenDataAndIgnoresRulesOfTheArchive() async throws {
        let inner = folder.appending(path: "inner"), kept = inner.appending(path: "kept"), file = inner.appending(path: "file")
        let zip = folder.appending(path: "hidden.zip"), small = folder.appending(path: "small"), out = folder.appending(path: "out")
        defer { try? run("/bin/chmod", "-R", "-N", folder.path) }
        try files.createDirectory(at: kept, withIntermediateDirectories: true)
        try Data("x".utf8).write(to: file)
        try Data("x".utf8).write(to: kept.appending(path: "file"))
        try Data(count: 3_000_000).write(to: file.appending(path: "..namedfork/rsrc"))
        try run("/bin/chmod", "+a", "everyone deny delete,delete_child,writesecurity", kept.path)
        try run("/usr/bin/ditto", "-c", "-k", "--rsrc", "--acl", "--sequesterRsrc", inner.path, zip.path)
        var failure = await unpack(zip, "small", maxSize: 1_000_000)
        XCTAssertEqual(failure, .tooLarge)
        Unpack.remove(small)
        XCTAssertFalse(files.fileExists(atPath: small.path))
        // Without the limit in the way, the rules must not survive either.
        failure = await unpack(zip, "out", maxSize: 10_000_000)
        XCTAssertNil(failure)
        XCTAssertTrue(files.fileExists(atPath: out.appending(path: "kept/file").path))
        Unpack.remove(out)
        XCTAssertFalse(files.fileExists(atPath: out.path))
    }

    /// `FileManager` does not tell about files with such names.
    func testCountsAndRemovesWhatMacOSDoesNotShow() async throws {
        let inner = folder.appending(path: "inner"), locked = inner.appending(path: "._locked"), out = folder.appending(path: "out")
        try files.createDirectory(at: locked, withIntermediateDirectories: true)
        try Data(count: 3_000_000).write(to: inner.appending(path: "._large"))
        try Data("x".utf8).write(to: locked.appending(path: "file"))
        let large = folder.appending(path: "large.zip"), closed = folder.appending(path: "closed.zip")
        try run("/usr/bin/zip", "-q", large.path, "._large", in: inner)
        var failure = await unpack(large, "small", maxSize: 1_000_000)
        XCTAssertEqual(failure, .tooLarge)
        failure = await unpack(large, "exact", maxSize: 3_000_000)
        XCTAssertNil(failure)
        try files.setAttributes([.posixPermissions: 0o300], ofItemAtPath: locked.path)
        try run("/usr/bin/zip", "-q", closed.path, "._locked", "._locked/file", in: inner)
        failure = await unpack(closed, "out", maxSize: 3_000_000)
        XCTAssertEqual(failure, .damaged)
        Unpack.remove(out)
        XCTAssertFalse(files.fileExists(atPath: out.path))
    }

    func testRefusesAndRemovesALockedFolder() async throws {
        let inner = folder.appending(path: "inner"), locked = inner.appending(path: "locked"), zip = folder.appending(path: "locked.zip")
        try files.createDirectory(at: locked, withIntermediateDirectories: true)
        try Data(count: 100_000).write(to: locked.appending(path: "large"))
        try files.setAttributes([.posixPermissions: 0o300], ofItemAtPath: locked.path)
        // Named one by one, because the folder cannot be listed.
        try run("/usr/bin/zip", "-q", zip.path, "locked", "locked/large", in: inner)
        // Nobody can see how large it is, so it must not pass as small.
        let failure = await unpack(zip, "out", maxSize: 1000), out = folder.appending(path: "out")
        XCTAssertEqual(failure, .damaged)
        XCTAssertTrue(files.fileExists(atPath: out.path))
        Unpack.remove(out)
        XCTAssertFalse(files.fileExists(atPath: out.path))
    }

    /// Waiting for a stopped unpacker once hung now and then, and no update came any more until Diet was started again.
    func testNeverHangsAfterStopping() async {
        let pipe = folder.appending(path: "Never.zip"), folder = folder
        XCTAssertEqual(mkfifo(pipe.path, 0o600), 0)
        // One thread stays free, so that the test can end even if all others hang.
        let count = max(1, min(4, ProcessInfo.processInfo.activeProcessorCount - 1))
        let lanes = (0..<count).map { lane in
            let ended = expectation(description: "Lane \(lane)")
            Task.detached {
                for round in 0..<300 / count {
                    try? await Unpack.zip(pipe, to: folder.appending(path: "\(lane)-\(round)"), maxSize: 1000, timeout: .milliseconds(5))
                }
                ended.fulfill()
            }
            return ended
        }
        await fulfillment(of: lanes, timeout: 60)
    }

    /// A zip with one stored file whose name leads out of the folder.
    func testWritesNothingOutsideItsFolder() async throws {
        let name = Data("../outside".utf8), text = Data("x".utf8)
        func bytes(_ numbers: [(Int, Int)]) -> Data { Data(numbers.flatMap { value, count in (0..<count).map { UInt8(truncatingIfNeeded: value >> ($0 * 8)) } }) }
        let facts = [(10, 2), (0, 2), (0, 2), (0, 2), (0x21, 2), (0x8CDC_1683, 4), (1, 4), (1, 4), (name.count, 2), (0, 2)]
        let file = bytes([(0x0403_4B50, 4)] + facts) + name + text
        let list = bytes([(0x0201_4B50, 4), (20, 2)] + facts + [(0, 2), (0, 2), (0, 2), (0, 4), (0, 4)]) + name
        let end = bytes([(0x0605_4B50, 4), (0, 2), (0, 2), (1, 2), (1, 2), (list.count, 4), (file.count, 4), (0, 2)])
        let zip = folder.appending(path: "out.zip")
        try (file + list + end).write(to: zip)
        let failure = await unpack(zip, "inside")
        XCTAssertNil(failure)
        XCTAssertTrue(files.fileExists(atPath: folder.appending(path: "inside/outside").path), "The test zip must be a good one")
        XCTAssertFalse(files.fileExists(atPath: folder.appending(path: "outside").path))
    }

    // MARK: - Damaged data

    func testAnyAnswerFromGitHubIsReadOrRefused() {
        let seed = UInt64.random(in: 0 ... .max)
        var dice = Dice(state: seed)
        for _ in 0..<5000 {
            let location = String(decoding: dice.damage(Data("https://github.com/a/b/releases/tag/v10.21.32".utf8)), as: UTF8.self)
            guard let release = try? Release(location: location, repository: "a/b") else { continue }
            XCTAssertEqual(location, "https://github.com/a/b/releases/tag/v\(release.version)", "Seed \(seed)")
            XCTAssertEqual(release.zip.absoluteString, "https://github.com/a/b/releases/download/v\(release.version)/Diet.zip", "Seed \(seed)")
        }
    }

    func testAnyArchiveIsUnpackedWithinLimitsOrRefused() async throws {
        let seed = UInt64.random(in: 0 ... .max)
        var dice = Dice(state: seed)
        let good = try pack(makeApp("Diet.app", Data((0..<20_000).map { UInt8(truncatingIfNeeded: $0 &* $0) })))
        for round in 0..<40 {
            let zip = folder.appending(path: "damaged.zip"), to = folder.appending(path: "round-\(round)")
            try dice.damage(good).write(to: zip)
            let before = try files.contentsOfDirectory(atPath: folder.path).count
            do {
                try await Unpack.zip(zip, to: to, maxSize: 1_000_000, timeout: .seconds(20))
            } catch {
                XCTAssertNotEqual(error as? Unpack.Failure, .tooSlow, "Seed \(seed)")
            }
            XCTAssertEqual(try files.contentsOfDirectory(atPath: folder.path).count, before + 1, "Seed \(seed)")
        }
    }

    // MARK: - Install

    @MainActor
    func testInstallsOnceWhenNobodyIsDisturbed() async throws {
        var asked = 0, steps: [String] = []
        try await Install.whenAllowed(isEnabled: { true }, mayRestart: { asked += 1; return asked > 2 }, pause: .zero,
                                      verify: { steps.append("verify") }, install: { steps.append("install") })
        XCTAssertEqual(steps, ["verify", "install"])
    }

    @MainActor
    func testInstallsNothingOnceAutoUpdateIsOff() async throws {
        var isEnabled = true, asked = 0
        try await Install.whenAllowed(isEnabled: { isEnabled }, mayRestart: { asked += 1; isEnabled = asked < 3; return false }, pause: .zero,
                                      verify: { XCTFail("Nothing to check") }, install: { XCTFail("Turned off while waiting") })
        isEnabled = true
        try await Install.whenAllowed(isEnabled: { isEnabled }, mayRestart: { true }, pause: .zero,
                                      verify: { isEnabled = false }, install: { XCTFail("Turned off during the check") })
    }

    @MainActor
    func testWaitsAgainIfTheWindowWasOpenedDuringTheCheck() async throws {
        var isOpen = false, checks = 0, installed = 0
        try await Install.whenAllowed(isEnabled: { true }, mayRestart: { defer { isOpen = false }; return !isOpen }, pause: .zero,
                                      verify: { checks += 1; isOpen = checks == 1 }, install: { installed += 1 })
        XCTAssertEqual(checks, 2)
        XCTAssertEqual(installed, 1)
    }

    @MainActor
    func testInstallsNothingThatChangedWhileWaiting() async {
        do {
            try await Install.whenAllowed(isEnabled: { true }, mayRestart: { true }, pause: .zero,
                                          verify: { throw DietError("Changed") }, install: { XCTFail("It was not checked") })
            XCTFail("It must fail")
        } catch {}
    }

    func testReplacesTheAppOrKeepsTheOldOne() throws {
        // Without ".app" in their names, or macOS would keep these made-up apps in mind.
        let installed = try makeApp("Applications/Diet", Data("old".utf8)), new = try makeApp("update/Diet")
        XCTAssertThrowsError(try Install.replace(installed, with: folder.appending(path: "nothing/Diet")))
        XCTAssertEqual(content(installed), "old")

        let applications = installed.deletingLastPathComponent().path
        try files.setAttributes([.posixPermissions: 0o555], ofItemAtPath: applications)
        XCTAssertThrowsError(try Install.replace(installed, with: new))
        XCTAssertEqual(content(installed), "old")

        try files.setAttributes([.posixPermissions: 0o755], ofItemAtPath: applications)
        try Install.replace(installed, with: new)
        XCTAssertEqual(content(installed), "new")
        XCTAssertEqual(try files.contentsOfDirectory(atPath: applications), ["Diet"])
    }
}
