import Security
import XCTest
@testable import DietCore

final class PlaceTests: XCTestCase {
    private func hdiutil(_ arguments: String...) throws -> Int32 {
        let process = Process()
        process.executableURL = URL(filePath: "/usr/bin/hdiutil")
        process.arguments = arguments
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        try process.run()
        guard finish(process) else { process.terminate(); return -1 }
        return process.terminationStatus
    }

    func testKnowsADiskImage() throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "DietTests-\(UUID().uuidString).noindex")
        let inside = folder.appending(path: "inside"), image = folder.appending(path: "Test.dmg"), mount = folder.appending(path: "mount")
        for one in [inside.appending(path: "Diet"), mount] { try FileManager.default.createDirectory(at: one, withIntermediateDirectories: true) }
        defer { try? FileManager.default.removeItem(at: folder) }
        XCTAssertFalse(Place.isPassing(inside.appending(path: "Diet")))
        XCTAssertEqual(try hdiutil("create", "-srcfolder", inside.path, "-volname", "DietTest", image.path), 0)
        XCTAssertEqual(try hdiutil("attach", image.path, "-readonly", "-nobrowse", "-noautoopen", "-mountpoint", mount.path), 0)
        // Runs before the folder is removed.
        defer { XCTAssertEqual(try? hdiutil("detach", mount.path, "-force"), 0) }
        XCTAssertTrue(Place.isPassing(mount.appending(path: "Diet")))
        XCTAssertFalse(Place.isPassing(URL(filePath: "/Applications")))
        XCTAssertFalse(Place.isPassing(URL(filePath: "/nowhere/Diet.app")))
    }
}

final class WindowPlaceTests: XCTestCase {
    private let size = CGSize(width: 290, height: 200)
    private let main = WindowPlace.Screen(frame: CGRect(x: 0, y: 0, width: 1500, height: 1000), visible: CGRect(x: 0, y: 80, width: 1500, height: 880))
    /// To the left of the main screen and lower.
    private let second = WindowPlace.Screen(frame: CGRect(x: -1000, y: -300, width: 1000, height: 800), visible: CGRect(x: -1000, y: -300, width: 1000, height: 770))

    private func frame(_ icon: CGRect?, height: Double = 200) -> CGRect? {
        WindowPlace.frame(CGSize(width: 290, height: height), under: icon, on: [main, second])
    }

    func testHangsUnderTheMiddleOfTheIcon() {
        XCTAssertEqual(frame(CGRect(x: 800, y: 965, width: 30, height: 30)), CGRect(x: 670, y: 759, width: 290, height: 200))
        XCTAssertEqual(frame(CGRect(x: -500, y: 472, width: 30, height: 26)), CGRect(x: -630, y: 266, width: 290, height: 200))
        // At the edges it moves inside.
        XCTAssertEqual(frame(CGRect(x: 1465, y: 965, width: 30, height: 30))?.maxX, 1492)
        XCTAssertEqual(frame(CGRect(x: 5, y: 965, width: 30, height: 30))?.minX, 8)
    }

    func testOpensInTheCornerOfTheMainScreenWithoutAnIcon() {
        let corner = CGRect(x: 1202, y: 754, width: 290, height: 200)
        XCTAssertEqual(frame(nil), corner)
        // Above the screen, beside it, and in the bottom corner, where macOS makes a new one.
        for hidden in [CGRect(x: 800, y: 1010, width: 30, height: 30), CGRect(x: 1600, y: 965, width: 30, height: 30), CGRect(x: 0, y: 0, width: 30, height: 24)] {
            XCTAssertNil(WindowPlace.screen(of: hidden, in: [main, second]))
            XCTAssertEqual(frame(hidden), corner)
        }
        XCTAssertNil(WindowPlace.frame(size, under: nil, on: []))
    }

    func testStaysInsideTheScreenAndKeepsItsTopEdge() {
        for icon in [nil, CGRect(x: 800, y: 965, width: 30, height: 30), CGRect(x: 1490, y: 970, width: 10, height: 24)] {
            for height in [100.0, 450, 860] {
                let place = frame(icon, height: height)
                XCTAssertTrue(main.visible.contains(place ?? .infinite))
                XCTAssertEqual(place?.maxY, frame(icon)?.maxY)
            }
        }
        XCTAssertEqual(frame(nil, height: 875)?.minY, 80, "Not under the Dock")
    }
}

