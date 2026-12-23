import SwiftUI
import WallpaperConfig

struct GeneralPage: View {
    @Bindable var controller: AppController

    var body: some View {
        VStack(spacing: 18) {
            PageSection(title: "App") {
                Toggle("Open at login", isOn: Binding(get: { controller.opensAtLogin == .enabled || controller.opensAtLogin == .requiresApproval },
                                                      set: { controller.setOpensAtLogin($0) }))
            }
            PageSection(title: "Updates", note: "Asks GitHub for the latest version at launch and once a day. Nothing about you or your Mac is sent. HorizonGlass goes online for nothing else.") {
                Toggle("Check for updates", isOn: $controller.preferences.checksForUpdates)
                HStack {
                    Button("Check Now") { Task { await controller.updates.check() } }.disabled(controller.updates.checking)
                    if controller.updates.checking { ProgressView().controlSize(.small) }
                    Text(status).font(.callout).foregroundStyle(.secondary).lineLimit(2)
                }
                .controlSize(.small)
                UpdateRow(updates: controller.updates)
            }
            PageSection(title: "Files", note: "The settings file is plain text. Edit it in any editor and the preview follows. The log holds times and sizes, for reporting a problem.") {
                HStack {
                    Button("Open Settings File") { NSWorkspace.shared.open(controller.store.url) }
                    Button("Show Log") { if let url = Log.url { controller.showInFinder(url) } }
                }
                .controlSize(.small)
            }
            PageSection(title: "\(AppController.appName) \(AppController.version) (\(AppController.build))", note: "Free software under the GNU General Public License, version 3 or later. It comes with no warranty.") {
                Link("Source code and help", destination: URL(string: "https://github.com/Tekkiech/HorizonGlass")!).font(.callout)
            }
        }
    }

    private var status: String {
        if let error = controller.updates.lastError { return error }
        if controller.updates.available != nil { return "" }
        return controller.updates.lastChecked == nil ? "" : "This is the latest version."
    }
}
