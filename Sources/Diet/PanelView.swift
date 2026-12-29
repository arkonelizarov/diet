import AppKit
import DietCore
import SwiftUI
import UniformTypeIdentifiers

enum FooterItem { case folder, shortcut, claude, launch, update, quit }

struct PanelView: View {
    @ObservedObject var model: AppModel
    /// The footer icon under the pointer.
    @State var hovered: FooterItem?
    /// What is being dragged over the drop area. Set from outside only for pictures of the window.
    @State var dragging: DropCheck?

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            DropZone(model: model, dragging: $dragging)
            footer
        }
        .padding(14)
        .frame(width: 290)
        // Opaque, so the desktop does not show through (also in screenshots).
        .background(Color(nsColor: .windowBackgroundColor).ignoresSafeArea())
    }

    /// "0.1.1 (2)".
    private var version: String {
        func info(_ key: String) -> String { Bundle.main.object(forInfoDictionaryKey: key) as? String ?? "" }
        return Release.shown(version: info("CFBundleShortVersionString"), build: info("CFBundleVersion"))
    }

    private var footer: some View {
        HStack(spacing: 14) {
            Button { model.openFolder() } label: {
                Image(systemName: "folder").frame(width: 28, height: 28).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .foregroundStyle(.primary.opacity(hovered == .folder ? 1 : 0.68))
            .padding(-5)
            .onHover { hover(.folder, $0) }
            .accessibilityLabel("Open the Diet folder")
            button(.shortcut, model.shortcut == nil && !model.isRecording ? .keysOff : .keys, isOn: model.isRecording) { model.isRecording.toggle() }
                .padding(-5)
                .accessibilityLabel("Keyboard shortcut")
                .accessibilityValue(model.isRecording ? "Press new keys" : model.shortcut?.text ?? "Off")
            Spacer()
            // 16 points between the icons: each has 5 more on every side to click.
            HStack(spacing: 6) {
                button(.claude, model.claudeAccess ? .claudeOn : .claudeOff, isOn: model.claudeAccess) { model.setClaudeAccess(!model.claudeAccess) }
                    .accessibilityLabel("Claude access")
                    .accessibilityValue(model.claudeAccess ? "On" : "Off")
                    .accessibilityHint("Lets Claude compress images, list them and update Diet. Image names go to its AI service; turning it off erases that list.")
                button(.launch, model.autoLaunch ? .launchOn : .launchOff, isOn: model.autoLaunch) { model.setAutoLaunch(!model.autoLaunch) }
                    .accessibilityLabel("Auto-launch")
                    .accessibilityValue(model.autoLaunch ? "On" : "Off")
                button(.update, model.autoUpdate ? .updateOn : .updateOff, isOn: model.autoUpdate) { model.autoUpdate.toggle() }
                    .accessibilityLabel("Auto-update")
                    .accessibilityValue(model.autoUpdate ? "On" : "Off")
                    .accessibilityHint([model.updateNote, "Version \(version)"].compactMap { $0 }.joined(separator: ". "))
                button(.quit, .quit) { NSApp.terminate(nil) }
                    .accessibilityLabel("Quit Diet")
            }
            // The space to click around the icons takes no room in the window.
            .padding(.horizontal, -5)
            .padding(.vertical, -6.5)
        }
        .font(.system(size: 13, weight: .medium))
        // Just above the icons, on the side of the one under the pointer, so it never covers an icon.
        .overlay(alignment: isTipLeading ? .topLeading : .topTrailing) {
            tip.alignmentGuide(.top) { $0[.bottom] + 2 }
        }
        .onDisappear { hovered = nil }
    }

    private func button(_ item: FooterItem, _ icon: FooterIcon, isOn: Bool = false, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            icon.image.frame(width: 28, height: 28).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .foregroundStyle(isOn ? Color.accentColor : .primary.opacity(hovered == item ? 1 : 0.68))
        .onHover { hover(item, $0) }
    }

    /// Shown at once, unlike the system tooltip, which waits.
    @ViewBuilder private var tip: some View {
        if let tipText {
            Text(tipText)
                .font(.caption)
                .lineLimit(2)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 6))
                .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(.primary.opacity(0.12)))
                .shadow(color: .black.opacity(0.18), radius: 4, y: 1)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
    }

    private var isTipLeading: Bool { [.folder, .shortcut].contains(hovered) || model.isRecording }

    private var tipText: String? {
        if model.isRecording { return "Press new keys · ⌫ turns off" }
        switch hovered {
        case .shortcut: return model.shortcut.map { "Open with \($0.text)" } ?? "Shortcut off"
        default: break
        }
        return switch hovered {
        case .folder: "Open \(model.folderPath)"
        case .claude: model.claudeAccess ? "Claude access on. Turning it off erases its list" : "Claude access off"
        case .launch: "Auto-launch \(model.autoLaunch ? "on" : "off")"
        case .update where model.autoUpdate && model.updateNote != nil: model.updateNote
        case .update: ["Auto-update \(model.autoUpdate ? "on" : "off")", version].filter { !$0.isEmpty }.joined(separator: ", ")
        case .quit: "Quit"
        case .shortcut, nil: nil
        }
    }

    private func hover(_ icon: FooterItem, _ inside: Bool) {
        if inside { hovered = icon } else if hovered == icon { hovered = nil }
    }
}