final class AnnouncementsTests: XCTestCase {
    func testSaysEveryMessageOnce() {
        var announcements = Announcements()
        XCTAssertNil(announcements.next(nil))
        XCTAssertEqual(announcements.next("a"), "a")
        XCTAssertNil(announcements.next("a"))
        XCTAssertEqual(announcements.next("b"), "b")
        XCTAssertNil(announcements.next(nil))
        XCTAssertEqual(announcements.next("b"), "b", "It was gone, so it is new")
    }
}

final class CopyTests: XCTestCase {
    private func start(_ script: String) throws -> (process: Process, copy: Copy) {
        let process = Process(), output = Pipe()
        process.executableURL = URL(filePath: "/bin/sh")
        process.arguments = ["-c", script + "; echo ready; while :; do /bin/sleep 0.1; done"]
        process.standardOutput = output
        try process.run()
        addTeardownBlock { kill(process.processIdentifier, SIGKILL) }
        XCTAssertEqual(output.fileHandleForReading.readData(ofLength: 5), Data("ready".utf8))
        return (process, try XCTUnwrap(Copy(pid: process.processIdentifier)))
    }

    func testTheCopyStartedLastStays() {
        let first = Copy(pid: 900, started: 1), second = Copy(pid: 50, started: 2), third = Copy(pid: 60, started: 2)
        XCTAssertEqual(first.toQuit(among: []), [])
        XCTAssertEqual(first.toQuit(among: [first]), [], "macOS lists this copy too")
        XCTAssertEqual(second.toQuit(among: [first, second]), [first])
        XCTAssertNil(first.toQuit(among: [first, second]))
        // Whatever they see of each other, in any order, exactly one stays.
        let all = [first, second, third]
        for copies in [all, all.reversed(), [second, third, first]] {
            XCTAssertEqual(copies.filter { $0.toQuit(among: copies) != nil }, [third])
        }
        XCTAssertEqual(third.toQuit(among: all), [first, second])
    }

    func testReadsWhenAProcessWasStarted() throws {
        let first = try start(":").copy, second = try start(":").copy
        XCTAssertEqual(second.toQuit(among: [first, second]), [first])
        XCTAssertNil(first.toQuit(among: [first, second]))
        XCTAssertTrue(first.isRunning)
        XCTAssertFalse(Copy(pid: first.pid, started: first.started - 1).isRunning, "another process with the same number")
        XCTAssertNil(Copy(pid: 1), "not of this person")
    }

    func testAsksFirstAndForcesOnlyWhatStays() throws {
        let polite = try start(":").copy, stubborn = try start("trap '' TERM").copy
        var forced: [Copy] = []
        XCTAssertTrue(Copy.quit([polite, stubborn], patience: .milliseconds(500), ask: { kill($0.pid, SIGTERM) }, force: {
            forced.append($0)
            kill($0.pid, SIGKILL)
        }))
        XCTAssertEqual(forced, [stubborn])
        XCTAssertFalse(polite.isRunning || stubborn.isRunning)
        XCTAssertTrue(Copy.quit([], ask: { _ in XCTFail() }, force: { _ in XCTFail() }))
    }

    func testDoesNotWaitForever() throws {
        let copy = try start(":").copy, begin = ContinuousClock.now
        XCTAssertFalse(Copy.quit([copy], patience: .milliseconds(200), ask: { _ in }, force: { _ in }))
        XCTAssertLessThan(ContinuousClock.now - begin, .seconds(4))
    }
}

final class VersionTests: XCTestCase {
    func testKnowsWhichOneIsNewer() throws {
        func version(_ text: String) throws -> Version { try XCTUnwrap(Version(text)) }
        for (old, new) in [("0.1.0", "0.1.1"), ("0.9.0", "0.10.0"), ("0.9.9", "1.0.0"), ("1.0.0", "1.0.1"), ("1.9.9", "2.0.0"), ("1.0", "1.0.1")] {
            XCTAssertTrue(try version(old) < version(new), "\(old) \(new)")
            XCTAssertFalse(try version(new) < version(old), "\(new) \(old)")
            XCTAssertNotEqual(try version(old), try version(new))
        }
        XCTAssertEqual(try version("1.0.0"), try version("1.0"))
        XCTAssertFalse(try version("1.0.0") < version("1.0.0"))
        for damaged in ["", "v", "1..0", "1.0.0-beta", "one", "-1.0.0", "1.0.0.0.0", "1.0.99999999999999999999"] { XCTAssertNil(Version(damaged), damaged) }
    }
}

