import SwiftUI
import WallpaperConfig

struct LookPage: View {
    let controller: AppController
    private let standard = Look()

    var body: some View {
        VStack(spacing: 18) {
            FamilyPicker(controller: controller)
            PageSection(title: "Shape") {
                HStack(spacing: 10) {
                    Text("Seed").foregroundStyle(.secondary).frame(width: 74, alignment: .leading)
                    TextField("Seed", value: controller.binding(\.seed), format: .number.grouping(.never)).labelsHidden().frame(width: 62)
                        .monospacedDigit()
                    Stepper("Seed", value: controller.binding(\.seed), in: Look.Limits.seed).labelsHidden()
                    Spacer()
                    Button { controller.edit { $0.seed = .random(in: Look.Limits.seed) } } label: { Label("New Shapes", systemImage: "shuffle") }
                }
                .font(.callout)
                ValueSlider(title: "Height", value: controller.binding(\.relief), range: Look.Limits.relief, step: 0.01, standard: standard.relief, format: ValueSlider.percent)
                ValueSlider(title: "Layers", value: Binding(get: { Double(controller.look.layers) }, set: { value in controller.edit { $0.layers = Int(value) } }),
                            range: Double(Look.Limits.layers.lowerBound)...Double(Look.Limits.layers.upperBound), step: 1, standard: Double(standard.layers)) { "\(Int($0))" }
                ValueSlider(title: "Softness", value: controller.binding(\.softness), range: Look.Limits.softness, step: 0.01, standard: standard.softness, format: ValueSlider.percent)
            }
            PageSection(title: "Colour", note: "Double-click a number to go back to its default.") {
                ValueSlider(title: "Hue", value: controller.binding(\.hue), range: Look.Limits.hue, step: 1, standard: standard.hue, format: ValueSlider.degrees)
                ValueSlider(title: "Vividness", value: controller.binding(\.vividness), range: Look.Limits.vividness, step: 0.01, standard: standard.vividness, format: ValueSlider.percent)
                ValueSlider(title: "Grain", value: controller.binding(\.grain), range: Look.Limits.grain, step: 0.01, standard: standard.grain, format: ValueSlider.percent)
            }
        }
    }
}
