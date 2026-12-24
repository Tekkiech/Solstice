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
        // Applications, and would be left with the menus of the app before. So it steps back for a moment, and the Dock comes
        // forward. Not NSApp.hide: that wakes the app before, which may push itself to the front again when it is awake.
        NotificationCenter.default.addObserver(self, selector: #selector(hasSteppedBack), name: NSApplication.didResignActiveNotification, object: nil)
        comeForwardSoon(after: 0.5)
        NSApp.setActivationPolicy(.regular)
        NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.dock").first?.activate()
    }

    /// While this notification is on its way the app is not done with stepping back, and coming forward mostly fails. So it waits
    /// for the next turn of the run loop.
    @objc private func hasSteppedBack() { comeForwardSoon(after: 0) }

    /// In every mode of the run loop. By default this waits while a mouse button is held on a control or a menu is open.
    private func comeForwardSoon(after delay: TimeInterval) { perform(#selector(comeForward), with: nil, afterDelay: delay, inModes: [.common]) }

    @objc private func comeForward() {
        NotificationCenter.default.removeObserver(self, name: NSApplication.didResignActiveNotification, object: nil)
        NSObject.cancelPreviousPerformRequests(withTarget: self)
        NSApp.setActivationPolicy(.regular)
        if isTest { window?.alphaValue = 0; window?.ignoresMouseEvents = true }
        if !isTest { NSApp.activate(ignoringOtherApps: true) }
        if window?.isMiniaturized == true { window?.deminiaturize(nil) }
        window?.makeKeyAndOrderFront(nil)
    }

    func windowWillClose(_ notification: Notification) { NSApp.setActivationPolicy(.accessory) }

    // MARK: Test (LaunchOptions)

    private var isTest = false

    /// Opens and closes the window, unseen and without taking the keyboard, and logs what becomes of the app.
    /// `scripts/panel-walk.swift` does the rest from outside, because only macOS can open an app again.
    func test(_ controller: AppController) async {
        isTest = true
        func note(_ when: String) async {
            try? await Task.sleep(for: .milliseconds(400))
            Log.write("studio: \(when) dock=\(NSApp.activationPolicy() == .regular) window=\(window?.isVisible ?? false) level=\(window?.level.rawValue ?? 0)")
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

        // Someone presses the red button while the window is closed from elsewhere. AppKit goes on waiting for the button, in a mode of its own
        // of the run loop, even after it is let go. Opened again, the studio has to come forward all the same.
        comeForward()
        try? await Task.sleep(for: .milliseconds(250))
        mouse(.leftMouseDown)
        try? await Task.sleep(for: .milliseconds(50))
        let waits = RunLoop.main.currentMode == .eventTracking
        window?.close()
        hasSteppedBack()
        try? await Task.sleep(for: .milliseconds(300))
        Log.write("studio: opened again while a mouse button is held waiting=\(waits) window=\(window?.isVisible ?? false)")
        mouse(.leftMouseUp)
        window?.close()
    }

    /// The mouse on the red button, through the app's own queue of events.
    private func mouse(_ type: NSEvent.EventType) {
        guard let window, let button = window.standardWindowButton(.closeButton), let event = NSEvent.mouseEvent(
            with: type, location: button.convert(NSPoint(x: button.bounds.midX, y: button.bounds.midY), to: nil), modifierFlags: [],
            timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber, context: nil, eventNumber: 1, clickCount: 1,
            pressure: type == .leftMouseUp ? 0 : 1) else { return }
        NSApp.postEvent(event, atStart: false)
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