private final class FakeStore: SettingsStore {
    var values: [String: Any]
    init(_ values: [String: Any] = [:]) { self.values = values }
    func object(forKey key: String) -> Any? { values[key] }
    func set(_ value: Any?, forKey key: String) { values[key] = value }
    func removeObject(forKey key: String) { values[key] = nil }
}

private final class FakeItem: LoginItem {
    var state: LoginItemState
    /// What macOS makes of `turnOn`, and whether it reports an error.
    var answer = LoginItemState.on, fails = false, calls = 0
    init(_ state: LoginItemState) { self.state = state }
    func turnOn() throws { calls += 1; state = answer; if fails { throw DietError("No") } }
    func turnOff() throws { calls += 1; if fails { throw DietError("No") }; state = .off }
}

final class AutoLaunchTests: XCTestCase {
    func testTurnsOnOnlyAtTheVeryFirstStart() {
        let store = FakeStore(), item = FakeItem(.off)
        XCTAssertNil(AutoLaunch.firstStart(store, item, app: "Diet", isPassing: false))
        XCTAssertEqual(item.state, .on)
        // Turned off by the user, in Diet or in System Settings. A restart or an update leaves it so.
        for state in [LoginItemState.off, .needsApproval] {
            item.state = state
            XCTAssertNil(AutoLaunch.firstStart(store, item, app: "Diet", isPassing: false))
            XCTAssertEqual(item.state, state)
        }
        XCTAssertEqual(item.calls, 1)
    }

    func testAStartFromADiskImageIsNotTheFirst() {
        let store = FakeStore(), item = FakeItem(.off)
        XCTAssertNil(AutoLaunch.firstStart(store, item, app: "Diet", isPassing: true))
        XCTAssertEqual(item.calls, 0)
        XCTAssertTrue(store.values.isEmpty)
        XCTAssertNil(AutoLaunch.firstStart(store, item, app: "Diet", isPassing: false))
        XCTAssertEqual(item.state, .on)
    }

    func testAChoiceMadeInTheDiskImageHoldsAfterTheMove() {
        for (choices, expected) in [([false], LoginItemState.off), ([false, true], .on)] {
            let store = FakeStore(), item = FakeItem(.off)
            for on in choices { AutoLaunch.remember(on, in: store, isPassing: true) }
            XCTAssertNil(AutoLaunch.firstStart(store, item, app: "Diet", isPassing: false))
            XCTAssertEqual(item.state, expected)
        }
        // In Applications nothing is turned on a second time, also not after it was turned off in System Settings.
        for on in [false, true] {
            let store = FakeStore(), item = FakeItem(.off)
            AutoLaunch.remember(on, in: store, isPassing: false)
            XCTAssertNil(AutoLaunch.firstStart(store, item, app: "Diet", isPassing: false))
            XCTAssertEqual(item.calls, 0)
        }
    }

    func testTurnsOnAndOff() {
        let item = FakeItem(.off)
        XCTAssertNil(AutoLaunch.set(true, item, app: "Diet"))
        XCTAssertEqual(item.state, .on)
        XCTAssertNil(AutoLaunch.set(true, item, app: "Diet"))
        XCTAssertNil(AutoLaunch.set(false, item, app: "Diet"))
        XCTAssertEqual(item.state, .off)
        XCTAssertNil(AutoLaunch.set(false, item, app: "Diet"))
        XCTAssertEqual(item.calls, 4, "Turned on anew the second time")
    }

    /// Turned on in the disk image, so the login item may still lead there.
    func testMakesTheLoginItemAnewAfterTheMove() {
        let store = FakeStore(), item = FakeItem(.on)
        AutoLaunch.remember(true, in: store, isPassing: true)
        XCTAssertNil(AutoLaunch.firstStart(store, item, app: "Diet", isPassing: false))
        XCTAssertEqual(item.state, .on)
        XCTAssertEqual(item.calls, 2, "Off and on again")
        // And only once.
        XCTAssertNil(AutoLaunch.firstStart(store, item, app: "Diet", isPassing: false))
        XCTAssertEqual(item.calls, 2)
    }

