import AppKit
import SwiftUI
import WallpaperConfig

/// The studio window. While it is open Solstice is an ordinary app, with a Dock icon, an entry in Cmd-Tab and a menu bar.
/// So other windows may cover it and it can still be found. Closed, only the icon in the menu bar is left.
@MainActor
final class StudioWindow: NSObject, NSWindowDelegate {
    static let shared = StudioWindow()
    private var window: NSWindow?

    func show(_ controller: AppController, page: StudioPage? = nil) {
        if let page { UserDefaults.standard.set(page.rawValue, forKey: StudioPage.key) }
        if window == nil {
            let window = NSWindow()
            Self.fill(window, with: StudioView(controller: controller))
            window.center()
            if controller.options.defaultsSuite == nil { window.setFrameAutosaveName("Studio") }
            window.delegate = self
            self.window = window
        }
        // Asks macOS, because NSApp.isActive is also true while only the panel is open.
        if NSApp.activationPolicy() == .regular || !NSRunningApplication.current.isActive { return comeForward() }
        // macOS hands the menu bar to an app that becomes active. This one is already, because someone opened it again from
        // Applications, and would be left with the menus of the app before. So it steps back first, for 60 ms as a rule.
        NotificationCenter.default.addObserver(self, selector: #selector(comeForward), name: NSApplication.didResignActiveNotification, object: nil)
        perform(#selector(comeForward), with: nil, afterDelay: 0.5)
        NSApp.hide(nil)
    }

    @objc private func comeForward() {
        NotificationCenter.default.removeObserver(self, name: NSApplication.didResignActiveNotification, object: nil)
        NSObject.cancelPreviousPerformRequests(withTarget: self)
        NSApp.setActivationPolicy(.regular)
        if isTest { window?.alphaValue = 0; window?.ignoresMouseEvents = true }
        if !isTest || Snapshots.nobodyIsHere { NSApp.activate(ignoringOtherApps: true) }
        if window?.isMiniaturized == true { window?.deminiaturize(nil) }
        window?.makeKeyAndOrderFront(nil)
    }

    func windowWillClose(_ notification: Notification) { NSApp.setActivationPolicy(.accessory) }

    // MARK: Test (LaunchOptions)

    private var isTest = false

    /// Opens and closes the window, unseen, and logs what becomes of the app. Takes the keyboard only if nobody is using the Mac.
    func test(_ controller: AppController) async {
        isTest = true
        func note(_ when: String) async {
            try? await Task.sleep(for: .milliseconds(400))
            let menuBar = NSWorkspace.shared.menuBarOwningApplication?.processIdentifier == getpid()
            Log.write("studio: \(when) dock=\(NSApp.activationPolicy() == .regular) window=\(window?.isVisible ?? false) level=\(window?.level.rawValue ?? 0)"
                + " active=\(NSApp.isActive) menubar=\(menuBar) hidden=\(NSApp.isHidden)")
        }
        await note("not yet open")
        show(controller)
        await note("open")
        for menu in NSApp.mainMenu?.items ?? [] {
            let entries = menu.submenu?.items.filter { !$0.isSeparatorItem && !$0.isHidden }.map { $0.title + ($0.keyEquivalent.isEmpty ? "" : " ⌘" + $0.keyEquivalent.uppercased()) }
            Log.write("studio: menu \(menu.title): \((entries ?? []).joined(separator: ", "))")
        }
        window?.performClose(nil)
        await note("closed")
        if Snapshots.nobodyIsHere {
            NSApp.activate(ignoringOtherApps: true)  // as macOS does before it passes on the click
            try? await Task.sleep(for: .milliseconds(300))
            _ = NSApp.delegate?.applicationShouldHandleReopen?(NSApp, hasVisibleWindows: false)
            await note("opened again")
            window?.miniaturize(nil)
            await note("minimised")
            _ = NSApp.delegate?.applicationShouldHandleReopen?(NSApp, hasVisibleWindows: false)
            await note("back from the Dock")
            window?.performClose(nil)
            await note("closed again")
        } else {
            Log.write("studio: someone is using the Mac, so the menu bar was not tested")
        }
    }

    static func fill(_ window: NSWindow, with root: some View) {
        window.styleMask = [.titled, .closable, .miniaturizable, .fullSizeContentView]
        window.title = "\(AppController.appName) Studio"
        // The content runs up behind a clear title bar, so the window is one surface.
        window.titlebarAppearsTransparent = true
        window.titleVisibility = .hidden
        window.isReleasedWhenClosed = false
        window.collectionBehavior.insert(.moveToActiveSpace)  // opens on the desktop in use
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
