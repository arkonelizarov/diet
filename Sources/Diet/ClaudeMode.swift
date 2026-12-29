import AppKit
import DietCore

/// Diet as Claude starts it, with `--mcp`: no icon, no window, no model of the app. It compresses by itself, with the same
/// code as the window, so the open app is not needed and gets no files from Claude. For an update it asks the open app,
/// or installs by itself when Diet is closed.
@MainActor
enum ClaudeMode {
    /// Without content: a program that sends it can only make Diet install a signed release, which it does anyway.
    static let updateNow = Notification.Name("co.superdone.diet.updateNow")

    private static let steps = UpdateSteps.standard
    private static let history = History.standard(bundleID: steps.bundleID)
    private static let session = URLSession(configuration: Download.settings)

    private static func info(_ key: String) -> String { Bundle.main.object(forInfoDictionaryKey: key) as? String ?? "" }
    private static let ownBuild = Int(info("CFBundleVersion"))
    static var shown: String { Release.shown(version: info("CFBundleShortVersionString"), build: info("CFBundleVersion")) }

    static func app() -> MCPApp {
        let tools = DietTools.tools(
            compress: { paths, call in
                await DietTools.compress(paths, history: history, isAllowed: { ClaudeAccess.isOn(bundleID: steps.bundleID) },
                                         isStopped: { call.isStopped }) { await Job.run($0, output: .standard) }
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

    private static let updates = makeUpdates()

    private static func makeUpdates() -> ClaudeUpdate {
        ClaudeUpdate(ClaudeUpdate.World(
            isSet: steps.isSet,
            installed: { Release.version(of: steps.installed) },
            shown: { Release.shown(version: Release.version(of: steps.installed)?.description ?? "", build: Release.build(of: steps.installed).map(String.init) ?? "") },
            latest: { try await steps.latest(session: session) },
            canReplace: { steps.canReplace },
            isAppOpen: { isAppOpen },
            isAllowed: { ClaudeAccess.isOn(bundleID: steps.bundleID) },
            askApp: { DistributedNotificationCenter.default().postNotificationName(updateNow, object: nil, userInfo: nil, deliverImmediately: true) },
            fetch: { try await steps.fetch($0, session: session, to: folder) },
            verify: { try await steps.verify($0, $1) },
            replace: { try steps.replace(with: $0, check: $1) },
            isInstalledSigned: { steps.isSigned(steps.installed) },
            cleanUp: { Unpack.remove(folder) }))
    }

    /// One per program; removed after every update.
    private static let folder = FileManager.default.temporaryDirectory.appending(path: "Diet-update-" + UUID().uuidString)

    static func check(_ call: MCPCall) async -> MCPResult { await updates.check(call) }
    static func update(_ call: MCPCall) async -> MCPResult { await updates.update(call) }
}
