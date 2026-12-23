import SwiftUI
import WallpaperConfig

/// A labelled slider that shows the value it stores.
struct ValueSlider: View {
    let title: String
    @Binding var value: Double
    let range: ClosedRange<Double>
    let step: Double
    /// Double-clicking the number goes back to this.
    var standard: Double?
    let format: (Double) -> String

    var body: some View {
        HStack(spacing: 10) {
            Text(title).foregroundStyle(.secondary).frame(width: 74, alignment: .leading)
            // Rounded here, because Slider(step:) draws tick marks.
            Slider(value: Binding(get: { min(max(value, range.lowerBound), range.upperBound) },
                                  set: { value = min(max(($0 / step).rounded() * step, range.lowerBound), range.upperBound) }), in: range) { Text(title) }
                .labelsHidden()
                .controlSize(.small)
            Text(format(value)).monospacedDigit().frame(width: 48, alignment: .trailing)
                .contentShape(Rectangle())
                .onTapGesture(count: 2) { if let standard { value = standard } }
                .help(standard.map { "Double-click for \(format($0))" } ?? "")
        }
        .font(.callout)
    }

    nonisolated static func percent(_ v: Double) -> String { "\(Int((v * 100).rounded()))%" }
    nonisolated static func degrees(_ v: Double) -> String { v == 0 ? "0°" : String(format: "%+.0f°", v) }
}

/// The one main action of a view. It has a colour of its own, because with the Graphite accent colour the
/// system draws white on light grey (contrast 1.8:1, measured). This one is about 6:1 in light and dark.
struct MainActionStyle: ViewModifier {
    func body(content: Content) -> some View {
        Group {
            if #available(macOS 26.0, *) { content.buttonStyle(.glassProminent) } else { content.buttonStyle(.borderedProminent) }
        }
        .tint(Color(red: 0.30, green: 0.34, blue: 0.74))
    }
}

/// The four families as pictures.
struct FamilyPicker: View {
    let controller: AppController
    var spacing: CGFloat = 8

    var body: some View {
        HStack(spacing: spacing) {
            ForEach(Family.allCases) { family in
                let chosen = controller.look.family == family
                Button { controller.edit { $0.family = family } } label: {
                    VStack(spacing: 5) {
                        Thumbnail(image: controller.thumbnail(Self.sample(family), hour: Self.hour))
                            .overlay(RoundedRectangle(cornerRadius: 7, style: .continuous)
                                .strokeBorder(chosen ? Color.accentColor : .primary.opacity(0.15), lineWidth: chosen ? 2.5 : 1))
                        Text(Self.shortTitle(family)).font(.caption).foregroundStyle(chosen ? .primary : .secondary).lineLimit(1)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help(family.title)
                .accessibilityLabel(family.title)
                .accessibilityAddTraits(chosen ? .isSelected : [])
            }
        }
    }

    /// Evening, when the families differ the most.
    static let hour = 17.6

    static func sample(_ family: Family) -> Look {
        var look = Look()
        look.family = family
        return look
    }

    static func shortTitle(_ family: Family) -> String {
        switch family {
        case .horizon: "Horizon"
        case .ridges: "Ribbons"
        case .depth: "Depth"
        case .crests: "Crests"
        }
    }
}

/// A 16:9 picture, or a grey one while it is being drawn.
struct Thumbnail: View {
    let image: CGImage?

    var body: some View {
        Color.clear.aspectRatio(16 / 9, contentMode: .fit)
            .overlay {
                if let image { Image(decorative: image, scale: 1).resizable().interpolation(.high) } else { Rectangle().fill(.quaternary) }
            }
            .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
    }
}

/// The preview, or why there is none.
struct PreviewPicture: View {
    let controller: AppController
    var corner: CGFloat = 10

    var body: some View {
        Color.clear.aspectRatio(16 / 9, contentMode: .fit)
            .overlay {
                if let image = controller.preview {
                    Image(decorative: image, scale: 1).resizable().interpolation(.high)
                } else {
                    Rectangle().fill(.quaternary)
                    if controller.renderFailure == nil { ProgressView().controlSize(.small) } else {
                        Image(systemName: "exclamationmark.triangle").foregroundStyle(.secondary)
                    }
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: corner, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: corner, style: .continuous).strokeBorder(.primary.opacity(0.12)))
            .accessibilityElement()
            .accessibilityLabel("Preview of \(controller.look.family.title) at \(DayScrubber.time(controller.hour))")
    }
}

/// Problems, which stay until they are fixed, and notices, which fade.
struct MessageList: View {
    let controller: AppController

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach(controller.problems) { problem in
                VStack(alignment: .leading, spacing: 4) {
                    line(problem.text, "exclamationmark.triangle.fill", .orange)
                    if let fix = problem.fix {
                        Button(Self.title(fix)) { controller.fix(fix) }.controlSize(.small).padding(.leading, 22)
                    }
                }
            }
            ForEach(controller.notices) { notice in
                line(notice.text, notice.isError ? "xmark.octagon.fill" : "info.circle.fill", notice.isError ? .red : .secondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func line(_ text: String, _ symbol: String, _ colour: Color) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Image(systemName: symbol).foregroundStyle(colour).frame(width: 16)
            Text(text).font(.callout).fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .combine)
    }

    private static func title(_ fix: AppController.Problem.Fix) -> String {
        switch fix {
        case .chooseFolder: "Choose Folder…"
        case .openSettingsFile: "Open Settings File"
        case .openPrivacy: "Open Privacy Settings"
        case .openLoginItems: "Open Login Items"
        }
    }
}

/// The export button, or the progress of the export that is running.
struct ExportControls: View {
    let controller: AppController
    var name: String?
    var large = false

    var body: some View {
        if let status = controller.exporting {
            HStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 4) {
                    ProgressView(value: Double(status.drawn), total: Double(status.total))
                    Text(status.cancelling ? "Cancelling…" : status.paused ? "Paused while the Mac sleeps"
                        : status.drawn == status.total ? "Saving…" : "Drawing picture \(status.drawn + 1) of \(status.total)")
                        .font(.caption).foregroundStyle(.secondary).monospacedDigit()
                }
                Button("Cancel") { controller.cancelExport() }.disabled(status.cancelling)
            }
        } else {
            Button { controller.export(name: name) } label: {
                Label("Export Wallpaper", systemImage: "square.and.arrow.down").frame(maxWidth: .infinity)
            }
            .modifier(MainActionStyle())
            .controlSize(.large)
            .disabled(!controller.isReady)
        }
    }

    static func summary(_ p: Preferences) -> String {
        let size = p.size == .fiveK ? "5K" : "6K"
        return p.kind == .solar ? "Follows the Sun · \(p.frames) pictures · \(size)" : "Light and Dark · 2 pictures · \(size)"
    }
}

/// What can be done with the wallpaper that was exported last.
struct LastExport: View {
    let controller: AppController

    var body: some View {
        if let last = controller.lastExport, controller.exporting == nil {
            VStack(alignment: .leading, spacing: 6) {
                Label {
                    Text("Saved “\(last.folder.lastPathComponent)”, \(ByteCountFormatter.string(fromByteCount: Int64(last.bytes), countStyle: .file))")
                        .lineLimit(1).truncationMode(.middle)
                } icon: {
                    Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
                }
                .font(.callout)
                HStack {
                    Button("Set as Wallpaper") { controller.setAsWallpaper() }
                        .help("Changes the wallpaper of every display to this one")
                    Button("Show in Finder") { controller.showInFinder(last.wallpaper) }
                }
                .controlSize(.small)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}
