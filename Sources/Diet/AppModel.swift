import AppKit
import DietCore
import ServiceManagement
import UniformTypeIdentifiers

@MainActor
final class AppModel: ObservableObject {
    /// What happens with the dropped images.
    enum Status: Equatable {
        case ready
        /// "3 of 10", or the name of the one image, and how far it is, from 0 to 1.
        case working(String, share: Double)
        /// The last result, until the next drop, the close button or a minute later.
        case done(Batch.Summary)
    }

    /// How long a result or a problem of the last drop stays in the window.
    static let shownFor: Duration = .seconds(60)

    @Published private(set) var status = Status.ready
    /// A problem, shown in the drop area. A new one replaces the old one.
    @Published var message: Notice?
    @Published private(set) var updateNote: String?
    /// Always what macOS says, because it can also be changed in System Settings.
    @Published private(set) var autoLaunch = false
    /// Install new versions by itself. Turning it on checks at once.
    @Published var autoUpdate: Bool {
        didSet {
            defaults.set(autoUpdate, forKey: "autoUpdate")
            if autoUpdate, !oldValue { Task { await updater.check() } }
        }
    }

    /// Claude may compress images and update Diet. Off until the person turns it on; turning it off erases the list.
    @Published private(set) var claudeAccess = false
    /// "Now connect Claude to Diet", until the help is opened or access is turned off.
    @Published private(set) var showsConnect = false
    private let history = History.standard(bundleID: Bundle.main.bundleIdentifier ?? "")
    private var askedForUpdate: NSObjectProtocol?
    private var lastAsked: ContinuousClock.Instant?