    func testSaysWhereToAllowIt() {
        for fails in [false, true] {
            let item = FakeItem(.needsApproval)
            item.answer = .needsApproval
            item.fails = fails
            XCTAssertEqual(AutoLaunch.set(true, item, app: "Diet"), "Allow Diet in System Settings → General → Login Items.")
        }
    }

    func testSaysWhenMacOSRefuses() {
        let off = FakeItem(.off), on = FakeItem(.on)
        off.answer = .off
        on.fails = true
        XCTAssertEqual(AutoLaunch.set(true, off, app: "Diet"), "Could not change Auto-launch.")
        off.fails = true
        XCTAssertEqual(AutoLaunch.set(true, off, app: "Diet"), "Could not change Auto-launch.")
        XCTAssertEqual(AutoLaunch.set(false, on, app: "Diet"), "Could not change Auto-launch.")
    }
}

final class SignatureTests: XCTestCase {
    func testChecksEverything() {
        let text = Signature.requirement(identifier: "com.example.app", team: "ABCDE12345")
        var requirement: SecRequirement?
        XCTAssertEqual(SecRequirementCreateWithString(text as CFString, [], &requirement), errSecSuccess)
        XCTAssertFalse(text.contains(" or "))
        for part in ["anchor apple generic", "identifier \"com.example.app\"", "subject.OU] = \"ABCDE12345\"", "1.2.840.113635.100.6.2.6", "notarized"] {
            XCTAssertTrue(text.contains(part))
        }
    }

    func testAnotherAppFromAppleIsRefused() throws {
        var code: SecStaticCode?, requirement: SecRequirement?
        let app = URL(filePath: "/System/Applications/Calculator.app")
        XCTAssertEqual(SecStaticCodeCreateWithPath(app as CFURL, [], &code), errSecSuccess)
        for name in ["com.example.app", "com.apple.calculator"] {
            let text = Signature.requirement(identifier: name, team: "ABCDE12345")
            XCTAssertEqual(SecRequirementCreateWithString(text as CFString, [], &requirement), errSecSuccess)
            XCTAssertNotEqual(SecStaticCodeCheckValidity(try XCTUnwrap(code), [], requirement), errSecSuccess)
        }
    }
}

final class ReleaseTests: XCTestCase {
    private let pages = "https://github.com/a/b/releases"

    func testReadsTheVersionFromTheAddress() throws {
        XCTAssertEqual(try Release.latest(of: "a/b").absoluteString, pages + "/latest")
        let release = try Release(location: pages + "/tag/v0.2.10", repository: "a/b")
        XCTAssertEqual(release.version, Version("0.2.10"))
        XCTAssertEqual(release.zip.absoluteString, pages + "/download/v0.2.10/Diet.zip")
    }

    func testRefusesAnyOtherAddress() {
        for location in [
            "https://github.com/x/b/releases/tag/v0.2.0", "https://github.com/a/x/releases/tag/v0.2.0", "https://github.com/a/bb/releases/tag/v0.2.0",
            "http://github.com/a/b/releases/tag/v0.2.0", "https://example.com/a/b/releases/tag/v0.2.0", "https://github.com.example.com/a/b/releases/tag/v0.2.0",
            "https://x@github.com/a/b/releases/tag/v0.2.0", "https://github.com:444/a/b/releases/tag/v0.2.0", "/a/b/releases/tag/v0.2.0", "", pages,
            pages + "/tag/v0.2.0/", pages + "/tag/v0.2.0/more", pages + "/tag/v0.2.0?x", pages + "/tag/v0.2.0#x", pages + "/tag/v0.2.0\n", pages + "/tag/../tag/v0.2.0",
            pages + "/tag/0.2.0", pages + "/tag/vv0.2.0", pages + "/tag/v", pages + "/tag/vlatest", pages + "/tag/v0.2", pages + "/tag/v0.2.0.1", pages + "/tag/v0.2.0-beta",
            pages + "/tag/v00.2.0", pages + "/tag/v+0.2.0", pages + "/tag/v0.-2.0", pages + "/tag/v0..0", pages + "/tag/v0.2.99999999999999999999",
        ] {
            XCTAssertThrowsError(try Release(location: location, repository: "a/b"), location)
        }
    }

