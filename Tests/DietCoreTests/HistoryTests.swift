import XCTest
@testable import DietCore

final class HistoryTests: XCTestCase {
    private var place: URL!

    override func setUpWithError() throws {
        place = FileManager.default.temporaryDirectory.appending(path: "DietTests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: place, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws { try FileManager.default.removeItem(at: place) }

    private func entry(_ name: String, _ when: Date = Date()) -> History.Entry { History.Entry(when: when, name: name, result: .alreadySmall) }

    func testKeepsTheNewestFirstAndPrivate() throws {
        let history = History(folder: place.appending(path: "co.example.app"))
        XCTAssertEqual(history.entries(), [])
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        XCTAssertTrue(history.add(History.Entry(.saved(URL(filePath: "/Users/a/Diet/logo.png"), before: 1000, after: 400),
                                                for: URL(filePath: "/Users/a/Desktop/logo.png"), when: now), now: now))
        XCTAssertTrue(history.add(History.Entry(.failed(.damaged), for: URL(filePath: "/x/b.png"), when: now + 1), now: now + 1))
        let list = history.entries(now: now + 2)
        XCTAssertEqual(list.map(\.name), ["b.png", "logo.png"])
        XCTAssertEqual(list[1].copy, "/Users/a/Diet/logo.png")
        XCTAssertEqual(list[0].reason, "This PNG could not be read.")
        // Not where the original was.
        XCTAssertFalse(try String(contentsOf: history.file, encoding: .utf8).contains("Desktop"))
        let file = try FileManager.default.attributesOfItem(atPath: history.file.path)
        XCTAssertEqual((file[.posixPermissions] as? NSNumber)?.intValue, 0o600)
        let folder = try FileManager.default.attributesOfItem(atPath: history.folder.path)
        XCTAssertEqual((folder[.posixPermissions] as? NSNumber)?.intValue, 0o700)
    }

    func testKeepsAtMost200AndThirtyDays() {
        let history = History(folder: place)
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        history.add(entry("old", now - 31 * 86_400), now: now - 31 * 86_400)
        for number in 0..<205 { history.add(entry("\(number)", now), now: now) }
        let list = history.entries(now: now)
        XCTAssertEqual(list.count, History.most)
        XCTAssertEqual(list.first?.name, "204")
        XCTAssertEqual(list.last?.name, "5")
        XCTAssertFalse(list.contains { $0.name == "old" })
        // Thirty days later, nothing is left.
        XCTAssertEqual(history.entries(now: now + 31 * 86_400), [])
    }

    func testReadsADamagedOrHugeFileAsEmpty() throws {
        let history = History(folder: place)
        try Data("[{\"when\": \"no\"".utf8).write(to: history.file)
        XCTAssertEqual(history.entries(), [])
        XCTAssertTrue(history.add(entry("new")))
        XCTAssertEqual(history.entries().map(\.name), ["new"])
        try Data(repeating: 0x20, count: History.maxBytes + 1).write(to: history.file)
        XCTAssertEqual(history.entries(), [])
        // A link in its place is not followed.
        try FileManager.default.removeItem(at: history.file)
        let other = place.appending(path: "other.json")
        try Data("[]".utf8).write(to: other)
        try FileManager.default.createSymbolicLink(at: history.file, withDestinationURL: other)
        XCTAssertEqual(history.entries(), [])
    }

    func testErasesEverything() {
        let history = History(folder: place.appending(path: "app"))
        XCTAssertTrue(history.erase(), "nothing to erase")
        history.add(entry("a"))
        XCTAssertTrue(history.erase())
        XCTAssertEqual(history.entries(), [])
        XCTAssertFalse(FileManager.default.fileExists(atPath: history.file.path))
    }

    /// The app and two programs that Claude started, at the same time.
    func testLosesNothingWhenSeveralWrite() async {
        let history = History(folder: place)
        await withTaskGroup(of: Void.self) { group in
            for writer in 0..<3 {
                group.addTask { for number in 0..<20 { history.add(History.Entry(when: Date(), name: "\(writer)-\(number)", result: .alreadySmall)) } }
            }
        }
        XCTAssertEqual(history.entries().count, 60)
        let names = try? FileManager.default.contentsOfDirectory(atPath: place.path)
        XCTAssertEqual(names?.sorted(), ["history.json", "history.lock"], "no temporary file is left")
    }
}

final class FileLockTests: XCTestCase {
    private func openFiles() -> Int { (0..<4096).filter { fcntl(Int32($0), F_GETFD) != -1 }.count }

    func testLetsOneHolderAtATimeAndClosesOnce() throws {
        let url = FileManager.default.temporaryDirectory.appending(path: "lock-\(UUID().uuidString)")
        defer { unlink(url.path) }
        let before = openFiles()
        var first: FileLock? = FileLock(url)
        XCTAssertNotNil(first)
        // A failed `init?` still runs `deinit`: the file must be closed exactly once.
        for _ in 0..<5 { XCTAssertNil(FileLock(url, waiting: .milliseconds(50))) }
        XCTAssertEqual(openFiles(), before + 1)
        first = nil
        XCTAssertNotNil(FileLock(url, waiting: .milliseconds(50)))
        XCTAssertEqual(openFiles(), before)
        // Cannot be opened at all.
        XCTAssertNil(FileLock(URL(filePath: "/no/such/folder/lock")))
        XCTAssertEqual(openFiles(), before)
        withExtendedLifetime(first) {}
    }
}