/// Drop PNG images here, or click to choose them. The new copies go to ~/Diet, and Finder shows them. Everything the window
/// has to say is said here: what is dragged over it, the progress, the result and any problem.
private struct DropZone: View {
    @ObservedObject var model: AppModel
    @Binding var dragging: DropCheck?
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.isPicture) private var isPicture
    @State private var isHovered = false

    /// What the area shows, the first that applies.
    private enum Shows { case dragging(DropCheck), working(String, Double), problem(Notice), done(Batch.Summary), connect, ready }

    private var shows: Shows {
        if let dragging { return .dragging(dragging) }
        if case .working(let progress, let share) = model.status { return .working(progress, share) }
        if let message = model.message { return .problem(message) }
        if case .done(let summary) = model.status { return .done(summary) }
        if model.showsConnect { return .connect }
        return .ready
    }

    var body: some View {
        Button { model.choose() } label: {
            content
                .padding(.horizontal, 14)
                .frame(maxWidth: .infinity)
                .frame(height: 124)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .background { RoundedRectangle(cornerRadius: 14).fill(fill) }
        .overlay {
            RoundedRectangle(cornerRadius: 14)
                .strokeBorder(border, style: StrokeStyle(lineWidth: dragging == nil ? 1.5 : 2.5, dash: dragging == nil ? [6, 5] : []))
        }
        .overlay(alignment: .topTrailing) {
            if isClearable {
                ClearButton { model.clear() }.padding(6)
            }
        }
        .overlayPreferenceValue(ButtonPlace.self) { place in
            if let place, case .connect = shows {
                GeometryReader { area in
                    let frame = area[place]
                    Button(ConnectHint.notice.button ?? "") { model.showConnectHelp() }
                        .controlSize(.small)
                        .position(x: frame.midX, y: frame.midY)
                        .accessibilityHint("Opens how to connect Claude to Diet, on superdone.co.")
                }
            }
        }
        .animation(reduceMotion ? nil : .easeOut(duration: 0.15), value: dragging)
        .onHover { isHovered = $0 }
        .modifier(DropTarget(model: model, dragging: $dragging))
        .accessibilityLabel(spoken)
        .accessibilityHint("Chooses PNG images to compress.")
        .accessibilityAction(named: "Show How") { if case .connect = shows { model.showConnectHelp() } }
    }

    // MARK: - What is in it

    @ViewBuilder private var content: some View {
        switch shows {
        case .ready:
            row(DietFile().opacity(0.85), Notice("Drop PNGs here", detail: "or click to pick them.\nThey come out lighter."))
        case .dragging(let check) where check.accepts:
            row(DietFile(squeeze: 0.7), check.notice).foregroundStyle(onLime)
        case .dragging(let check):
            row(DietFile(mark: .cross).foregroundStyle(.red.opacity(0.8)), check.notice)
        case .working(let progress, let share):
            HStack(spacing: 8) {
                // Pictures of the window show one moment of the jump; Reduce Motion shows the file standing.
                JumpRope(share: share, isMoving: !reduceMotion && !isPicture, moment: isPicture ? 0.6 : nil)
                    .frame(width: 92, height: 106)
                    .padding(.leading, -8)
                VStack(alignment: .leading, spacing: 3) {
                    Text("Slimming down…").font(.system(size: 15, weight: .semibold))
                    Text(progress).font(.callout).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
                    ProgressBar(share: share).padding(.top, 9)
                }
            }
        case .problem(let notice):
            row(DietFile(mark: notice.isGood ? .check : .cross).foregroundStyle(.secondary), notice)
        case .done(let summary):
            Result(summary: summary, number: number)
        case .connect:
            row(DietFile(mark: .check).foregroundStyle(.secondary), ConnectHint.notice)
        }
    }

    /// The file on the left, a title and a line under it.
    private func row(_ file: some View, _ notice: Notice) -> some View {
        HStack(spacing: 14) {
            file.frame(width: 44, height: 52)
            VStack(alignment: .leading, spacing: 3) {
                // Only the name is shortened, in the middle, so its ending stays; what is said about it is always whole.
                if let file = notice.file {
                    Text(file).font(.system(size: 15, weight: .semibold)).lineLimit(1).truncationMode(.middle)
                        .padding(.trailing, 16) // clear of the cross in the corner
                }
                if !notice.title.isEmpty {
                    Text(notice.title).font(.system(size: 15, weight: .semibold)).fixedSize(horizontal: false, vertical: true)
                }
                if let detail = notice.detail {
                    Text(detail).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
                if let button = notice.button {
                    // Only its place: the real button lies over the area, outside the area's own button, like the cross.
                    Button(button) {}
                        .controlSize(.small)
                        .anchorPreference(key: ButtonPlace.self, value: .bounds) { $0 }
                        .hidden()
                        .accessibilityHidden(true)
                        .padding(.top, 4)
                }
            }
            Spacer(minLength: 0)
        }
    }

    /// A result or a problem can be put away.
    private var isClearable: Bool {
        switch shows {
        case .done, .problem: true
        default: false
        }
    }

    private var spoken: String {
        switch shows {
        case .ready: "Drop PNG images here, or choose them."
        case .dragging(let check): check.notice.spoken
        case .working(let progress, _): "Compressing \(progress)"
        case .problem(let notice): notice.spoken
        case .connect: ConnectHint.notice.spoken
        case .done(let summary): summary.spoken
        }
    }

    // MARK: - Colours

    private var lime: Color { Color(red: 0xD0 / 255, green: 1, blue: 0) }
    /// Lime that can be read as text: on light windows a darker olive. Contrast is at least 4.5 to 1 in both.
    private var number: Color { colorScheme == .dark ? lime : Color(red: 0.33, green: 0.45, blue: 0) }
    /// On the lime area: black, or white in dark mode, where the lime is dimmed.
    private var onLime: Color { colorScheme == .dark ? .white : .black }

    private var fill: AnyShapeStyle {
        switch dragging {
        case .some(let check) where check.accepts: AnyShapeStyle(lime.opacity(colorScheme == .dark ? 0.15 : 0.75))
        case .some: AnyShapeStyle(Color.red.opacity(colorScheme == .dark ? 0.16 : 0.10))
        case nil: AnyShapeStyle(.primary.opacity(isHovered ? 0.07 : 0.04))
        }
    }

    private var border: AnyShapeStyle {
        switch dragging {
        case .some(let check) where check.accepts: AnyShapeStyle(lime)
        case .some: AnyShapeStyle(Color.red.opacity(0.7))
        case nil: AnyShapeStyle(.primary.opacity(isHovered ? 0.4 : 0.22))
        }
    }
}

/// Where the button under a line goes, such as "Show How".
private struct ButtonPlace: PreferenceKey {
    static let defaultValue: Anchor<CGRect>? = nil
    static func reduce(value: inout Anchor<CGRect>?, nextValue: () -> Anchor<CGRect>?) { value = value ?? nextValue() }
}

/// Puts the result or the problem away: a small cross in the corner of the area.
private struct ClearButton: View {
    let action: () -> Void
    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            Image(systemName: "xmark")
                .font(.system(size: 10, weight: .bold))
                .foregroundStyle(isHovered ? .primary : .secondary)
                .frame(width: 20, height: 20)
                .background(Circle().fill(.primary.opacity(isHovered ? 0.12 : 0.06)))
                .frame(width: 28, height: 28)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
        .help("Clear")
        .accessibilityLabel("Clear")
    }
}