    func testStopsReadingAnAnswerThatIsTooLong() async throws {
        let exact = AsyncStream<UInt8> { for byte in 1...3 { $0.yield(UInt8(byte)) }; $0.finish() }
        let data = try await Data(exact, limit: 3)
        XCTAssertEqual(data, Data([1, 2, 3]))

        // Without the limit, this would never end.
        let endless = AsyncStream<UInt8> { 0 }
        do {
            _ = try await Data(endless, limit: 3)
            XCTFail("It must stop")
        } catch is DietError {}
    }

    func testReadsTheVersionFromTheDiskEveryTime() throws {
        let app = FileManager.default.temporaryDirectory.appending(path: "DietTests-\(UUID().uuidString).app")
        defer { try? FileManager.default.removeItem(at: app) }
        try FileManager.default.createDirectory(at: app.appending(path: "Contents"), withIntermediateDirectories: true)
        XCTAssertNil(Release.version(of: app))
        func write(_ version: String, build: String?, to app: URL) throws {
            try FileManager.default.createDirectory(at: app.appending(path: "Contents"), withIntermediateDirectories: true)
            var info = ["CFBundleShortVersionString": version]
            info["CFBundleVersion"] = build
            try PropertyListSerialization.data(fromPropertyList: info, format: .xml, options: 0).write(to: app.appending(path: "Contents/Info.plist"))
        }
        for version in ["0.2.0", "0.1.0"] {
            try write(version, build: "1", to: app)
            XCTAssertEqual(Release.version(of: app), Version(version))
        }
        // The app on the disk now is 0.1.0.
        func release(_ version: String) throws -> Release { try Release(location: pages + "/tag/v" + version, repository: "a/b") }
        XCTAssertTrue(try release("0.1.1").isNewer(than: app))
        XCTAssertFalse(try release("0.1.0").isNewer(than: app))
        XCTAssertFalse(try release("0.0.9").isNewer(than: app))
        let nothing = app.appending(path: "nothing")
        XCTAssertThrowsError(try release("0.1.1").isNewer(than: nothing))

        // The download must be the promised version with a higher build number than the installed 0.1.0 (1).
        let download = app.deletingLastPathComponent().appending(path: "DietTests-\(UUID().uuidString).app")
        defer { try? FileManager.default.removeItem(at: download) }
        try write("0.1.1", build: "2", to: download)
        XCTAssertTrue(try release("0.1.1").isInside(download, replacing: app))
        XCTAssertFalse(try release("0.1.2").isInside(download, replacing: app))
        XCTAssertFalse(try release("0.1.1").isInside(download, replacing: nothing))
        for build in ["1", "0", "", "-3", "２", "2a", "99999999999", nil] {
            try write("0.1.1", build: build, to: download)
            XCTAssertFalse(try release("0.1.1").isInside(download, replacing: app), build ?? "no build")
        }
        XCTAssertFalse(try release("0.1.1").isInside(nothing, replacing: app))
        XCTAssertEqual(Release.build(of: app), 1)
        XCTAssertEqual(Release.shown(version: "0.1.1", build: "2"), "0.1.1 (2)")
        XCTAssertEqual(Release.shown(version: "0.1.1", build: ""), "0.1.1")
    }
}

final class IdleTests: XCTestCase {
    func testAnUpdateWaitsForTheWindow() {
        XCTAssertTrue(Idle.mayRestart(isWindowOpen: false, untouched: 0, isAsking: false, isCompressing: false))
        XCTAssertFalse(Idle.mayRestart(isWindowOpen: true, untouched: 299, isAsking: false, isCompressing: false))
        XCTAssertTrue(Idle.mayRestart(isWindowOpen: true, untouched: 300, isAsking: false, isCompressing: false))
    }

    func testAnUpdateNeverInterruptsACompression() {
        XCTAssertFalse(Idle.mayRestart(isWindowOpen: false, untouched: 9999, isAsking: false, isCompressing: true))
    }

    func testAnUpdateNeverInterruptsAQuestion() {
        XCTAssertFalse(Idle.mayRestart(isWindowOpen: false, untouched: 9999, isAsking: true, isCompressing: false))
        XCTAssertFalse(Idle.mayRestart(isWindowOpen: true, untouched: 9999, isAsking: true, isCompressing: false))
    }
}

