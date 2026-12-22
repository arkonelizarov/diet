import AppKit

/// Made-up data for pictures of the window. Changes nothing on the Mac.
@MainActor final class AppModel: ObservableObject {
    enum Status: Equatable {
        case ready
        case working(name: String, left: Int)
        case done(String)
    }

    @Published var status = Status.ready
    @Published var message: String?
    @Published var autoLaunch = true
    @Published var autoUpdate = true
    @Published var updateNote: String?

    init() {
        let arguments = CommandLine.arguments
        if arguments.contains("working") { status = .working(name: "logo.png", left: 2) }
        if arguments.contains("done") { status = .done("logo.png −72%") }
        if arguments.contains("many") { status = .done("3 images −64%") }
        if arguments.contains("long") { status = .done("a very long name of a picture that somebody exported from a design tool.png −58%") }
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
