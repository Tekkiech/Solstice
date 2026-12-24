import SwiftUI
import WallpaperConfig

/// What opens from the menu bar: enough to choose a look, a time and export it. The rest is in the studio.
struct PanelView: View {
    /// Closes the panel. NSWindow.close would too, but then the next click on the icon does nothing.
    @Environment(\.dismiss) private var dismiss
    @Bindable var controller: AppController

    static let width: CGFloat = 380

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            header
            PreviewPicture(controller: controller)
            VStack(spacing: 6) {
                DayScrubber(hour: $controller.hour, colours: controller.skyColours, light: controller.look.lightHour,
                            dark: controller.look.darkHour, sun: controller.moment.sun)
                HStack {
                    Text(DayScrubber.time(controller.hour)).monospacedDigit()
                    Spacer()
                    Text(DayScrubber.describe(controller.moment.sun)).foregroundStyle(.secondary)
                }
                .font(.callout)
            }
            FamilyPicker(controller: controller)
            HStack(spacing: 8) {
                PresetMenu(controller: controller)
                Button { controller.edit { $0.seed = .random(in: Look.Limits.seed) } } label: {
                    Label("New Shapes", systemImage: "shuffle").frame(maxWidth: .infinity)
                }
                .help("Draw the same scene with other shapes")
            }
            Divider()
            VStack(alignment: .leading, spacing: 6) {
                ExportControls(controller: controller)
                if controller.exporting == nil {
                    Text(ExportControls.summary(controller.preferences)).font(.caption).foregroundStyle(.secondary).frame(maxWidth: .infinity)
                }
            }
            LastExport(controller: controller)
            UpdateRow(updates: controller.updates)
            if !controller.problems.isEmpty || !controller.notices.isEmpty { MessageList(controller: controller) }
            Divider()
            footer
        }
        .padding(14)
        .frame(width: Self.width)
        // The menu bar window's own material is so clear that whatever is behind it decides the contrast.
        .background { Rectangle().fill(.thickMaterial).ignoresSafeArea() }
        .onAppear {
            controller.refreshPresets()
            controller.refreshLoginItem()
        }
        // Esc. onExitCommand hears it only while a control has the focus.
        .background { Button("") { dismiss() }.keyboardShortcut(.cancelAction).opacity(0).accessibilityHidden(true) }
    }

    private var header: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(AppController.appName).font(.headline)
            Spacer()
            Text(controller.activePreset ?? controller.look.family.title).font(.callout).foregroundStyle(.secondary).lineLimit(1)
        }
    }

    private var footer: some View {
        HStack {
            Button("Open Studio…") { dismiss(); StudioWindow.shared.show(controller) }.keyboardShortcut(",", modifiers: .command)
            Spacer()
            Button("Quit") { NSApp.terminate(nil) }.keyboardShortcut("q", modifiers: .command)
        }
        .buttonStyle(.accessoryBar)
    }
}

/// Loads a preset, or opens the studio to save and manage them.
struct PresetMenu: View {
    let controller: AppController
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        Menu {
            ForEach(controller.presets, id: \.name) { preset in
                Button { controller.loadPreset(preset.name) } label: {
                    if preset.name == controller.activePreset { Label(preset.name, systemImage: "checkmark") } else { Text(preset.name) }
                }
            }
            Divider()
            Button("Save or Manage Presets…") { dismiss(); StudioWindow.shared.show(controller, page: .presets) }
        } label: {
            Label(controller.activePreset ?? "Presets", systemImage: "square.stack").lineLimit(1).truncationMode(.middle).frame(maxWidth: .infinity)
        }
        .menuStyle(.button)
    }
}

/// A newer release: install it, read about it, or hide the row until the next launch.
struct UpdateRow: View {
    let updates: UpdateCheck

    var body: some View {
        if let update = updates.available, !updates.dismissed {
            HStack(spacing: 8) {
                Image(systemName: "arrow.down.circle.fill").foregroundStyle(Color.accentColor)
                switch updates.install {
                case .working(let text):
                    Text(text).font(.callout)
                    Spacer()
                    ProgressView().controlSize(.small)
                case .failed(let reason):
                    Text(reason).font(.callout).fixedSize(horizontal: false, vertical: true)
                    Spacer()
                    Link("Download", destination: update.page)
                case .idle:
                    Text("Solstice \(update.version) is available").font(.callout)
                    Spacer()
                    if updates.canInstall {
                        Button("Install") { updates.installAvailable() }.controlSize(.small)
                    } else {
                        Link("Download", destination: update.page)
                    }
                    Button { updates.dismissed = true } label: { Image(systemName: "xmark") }
                        .buttonStyle(.borderless).help("Hide until the next launch").accessibilityLabel("Hide")
                }
            }
        }
    }
}
