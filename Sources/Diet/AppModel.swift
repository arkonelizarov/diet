import AppKit
import DietCore
import ServiceManagement
import UniformTypeIdentifiers

@MainActor
final class AppModel: ObservableObject {
    /// What happens with the dropped images.
    enum Status: Equatable {
        case ready
        case working(name: String, left: Int)
        /// The last result, until the next drop.
        case done(String)
    }

    @Published private(set) var status = Status.ready
    /// A problem, in one sentence. A new one replaces the old one.
    @Published var message: String?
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

    private let defaults: UserDefaults
    private let output = Output.standard
    private let isPassing = Place.isPassing(Bundle.main.bundleURL)
    private let updater: Updater
    private var waiting: [URL] = []
    private(set) var isCompressing = false
    /// Opens the window again after a file dialog: it closes when the dialog takes the keyboard.
    var openWindow: () -> Void = {}

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        autoUpdate = defaults.object(forKey: "autoUpdate") as? Bool ?? true
        func info(_ key: String) -> String { Bundle.main.object(forInfoDictionaryKey: key) as? String ?? "" }
        updater = Updater(repository: info("DietUpdateRepository"), team: info("DietTeam"))
    }

    /// `mayRestart` says whether an update would disturb nobody, also given whether images are being compressed.
    func start(mayRestart: @escaping @MainActor (Bool) -> Bool) {
        message = AutoLaunch.firstStart(defaults, MainApp(), app: "Diet", isPassing: isPassing)
        autoLaunch = MainApp().state == .on
        output.removeLeftovers()
        updater.onNote = { [weak self] in self?.updateNote = $0 }
        updater.start(isEnabled: { [weak self] in self?.autoUpdate ?? false }, mayRestart: { [weak self] in mayRestart(self?.isCompressing ?? false) })
    }

    /// The window opens. Auto-launch may have been changed in System Settings meanwhile.
    func opened() {
        autoLaunch = MainApp().state == .on
        if message == nil, isPassing { message = "Move Diet to Applications." }
    }

    // MARK: - Images

    /// Compresses one file after another and shows all new ones in Finder at the end.
    func drop(_ files: [URL]) {
        message = nil
        let room = Job.maxWaiting - waiting.count
        if files.count > room { message = "Diet takes up to \(Job.maxWaiting) images at a time." }
        waiting += files.prefix(max(room, 0))
        guard !isCompressing, !waiting.isEmpty else { return }
        isCompressing = true
        Task { await compressWaiting() }
    }

    private func compressWaiting() async {
        var saved: [URL] = [], before = 0, after = 0
        var lastName = ""
        while !waiting.isEmpty {
            let file = waiting.removeFirst()
            lastName = file.lastPathComponent
            status = .working(name: lastName, left: waiting.count)
            switch await Job.run(file, output: output) {
            case .saved(let url, let old, let new):
                saved.append(url)
                before += old
                after += new
            case .alreadySmall:
                message = "\(lastName) is already small."
            case .failed(let failure):
                message = "\(lastName): \(failure.message)"
            }
        }
        isCompressing = false
        if saved.isEmpty {
            status = .ready
            return
        }
        let name = saved.count == 1 ? saved[0].lastPathComponent : "\(saved.count) images"
        status = .done("\(name) \(Self.saving(before: before, after: after))")
        NSWorkspace.shared.activateFileViewerSelecting(saved)
    }

    /// "−72%", in the Mac's own number format.
    static func saving(before: Int, after: Int) -> String {
        guard before > 0 else { return "" }
        let share = Double(before - after) / Double(before)
        return "−" + share.formatted(.percent.precision(.fractionLength(0)))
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

    func openFolder() {
        var isFolder: ObjCBool = false
        guard FileManager.default.fileExists(atPath: output.folder.path, isDirectory: &isFolder), isFolder.boolValue else {
            message = "Nothing has been saved yet."
            return
        }
        NSWorkspace.shared.open(output.folder)
    }

    // MARK: - Auto-launch

    func setAutoLaunch(_ on: Bool) {
        AutoLaunch.remember(on, in: defaults, isPassing: isPassing)
        message = AutoLaunch.set(on, MainApp(), app: "Diet")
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
