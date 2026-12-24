import AppKit
import SwiftUI

/// The studio window. The app owns it, because SwiftUI's Settings scene gets lost behind other windows
/// in an app with no Dock icon: it floats above them and opens on the desktop in use.
@MainActor
final class StudioWindow {
    static let shared = StudioWindow()
    private var window: NSWindow?

    func show(_ controller: AppController, page: StudioPage? = nil) {
        if let page { UserDefaults.standard.set(page.rawValue, forKey: StudioPage.key) }
        if window == nil {
            let window = NSWindow()
            Self.fill(window, with: StudioView(controller: controller))
            window.center()
            window.setFrameAutosaveName("Studio")
            self.window = window
        }
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
    }

    static func fill(_ window: NSWindow, with root: some View) {
        window.styleMask = [.titled, .closable, .miniaturizable, .fullSizeContentView]
        window.title = "\(AppController.appName) Studio"
        // The content runs up behind a clear title bar, so the window is one surface.
        window.titlebarAppearsTransparent = true
        window.titleVisibility = .hidden
        window.isReleasedWhenClosed = false
        window.level = .floating
        window.collectionBehavior.insert(.moveToActiveSpace)
        let host = NSHostingView(rootView: root)
        host.safeAreaRegions = []  // StudioView leaves room for the title bar itself
        window.contentView = host
        window.setContentSize(StudioView.size)
    }
}

enum StudioPage: String, CaseIterable, Identifiable {
    case look, light, motion, export, presets, general

    static let key = "studioPage"
    var id: String { rawValue }

    var title: String {
        switch self {
        case .look: "Look"
        case .light: "Light"
        case .motion: "Motion"
        case .export: "Export"
        case .presets: "Presets"
        case .general: "General"
        }
    }

    var symbol: String {
        switch self {
        case .look: "paintpalette"
        case .light: "sun.horizon"
        case .motion: "play.display"
        case .export: "square.and.arrow.down"
        case .presets: "square.stack"
        case .general: "gearshape"
        }
    }
}
