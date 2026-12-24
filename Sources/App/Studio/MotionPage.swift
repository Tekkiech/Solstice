import SwiftUI
import WallpaperConfig

/// The wallpaper in motion: the screen saver, and how it ends.
struct MotionPage: View {
    @Bindable var controller: AppController

    var body: some View {
        VStack(spacing: 18) {
            if let saver = controller.saver {
                installed(saver)
                PageSection(title: "When You Come Back", note: "The picture keeps moving for a few seconds and settles into your wallpaper. For this, HorizonGlass has to be open, and your wallpaper has to have the same look as the screen saver.") {
                    Toggle("Come to rest on the desktop", isOn: $controller.preferences.settlesOnDesktop)
                }
            } else {
                PageSection(title: "Screen Saver", note: "HorizonGlass adds it to the screen savers of your Mac. You choose it in System Settings, and you can remove it here again.") {
                    Text("Your wallpaper, slowly moving while you are away. It starts from the picture on your desktop and has the same light.")
                        .font(.callout).fixedSize(horizontal: false, vertical: true)
                    useButton("Use as Screen Saver")
                }
            }
        }
        .onAppear { controller.refreshSaver() }
    }

    private func installed(_ saver: SaverSettings) -> some View {
        let same = controller.look.movesLike(saver.look)
        return PageSection(title: "Screen Saver", note: "Choose it once in System Settings › Wallpaper › Screen Saver…, under Other. It is called \(AppController.appName) there.") {
            HStack(spacing: 12) {
                Thumbnail(image: controller.thumbnail(saver.look)).frame(width: 132)
                VStack(alignment: .leading, spacing: 3) {
                    Text(same ? "Shows this look" : "Shows \(controller.name(of: saver.look))").font(.callout)
                    if !same { Text("not the one on the left").font(.caption).foregroundStyle(.secondary) }
                }
                Spacer(minLength: 0)
            }
            if !same { useButton("Use This Look") }
            HStack {
                Button("Open System Settings") { controller.openWallpaperSettings() }
                Spacer()
                Button("Remove") { controller.removeScreenSaver() }
            }
            .controlSize(.small)
        }
    }

    private func useButton(_ title: String) -> some View {
        Button { controller.useAsScreenSaver() } label: { Label(title, systemImage: "play.display").frame(maxWidth: .infinity) }
            .modifier(MainActionStyle())
            .controlSize(.large)
    }
}
