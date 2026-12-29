import AppKit
import DietCore

/// Made-up data for pictures of the window. Changes nothing on the Mac.
@MainActor final class AppModel: ObservableObject {
    enum Status: Equatable {
        case ready
        case working(String, share: Double)
        case done(Batch.Summary)
    }

    @Published var status = Status.ready
    @Published var message: Notice?
    @Published var autoLaunch = true
    @Published var claudeAccess = false
    @Published var showsConnect = false
    @Published var autoUpdate = true
    @Published var updateNote: String?

    init() {
        let arguments = CommandLine.arguments
        if arguments.contains("working") { status = .working(arguments.contains("longname") ? Self.longName : "3 of 10", share: 0.2) }
        if arguments.contains("done") {
            status = .done(Batch.Summary(what: "logo.png", before: "18 KB", after: "7 KB", percent: "−61%", lighter: "11 KB lighter", skipped: 0))
        }
        if arguments.contains("many") {
            status = .done(Batch.Summary(what: "8 images", before: "3.8 MB", after: "1.4 MB", percent: "−64%", lighter: "2.4 MB lighter", skipped: 2))
        }
        if arguments.contains("long") {
            status = .done(Batch.Summary(what: "a very long name of a picture that somebody exported from a design tool.png", before: "1.9 MB",
                                         after: "820 KB", percent: "−58%", lighter: "1.1 MB lighter", skipped: 0))
        }
        if arguments.contains("small") { message = Notice(file: arguments.contains("longname") ? Self.longName : "icon.png", title: "is already small", detail: "Nothing to slim down.") }
        if arguments.contains("error") { message = Notice(file: arguments.contains("longname") ? Self.longName : "photo.png", detail: "This PNG could not be read.") }
        if arguments.contains("large") { message = Notice(file: arguments.contains("longname") ? Self.longName : "poster.png", detail: "Diet takes images up to 16 megapixels and 50 MB.") }
        if arguments.contains("move") { message = Notice("Move Diet to Applications", detail: "It runs from the disk image now.") }
        if arguments.contains("taken") { message = Notice("⌃⌥⌘D is taken", detail: "macOS or another app uses it. Click the keyboard to choose other keys.") }
        if arguments.contains("off") { (autoLaunch, autoUpdate) = (false, false) }
        if arguments.contains("claude") {
            claudeAccess = true
            showsConnect = true
        }
    }

    static let longName = "Screenshot 2026-12-22 at 14.07.31 with a very long name from a design tool.png"

    func drop(_ files: [URL]) {}
    func choose() {}
    func clear() {}
    @Published var shortcut: Shortcut? = CommandLine.arguments.contains("keysoff") ? nil : .standard
    @Published var isRecording = CommandLine.arguments.contains("recording")
    var folderPath: String { Output.standard.shownPath }
    func openFolder() {}
    func setAutoLaunch(_ on: Bool) { autoLaunch = on }
    func setClaudeAccess(_ on: Bool) { claudeAccess = on }
    func showConnectHelp() { showsConnect = false }
}
