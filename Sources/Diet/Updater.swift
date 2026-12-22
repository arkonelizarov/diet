import AppKit
import Security
import DietCore

/// Installs new releases from GitHub by itself. A download is used only if it is signed with the
/// same team's Developer ID, notarized by Apple and newer than this copy; otherwise it is ignored.
@MainActor
final class Updater {
    private let repository: String
    private let team: String
    private let bundleID = Bundle.main.bundleIdentifier ?? ""
    private nonisolated let installed = Bundle.main.bundleURL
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

    init(repository: String, team: String) {
        self.repository = repository
        self.team = team
    }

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

    /// Looks for a newer release right now and installs it.
    func check() async {
        guard !repository.isEmpty, !team.isEmpty, isEnabled(), !isRunning else { return }
        isRunning = true
        defer { isRunning = false }
        clearing?.cancel()
        onNote("Checking…")
        let folder = FileManager.default.temporaryDirectory.appending(path: "Diet-update-" + UUID().uuidString)
        defer { Unpack.remove(folder) }
        do {
            let release = try await Download.latest(of: repository, session: session)
            if try release.isNewer(than: installed) {
                // Also when macOS runs a fresh download from a read-only place.
                guard FileManager.default.isWritableFile(atPath: installed.deletingLastPathComponent().path) else {
                    onNote("Move Diet to Applications to update")
                    return
                }
                onNote("Updating to \(release.version)…")
                let app = try await Download.app(release, session: session, to: folder)
                try await verify(app, release)
                try await Install.whenAllowed(isEnabled: isEnabled, mayRestart: mayRestart,
                                              verify: { try await self.verify(app, release) },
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

    /// Same identifier, same team, Developer ID, notarized, every nested part intact, and the version
    /// the release promised. Off the main thread, because it takes a while.
    nonisolated private func verify(_ app: URL, _ release: Release) async throws {
        var code: SecStaticCode?
        var requirement: SecRequirement?
        let text = Signature.requirement(identifier: bundleID, team: team)
        guard SecStaticCodeCreateWithPath(app as CFURL, [], &code) == errSecSuccess, let code,
              SecRequirementCreateWithString(text as CFString, [], &requirement) == errSecSuccess, let requirement else {
            throw DietError("Could not check the download.")
        }
        let flags = SecCSFlags(rawValue: kSecCSCheckAllArchitectures | kSecCSCheckNestedCode | kSecCSStrictValidate)
        guard SecStaticCodeCheckValidity(code, flags, requirement) == errSecSuccess else {
            throw DietError("The download is not signed by Diet's developer.")
        }
        guard release.isInside(app, replacing: installed) else { throw DietError("The download is not the expected version.") }
    }

    /// Swaps the app in place and opens the new copy quietly, once this one is gone.
    private func install(_ app: URL, from folder: URL) throws {
        try Install.replace(installed, with: app)
        let reopen = Process()
        reopen.executableURL = URL(filePath: "/bin/sh")
        reopen.arguments = ["-c", Reopen.script(), installed.path, String(ProcessInfo.processInfo.processIdentifier), Self.quietly]
        try reopen.run()
        // Quitting skips the usual cleanup.
        Unpack.remove(folder)
        NSApp.terminate(nil)
    }
}