/// The result: the heavy file before, the slim one after, and how much lighter in large type.
private struct Result: View {
    let summary: Batch.Summary
    let number: Color

    var body: some View {
        VStack(spacing: 4) {
            HStack(alignment: .bottom, spacing: 10) {
                VStack(spacing: 2) {
                    DietFile(width: 1.2).frame(width: 40, height: 40).opacity(0.35)
                    Text(summary.before).font(.caption.monospacedDigit()).strikethrough().foregroundStyle(.secondary)
                }
                Image(systemName: "arrow.right").font(.callout.weight(.bold)).foregroundStyle(.secondary).padding(.bottom, 20)
                VStack(spacing: 2) {
                    DietFile(squeeze: 1, mark: .check, width: 0.8).frame(width: 40, height: 40)
                    Text(summary.after).font(.caption.monospacedDigit().weight(.semibold))
                }
                Spacer(minLength: 0)
                Text(summary.percent)
                    .font(.system(size: 38, weight: .bold, design: .rounded)).monospacedDigit()
                    .foregroundStyle(number)
                    .lineLimit(1).minimumScaleFactor(0.7)
                    .padding(.bottom, 14)
            }
            // Only the name is shortened; "· 11 KB lighter · 2 skipped" is always whole.
            HStack(spacing: 0) {
                Text(summary.what).lineLimit(1).truncationMode(.middle)
                Text(summary.rest).lineLimit(1).fixedSize()
            }
            .font(.caption).foregroundStyle(.secondary)
        }
    }
}

