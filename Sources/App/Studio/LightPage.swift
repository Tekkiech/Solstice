import SwiftUI
import WallpaperConfig
import WallpaperEngine
import WallpaperPacker

struct LightPage: View {
    @Bindable var controller: AppController

    var body: some View {
        VStack(spacing: 18) {
            PageSection(title: "The sun over the day", note: note) {
                SunChart(controller: controller).frame(height: 132)
            }
            PageSection(title: "Stills", note: "Shown to anyone who sets the wallpaper to Light or Dark in System Settings.") {
                still("Light", "sun.max.fill", .yellow, \.lightHour)
                still("Dark", "moon.fill", .indigo, \.darkHour)
            }
            PageSection(title: "Latitude", note: "Decides how high the sun climbs in the file, and can be worked out from it. The first guess is the city your time zone is named after. HorizonGlass never asks for your location.") {
                ValueSlider(title: "Latitude", value: $controller.preferences.latitude, range: Preferences.latitudes, step: 1, standard: HomeLatitude.estimate(), format: Self.latitude)
            }
        }
    }

    private var note: String {
        controller.preferences.kind == .solar ? "Each dot is one of the \(controller.preferences.frames) pictures in the file. macOS shows the one nearest to the real sun."
            : "Only the Light and Dark pictures are saved. Choose “Follows the Sun” in Export for the whole day."
    }

    private func still(_ title: String, _ symbol: String, _ colour: Color, _ path: WritableKeyPath<Look, Double> & Sendable) -> some View {
        let hour = controller.look[keyPath: path]
        return HStack(spacing: 8) {
            Image(systemName: symbol).foregroundStyle(colour).frame(width: 18)
            Text(title).frame(width: 40, alignment: .leading)
            Text(DayScrubber.time(hour)).monospacedDigit().foregroundStyle(.secondary)
            Spacer()
            Button("Show") { withAnimation { controller.hour = hour } }.disabled(controller.hour == hour)
            Button("Use \(DayScrubber.time(controller.hour))") { controller.edit { $0[keyPath: path] = controller.hour } }.disabled(controller.hour == hour)
        }
        .font(.callout)
        .controlSize(.small)
    }

    nonisolated static func latitude(_ v: Double) -> String { v == 0 ? "0°" : "\(Int(abs(v)))° \(v > 0 ? "N" : "S")" }
}

/// Height of the sun from midnight to midnight, with a dot for every picture. Drag sideways to move the
/// preview's time.
struct SunChart: View {
    @Bindable var controller: AppController
    @State private var anchor: DragScale.Anchor?

    var body: some View {
        GeometryReader { geo in
            let scale = DragScale(range: 0...24, from: 6, to: geo.size.width - 6, step: DayScrubber.step)
            let curve = controller.curve
            Canvas { context, size in
                func point(_ hour: Double) -> CGPoint {
                    CGPoint(x: scale.position(of: hour), y: size.height * (0.5 - 0.46 * curve.sun(at: hour).altitude / 90))
                }
                let horizon = size.height / 2
                var line = Path()
                line.move(to: point(0))
                for step in 1...96 { line.addLine(to: point(Double(step) / 4)) }
                var fill = line
                fill.addLine(to: CGPoint(x: point(24).x, y: horizon))
                fill.addLine(to: CGPoint(x: point(0).x, y: horizon))
                fill.closeSubpath()
                var day = context
                day.clip(to: Path(CGRect(x: 0, y: 0, width: size.width, height: horizon)))
                day.fill(fill, with: .color(.yellow.opacity(0.22)))
                var night = context
                night.clip(to: Path(CGRect(x: 0, y: horizon, width: size.width, height: horizon)))
                night.fill(fill, with: .color(.indigo.opacity(0.22)))
                context.stroke(Path { $0.move(to: CGPoint(x: 0, y: horizon)); $0.addLine(to: CGPoint(x: size.width, y: horizon)) },
                               with: .color(.secondary.opacity(0.5)), lineWidth: 1)
                context.stroke(line, with: .color(.secondary), lineWidth: 1.5)

                let now = scale.position(of: controller.hour)
                context.stroke(Path { $0.move(to: CGPoint(x: now, y: 0)); $0.addLine(to: CGPoint(x: now, y: size.height)) },
                               with: .color(.accentColor), lineWidth: 1.5)

                let look = controller.look
                let plan = ExportPlan(ExportJob(look: look, kind: controller.preferences.kind, size: .fiveK, frames: controller.preferences.frames,
                                                quality: 1, latitude: controller.preferences.latitude, name: ""))
                for frame in plan.frames {
                    let p = point(frame.hour)
                    let isStill = frame.index == 0 || frame.index == plan.dark
                    let radius: CGFloat = isStill ? 5 : 3
                    let dot = Path(ellipseIn: CGRect(x: p.x - radius, y: p.y - radius, width: radius * 2, height: radius * 2))
                    context.fill(dot, with: .color(frame.index == 0 ? .yellow : frame.index == plan.dark ? .indigo : .primary))
                    if isStill { context.stroke(dot, with: .color(.primary.opacity(0.7)), lineWidth: 1) }
                }
            }
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0)
                .onChanged { drag in
                    if anchor == nil { controller.hour = scale.value(at: drag.startLocation.x) }
                    controller.hour = scale.drag(from: drag.startLocation.x, to: drag.location.x, value: controller.hour,
                                                 fine: NSEvent.modifierFlags.contains(.option), anchor: &anchor)
                }
                .onEnded { _ in anchor = nil })
        }
        .background(.quaternary.opacity(0.4), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        .accessibilityElement()
        .accessibilityLabel("Height of the sun over the day")
        .accessibilityValue("At noon \(Int(controller.curve.sun(at: 12).altitude.rounded())) degrees")
    }
}
