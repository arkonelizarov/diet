import DietCore
import SwiftUI

enum FooterItem { case folder, launch, update, quit }

struct PanelView: View {
    @ObservedObject var model: AppModel
    /// The footer icon under the pointer.
    @State var hovered: FooterItem?

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            header
            DropZone(model: model)
            footer
        }
        .padding(14)
        .frame(width: 290)
        // Opaque, so the desktop does not show through (also in screenshots).
        .background(Color(nsColor: .windowBackgroundColor).ignoresSafeArea())
    }

    /// A message takes the place of the title, so the window does not jump.
    private var header: some View {
        Group {
            if let message = model.message {
                Text(message).font(.caption).lineLimit(2).fixedSize(horizontal: false, vertical: true)
            } else {
                Text("Diet").font(.headline)
            }
        }
        .frame(maxWidth: .infinity, minHeight: 30, alignment: .leading)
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

/// Drop PNG images here, or click to choose them. The new copies go to ~/Diet, and Finder shows them.
private struct DropZone: View {
    @ObservedObject var model: AppModel
    @Environment(\.colorScheme) private var colorScheme
    @State private var isTargeted = false
    @State private var isHovered = false
    @Environment(\.isPicture) private var isPicture

    var body: some View {
        Button { model.choose() } label: {
            VStack(spacing: 8) {
                symbol.font(.system(size: 28, weight: .regular)).frame(height: 34).accessibilityHidden(true)
                Text(caption)
                    .font(.callout.monospacedDigit())
                    // A long name, and below it how many were skipped.
                    .lineLimit(3)
                    .truncationMode(.middle)
                    .multilineTextAlignment(.center)
            }
            .foregroundStyle(isLime ? onLime : .primary)
            .padding(.horizontal, 12)
            .frame(maxWidth: .infinity)
            .frame(height: 140)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .background {
            RoundedRectangle(cornerRadius: 14).fill(isLime ? AnyShapeStyle(lime.opacity(strong)) : AnyShapeStyle(.primary.opacity(isHovered ? 0.07 : 0.04)))
        }
        .overlay {
            RoundedRectangle(cornerRadius: 14)
                .strokeBorder(isTargeted ? AnyShapeStyle(lime) : AnyShapeStyle(.primary.opacity(isHovered ? 0.4 : 0.22)),
                              style: StrokeStyle(lineWidth: isTargeted ? 2.5 : 1.5, dash: isTargeted ? [] : [6, 5]))
        }
        .animation(.easeOut(duration: 0.15), value: isTargeted)
        .onHover { isHovered = $0 }
        .modifier(DropTarget(model: model, isTargeted: $isTargeted))
        .accessibilityLabel(caption)
        .accessibilityHint("Chooses PNG images to compress.")
    }

    @ViewBuilder private var symbol: some View {
        switch model.status {
        // ImageRenderer cannot draw the system spinner, so pictures of the window show a still one.
        case .working: if isPicture { Image(systemName: "circle.dotted") } else { ProgressView().controlSize(.regular) }
        case .done: Image(systemName: "checkmark.circle")
        case .ready: Image(systemName: isTargeted ? "arrow.down.circle" : "photo")
        }
    }

    private var caption: String {
        if isTargeted { return "Let go to compress" }
        switch model.status {
        case .ready: return "Drop PNG images here"
        case .working(let progress): return progress
        case .done(let result): return result
        }
    }

    private var isLime: Bool { isTargeted }
    private var lime: Color { Color(red: 0xD0 / 255, green: 1, blue: 0) }
    /// Darker in dark mode, where the text on it is white. Contrast is at least 4.5 to 1 in both.
    private var strong: Double { colorScheme == .dark ? 0.15 : 0.75 }
    private var onLime: Color { colorScheme == .dark ? .white : .black }
}

/// Takes the dropped files. Pictures of the window leave it out: ImageRenderer cannot draw a drop target.
private struct DropTarget: ViewModifier {
    @ObservedObject var model: AppModel
    @Binding var isTargeted: Bool
    @Environment(\.isPicture) private var isPicture

    func body(content: Content) -> some View {
        if isPicture {
            content
        } else {
            content.dropDestination(for: URL.self) { urls, _ in
                model.drop(urls)
                return true
            } isTargeted: {
                isTargeted = $0
            }
        }
    }
}

extension EnvironmentValues {
    /// True only in scripts/screenshot, which draws the window into a file.
    @Entry var isPicture = false
}