/// The file pulls its waist in, again and again, while images are compressed. Still with Reduce Motion.
private struct ProgressBar: View {
    let share: Double

    var body: some View {
        GeometryReader { space in
            ZStack(alignment: .leading) {
                Capsule().fill(.primary.opacity(0.1))
                Capsule().fill(Color(red: 0xD0 / 255, green: 1, blue: 0)).frame(width: max(6, space.size.width * share))
            }
        }
        .frame(height: 6)
        .accessibilityHidden(true)
    }
}

/// Takes the dropped files, and says while they are dragged whether they will do. Only their names are looked at then;
/// every file is checked again when it is compressed. Pictures of the window leave it out: ImageRenderer cannot draw a drop
/// target.
private struct DropTarget: ViewModifier {
    @ObservedObject var model: AppModel
    @Binding var dragging: DropCheck?
    @Environment(\.isPicture) private var isPicture

    func body(content: Content) -> some View {
        if isPicture {
            content
        } else {
            content.onDrop(of: [.fileURL], delegate: Delegate(model: model, dragging: $dragging))
        }
    }

    struct Delegate: DropDelegate {
        let model: AppModel
        @Binding var dragging: DropCheck?

        /// The files being dragged, from the system's drag pasteboard: their addresses, not what is in them.
        private var files: [URL] { NSPasteboard(name: .drag).fileURLs }

        // Refused files still enter, so the area can say why; the proposal below then refuses the drop.
        func validateDrop(info: DropInfo) -> Bool { true }
        func dropEntered(info: DropInfo) { dragging = DropCheck(files) }
        func dropUpdated(info: DropInfo) -> DropProposal? { DropProposal(operation: dragging?.accepts == false ? .forbidden : .copy) }
        func dropExited(info: DropInfo) { dragging = nil }

        func performDrop(info: DropInfo) -> Bool {
            dragging = nil
            let files = files
            guard DropCheck(files).accepts else { return false }
            model.drop(files)
            return true
        }
    }
}

extension NSPasteboard {
    /// The files on it, without reading what is in them.
    var fileURLs: [URL] {
        readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL] ?? []
    }
}

extension EnvironmentValues {
    /// True only in scripts/screenshot, which draws the window into a file.
    @Entry var isPicture = false
}
