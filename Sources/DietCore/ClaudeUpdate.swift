import Foundation

/// `check_for_update` and `update` for Claude, decided here and tested with a made-up world. The app wires it to GitHub,
/// the signature check and the disk.
@MainActor
public final class ClaudeUpdate {
    /// What an update needs from the Mac.
    public struct World {
        public var isSet: Bool
        /// The version on the disk now, read every time.
        public var installed: @MainActor () -> Version?
        /// "0.2.0 (4)", as on the disk now.
        public var shown: @MainActor () -> String
        public var latest: @MainActor () async throws -> Release
        public var canReplace: @MainActor () -> Bool
        /// A person opened Diet. This program never counts.
        public var isAppOpen: @MainActor () -> Bool
        public var isAllowed: @MainActor () -> Bool
        /// Asks the open app to install, without content.
        public var askApp: @MainActor () -> Void
        /// Downloads and checks the app, into a temporary folder.
        public var fetch: @MainActor (Release) async throws -> URL
        public var verify: @MainActor (URL, Release) async throws -> Void
        /// Replaces the app under the update lock, after `check`, which runs under the lock too.
        public var replace: @MainActor (URL, () throws -> Void) throws -> Void
        /// The installed app has a valid signature of Diet's developer.
        public var isInstalledSigned: @MainActor () -> Bool
        public var cleanUp: @MainActor () -> Void

        public init(isSet: Bool, installed: @escaping @MainActor () -> Version?, shown: @escaping @MainActor () -> String,
                    latest: @escaping @MainActor () async throws -> Release, canReplace: @escaping @MainActor () -> Bool,
                    isAppOpen: @escaping @MainActor () -> Bool, isAllowed: @escaping @MainActor () -> Bool, askApp: @escaping @MainActor () -> Void,
                    fetch: @escaping @MainActor (Release) async throws -> URL, verify: @escaping @MainActor (URL, Release) async throws -> Void,
                    replace: @escaping @MainActor (URL, () throws -> Void) throws -> Void, isInstalledSigned: @escaping @MainActor () -> Bool,
                    cleanUp: @escaping @MainActor () -> Void) {
            (self.isSet, self.installed, self.shown, self.latest, self.canReplace, self.isAppOpen, self.isAllowed) =
                (isSet, installed, shown, latest, canReplace, isAppOpen, isAllowed)
            (self.askApp, self.fetch, self.verify, self.replace, self.isInstalledSigned, self.cleanUp) = (askApp, fetch, verify, replace, isInstalledSigned, cleanUp)
        }
    }

    /// Asked again within this time, the last answer is given.
    public static let checkPause: Duration = .seconds(60)
    /// One question to GitHub may not keep the next requests waiting longer.
    public static let checkLimit: Duration = .seconds(20)

    private let world: World
    private let appWait: Duration
    private let installLimit: Duration
    private var lastCheck: (at: ContinuousClock.Instant, release: Release)?

    public init(_ world: World, appWait: Duration = .seconds(60), installLimit: Duration = .seconds(300)) {
        (self.world, self.appWait, self.installLimit) = (world, appWait, installLimit)
    }

    private func state(_ state: String, latest: Release? = nil, reason: String? = nil, isError: Bool = false) -> MCPResult {
        var content: [String: MCPValue] = ["state": .string(state), "installed": .string(world.shown())]
        if let latest { content["latest"] = .string(latest.version.description) }
        if let reason { content["reason"] = .string(reason) }
        return MCPResult(content, isError: isError)
    }

    private var notBuilt: MCPResult { state("failed", reason: "This copy of Diet was built without updates.", isError: true) }

    private func cannotAsk(_ error: Error) -> MCPResult {
        state("failed", reason: "Could not ask GitHub: \(error.localizedDescription) Try again later.", isError: true)
    }

    /// The newest release, at most once a minute.
    private func latest() async throws -> Release {
        let clock = ContinuousClock()
        if let last = lastCheck, clock.now - last.at < Self.checkPause { return last.release }
        let ask = world.latest
        let release = try await limited(Self.checkLimit) { try await ask() }
        lastCheck = (clock.now, release)
        return release
    }

    private func isNewer(_ release: Release) throws -> Bool {
        guard let installed = world.installed() else { throw DietError("Could not read the installed version.") }
        return installed < release.version
    }

    public func check(_ call: MCPCall) async -> MCPResult {
        guard world.isSet else { return notBuilt }
        do {
            let release = try await latest()
            return try isNewer(release) ? state("available", latest: release) : state("up_to_date", latest: release)
        } catch {
            return cannotAsk(error)
        }
    }

    enum Stop: Error { case appOpened, installed }

    public func update(_ call: MCPCall) async -> MCPResult {
        guard world.isSet else { return notBuilt }
        let release: Release
        do {
            release = try await latest()
            guard try isNewer(release) else { return state("up_to_date", latest: release) }
        } catch {
            return cannotAsk(error)
        }
        guard world.canReplace() else {
            return state("failed", latest: release, reason: "Diet is not in a folder it can update, such as Applications.", isError: true)
        }
        if world.isAppOpen() { return await askApp(for: release, call) }
        defer { world.cleanUp() }
        do {
            let fetch = world.fetch
            let app = try await limited(installLimit) { try await fetch(release) }
            // Opened meanwhile: the app installs it then, by its own rules.
            if world.isAppOpen() { return await askApp(for: release, call) }
            try await world.verify(app, release)
            try world.replace(app) { try self.mayReplace(release, call) }
        } catch Stop.appOpened {
            return await askApp(for: release, call)
        } catch Stop.installed {
            return installed(release)
        } catch {
            return state("failed", latest: release, reason: "\(error.localizedDescription) Diet was not changed.", isError: true)
        }
        return installed(release)
    }

    /// Under the update lock, right before the old app is replaced: the person may have turned access off, Claude may have
    /// taken the request back, someone may have opened Diet or installed this version meanwhile.
    private func mayReplace(_ release: Release, _ call: MCPCall) throws {
        guard world.isAllowed() else { throw DietError("Claude access was turned off.") }
        guard !call.isStopped else { throw DietError("The request was taken back.") }
        guard !world.isAppOpen() else { throw Stop.appOpened }
        guard let version = world.installed() else { throw DietError("Could not read the installed version.") }
        if version == release.version { throw Stop.installed }
        guard version < release.version else { throw DietError("A newer version is installed already.") }
    }

    /// Said only once the new version is read back from the disk, with a valid signature.
    private func installed(_ release: Release) -> MCPResult {
        guard world.installed() == release.version, world.isInstalledSigned() else {
            return state("failed", latest: release, reason: "The new version could not be read back from the disk.", isError: true)
        }
        return state("installed", latest: release, reason: "Reconnect Diet to use the new version: type /mcp in Claude Code, or quit and reopen the Claude app.")
    }

    /// The open app installs it when nobody is using it. Waits a little for that.
    private func askApp(for release: Release, _ call: MCPCall) async -> MCPResult {
        world.askApp()
        let clock = ContinuousClock(), deadline = clock.now + appWait
        while clock.now < deadline, !call.isStopped {
            if world.installed() == release.version { return installed(release) }
            try? await Task.sleep(for: .milliseconds(200))
        }
        if world.installed() == release.version { return installed(release) }
        return state("waiting", latest: release, reason: "Diet is open and installs the update as soon as nobody is using it, "
                     + "such as when no images are being compressed and its window has been left alone for five minutes.")
    }
}

/// Gives up on `work` after `limit`.
func limited<Value: Sendable>(_ limit: Duration, _ work: @escaping @Sendable () async throws -> Value) async throws -> Value {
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
