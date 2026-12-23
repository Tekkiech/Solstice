import SwiftUI
import WallpaperConfig

struct ExportPage: View {
    @Bindable var controller: AppController
    @State private var name = ""

    var body: some View {
        VStack(spacing: 18) {
            PageSection(title: "Wallpaper", note: kindNote) {
                Picker("Changes with", selection: $controller.preferences.kind) {
                    Text("Follows the Sun").tag(DynamicKind.solar)
                    Text("Light and Dark").tag(DynamicKind.appearance)
                }
                .pickerStyle(.segmented).labelsHidden()
            }
            PageSection(title: "File") {
                HStack(spacing: 10) {
                    Text("Size").foregroundStyle(.secondary).frame(width: 74, alignment: .leading)
                    Picker("Size", selection: $controller.preferences.size) {
                        Text("5K, 5120 × 2880").tag(ExportSize.fiveK)
                        Text("6K, 6016 × 3384").tag(ExportSize.sixK)
                    }
                    .labelsHidden()
                    Spacer(minLength: 0)
                }
                .font(.callout)
                ValueSlider(title: "Pictures", value: Binding(get: { Double(frames) }, set: { controller.preferences.frames = Int($0) }),
                            range: Double(Preferences.frameCounts.lowerBound)...Double(Preferences.frameCounts.upperBound), step: 1, standard: 16) { "\(Int($0))" }
                    .disabled(controller.preferences.kind == .appearance)
                ValueSlider(title: "Quality", value: $controller.preferences.quality, range: Preferences.qualities, step: 0.01, standard: 0.9, format: ValueSlider.percent)
                HStack(spacing: 10) {
                    Text("Name").foregroundStyle(.secondary).frame(width: 74, alignment: .leading)
                    TextField("Name", text: $name, prompt: Text(controller.suggestedName)).labelsHidden()
                }
                .font(.callout)
                HStack(spacing: 10) {
                    Text("Folder").foregroundStyle(.secondary).frame(width: 74, alignment: .leading)
                    Text((controller.preferences.outputFolder.path as NSString).abbreviatingWithTildeInPath).lineLimit(1).truncationMode(.middle)
                        .help(controller.preferences.outputFolder.path)
                    Spacer(minLength: 0)
                    Button("Choose…") { controller.chooseOutputFolder() }.controlSize(.small)
                }
                .font(.callout)
            }
            ExportControls(controller: controller, name: name.isEmpty ? nil : name)
            LastExport(controller: controller)
        }
    }

    /// An appearance wallpaper always has two pictures.
    private var frames: Int { controller.preferences.kind == .solar ? controller.preferences.frames : Preferences.frameCounts.lowerBound }

    private var kindNote: String {
        switch controller.preferences.kind {
        case .solar: "Changes through the day with the real sun. macOS needs Location Services for Wallpaper to know where that is."
        case .appearance: "Two pictures, one for Light mode and one for Dark mode."
        }
    }
}
