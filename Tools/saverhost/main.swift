import AppKit
import ScreenCaptureKit
import ScreenSaver

// Stands in for legacyScreenSaver, macOS's sandboxed process for screen savers, and films how one starts. macOS puts
// the view into a window and says only half a second later that it may begin. Prints what was in the window and
// from when on: G its own green, K black, W the wallpaper. Then the memory over several runs, unless the second
// argument is "film". For scripts/gate.zsh; not shipped.
final class Film: NSObject, SCStreamOutput, @unchecked Sendable {
    var seen: [(Double, Character)] = []
    func stream(_ stream: SCStream, didOutputSampleBuffer b: CMSampleBuffer, of type: SCStreamOutputType) {
        guard let p = b.imageBuffer else { return }
        CVPixelBufferLockBaseAddress(p, .readOnly); defer { CVPixelBufferUnlockBaseAddress(p, .readOnly) }
        let base = CVPixelBufferGetBaseAddress(p)!.assumingMemoryBound(to: UInt8.self), row = CVPixelBufferGetBytesPerRow(p)
        var s = (0, 0, 0), n = 0
        for y in stride(from: 10, to: CVPixelBufferGetHeight(p) - 10, by: 23) { for x in stride(from: 10, to: CVPixelBufferGetWidth(p) - 10, by: 23) {
            let q = base + y * row + x * 4; s.0 += Int(q[2]); s.1 += Int(q[1]); s.2 += Int(q[0]); n += 1 } }
        let (r, g, bl) = (s.0 / n, s.1 / n, s.2 / n)
        seen.append((b.presentationTimeStamp.seconds, max(r, g, bl) < 12 ? "K" : g > r + 60 && g > bl + 60 ? "G" : "W"))
    }
}
let app = NSApplication.shared; app.setActivationPolicy(.accessory)
let bundle = Bundle(path: CommandLine.arguments[1])!; try! bundle.loadAndReturnError()
let type = bundle.principalClass as! ScreenSaverView.Type, frame = NSScreen.main!.frame
let window = NSWindow(contentRect: frame, styleMask: .borderless, backing: .buffered, defer: false)
window.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.desktopWindow)) - 10); window.ignoresMouseEvents = true
window.backgroundColor = NSColor(red: 0, green: 1, blue: 0, alpha: 1); window.contentView = NSView(frame: NSRect(origin: .zero, size: frame.size)); window.orderBack(nil)
let film = Film()
func footprint() -> Double {
    var info = task_vm_info_data_t(), count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<natural_t>.size)
    _ = withUnsafeMutablePointer(to: &info) { $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count) } }
    return Double(info.phys_footprint) / 1e6
}
@MainActor func play() async throws {
    let content = try await SCShareableContent.currentProcess
    let w = content.windows.first { $0.windowID == CGWindowID(window.windowNumber) }!
    let c = SCStreamConfiguration(); (c.width, c.height, c.showsCursor, c.pixelFormat, c.queueDepth) = (600, 390, false, kCVPixelFormatType_32BGRA, 8)
    c.minimumFrameInterval = CMTime(value: 1, timescale: 120)
    let stream = SCStream(filter: SCContentFilter(desktopIndependentWindow: w), configuration: c, delegate: nil)
    try stream.addStreamOutput(film, type: .screen, sampleHandlerQueue: DispatchQueue(label: "film")); try await stream.startCapture()
    let early = type.init(frame: NSRect(origin: .zero, size: frame.size), isPreview: false)!
    try await Task.sleep(for: .seconds(0.4))
    let made = CACurrentMediaTime(), view = type.init(frame: NSRect(origin: .zero, size: frame.size), isPreview: false)!
    window.contentView!.addSubview(view)
    try await Task.sleep(for: .seconds(0.5)); view.startAnimation()
    try await Task.sleep(for: .seconds(0.8)); view.stopAnimation(); try await stream.stopCapture()
    var line = "", last: Character = " "
    for (t, k) in film.seen where k != last { line += String(format: "%@ from %+.0f ms   ", String(k), (t - made) * 1000); last = k }
    print(line, "(\(film.seen.count) pictures)")
    if CommandLine.arguments.contains("film") { exit(0) }

    // macOS keeps the view of every run. More runs must not need more memory.
    var kept = [early, view]
    view.removeFromSuperview()
    try await Task.sleep(for: .seconds(2.6))
    let one = footprint()
    for _ in 0..<5 {
        let next = type.init(frame: NSRect(origin: .zero, size: frame.size), isPreview: false)!
        kept.append(next)
        window.contentView!.addSubview(next); next.startAnimation(); try await Task.sleep(for: .seconds(0.3))
        next.stopAnimation(); next.removeFromSuperview()
    }
    let most = footprint()
    try await Task.sleep(for: .seconds(2.6))
    print(String(format: "memory %.0f MB after one run, %.0f MB after six, %.0f MB while they ran (%d views kept)", one, footprint(), most, kept.count))
    exit(0)
}
Task { @MainActor in
    do { try await play() } catch { print("failed: \(error)"); exit(1) }
}
app.run()
