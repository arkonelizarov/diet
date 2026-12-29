import AppKit
import DietCore

/// Diet as Claude starts it, with `--mcp`: no icon, no window, no model of the app. It compresses by itself, with the same
/// code as the window, so the open app is not needed and gets no files from Claude. For an update it asks the open app,
/// or installs by itself when Diet is closed.
@MainActor
enum ClaudeMode {
    /// Without content: a program that sends it can only make Diet install a signed release, which it does anyway.
    static let updateNow = Notification.Name("co.superdone.diet.updateNow")
    /// Asked again within this time, the last answer is given.
    static let checkPause: Duration = .seconds(60)
    /// One question to GitHub may not keep the next requests waiting longer.
    static let checkLimit: Duration = .seconds(20)
    /// How long `update` waits for the open app.
    static let appWait: Duration = .seconds(60)
    /// Downloading, checking and replacing, when Diet is closed.
    static let installLimit: Duration = .seconds(300)

    private static let steps = UpdateSteps.standard
    private static let history = History.standard(bundleID: steps.bundleID)
    private static let session = URLSession(configuration: Download.settings)
    private static var lastCheck: (at: ContinuousClock.Instant, release: Release)?

    private static func info(_ key: String) -> String { Bundle.main.object(forInfoDictionaryKey: key) as? String ?? "" }
    private static let ownBuild = Int(info("CFBundleVersion"))
    static var shown: String { Release.shown(version: info("CFBundleShortVersionString"), build: info("CFBundleVersion")) }

    static func app() -> MCPApp {
        let tools = DietTools.tools(
            compress: { paths, call in
                await DietTools.compress(paths, history: history, isStopped: { call.isStopped }) { await Job.run($0, output: .standard) }
            },
            list: { limit, offset in DietTools.list(history, limit: limit, offset: offset) },
            check: { call in await check(call) },
            update: { call in await update(call) })
        return DietTools.app(version: shown, tools: tools, isAllowed: { ClaudeAccess.isOn(bundleID: steps.bundleID) },
                             replacedBy: replacedBy)
    }

    /// The version on the disk, if an update has put another build there since this program started.
    private static func replacedBy() -> String? {
        guard let build = Release.build(of: steps.installed), build != ownBuild else { return nil }
        return Release.shown(version: Release.version(of: steps.installed)?.description ?? "", build: String(build))
    }

    /// The app that a person opened. This program never counts: it has no `NSApplication`, so macOS does not list it.
    private static var isAppOpen: Bool {
        NSRunningApplication.runningApplications(withBundleIdentifier: steps.bundleID).contains { $0.processIdentifier != getpid() }
    }

    // MARK: - Update

    private static func state(_ state: String, latest: Release? = nil, reason: String? = nil, isError: Bool = false) -> MCPResult {
        var content: [String: MCPValue] = ["state": .string(state), "installed": .string(installedShown)]
        if let latest { content["latest"] = .string(latest.version.description) }
        if let reason { content["reason"] = .string(reason) }
        return MCPResult(content, isError: isError)
    }

    /// What is on the disk now.
    private static var installedShown: String {
        let build = Release.build(of: steps.installed).map(String.init) ?? ""
        return Release.shown(version: Release.version(of: steps.installed)?.description ?? "", build: build)
    }

    /// The newest release, at most once a minute.
    private static func latest() async throws -> Release {
        let clock = ContinuousClock()
        if let last = lastCheck, clock.now - last.at < checkPause { return last.release }
        let release = try await limited(checkLimit) { try await steps.latest(session: session) }
        lastCheck = (clock.now, release)
        return release
    }

    static func check(_ call: MCPCall) async -> MCPResult {
        guard steps.isSet else { return state("failed", reason: "This copy of Diet was built without updates.", isError: true) }
        do {
            let release = try await latest()
            return try release.isNewer(than: steps.installed) ? state("available", latest: release) : state("up_to_date", latest: release)
        } catch {
            return state("failed", reason: "Could not ask GitHub: \(error.localizedDescription) Try again later.", isError: true)
        }
    }

    static func update(_ call: MCPCall) async -> MCPResult {
        guard steps.isSet else { return state("failed", reason: "This copy of Diet was built without updates.", isError: true) }
        let release: Release
        do {
            release = try await latest()
            guard try release.isNewer(than: steps.installed) else { return state("up_to_date", latest: release) }
        } catch {
            return state("failed", reason: "Could not ask GitHub: \(error.localizedDescription) Try again later.", isError: true)
        }
        guard steps.canReplace else { return state("failed", latest: release, reason: "Diet is not in a folder it can update, such as Applications.", isError: true) }
        if isAppOpen { return await askApp(for: release, call) }
        let folder = FileManager.default.temporaryDirectory.appending(path: "Diet-update-" + UUID().uuidString)
        defer { Unpack.remove(folder) }
        do {
            let app = try await limited(installLimit) { try await steps.fetch(release, session: session, to: folder) }
            // Opened meanwhile: the app installs it then, by its own rules.
            if isAppOpen { return await askApp(for: release, call) }
            try await steps.verify(app, release)
            try steps.replace(with: app)
        } catch {
            return state("failed", latest: release, reason: "\(error.localizedDescription) Diet was not changed.", isError: true)
        }
        return installed(release)
    }

    /// Said only once the new version is read back from the disk, with a valid signature.
    private static func installed(_ release: Release) -> MCPResult {
        guard Release.version(of: steps.installed) == release.version, steps.isSigned(steps.installed) else {
            return state("failed", latest: release, reason: "The new version could not be read back from the disk.", isError: true)
        }
        return state("installed", latest: release, reason: "Reconnect Diet with /mcp to use the new version.")
    }

    /// The open app installs it when nobody is using it. Waits a little for that.
    private static func askApp(for release: Release, _ call: MCPCall) async -> MCPResult {
        DistributedNotificationCenter.default().postNotificationName(updateNow, object: nil, userInfo: nil, deliverImmediately: true)
        let clock = ContinuousClock(), deadline = clock.now + appWait
        while clock.now < deadline, !call.isStopped {
            if Release.version(of: steps.installed) == release.version { return installed(release) }
            try? await Task.sleep(for: .seconds(1))
        }
        return state("waiting", latest: release, reason: "Diet is open and installs the update as soon as nobody is using it, "
                     + "such as when no images are being compressed and its window has been left alone for five minutes.")
    }

    /// Gives up on `work` after `limit`.
    private static func limited<Value: Sendable>(_ limit: Duration, _ work: @escaping @Sendable () async throws -> Value) async throws -> Value {
        try await withThrowingTaskGroup(of: Value?.self) { group in
            group.addTask { try await work() }
            group.addTask {
                try await Task.sleep(for: limit)
                return nil
            }
            defer { group.cancelAll() }
            guard let first = try await group.next(), let value = first else { throw DietError("It took too long.") }
            return value
        }
    }
}
