import XCTest
@testable import DietCore

/// Every way `update` and `check_for_update` can end, with a made-up Mac and GitHub.
@MainActor
final class ClaudeUpdateTests: XCTestCase {
    private var installed = Version("0.2.0")
    private var latest: Result<Release, Error> = .success(ClaudeUpdateTests.release("0.3.0"))
    private var asked = 0
    private var open = false
    private var allowed = true
    private var signatureFits = true
    private var replaced = 0
    private var cleaned = 0
    private var onReplace: () -> Void = {}
    private var onAsk: () -> Void = {}
    private var fetchError: Error?

    static func release(_ version: String) -> Release {
        try! Release(location: "https://github.com/o/r/releases/tag/v\(version)", repository: "o/r")
    }

    private func updates(isSet: Bool = true, canReplace: Bool = true) -> ClaudeUpdate {
        ClaudeUpdate(ClaudeUpdate.World(
            isSet: isSet,
            installed: { [unowned self] in installed },
            shown: { [unowned self] in installed?.description ?? "" },
            latest: { [unowned self] in asked += 1; return try latest.get() },
            canReplace: { canReplace },
            isAppOpen: { [unowned self] in open },
            isAllowed: { [unowned self] in allowed },
            askApp: { [unowned self] in onAsk() },
            fetch: { [unowned self] _ in
                if let fetchError { throw fetchError }
                return URL(filePath: "/tmp/new/Diet.app")
            },
            verify: { [unowned self] _, _ in if !signatureFits { throw DietError("The download is not signed by Diet's developer.") } },
            replace: { [unowned self] _, check in
                onReplace()
                try check()
                replaced += 1
                installed = try latest.get().version
            },
            isInstalledSigned: { true },
            cleanUp: { [unowned self] in cleaned += 1 }), appWait: .milliseconds(500))
    }

    private func state(_ result: MCPResult) -> String? { result.content["state"]?.string }
    private let call = MCPCall(stopped: { false })

    func testSaysWhenNothingIsNewer() async {
        latest = .success(Self.release("0.2.0"))
        let updates = updates()
        do { let value = state(await updates.check(call)); XCTAssertEqual(value, "up_to_date") }
        do { let value = state(await updates.update(call)); XCTAssertEqual(value, "up_to_date") }
        XCTAssertEqual(replaced, 0)
        XCTAssertEqual(asked, 1, "GitHub is asked at most once a minute")
    }

    func testInstallsWhenDietIsClosed() async {
        let updates = updates()
        do { let value = state(await updates.check(call)); XCTAssertEqual(value, "available") }
        let result = await updates.update(call)
        XCTAssertEqual(state(result), "installed")
        XCTAssertFalse(result.isError)
        XCTAssertEqual(installed, Version("0.3.0"))
        XCTAssertEqual(cleaned, 1)
    }

    func testRefusesAWrongSignature() async {
        signatureFits = false
        let result = await updates().update(call)
        XCTAssertEqual(state(result), "failed")
        XCTAssertTrue(result.isError)
        XCTAssertEqual(replaced, 0)
        XCTAssertEqual(installed, Version("0.2.0"))
        XCTAssertEqual(cleaned, 1, "the download is removed")
    }

    func testFailsWithoutGitHubOrADownload() async {
        latest = .failure(DietError("No network."))
        do { let value = await updates().update(call); XCTAssertEqual(state(value), "failed"); XCTAssertTrue(value.isError) }
        latest = .success(Self.release("0.3.0"))
        fetchError = DietError("The download broke off.")
        do { let value = state(await updates().update(call)); XCTAssertEqual(value, "failed") }
        do { let value = state(await updates(canReplace: false).update(call)); XCTAssertEqual(value, "failed") }
        do { let value = state(await updates(isSet: false).check(call)); XCTAssertEqual(value, "failed") }
        XCTAssertEqual(replaced, 0)
    }

    /// Open, the app installs it itself. Busy, it waits, and Claude is told so.
    func testAsksTheOpenApp() async {
        open = true
        var asks = 0
        onAsk = { asks += 1 }
        do { let value = state(await updates().update(call)); XCTAssertEqual(value, "waiting") }
        // The app installs it while Claude waits.
        onAsk = { [unowned self] in asks += 1; installed = Version("0.3.0") }
        do { let value = state(await updates().update(call)); XCTAssertEqual(value, "installed") }
        XCTAssertEqual(asks, 2)
        XCTAssertEqual(replaced, 0, "this program never replaces an open app")
    }

    /// Under the lock, right before replacing, everything is looked at again.
    func testChecksAgainRightBeforeReplacing() async {
        onReplace = { [unowned self] in allowed = false }
        do { let value = state(await updates().update(call)); XCTAssertEqual(value, "failed") }
        allowed = true
        let stopped = MCPCall(stopped: { true })
        onReplace = {}
        do { let value = state(await updates().update(stopped)); XCTAssertEqual(value, "failed") }
        // Opened while the lock was waited for: the app is asked instead.
        onReplace = { [unowned self] in open = true }
        do { let value = state(await updates().update(call)); XCTAssertEqual(value, "waiting") }
        open = false
        // Another program installed it meanwhile.
        onReplace = { [unowned self] in installed = Version("0.3.0") }
        do { let value = state(await updates().update(call)); XCTAssertEqual(value, "installed") }
        installed = Version("0.2.0")
        onReplace = { [unowned self] in installed = Version("0.4.0") }
        do { let value = state(await updates().update(call)); XCTAssertEqual(value, "failed") }
        XCTAssertEqual(replaced, 0)
    }
}
