import AppKit
@preconcurrency import ScreenCaptureKit
import SwiftUI
import WallpaperConfig
import WallpaperEngine
import WallpaperPacker

/// Test mode (`--snapshots <folder>`): puts every state of the interface in a window, in light and dark,
/// saves a picture of each and quits. From macOS 14.4 an app may capture its own windows without screen
/// recording permission (SCShareableContent.h), and those pictures include Liquid Glass. If that fails the
/// view draws itself, without glass. Nothing here is clicked or dragged.
@MainActor
enum Snapshots {
    static func run(_ controller: AppController) {
        Task {
            if controller.options.testDrags { await DragTest(controller).run() }
            if let folder = controller.options.snapshots { await write(controller, to: folder) }
            controller.removeScratch()
            NSApp.terminate(nil)
        }
    }

    /// Whether nobody has touched the Mac for a while. Becoming active takes the keyboard, so tests only do it then.
    static var nobodyIsHere: Bool { CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: CGEventType(rawValue: ~0)!) > 30 }

    private static func write(_ controller: AppController, to folder: URL) async {
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let started = ContinuousClock.now
        // Controls look different in an app that is not active.
        if nobodyIsHere { NSApp.activate(ignoringOtherApps: true) }
        await waitForPictures(controller)
        let states: [(String, (AppController) -> Void)] = [
            ("ready", { _ in }),
            ("exporting", { $0.exporting = .init(name: "Dusk", drawn: 4, total: 16) }),
            ("done", { $0.lastExport = sample }),
            ("trouble", {
                $0.exportFailure = AppController.problem(PackError.cannotWrite(folder: "/Volumes/Backup", reason: "the disk is read-only."))
                $0.settingsIssues = ["horizon=9 is outside 0.15 to 0.85, so 0.85 is used", "seed=x is not a whole number, so 7 is used"]
                $0.notify("Export cancelled. Nothing was saved.")
                $0.updates.available = .init(version: "9.9.9", page: URL(string: "https://example.com")!, zip: nil, checksum: nil)
            }),
            ("refused", { $0.exportFailure = AppController.problem(PackError.notAllowed(folder: "~/Desktop")) }),
        ]
        for (appearance, mode) in [(NSAppearance.Name.aqua, "light"), (.darkAqua, "dark")] {
            for (state, prepare) in states {
                reset(controller)
                prepare(controller)
                await draw(PanelView(controller: controller), "panel-\(state)-\(mode)", appearance, folder)
            }
            reset(controller)
            for page in StudioPage.allCases {
                if page == .export { controller.lastExport = sample }
                await draw(StudioView(controller: controller, page: page), "studio-\(page.rawValue)-\(mode)", appearance, folder, studio: true)
            }
            for (state, seed) in [("same", controller.look.seed), ("other", 21)] {
                var look = controller.look
                look.seed = seed
                if state == "other" { look.family = .ridges }
                controller.saver = SaverSettings(look: look, latitude: 45)
                await draw(StudioView(controller: controller, page: .motion), "studio-motion-\(state)-\(mode)", appearance, folder, studio: true)
            }
            controller.saver = nil
            controller.preferences.kind = .appearance
            states[3].1(controller)
            await draw(StudioView(controller: controller, page: .light), "studio-trouble-\(mode)", appearance, folder, studio: true)
            controller.preferences.kind = .solar
        }
        reset(controller)
        for (state, name) in [(IconState.ready, "ready"), (.exporting, "exporting"), (.problem, "problem")] {
            let icon = Image(nsImage: MenuBarIcon.image(state)).resizable().frame(width: 144, height: 144).foregroundStyle(.primary).padding(20)
            await draw(icon, "icon-\(name)", .aqua, folder)
        }
        Log.write(String(format: "snapshots done captured=%d drawn=%d active=%@ seconds=%.1f folder=%@", captured, drawn,
                         NSApp.isActive ? "yes" : "no", started.duration(to: .now).seconds, folder.path))
    }

    private static var captured = 0, drawn = 0

    /// Waits until the preview and every thumbnail are there, so that each picture after that needs only a
    /// moment. Task.sleep, not a nested run loop: that would hold up the main actor and with it the very
    /// pictures this is waiting for.
    private static func waitForPictures(_ controller: AppController) async {
        for _ in 0..<200 {
            let missing = controller.presets.filter { controller.thumbnail($0.look) == nil }.count
                + Family.allCases.filter { controller.thumbnail(FamilyPicker.sample($0), hour: FamilyPicker.hour) == nil }.count
            if missing == 0, controller.preview != nil { return }
            try? await Task.sleep(for: .milliseconds(25))
        }
        Log.write("snapshots: some pictures never arrived")
    }

    private static let sample = ExportResult(folder: URL(fileURLWithPath: "/tmp/Dusk"), wallpaper: URL(fileURLWithPath: "/tmp/Dusk/Dusk.heic"),
                                             bytes: 28_400_000, frames: 16, tiles: 240, gpuSeconds: 3, seconds: 6)

    private static func reset(_ controller: AppController) {
        controller.exporting = nil
        controller.lastExport = nil
        controller.exportFailure = nil
        controller.settingsIssues = []
        controller.updates.available = nil
        controller.clearNotices()
    }

    private static func draw(_ root: some View, _ name: String, _ appearance: NSAppearance.Name, _ folder: URL, studio: Bool = false) async {
        let view = root.environment(\.controlActiveState, .key)
        let window = SnapshotWindow(contentRect: .zero, styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.animationBehavior = .none  // a picture taken while it still grows into place is blurred
        if studio {
            StudioWindow.fill(window, with: view)
        } else {
            window.hasShadow = false
            let host = NSHostingView(rootView: view.background(Color(nsColor: .windowBackgroundColor)))
            window.contentView = host
            let size = host.fittingSize
            window.setContentSize(NSSize(width: size.width.rounded(.up), height: size.height.rounded(.up)))
        }
        window.appearance = NSAppearance(named: appearance)
        // Only a window on a screen can be captured, and one point of it is enough: the last one in the
        // bottom right corner.
        let corner = NSScreen.screens.map(\.frame).max { $0.maxX < $1.maxX } ?? .zero
        window.setFrameOrigin(NSPoint(x: corner.maxX - 1, y: corner.minY + 1 - window.frame.height))
        if NSApp.isActive { window.makeKeyAndOrderFront(nil) } else { window.orderFrontRegardless() }
        window.makeFirstResponder(nil)
        try? await Task.sleep(for: .milliseconds(120))
        window.contentView?.layoutSubtreeIfNeeded()
        let file = folder.appendingPathComponent("\(name).png")
        do {
            try save(NSBitmapImageRep(cgImage: await capture(window)), file)
            captured += 1
        } catch {
            Log.write("snapshot \(name): capture failed, drawing it instead: \(error)")
            if let view = window.contentView, let bitmap = view.bitmapImageRepForCachingDisplay(in: view.bounds) {
                view.cacheDisplay(in: view.bounds, to: bitmap)
                try? save(bitmap, file)
                drawn += 1
            }
        }
        window.orderOut(nil)
    }

    private static func save(_ bitmap: NSBitmapImageRep, _ file: URL) throws {
        guard let data = bitmap.representation(using: .png, properties: [:]) else { throw CocoaError(.fileWriteUnknown) }
        try data.write(to: file)
    }

    static func capture(_ window: NSWindow) async throws -> CGImage {
        let number = CGWindowID(window.windowNumber)
        guard let own = try await SCShareableContent.currentProcess.windows.first(where: { $0.windowID == number }) else { throw CocoaError(.fileNoSuchFile) }
        let filter = SCContentFilter(desktopIndependentWindow: own)
        let settings = SCStreamConfiguration()
        settings.width = Int(window.frame.width * CGFloat(filter.pointPixelScale))
        settings.height = Int(window.frame.height * CGFloat(filter.pointPixelScale))
        settings.showsCursor = false
        settings.ignoreShadowsSingleWindow = true
        return try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: settings)
    }
}

/// Stays where it is put, and draws as the window in front even when it is not.
private final class SnapshotWindow: NSWindow {
    override func constrainFrameRect(_ frame: NSRect, to screen: NSScreen?) -> NSRect { frame }
    override var canBecomeKey: Bool { true }
    override var isKeyWindow: Bool { true }
    override var isMainWindow: Bool { true }
}
