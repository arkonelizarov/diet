import AppKit

/// Made-up data for pictures of the window. Changes nothing on the Mac.
@MainActor final class AppModel: ObservableObject {
    enum Status: Equatable {
        case ready
        case working(String)
        case done(String)
    }

    @Published var status = Status.ready
    @Published var message: String?
    @Published var autoLaunch = true
    @Published var autoUpdate = true
    @Published var updateNote: String?

    init() {
        let arguments = CommandLine.arguments
        if arguments.contains("working") { status = .working("Compressing 3 of 10…") }
        if arguments.contains("done") { status = .done("logo.png −72%, 412 kB less") }
        if arguments.contains("many") { status = .done("8 images −64%, 2.4 MB less\n2 skipped") }
        if arguments.contains("long") { status = .done("a very long name of a picture that somebody exported from a design tool.png −58%, 1.1 MB less") }
        if arguments.contains("small") { message = "icon.png is already small." }
        if arguments.contains("error") { message = "photo.jpg: Only PNG images are supported." }
        if arguments.contains("large") { message = "poster.png: Diet takes images up to 16 megapixels and 50 MB." }
        if arguments.contains("off") { (autoLaunch, autoUpdate) = (false, false) }
    }

    func drop(_ files: [URL]) {}
    func choose() {}
    func openFolder() {}
    func setAutoLaunch(_ on: Bool) { autoLaunch = on }
}
