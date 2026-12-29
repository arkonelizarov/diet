import AppKit
import Security
import DietCore

/// The steps of every update, for the app and for the program that Claude starts: one way to install. A download is used
/// only if it is signed with the same team's Developer ID, notarized by Apple and newer than the installed copy.
struct UpdateSteps: Sendable {
    let repository: String
    let team: String
    let bundleID: String
    let installed: URL

    static var standard: UpdateSteps {
        func info(_ key: String) -> String { Bundle.main.object(forInfoDictionaryKey: key) as? String ?? "" }
        return UpdateSteps(repository: info("DietUpdateRepository"), team: info("DietTeam"), bundleID: Bundle.main.bundleIdentifier ?? "",
                           installed: Bundle.main.bundleURL)
    }

    var isSet: Bool { !repository.isEmpty && !team.isEmpty }
    /// Also false when macOS runs a fresh download from a read-only place.
    var canReplace: Bool { FileManager.default.isWritableFile(atPath: installed.deletingLastPathComponent().path) }
    /// One update at a time, by the app or by a program that Claude started.
    var lock: URL { History.standard(bundleID: bundleID).folder.appending(path: "update.lock") }

    func latest(session: URLSession) async throws -> Release { try await Download.latest(of: repository, session: session) }

    /// Downloads and checks the app; it is not installed yet.
    func fetch(_ release: Release, session: URLSession, to folder: URL) async throws -> URL {
        let app = try await Download.app(release, session: session, to: folder)
        try await verify(app, release)
        return app
    }

    /// Same identifier, same team, Developer ID, notarized, every nested part intact, and the version
    /// the release promised. Off the main thread, because it takes a while.
    @concurrent
    func verify(_ app: URL, _ release: Release) async throws {
        guard isSigned(app) else { throw DietError("The download is not signed by Diet's developer.") }
        guard release.isInside(app, replacing: installed) else { throw DietError("The download is not the expected version.") }
    }

    func isSigned(_ app: URL) -> Bool {
        var code: SecStaticCode?
        var requirement: SecRequirement?
        let text = Signature.requirement(identifier: bundleID, team: team)
        guard SecStaticCodeCreateWithPath(app as CFURL, [], &code) == errSecSuccess, let code,
              SecRequirementCreateWithString(text as CFString, [], &requirement) == errSecSuccess, let requirement else { return false }
        let flags = SecCSFlags(rawValue: kSecCSCheckAllArchitectures | kSecCSCheckNestedCode | kSecCSStrictValidate)
        return SecStaticCodeCheckValidity(code, flags, requirement) == errSecSuccess
    }

    /// Swaps the app in one step, under the lock. `check` runs under the lock right before, and stops it by throwing:
    /// much may have changed while the download was checked and the lock was waited for.
    func replace(with app: URL, check: () throws -> Void = {}) throws {
        _ = try? FileManager.default.createDirectory(at: lock.deletingLastPathComponent(), withIntermediateDirectories: true,
                                                    attributes: [.posixPermissions: 0o700])
        guard let held = FileLock(lock, waiting: .seconds(30)) else { throw DietError("Another update is being installed.") }
        defer { withExtendedLifetime(held) {} }
        try check()
        try Install.replace(installed, with: app)
    }
}

/// Installs new releases from GitHub by itself, and when Claude asks for one.
@MainActor
final class Updater {
    private let steps: UpdateSteps
    private var repository: String { steps.repository }
    private var team: String { steps.team }
    private nonisolated var installed: URL { steps.installed }
    /// "0.1.1 (2)", of the running app.
    static var shown: String {
        func info(_ key: String) -> String { Bundle.main.object(forInfoDictionaryKey: key) as? String ?? "" }
        return Release.shown(version: info("CFBundleShortVersionString"), build: info("CFBundleVersion"))
    }
    /// Tells the new copy that an update opened it, not a person.
    static let quietly = "--quietly"
    private let session = URLSession(configuration: Download.settings)
    private var isRunning = false
    private var clearing: Task<Void, Never>?
    private var isEnabled: @MainActor () -> Bool = { false }
    private var mayRestart: @MainActor () -> Bool = { false }
    /// What the updater is doing, in a few words, or nil when there is nothing to say.
    var onNote: (String?) -> Void = { _ in }

    init(steps: UpdateSteps = .standard) { self.steps = steps }

    /// Checks a minute after launch and then every hour, while `isEnabled` says so.
    func start(isEnabled: @escaping @MainActor () -> Bool, mayRestart: @escaping @MainActor () -> Bool) {
        self.isEnabled = isEnabled
        self.mayRestart = mayRestart
        Task { [weak self] in
            try? await Task.sleep(for: .seconds(60))
            while let self {
                await self.check()
                try? await Task.sleep(for: .seconds(3600))
            }
        }
    }

    /// Looks for a newer release right now and installs it. `asked` is a request from Claude: it is followed even with
    /// Auto-update off, while `asked` says Claude access is still on.
    func check(asked: (@MainActor () -> Bool)? = nil) async {
        let isEnabled = asked ?? isEnabled
        guard steps.isSet, isEnabled(), !isRunning else { return }
        isRunning = true
        defer { isRunning = false }
        clearing?.cancel()
        onNote("Checking…")
        let folder = FileManager.default.temporaryDirectory.appending(path: "Diet-update-" + UUID().uuidString)
        defer { Unpack.remove(folder) }
        do {
            let release = try await steps.latest(session: session)
            if try release.isNewer(than: installed) {
                guard steps.canReplace else {
                    onNote("Move Diet to Applications to update")
                    return
                }
                onNote("Updating to \(release.version)…")
                let app = try await steps.fetch(release, session: session, to: folder)
                try await Install.whenAllowed(isEnabled: isEnabled, mayRestart: mayRestart,
                                              verify: { try await self.steps.verify(app, release) },
                                              install: { try self.install(app, from: folder) })
                onNote(nil)
                return
            }
            onNote("Up to date · \(Self.shown)")
        } catch {
            // Tried again at the next check; nothing the user must do.
            NSLog("Diet update failed: %@", error.localizedDescription)
            onNote("Could not update")
        }
        // The result stays for a moment; a new check does not have to wait for it.
        clearing = Task { [weak self] in
            try? await Task.sleep(for: .seconds(4))
            if !Task.isCancelled { self?.onNote(nil) }
        }
    }

    /// Swaps the app in place and opens the new copy quietly, once this one is gone.
    private func install(_ app: URL, from folder: URL) throws {
        try steps.replace(with: app)
        let reopen = Process()
        reopen.executableURL = URL(filePath: "/bin/sh")
        reopen.arguments = ["-c", Reopen.script(), installed.path, String(ProcessInfo.processInfo.processIdentifier), Self.quietly]
        try reopen.run()
        // Quitting skips the usual cleanup.
        Unpack.remove(folder)
        NSApp.terminate(nil)
    }
}