final class ReopenTests: XCTestCase {
    /// Runs the script with a stand-in for `open` that starts Diet only at the given try, and returns the tries made.
    private func tries(startsAt start: Int) throws -> (count: Int, arguments: String, status: Int32) {
        let folder = FileManager.default.temporaryDirectory.appending(path: "DietTests-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let open = folder.appending(path: "open"), log = folder.appending(path: "log"), running = folder.appending(path: "running")
        try """
        #!/bin/sh
        echo "$@" >> '\(log.path)'
        [ "$(wc -l < '\(log.path)')" -lt \(start) ] || touch '\(running.path)'
        """.write(to: open, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: open.path)

        let ending = Process()
        ending.executableURL = URL(filePath: "/bin/sleep")
        ending.arguments = ["0.3"]
        try ending.run()
        let shell = Process()
        shell.executableURL = URL(filePath: "/bin/sh")
        shell.arguments = ["-c", Reopen.script(open: "'\(open.path)'", isRunning: "test -e '\(running.path)'"),
                           "/My Apps/Diet.app", String(ending.processIdentifier), "--quietly"]
        try shell.run()
        XCTAssertTrue(finish(shell))
        XCTAssertFalse(ending.isRunning, "The old copy must be gone first")
        let lines = try String(contentsOf: log, encoding: .utf8).split(separator: "\n")
        return (lines.count, String(lines[0]), shell.terminationStatus)
    }

    func testOpensTheNewCopyOnceIfItStarts() throws {
        let result = try tries(startsAt: 1)
        XCTAssertEqual(result.count, 1)
        XCTAssertEqual(result.arguments, "-g /My Apps/Diet.app --args --quietly")
        XCTAssertEqual(result.status, 0)
    }

    func testTriesAgainIfMacOSStartedNothing() throws {
        let result = try tries(startsAt: 2)
        XCTAssertEqual(result.count, 2)
        XCTAssertEqual(result.status, 0)
    }

    private static func isListed(_ pid: Int32) -> Bool {
        let ps = Process()
        ps.executableURL = URL(filePath: "/bin/ps")
        ps.arguments = ["-o", "args=", "-p", String(pid)]
        let out = Pipe()
        (ps.standardOutput, ps.standardError) = (out, FileHandle.nullDevice)
        guard (try? ps.run()) != nil else { return false }
        ps.waitUntilExit()
        return String(decoding: out.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self).hasSuffix(" --mcp\n")
    }

    /// After an update the script waits for the new app. A program that Claude started has the same name and is not it.
    func testDoesNotTakeClaudesProgramForTheApp() throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "DietTests-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        // A short name of its own, so that a real Diet on this Mac does not count.
        let name = "DietT\(Int.random(in: 1000...9999))", program = folder.appending(path: name)
        // A link, not a copy: macOS stops a copy of /bin/sh, which loses its platform signature. The process takes the
        // link's name.
        try FileManager.default.createSymbolicLink(at: program, withDestinationURL: URL(filePath: "/bin/sh"))
        func isRunning() throws -> Bool {
            let shell = Process()
            shell.executableURL = URL(filePath: "/bin/sh")
            shell.arguments = ["-c", Reopen.isRunning(named: name)]
            (shell.standardOutput, shell.standardError) = (FileHandle.nullDevice, FileHandle.nullDevice)
            try shell.run()
            shell.waitUntilExit()
            return shell.terminationStatus == 0
        }
        func start(_ arguments: [String]) throws -> Process {
            let process = Process()
            process.executableURL = program
            process.arguments = arguments
            try process.run()
            return process
        }
        XCTAssertFalse(try isRunning())
        // A shell under that name, waiting; what follows the command is only its name for itself.
        let claude = try start(["-c", "sleep 30; :", "--mcp"])
        defer { claude.terminate() }
        // Wait until it is listed, so that the next check really looks at it.
        for _ in 0..<50 where !Self.isListed(claude.processIdentifier) { usleep(100_000) }
        XCTAssertTrue(Self.isListed(claude.processIdentifier))
        XCTAssertFalse(try isRunning(), "Claude's program is not the app")
        let app = try start(["-c", "sleep 30; :", "--quietly"])
        defer { app.terminate() }
        // Under load the new process may take a while to be listed.
        var seen = false
        for _ in 0..<50 where !seen {
            seen = try isRunning()
            if !seen { usleep(100_000) }
        }
        XCTAssertTrue(seen, "the app counts, also next to Claude's program")
        XCTAssertEqual(Reopen.isRunning, Reopen.isRunning(named: "Diet"))
    }
}
