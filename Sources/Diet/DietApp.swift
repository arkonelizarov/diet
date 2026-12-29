import Accessibility
import Carbon.HIToolbox
import Combine
import DietCore
import SwiftUI

@main
@MainActor
final class DietApp: NSObject, NSApplicationDelegate, NSWindowDelegate, NSDraggingDestination {
    private static let shared = DietApp()
    private let model = AppModel()
    private let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
    private lazy var panel = Panel(model: model)
    private var watching: AnyCancellable?
    private var announcements = Announcements()
    private var shownMood: Logo.Mood?
    /// Moves the menu bar logo while images are compressed, or takes the check mark away.
    private var squeezing: Timer?

    static func main() {
        // First of all: Claude's program gets no icon, no window and no other copy closed.
        switch MCPMode.asked(CommandLine.arguments) {
        case .yes: MCPMode.run { ClaudeMode.app() }
        case .wrongly:
            FileHandle.standardError.write(Data("Diet: --mcp takes no other arguments.\n".utf8))
            exit(64)
        case .no: break
        }
        OneCopy.keep([Bundle.main.bundleIdentifier ?? ""])
        NSApplication.shared.delegate = shared
        NSApplication.shared.setActivationPolicy(.accessory)
        NSApplication.shared.run()
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        showLogo()
        item.button?.target = self
        item.button?.action = #selector(toggle)
        item.button?.sendAction(on: .leftMouseDown)
        // Images can be dropped on the icon too.
        item.button?.window?.registerForDraggedTypes([.fileURL])
        item.button?.window?.delegate = self
        panel.onEscape = { [weak self] in self?.hide() }
        panel.onKey = { [weak self] in self?.record($0) ?? false }
        model.listener.onPress = { [weak self] in self?.toggle() }
        NSApp.mainMenu = menu()
        model.openWindow = { [weak self] in DispatchQueue.main.async { self?.show() } }
        watching = model.objectWillChange.receive(on: DispatchQueue.main).sink { [weak self] in
            self?.showLogo()
            self?.announce()
        }
        model.start(mayRestart: { [weak self] isCompressing in
            guard let self else { return false }
            return Idle.mayRestart(isWindowOpen: panel.isVisible, untouched: ProcessInfo.processInfo.systemUptime - panel.lastUsed,
                                   isAsking: NSApp.modalWindow != nil, isCompressing: isCompressing)
        })
        if !startedQuietly { openAfterLaunch() }
    }

    /// Started by macOS at login or by an update, not by a person: no window then.
    private var startedQuietly: Bool {
        if CommandLine.arguments.contains(Updater.quietly) { return true }
        let event = NSAppleEventManager.shared().currentAppleEvent
        return event?.eventID == kAEOpenApplication
            && event?.paramDescriptor(forKeyword: keyAEPropData)?.enumCodeValue == keyAELaunchedAsLogInItem
    }

    /// The menu bar places the icon a moment after launch. If it has not by then, the icon is hidden.
    private func openAfterLaunch() {
        Task {
            for _ in 0..<20 {
                try? await Task.sleep(for: .seconds(0.1))
                if WindowPlace.screen(of: iconFrame, in: Panel.screens) != nil { break }
            }
            // Let it come to rest there.
            try? await Task.sleep(for: .seconds(0.2))
            show()
        }
    }

    /// Opened again from Finder or Spotlight.
    func applicationShouldHandleReopen(_ app: NSApplication, hasVisibleWindows: Bool) -> Bool {
        // It may have been moved out of sight.
        if panel.isVisible, !panel.isWholeOnScreen { panel.place(under: iconFrame) }
        show()
        return false
    }

    /// A plain picture file while Diet waits. It pulls its waist in, again and again, while images are compressed, and shows a
    /// check mark for a few seconds when they are done.
    private func showLogo() {
        let (mood, label): (Logo.Mood, String) = switch model.status {
        case .ready: (.ready, "Diet")
        case .working: (.working, "Diet: compressing")
        case .done: (.done, "Diet: done")
        }
        guard mood != shownMood else { return }
        shownMood = mood
        item.button?.setAccessibilityLabel(label)
        squeezing?.invalidate()
        squeezing = nil
        switch mood {
        case .ready: item.button?.image = Logo.menuBarImage(squeeze: 0, done: false)
        case .done:
            item.button?.image = Logo.menuBarImage(squeeze: 1, done: true)
            // The check mark stays for a moment; then the mark is a plain file again, ready for more.
            let timer = Timer(timeInterval: 3, repeats: false) { [weak self] _ in
                MainActor.assumeIsolated {
                    self?.item.button?.image = Logo.menuBarImage(squeeze: 0, done: false)
                    self?.item.button?.setAccessibilityLabel("Diet")
                }
            }
            RunLoop.main.add(timer, forMode: .common)
            squeezing = timer
        case .working where NSWorkspace.shared.accessibilityDisplayShouldReduceMotion:
            item.button?.image = Logo.menuBarImage(squeeze: 1, done: false)
        case .working:
            let start = ProcessInfo.processInfo.systemUptime
            let timer = Timer(timeInterval: 1 / 30, repeats: true) { [weak self] _ in
                MainActor.assumeIsolated {
                    let squeeze = Logo.squeeze(after: ProcessInfo.processInfo.systemUptime - start)
                    self?.item.button?.image = Logo.menuBarImage(squeeze: squeeze, done: false)
                }
            }
            RunLoop.main.add(timer, forMode: .common)
            squeezing = timer
            timer.fire()
        }
    }

