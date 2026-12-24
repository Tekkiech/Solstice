import SwiftUI
import WallpaperConfig

/// A large preview with its time and horizon on the left, everything else in pages on the right.
struct StudioView: View {
    @Bindable var controller: AppController
    @AppStorage(StudioPage.key) private var saved = StudioPage.look
    /// Animated here, then saved. An animation of the stored value itself does not run.
    @State private var page: StudioPage

    static let size = NSSize(width: 1180, height: 560)

    init(controller: AppController, page: StudioPage? = nil) {
        self.controller = controller
        let stored = UserDefaults.standard.string(forKey: StudioPage.key).flatMap(StudioPage.init)
        _page = State(initialValue: page ?? stored ?? .look)
    }

    var body: some View {
        HStack(alignment: .top, spacing: 22) {
            stage
            VStack(spacing: 14) {
                GlassTabBar(selection: $page)
                ScrollView {
                    Group {
                        switch page {
                        case .look: LookPage(controller: controller)
                        case .light: LightPage(controller: controller)
                        case .motion: MotionPage(controller: controller)
                        case .export: ExportPage(controller: controller)
                        case .presets: PresetsPage(controller: controller)
                        case .general: GeneralPage(controller: controller)
                        }
                    }
                    .padding(.horizontal, 2)
                    .padding(.bottom, 8)
                }
                .scrollBounceBehavior(.basedOnSize)
            }
            .frame(width: 356)
        }
        .padding(.init(top: 40, leading: 20, bottom: 16, trailing: 20))
        .frame(width: Self.size.width, height: Self.size.height)
        .onChange(of: page) { saved = page }
        .onChange(of: saved) { page = saved }
        .onAppear {
            controller.refreshPresets()
            controller.refreshLoginItem()
        }
    }

    private var stage: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 8) {
                PreviewPicture(controller: controller, corner: 12).overlay(alignment: .bottom) { messages }
                HorizonSlider(value: controller.binding(\.horizon), range: Look.Limits.horizon, standard: Look().horizon)
            }
            .fixedSize(horizontal: false, vertical: true)
            VStack(spacing: 6) {
                DayScrubber(hour: $controller.hour, colours: controller.skyColours, light: controller.look.lightHour,
                            dark: controller.look.darkHour, sun: controller.moment.sun)
                HStack(alignment: .firstTextBaseline) {
                    Text(DayScrubber.time(controller.hour)).font(.title3).monospacedDigit()
                    Spacer()
                    Text(DayScrubber.describe(controller.moment.sun)).foregroundStyle(.secondary)
                }
            }
            .padding(.trailing, HorizonSlider.width + 8)  // as wide as the picture
            Spacer(minLength: 0)
        }
    }

    /// Over the picture, so that nothing moves when one appears.
    @ViewBuilder private var messages: some View {
        if !controller.problems.isEmpty || !controller.notices.isEmpty {
            MessageList(controller: controller)
                .padding(12)
                .background(.thickMaterial, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                .shadow(color: .black.opacity(0.25), radius: 8, y: 2)
                .padding(12)
                .transition(.opacity)
        }
    }
}

/// A titled group of controls on a page.
struct PageSection<Content: View>: View {
    let title: String
    var note: String?
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            Text(title).font(.headline)
            content
            if let note { Text(note).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
