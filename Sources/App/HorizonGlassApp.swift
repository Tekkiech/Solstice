import SwiftUI

@main
struct HorizonGlassApp: App {
    var body: some Scene {
        MenuBarExtra("HorizonGlass", systemImage: "sun.horizon") { Text("HorizonGlass") }
            .menuBarExtraStyle(.window)
    }
}
