import AppKit
import DietCore
import SwiftUI
import UniformTypeIdentifiers

enum FooterItem { case folder, launch, update, quit }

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

    private var version: String { Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "" }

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
            Spacer().overlay(alignment: hovered == .folder ? .leading : .trailing) { tip }
            // 16 points between the icons: each has 5 more on every side to click.
            HStack(spacing: 6) {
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

    /// Shown at once, unlike the system tooltip, which waits. It uses the free space next to the icons, so it covers nothing.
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

    private var tipText: String? {
        switch hovered {
        case .folder: "Open ~/Diet"
        case .launch: "Auto-launch \(model.autoLaunch ? "on" : "off")"
        case .update where model.autoUpdate && model.updateNote != nil: model.updateNote
        case .update: "Auto-update \(model.autoUpdate ? "on" : "off"), \(version)"
        case .quit: "Quit"
        case nil: nil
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
    private enum Shows { case dragging(DropCheck), working(String, Double), problem(Notice), done(Batch.Summary), ready }

    private var shows: Shows {
        if let dragging { return .dragging(dragging) }
        if case .working(let progress, let share) = model.status { return .working(progress, share) }
        if let message = model.message { return .problem(message) }
        if case .done(let summary) = model.status { return .done(summary) }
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
        .animation(reduceMotion ? nil : .easeOut(duration: 0.15), value: dragging)
        .onHover { isHovered = $0 }
        .modifier(DropTarget(model: model, dragging: $dragging))
        .accessibilityLabel(spoken)
        .accessibilityHint("Chooses PNG images to compress.")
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
            VStack(alignment: .leading, spacing: 10) {
                row(SqueezingFile(isMoving: !reduceMotion && !isPicture), Notice("Slimming down…", detail: progress))
                ProgressBar(share: share)
            }
        case .problem(let notice):
            row(DietFile(mark: .cross).foregroundStyle(.secondary), notice)
        case .done(let summary):
            Result(summary: summary, number: number)
        }
    }

    /// The file on the left, a title and a line under it.
    private func row(_ file: some View, _ notice: Notice) -> some View {
        HStack(spacing: 14) {
            file.frame(width: 44, height: 52)
            VStack(alignment: .leading, spacing: 3) {
                Text(notice.title).font(.system(size: 15, weight: .semibold)).lineLimit(2).truncationMode(.middle)
                if let detail = notice.detail {
                    Text(detail).font(.callout).foregroundStyle(.secondary).lineLimit(3).fixedSize(horizontal: false, vertical: true)
                }
            }
            Spacer(minLength: 0)
        }
    }

    private var spoken: String {
        switch shows {
        case .ready: "Drop PNG images here, or choose them."
        case .dragging(let check): check.notice.spoken
        case .working(let progress, _): "Compressing \(progress)"
        case .problem(let notice): notice.spoken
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
            Text(summary.caption).font(.caption).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
        }
    }
}

/// The file pulls its waist in, again and again, while images are compressed. Still with Reduce Motion.
private struct SqueezingFile: View {
    let isMoving: Bool
    @State private var start = Date()

    var body: some View {
        if isMoving {
            TimelineView(.animation) { timeline in
                DietFile(squeeze: Logo.squeeze(after: timeline.date.timeIntervalSince(start)))
            }
        } else {
            DietFile(squeeze: 1)
        }
    }
}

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