    /// VoiceOver says by itself what has changed, while the window shows it.
    private func announce() {
        let news: String? = switch model.status {
        case .done(let result): model.message?.spoken ?? result.spoken
        default: model.message?.spoken
        }
        guard let news = announcements.next(panel.isVisible ? news : nil) else { return }
        var text = AttributedString(news)
        text.accessibilitySpeechAnnouncementPriority = .high
        AccessibilityNotification.Announcement(text).post()
    }

    /// Never seen, because Diet has no menu bar of its own, but macOS takes the usual keys from it.
    private func menu() -> NSMenu {
        let app = NSMenu(), main = NSMenu()
        app.addItem(withTitle: "Close", action: #selector(hide), keyEquivalent: "w").target = self
        app.addItem(withTitle: "Quit Diet", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        main.addItem(withTitle: "Diet", action: nil, keyEquivalent: "").submenu = app
        return main
    }

    // MARK: - Window

    @objc private func toggle() { panel.isVisible ? hide() : show() }

    private var iconFrame: CGRect? { item.isVisible ? item.button?.window?.frame : nil }

    private func show() {
        guard !panel.isVisible else { return panel.makeKeyAndOrderFront(nil) }
        model.opened()
        panel.place(under: iconFrame)
        panel.lastUsed = ProcessInfo.processInfo.systemUptime
        panel.makeKeyAndOrderFront(nil)
        // The button drops its highlight when the mouse goes up, which ends its own event loop.
        RunLoop.main.perform(inModes: [.default]) { [weak self] in
            MainActor.assumeIsolated { if let self, self.panel.isVisible { self.item.button?.highlight(true) } }
        }
    }

    @objc private func hide() {
        model.isRecording = false
        guard panel.isVisible else { return }
        panel.orderOut(nil)
        item.button?.highlight(false)
        model.message = nil
    }

    /// Takes the keys for a new shortcut. Escape leaves it as it was, Delete turns it off.
    private func record(_ event: NSEvent) -> Bool {
        guard model.isRecording else { return false }
        switch Int(event.keyCode) {
        case kVK_Escape: model.isRecording = false
        case kVK_Delete: model.use(nil)
        default: if let new = Shortcut(event) { model.use(new) } else { NSSound.beep() }
        }
        return true
    }

    // MARK: - Dropping on the icon

    func draggingEntered(_ sender: any NSDraggingInfo) -> NSDragOperation {
        show()
        // Files that are not PNG are refused before they are let go, by their names only.
        return DropCheck(sender.draggingPasteboard.fileURLs).accepts ? .copy : []
    }

    func performDragOperation(_ sender: any NSDraggingInfo) -> Bool {
        let urls = sender.draggingPasteboard.fileURLs
        guard DropCheck(urls).accepts else { return false }
        model.drop(urls)
        show()
        return true
    }
}

/// The window under the menu bar icon, or in the corner of the screen if the icon is hidden. Like Freeport's, it stays open and over
/// other windows until it is closed, so images can be dragged to it from anywhere, and it can be moved.
final class Panel: NSPanel {
    var onEscape: () -> Void = {}
    /// Keys while a new shortcut is recorded; true when taken.
    var onKey: (NSEvent) -> Bool = { _ in false }
    /// When the window last got a click, a key or a move of the pointer.
    var lastUsed = 0.0
    private var sizing: NSKeyValueObservation?
    private static let uses: Set<NSEvent.EventType> = [.keyDown, .leftMouseDown, .rightMouseDown, .scrollWheel, .mouseMoved, .mouseEntered]

    init(model: AppModel) {
        super.init(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        let controller = NSHostingController(rootView: PanelView(model: model).clipShape(RoundedRectangle(cornerRadius: 12))
            .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(.primary.opacity(0.12), lineWidth: 0.5)))
        controller.sizingOptions = .preferredContentSize
        contentViewController = controller
        // Never seen, but VoiceOver says it.
        title = "Diet"
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
        level = .floating
        isMovableByWindowBackground = true
        // Panels hide by default when another app comes to the front, such as Finder with the new images.
        hidesOnDeactivate = false
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        isReleasedWhenClosed = false
        sizing = controller.observe(\.preferredContentSize) { [weak self] _, _ in
            MainActor.assumeIsolated { self?.fit() }
        }
    }

    override var canBecomeKey: Bool { true }
    override func cancelOperation(_ sender: Any?) { onEscape() }

    override func sendEvent(_ event: NSEvent) {
        if Self.uses.contains(event.type) { lastUsed = ProcessInfo.processInfo.systemUptime }
        if event.type == .keyDown, onKey(event) { return }
        super.sendEvent(event)
    }

    /// The main screen, the one with the menu bar, comes first.
    static var screens: [WindowPlace.Screen] { NSScreen.screens.map { .init(frame: $0.frame, visible: $0.visibleFrame) } }
    var isWholeOnScreen: Bool { Self.screens.contains { $0.visible.contains(frame) } }

    func place(under icon: NSRect?) {
        guard let size = contentViewController?.view.fittingSize, let frame = WindowPlace.frame(size, under: icon, on: Self.screens) else { return }
        setFrame(frame, display: true)
        invalidateShadow()
    }

    /// Grows downwards: the top stays where it is.
    private func fit() {
        guard isVisible, let size = contentViewController?.preferredContentSize, size.width > 0 else { return }
        setFrame(NSRect(x: frame.minX, y: frame.maxY - size.height, width: size.width, height: size.height), display: true)
        invalidateShadow()
    }
}
