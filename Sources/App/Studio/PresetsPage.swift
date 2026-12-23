import SwiftUI
import WallpaperConfig

struct PresetsPage: View {
    let controller: AppController
    @State private var name = ""
    /// The preset being renamed, and its new name.
    @State private var renaming: String?
    @State private var newName = ""
    @FocusState private var renameFocused: Bool

    var body: some View {
        VStack(spacing: 14) {
            HStack {
                TextField("Name", text: $name, prompt: Text("Name for the current look")).labelsHidden().onSubmit(save)
                Button("Save", action: save).disabled(name.trimmingCharacters(in: .whitespaces).isEmpty)
                Button { NSWorkspace.shared.open(controller.presetStore.folder) } label: { Image(systemName: "folder") }
                    .help("Show the presets in Finder").accessibilityLabel("Show the presets in Finder")
            }
            VStack(spacing: 2) { ForEach(controller.presets, id: \.name) { row($0.name, $0.look) } }
            if controller.presets.isEmpty { Text("No presets yet. Give the current look a name to keep it.").font(.callout).foregroundStyle(.secondary) }
            if let bundled = controller.bundledPresets, !controller.presetStore.missing(from: bundled).isEmpty {
                Button("Restore Starter Presets") { controller.attempt("restore the starter presets") { controller.presetStore.restore(from: bundled) } }
                    .controlSize(.small)
            }
        }
    }

    private func row(_ preset: String, _ look: Look) -> some View {
        let active = preset == controller.activePreset
        return HStack(spacing: 10) {
            Thumbnail(image: controller.thumbnail(look)).frame(width: 64)
            if renaming == preset {
                TextField("New name", text: $newName).labelsHidden().focused($renameFocused).onSubmit { rename(preset) }.onExitCommand { renaming = nil }
            } else {
                VStack(alignment: .leading, spacing: 1) {
                    Text(preset).lineLimit(1)
                    Text(look.family.title).font(.caption).foregroundStyle(.secondary)
                }
            }
            Spacer(minLength: 0)
            if active { Image(systemName: "checkmark").foregroundStyle(Color.accentColor).accessibilityLabel("In use") }
            Menu { actions(preset) } label: { Image(systemName: "ellipsis.circle") }
                .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize().accessibilityLabel("Actions for \(preset)")
        }
        .padding(6)
        .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(.primary.opacity(active ? 0.07 : 0)))
        .contentShape(Rectangle())
        .onTapGesture { if renaming != preset { controller.loadPreset(preset) } }
        .contextMenu { actions(preset) }
        .accessibilityElement(children: .contain)
        .accessibilityAction(named: "Use") { controller.loadPreset(preset) }
    }

    @ViewBuilder private func actions(_ preset: String) -> some View {
        Button("Use") { controller.loadPreset(preset) }
        Button("Rename…") { newName = preset; renaming = preset; renameFocused = true }
        Button("Duplicate") { controller.attempt("duplicate “\(preset)”") { try controller.presetStore.duplicate(preset) } }
        Divider()
        Button("Move to Trash") { controller.attempt("move “\(preset)” to the Trash") { try controller.presetStore.trash(preset) } }
    }

    private func save() {
        let wanted = PresetStore.clean(name)
        if controller.presetStore.exists(wanted) {
            let alert = NSAlert()
            alert.messageText = "Replace “\(wanted)”?"
            alert.informativeText = "A preset with this name exists. Replacing it cannot be undone."
            alert.addButton(withTitle: "Replace").hasDestructiveAction = true
            alert.addButton(withTitle: "Cancel")
            NSApp.activate(ignoringOtherApps: true)
            guard alert.runModal() == .alertFirstButtonReturn else { return }
        }
        controller.attempt("save “\(wanted)”") {
            try controller.presetStore.save(as: wanted)
            name = ""
        }
    }

    private func rename(_ preset: String) {
        renaming = nil
        controller.attempt("rename “\(preset)”") { try controller.presetStore.rename(preset, to: newName) }
    }
}
