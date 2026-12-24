import SwiftUI

@main
struct SolsticeApp: App {
    @NSApplicationDelegateAdaptor private var delegate: AppDelegate
    @State private var controller: AppController

    init() {
        let controller = AppController()
        _controller = State(initialValue: controller)
        delegate.controller = controller
    }

    var body: some Scene {
        MenuBarExtra {
            PanelView(controller: controller)
        } label: {
            Image(nsImage: MenuBarIcon.image(controller.iconState))
        }
        .menuBarExtraStyle(.window)
        .commands { StudioCommands(controller: controller) }
    }
}

/// Answers a click on the Dock icon. Opening the app again while it runs, from Applications for example, does the same.
final class AppDelegate: NSObject, NSApplicationDelegate {
    var controller: AppController?

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        if let controller { StudioWindow.shared.show(controller) }
        return false
    }
}

/// The menus next to the Apple menu, which show while the studio is open.
struct StudioCommands: Commands {
    let controller: AppController

    var body: some Commands {
        CommandGroup(replacing: .appSettings) {
            Button("Settings…") { StudioWindow.shared.show(controller, page: .general) }.keyboardShortcut(",", modifiers: .command)
        }
        CommandGroup(replacing: .newItem) {  // macOS adds Close below it
            Button("Export Wallpaper") { controller.export() }.keyboardShortcut("e", modifiers: .command)
                .disabled(!controller.isReady || controller.exporting != nil)
        }
        CommandGroup(replacing: .toolbar) {
            ForEach(Array(StudioPage.allCases.enumerated()), id: \.element) { index, page in
                Button(page.title) { StudioWindow.shared.show(controller, page: page) }
                    .keyboardShortcut(KeyEquivalent(Character("\(index + 1)")), modifiers: .command)
            }
        }
        CommandGroup(replacing: .help) {
            Link("Solstice Help", destination: URL(string: "https://github.com/Tekkiech/Solstice#use")!)
        }
    }
}
