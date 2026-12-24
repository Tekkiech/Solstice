// An app that is slow to wake up: a tenth of a second after it became active it brings its window to the front. The gate puts it
// in front before it opens Solstice again. Whoever wakes it on the way loses the front to it.
import AppKit

final class SlowApp: NSObject, NSApplicationDelegate {
    let window = NSWindow(contentRect: NSRect(x: 200, y: 200, width: 320, height: 90), styleMask: [.titled], backing: .buffered, defer: false)

    func applicationDidFinishLaunching(_ notification: Notification) {
        window.title = "Slow test app"
        window.makeKeyAndOrderFront(nil)
    }

    func applicationDidBecomeActive(_ notification: Notification) {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { [window] in
            NSApp.activate(ignoringOtherApps: true)
            window.makeKeyAndOrderFront(nil)
        }
    }
}

let slow = SlowApp()
NSApplication.shared.setActivationPolicy(.regular)
NSApp.delegate = slow
DispatchQueue.main.asyncAfter(deadline: .now() + 60) { exit(0) }  // should the gate be stopped
NSApp.run()
