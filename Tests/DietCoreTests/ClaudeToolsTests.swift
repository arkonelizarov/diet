import XCTest
@testable import DietCore

@MainActor
final class ClaudeToolsTests: XCTestCase {
    private var place: URL!

    override func setUpWithError() throws {
        place = FileManager.default.temporaryDirectory.appending(path: "DietTests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: place, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws { try FileManager.default.removeItem(at: place) }

    private func files(_ result: MCPResult) -> [[String: MCPValue]] {
        result.content["files"]?.array?.compactMap { if case .object(let item) = $0 { item } else { nil } } ?? []
    }

    func testOnlyARealYesTurnsAccessOn() {
        XCTAssertTrue(ClaudeAccess.isOn(true))
        XCTAssertTrue(ClaudeAccess.isOn(kCFBooleanTrue))
        for value: Any? in [nil, false, 1, NSNumber(value: 1), "true", "YES", Data([1]), [true], ["on": true]] {
            XCTAssertFalse(ClaudeAccess.isOn(value), "\(String(describing: value))")
        }
        // A setting that was never written.
        XCTAssertFalse(ClaudeAccess.isOn(bundleID: "co.example.never-\(UUID().uuidString)"))
    }

    func testCompressesRealImagesAndSaysWhereTheyAre() async throws {
        let output = Output(folder: place.appending(path: "Diet"))
        let history = History(folder: place.appending(path: "support"))
        let image = place.appending(path: "logo.png"), text = place.appending(path: "notes.png")
        try Make.gradient().write(to: image)
        try Data("hello".utf8).write(to: text)
        let result = await DietTools.compress([image.path, text.path, image.path], history: history, isStopped: { false }) {
            await Job.run($0, output: output)
        }
        XCTAssertFalse(result.isError)
        XCTAssertEqual(result.content["saved"], .int(2))
        let list = files(result)
        XCTAssertEqual(list.map { $0["result"] }, [.string("saved"), .string("failed"), .string("saved")])
        XCTAssertEqual(list[0]["copy"], .string(output.folder.appending(path: "logo.png").path))
        // Asked twice, two copies; nothing is replaced.
        XCTAssertEqual(list[2]["copy"], .string(output.folder.appending(path: "logo 2.png").path))
        XCTAssertEqual(list[1]["reason"], .string("Only PNG images are supported."))
        XCTAssertNotNil(list[0]["before_bytes"]?.int)
        XCTAssertEqual(history.entries().count, 3)
    }

    func testNamesWhatWasNotStarted() async {
        var calls = 0
        let paths = (1...5).map { "/images/\($0).png" }
        let timed = await DietTools.compress(paths, history: nil, isStopped: { false }, limit: .milliseconds(300)) { _ in
            calls += 1
            try? await Task.sleep(for: .milliseconds(200))
            return .alreadySmall
        }
        XCTAssertEqual(calls, 2)
        XCTAssertEqual(files(timed).map { $0["result"] }, [.string("already_small"), .string("already_small")] + Array(repeating: .string("not_started"), count: 3))
        XCTAssertEqual(timed.content["not_started"], .int(3))
        XCTAssertEqual(files(timed)[4]["name"], .string("5.png"))
        XCTAssertFalse(timed.isError, "a partial answer is not an error")

        var stopped = false
        let ended = await DietTools.compress(paths, history: nil, isStopped: { stopped }) { _ in
            stopped = true
            return .failed(.damaged)
        }
        XCTAssertEqual(ended.content["not_started"], .int(4))
    }

    /// Access turned off, and the list erased, while the first image is compressed: nothing is written afterwards.
    func testWritesNothingOnceAccessIsTurnedOff() async throws {
        let history = History(folder: place.appending(path: "support"))
        history.add(History.Entry(when: Date(), name: "before.png", result: .alreadySmall))
        var allowed = true
        _ = await DietTools.compress(["/a.png", "/b.png"], history: history, isAllowed: { allowed }, isStopped: { !allowed }) { _ in
            allowed = false
            history.erase()
            return .alreadySmall
        }
        XCTAssertEqual(history.entries(), [])
        XCTAssertFalse(FileManager.default.fileExists(atPath: history.file.path))
        // Not even the folder is made again.
        history.add(History.Entry(when: Date(), name: "c.png", result: .alreadySmall), isAllowed: { false })
        try FileManager.default.removeItem(at: history.folder)
        history.add(History.Entry(when: Date(), name: "c.png", result: .alreadySmall), isAllowed: { false })
        XCTAssertFalse(FileManager.default.fileExists(atPath: history.folder.path))
    }

    /// "~/" is the home folder; "~name/" never reaches Diet; the length counts for the whole path.
    func testTakesPathsInTheHomeFolder() async {
        XCTAssertEqual(DietTools.fullPath("~/Desktop/a.png", home: "/Users/a"), "/Users/a/Desktop/a.png")
        XCTAssertEqual(DietTools.fullPath("~/a.png", home: "/Users/a/"), "/Users/a/a.png")
        XCTAssertEqual(DietTools.fullPath("/x/a.png", home: "/Users/a"), "/x/a.png")
        for bad in ["~name/a.png", "~", "a.png", "./a.png"] { XCTAssertNil(DietTools.fullPath(bad, home: "/Users/a"), bad) }
        XCTAssertNil(DietTools.fullPath("~/a.png", home: ""))
        let long = "~/" + String(repeating: "a", count: DietTools.maxPath - 2)
        XCTAssertNotNil(DietTools.fullPath(long, home: "/"))
        XCTAssertNil(DietTools.fullPath(long, home: "/Users/a"), "too long once whole")

        var given: [URL] = []
        let result = await DietTools.compress(["~/Desktop/a.png", long], history: nil, home: "/Users/a", isStopped: { false }) { file in
            given.append(file)
            return .alreadySmall
        }
        XCTAssertEqual(given.map(\.path), ["/Users/a/Desktop/a.png"])
        XCTAssertEqual(files(result).map { $0["result"] }, [.string("already_small"), .string("failed")])
    }

    func testSaysSavedOnlyForACopyThatIsThere() async {
        let missing = place.appending(path: "gone.png")
        let result = await DietTools.compress(["/a.png"], history: nil, isStopped: { false }) { _ in .saved(missing, before: 10, after: 5) }
        XCTAssertEqual(files(result).first?["result"], .string("failed"))
        XCTAssertTrue(result.isError)
    }

    func testListsInPartsAndSaysWhetherTheCopyIsThere() throws {
        let history = History(folder: place)
        let copy = place.appending(path: "a.png")
        try Data("x".utf8).write(to: copy)
        for number in 0..<25 { history.add(History.Entry(when: Date(), name: "\(number).png", result: .saved, copy: copy.path, before: 10, after: 4)) }
        history.add(History.Entry(when: Date(), name: "gone.png", result: .saved, copy: place.appending(path: "gone.png").path, before: 10, after: 4))
        let first = DietTools.list(history, limit: 20, offset: 0)
        let items = first.content["items"]?.array ?? []
        XCTAssertEqual(items.count, 20)
        XCTAssertEqual(first.content["total"], .int(26))
        XCTAssertEqual(first.content["has_more"], .bool(true))
        guard case .object(let newest) = items[0], case .object(let older) = items[1] else { return XCTFail() }
        XCTAssertEqual(newest["name"], .string("gone.png"))
        XCTAssertEqual(newest["exists"], .bool(false))
        XCTAssertEqual(older["exists"], .bool(true))
        XCTAssertEqual(older["saving"], .string("−60%"))
        let last = DietTools.list(history, limit: 20, offset: 20)
        XCTAssertEqual(last.content["items"]?.array?.count, 6)
        XCTAssertEqual(last.content["has_more"], .bool(false))
        XCTAssertNotNil(DietTools.list(History(folder: place.appending(path: "none")), limit: 5, offset: 0).content["message"])
    }

    /// The tools that Claude sees are the ones in `docs/mcp-tools.json`, which a review reads.
    func testToolsMatchTheirFile() throws {
        let tools = DietTools.tools(compress: { _, _ in .message("", isError: false) }, list: { _, _ in .message("", isError: false) },
                                    check: { _ in .message("", isError: false) }, update: { _ in .message("", isError: false) })
        let made = MCPServer(DietTools.app(version: "", tools: tools, isAllowed: { true }, replacedBy: { nil })).toolsFile() + Data([0x0A])
        let file = URL(filePath: #filePath).deletingLastPathComponent().appending(path: "../../docs/mcp-tools.json")
        XCTAssertEqual(String(decoding: made, as: UTF8.self), try String(contentsOf: file, encoding: .utf8))
        for tool in tools {
            XCTAssertLessThanOrEqual(tool.description.count, 500)
            XCTAssertNotNil(tool.name.range(of: "^[a-z_]{1,40}$", options: .regularExpression))
        }
        XCTAssertEqual(tools.map(\.name), ["compress_images", "list_compressed", "check_for_update", "update"])
    }
}

final class ConnectHintTests: XCTestCase {
    func testShowsUntilTheHelpIsOpenedOrAccessIsTurnedOff() throws {
        let name = "co.example.hint-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        let hint = ConnectHint(defaults)
        XCTAssertFalse(hint.isShown(accessOn: false), "never while access is off")
        hint.accessChanged()
        XCTAssertTrue(hint.isShown(accessOn: true))
        // At every opening of the window, still.
        XCTAssertTrue(ConnectHint(defaults).isShown(accessOn: true))
        hint.helpShown()
        XCTAssertFalse(hint.isShown(accessOn: true))
        // Turned off and on again: back.
        hint.accessChanged()
        XCTAssertFalse(hint.isShown(accessOn: false))
        hint.accessChanged()
        XCTAssertTrue(hint.isShown(accessOn: true))
        XCTAssertEqual(ConnectHint.help.absoluteString, "https://superdone.co/diet#claude")
        XCTAssertEqual(ConnectHint.notice.title, "Now connect Claude to Diet")
        XCTAssertEqual(ConnectHint.notice.button, "Show How")
    }
}
