import SwiftUI

@main
struct HorizonGlassApp: App {
    @State private var controller = AppController()

    var body: some Scene {
        MenuBarExtra {
            PanelView(controller: controller)
        } label: {
            Image(nsImage: MenuBarIcon.image(controller.iconState))
        }
        .menuBarExtraStyle(.window)
    }
}
