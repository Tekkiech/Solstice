import AppKit
import SwiftUI
import WallpaperConfig

/// Test mode (`--test-drags`): drags the controls that are drawn by hand with mouse events the app sends to
/// its own window, logs what they did and quits. It checks that each control follows its own axis and
/// ignores the other one. How a drag feels still needs a person.
@MainActor
final class DragTest {
    private let controller: AppController
    private var passed = 0, failed = 0
    private var window = NSWindow()
    private var height: CGFloat = 0
    private var eventNumber = 0

    init(_ controller: AppController) { self.controller = controller }

    func run() async {
        await time("scrubber", DayScrubber(hour: hour, colours: controller.skyColours, light: 10, dark: 22, sun: controller.moment.sun),
                   NSSize(width: 424, height: 40), y: 12)
        await time("sun chart", SunChart(controller: controller), NSSize(width: 412, height: 132), y: 60)
        await horizon()
        await tabs()
        Log.write("drags done passed=\(passed) failed=\(failed)")
    }

    private var hour: Binding<Double> { Binding(get: { self.controller.hour }, set: { self.controller.hour = $0 }) }

    /// The two controls that move the time: left and right only.
    private func time(_ name: String, _ view: some View, _ size: NSSize, y: CGFloat) async {
        await show(view, size)
        let ends = name == "scrubber" ? (from: CGFloat(12), to: size.width - 12) : (from: CGFloat(6), to: size.width - 6)
        let scale = DragScale(range: 0...24, from: ends.from, to: ends.to, step: DayScrubber.step)
        func x(_ hour: Double) -> CGFloat { scale.position(of: hour) }

        controller.hour = 12
        await settle()
        await drag([CGPoint(x: x(12), y: y), CGPoint(x: x(15), y: y), CGPoint(x: x(18), y: y)])
        expect("\(name) right", controller.hour, 18)
        await drag([CGPoint(x: x(18), y: y), CGPoint(x: x(12), y: y), CGPoint(x: x(6), y: y)])
        expect("\(name) left", controller.hour, 6)
        await drag([CGPoint(x: x(6), y: y), CGPoint(x: x(6), y: y + 60), CGPoint(x: x(6), y: y - 60)])
        expect("\(name) up and down does nothing", controller.hour, 6)
        await drag([CGPoint(x: x(6), y: y), CGPoint(x: x(24) + 200, y: y)])
        expect("\(name) past the end", controller.hour, 24)
        await drag([CGPoint(x: x(9), y: y)])
        expect("\(name) click", controller.hour, 9)
    }

    /// Up and down only, and a click alone changes nothing.
    private func horizon() async {
        let size = NSSize(width: 24, height: 400)
        await show(HorizonSlider(value: controller.binding(\.horizon), range: Look.Limits.horizon, standard: Look().horizon), size)
        func y(_ value: Double) -> CGFloat { size.height * (1 - value) }
        controller.edit { $0.horizon = 0.4 }
        await settle()
        await drag([CGPoint(x: 12, y: y(0.4)), CGPoint(x: 12, y: y(0.5)), CGPoint(x: 12, y: y(0.6))])
        expect("horizon up", controller.look.horizon, 0.6)
        await drag([CGPoint(x: 12, y: y(0.6)), CGPoint(x: 12, y: y(0.45)), CGPoint(x: 12, y: y(0.3))])
        expect("horizon down", controller.look.horizon, 0.3)
        let now = controller.look.horizon
        await drag([CGPoint(x: 12, y: y(now)), CGPoint(x: 90, y: y(now)), CGPoint(x: -90, y: y(now))])
        expect("horizon sideways does nothing", controller.look.horizon, now)
        await drag([CGPoint(x: 12, y: y(0.8))])
        expect("horizon click does nothing", controller.look.horizon, now)
        await click(CGPoint(x: 12, y: y(now)), count: 2)
        expect("horizon double-click", controller.look.horizon, Look().horizon)
    }

    private func tabs() async {
        let size = NSSize(width: 8 + 80 * CGFloat(StudioPage.allCases.count), height: 52)
        let box = Box()
        await show(TabHost(box: box), size)
        func x(_ page: Int) -> CGFloat { 4 + 80 * (CGFloat(page) + 0.5) }
        await drag([CGPoint(x: x(4), y: 26)])
        expect("tabs click", box.page, .presets)
        await drag([CGPoint(x: x(4), y: 26), CGPoint(x: x(2), y: 26), CGPoint(x: x(1), y: 26), CGPoint(x: x(1), y: 26)])
        expect("tabs drag", box.page, .light)
    }

    @Observable final class Box { var page = StudioPage.look }
    private struct TabHost: View {
        @Bindable var box: Box
        var body: some View { GlassTabBar(selection: $box.page) }
    }

    // MARK: Events

    private func show(_ view: some View, _ size: NSSize) async {
        window.orderOut(nil)
        window = NSWindow(contentRect: NSRect(origin: .zero, size: size), styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: view.frame(width: size.width, height: size.height))
        height = size.height
        let corner = NSScreen.screens.map(\.frame).max { $0.maxX < $1.maxX } ?? .zero
        window.setFrameOrigin(NSPoint(x: corner.maxX - 1, y: corner.minY + 1 - size.height))
        window.orderFrontRegardless()
        await settle()
    }

    /// Presses at the first point, moves through the others and lets go. Points count from the top left.
    private func drag(_ points: [CGPoint]) async {
        send(.leftMouseDown, points[0])
        await settle(20)
        for (from, to) in zip(points, points.dropFirst()) {
            for step in 1...6 {
                let t = CGFloat(step) / 6
                send(.leftMouseDragged, CGPoint(x: from.x + (to.x - from.x) * t, y: from.y + (to.y - from.y) * t))
                await settle(8)
            }
        }
        send(.leftMouseUp, points[points.count - 1])
        await settle()
    }

    private func click(_ point: CGPoint, count: Int) async {
        for n in 1...count {
            send(.leftMouseDown, point, clicks: n)
            send(.leftMouseUp, point, clicks: n)
            await settle(40)
        }
        await settle()
    }

    private func send(_ type: NSEvent.EventType, _ point: CGPoint, clicks: Int = 1) {
        eventNumber += 1
        guard let event = NSEvent.mouseEvent(with: type, location: NSPoint(x: point.x, y: height - point.y), modifierFlags: [],
                                             timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber, context: nil,
                                             eventNumber: eventNumber, clickCount: clicks, pressure: type == .leftMouseUp ? 0 : 1) else { return }
        window.sendEvent(event)
    }

    private func settle(_ milliseconds: Int = 60) async { try? await Task.sleep(for: .milliseconds(milliseconds)) }

    private func expect(_ what: String, _ value: Double, _ wanted: Double) {
        report(what, abs(value - wanted) < 1e-6, "wanted=\(wanted) got=\(value)")
    }

    private func expect(_ what: String, _ value: StudioPage, _ wanted: StudioPage) {
        report(what, value == wanted, "wanted=\(wanted.rawValue) got=\(value.rawValue)")
    }

    private func report(_ what: String, _ ok: Bool, _ detail: String) {
        if ok { passed += 1 } else { failed += 1 }
        Log.write("drag \(ok ? "ok" : "FAILED") \(what): \(detail)")
    }
}