    private let defaults: UserDefaults
    private let output = Output.standard
    private let isPassing = Place.isPassing(Bundle.main.bundleURL)
    private let updater: Updater
    private var waiting: [URL] = []
    /// The files of the current drop, for the progress and the result.
    private var batch = Batch()
    private(set) var isCompressing = false
    /// Opens and closes the window from any app; nil when turned off.
    @Published private(set) var shortcut: Shortcut?
    /// The next keys pressed become the shortcut.
    @Published var isRecording = false {
        didSet { if isRecording != oldValue { listen() } }
    }
    let listener = ShortcutListener()
    /// Clears the last result a minute after it is shown.
    private var forget: Task<Void, Never>?
    /// Opens the window again after a file dialog: it closes when the dialog takes the keyboard.
    var openWindow: () -> Void = {}

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        autoUpdate = defaults.object(forKey: "autoUpdate") as? Bool ?? true
        updater = Updater()
    }

    /// `mayRestart` says whether an update would disturb nobody, also given whether images are being compressed.
    func start(mayRestart: @escaping @MainActor (Bool) -> Bool) {
        message = AutoLaunch.firstStart(defaults, MainApp(), app: "Diet", isPassing: isPassing).map { Notice($0) }
        autoLaunch = MainApp().state == .on
        shortcut = SystemKeys.saved(defaults.object(forKey: "shortcut"), standard: Shortcut.standard)
        listen()
        output.removeLeftovers()
        claudeAccess = ClaudeAccess.isOn(defaults.object(forKey: ClaudeAccess.key))
        // From the program that Claude started. It says nothing but "now", and is followed only while access is on.
        askedForUpdate = DistributedNotificationCenter.default().addObserver(forName: ClaudeMode.updateNow, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.updateAsked() }
        }
        updater.onNote = { [weak self] in self?.updateNote = $0 }
        updater.start(isEnabled: { [weak self] in self?.autoUpdate ?? false }, mayRestart: { [weak self] in mayRestart(self?.isCompressing ?? false) })
    }

    /// The window opens. Auto-launch may have been changed in System Settings meanwhile.
    func opened() {
        autoLaunch = MainApp().state == .on
        readAccess()
        if message == nil, isPassing { message = Notice("Move Diet to Applications", detail: "It runs from the disk image now.") }
    }

    // MARK: - Images

    /// Compresses one file after another and shows all new ones in Finder at the end.
    func drop(_ files: [URL]) {
        forget?.cancel()
        message = nil
        let room = Job.maxWaiting - waiting.count
        if files.count > room { message = Notice("Too many at once", detail: "Diet takes up to \(Job.maxWaiting) images at a time.") }
        let taken = files.prefix(max(room, 0))
        waiting += taken
        batch.add(taken.count)
        guard !isCompressing, !waiting.isEmpty else { return }
        isCompressing = true
        Task { await compressWaiting() }
    }

    private func compressWaiting() async {
        while !waiting.isEmpty {
            let file = waiting.removeFirst()
            status = .working(batch.progress(of: file), share: batch.share)
            let result = await Job.run(file, output: output)
            batch.record(result, for: file)
            history.add(History.Entry(result, for: file), isAllowed: { ClaudeAccess.isOn(bundleID: Bundle.main.bundleIdentifier ?? "") })
        }
        isCompressing = false
        let finished = batch
        batch = Batch()
        if let summary = finished.summary {
            status = .done(summary)
            // Finder opens once, with all new copies selected.
            NSWorkspace.shared.activateFileViewerSelecting(finished.saved)
        } else {
            status = .ready
            if let problem = finished.nothingSaved { message = problem }
        }
        forget = Task { [weak self] in
            try? await Task.sleep(for: Self.shownFor)
            guard !Task.isCancelled, let self, !self.isCompressing else { return }
            self.clear()
        }
    }

    /// Back to the empty area: the close button, and a minute after the last result.
    func clear() {
        forget?.cancel()
        forget = nil
        guard !isCompressing else { return }
        status = .ready
        message = nil
    }

    /// For the keyboard and VoiceOver, and for anyone who does not want to drag.
    func choose() {
        let panel = NSOpenPanel()
        panel.title = "Choose PNG Images"
        panel.prompt = "Compress"
        panel.allowedContentTypes = [.png]
        panel.allowsMultipleSelection = true
        NSApp.activate(ignoringOtherApps: true)
        defer { openWindow() }
        guard panel.runModal() == .OK else { return }
        drop(panel.urls)
    }

    /// "~/Diet", from the same place the copies go.
    var folderPath: String { output.shownPath }

    func openFolder() {
        var isFolder: ObjCBool = false
        guard FileManager.default.fileExists(atPath: output.folder.path, isDirectory: &isFolder), isFolder.boolValue else {
            message = Notice("Nothing here yet", detail: "Nothing has been saved to \(output.shownPath).")
            return
        }
        NSWorkspace.shared.open(output.folder)
    }

    // MARK: - Shortcut

    /// nil turns it off.
    func use(_ new: Shortcut?) {
        message = nil
        shortcut = new
        defaults.set(new.flatMap { try? JSONEncoder().encode($0) } ?? Data(), forKey: "shortcut")
        isRecording = false
        listen()
    }

    private func listen() {
        if !listener.listen(for: isRecording ? nil : shortcut), let shortcut {
            message = Notice("\(shortcut.text) is taken", detail: "macOS or another app uses it. Click the keyboard to choose other keys.")
        }
    }

    // MARK: - Claude

    /// What is written, read again: also changed by `defaults write`, and the window shows only what is true.
    @discardableResult
    private func readAccess() -> Bool {
        let isOn = ClaudeAccess.isOn(bundleID: Bundle.main.bundleIdentifier ?? "")
        if claudeAccess != isOn { claudeAccess = isOn }
        let connect = ConnectHint(defaults).isShown(accessOn: isOn)
        if showsConnect != connect { showsConnect = connect }
        if !isOn { history.erase() }
        return isOn
    }

    /// "Show How": the help on the website, how to connect Claude.
    func showConnectHelp() {
        ConnectHint(defaults).helpShown()
        readAccess()
        NSWorkspace.shared.open(ConnectHint.help)
    }

    /// Claude asked for an update: installed by the usual rules, also with Auto-update off, while access stays on.
    /// At most once a minute, so that a flood of requests does not send Diet to GitHub each time.
    private func updateAsked() {
        let clock = ContinuousClock()
        if let last = lastAsked, clock.now - last < ClaudeUpdate.checkPause { return }
        guard readAccess() else { return }
        lastAsked = clock.now
        let updater = updater, stillOn: @MainActor () -> Bool = { [weak self] in self?.readAccess() ?? false }
        Task { await updater.check(asked: stillOn) }
    }

    func setClaudeAccess(_ on: Bool) {
        defaults.set(on, forKey: ClaudeAccess.key)
        ConnectHint(defaults).accessChanged()
        let isOn = readAccess()
        if isOn != on {
            message = Notice("Could not change Claude access", detail: "Diet could not save the setting. It stays \(isOn ? "on" : "off").")
        } else if on {
            // The line under the icons says what to do next; it stays until the help is opened.
            message = nil
            if case .done = status { clear() }
        } else {
            message = Notice("Claude access is off", detail: "Its list of compressed images is erased.", isGood: true)
        }
    }

    // MARK: - Auto-launch

    func setAutoLaunch(_ on: Bool) {
        AutoLaunch.remember(on, in: defaults, isPassing: isPassing)
        message = AutoLaunch.set(on, MainApp(), app: "Diet").map { Notice($0) }
        autoLaunch = MainApp().state == .on
    }

    private struct MainApp: LoginItem {
        var state: LoginItemState {
            switch SMAppService.mainApp.status {
            case .enabled: .on
            case .requiresApproval: .needsApproval
            default: .off
            }
        }

        func turnOn() throws { try logged { try SMAppService.mainApp.register() } }
        func turnOff() throws { try logged { try SMAppService.mainApp.unregister() } }

        private func logged(_ change: () throws -> Void) throws {
            do { try change() } catch {
                NSLog("Diet could not change the login item: %@", error.localizedDescription)
                throw error
            }
        }
    }
}
