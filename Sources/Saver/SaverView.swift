import Metal
import QuartzCore
import ScreenSaver
import WallpaperConfig
import WallpaperEngine
import os

/// A HorizonGlass wallpaper that moves. macOS loads this bundle into a sandboxed process of its own
/// (legacyScreenSaver) and makes one view per display, and one for the preview in System Settings.
@objc(HorizonGlassSaverView)
final class SaverView: ScreenSaverView {
    /// More would cost power without showing: the picture is soft, and it moves.
    private static let mostPixels = 6_000_000.0
    /// Read them with: log show --last 10m --predicate 'subsystem == "tech.tekkiech.horizonglass.saver"'
    private static let log = Logger(subsystem: "tech.tekkiech.horizonglass.saver", category: "saver")
    private static var made = 0
    private static let views = NSHashTable<SaverView>.weakObjects()

    private struct Work { var onTheWay = 0, pictures = 0, gpu = 0.0 }

    private let number: Int
    private let look: Look
    private let curve = SolarCurve(latitude: HomeLatitude.estimate())
    private let picture = CAMetalLayer()
    private var live: LiveRenderer?
    private let work = OSAllocatedUnfairLock(initialState: Work())
    /// Nil while the picture does not move.
    private var began: CFTimeInterval?
    private var reported = CACurrentMediaTime()

    override init?(frame: NSRect, isPreview: Bool) {
        Self.made += 1
        number = Self.made
        look = Self.bundledLook()
        super.init(frame: frame, isPreview: isPreview)
        animationTimeInterval = ProcessInfo.processInfo.isLowPowerModeEnabled ? 1 / 30 : 1 / 60
        do {
            let live = try LiveRenderer(look.family)
            picture.device = live.device
            picture.pixelFormat = .bgr10a2Unorm
            picture.colorspace = CGColorSpace(name: CGColorSpace.displayP3)
            picture.framebufferOnly = false  // the shaders write to it directly
            picture.isOpaque = true
            self.live = live
        } catch {
            Self.log.error("\(self.number) cannot draw: \(error.localizedDescription, privacy: .public)")
        }
        layer = picture
        wantsLayer = true
        Self.views.add(self)
        // From macOS 14 on stopAnimation is often not called when a screen saver ends, and views of earlier runs
        // stay behind. Without care they all go on drawing unseen. So a view stops on this notification, when
        // a newer one takes over its display, and when someone is using the Mac again (see `check`).
        let centre = DistributedNotificationCenter.default()
        centre.addObserver(self, selector: #selector(ended), name: .init("com.apple.screensaver.willstop"), object: nil, suspensionBehavior: .deliverImmediately)
        centre.addObserver(self, selector: #selector(started), name: .init("com.apple.screensaver.didstart"), object: nil, suspensionBehavior: .deliverImmediately)
        Self.log.notice("\(self.number) made \(Int(frame.width))x\(Int(frame.height)) preview=\(isPreview) family=\(self.look.family.rawValue, privacy: .public) seed=\(self.look.seed)")
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError("not used by macOS") }

    /// The look this copy was installed with.
    private static func bundledLook() -> Look {
        guard let url = Bundle(for: SaverView.self).url(forResource: "Look", withExtension: "conf"),
              let text = try? String(contentsOf: url, encoding: .utf8) else { return Look() }
        var issues: [String] = []
        return Look(ConfFile(text: text), issues: &issues)
    }

    // MARK: Start and stop

    override func startAnimation() {
        super.startAnimation()
        begin("start")
    }

    override func stopAnimation() {
        super.stopAnimation()
        halt("stop")
    }

    @objc private func started() { if began == nil, window != nil, !rivals.contains(where: { $0.number > number }) { begin("didstart") } }
    @objc private func ended() { halt("willstop") }

    /// The preview in System Settings. `isPreview` is not used: some versions of macOS always say true.
    private var small: Bool { bounds.width < 600 }
    private var rivals: [SaverView] { Self.views.allObjects.filter { $0 !== self && $0.small == small && $0.window?.screen == window?.screen } }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if window == nil { halt("no window") }
    }

    private func begin(_ why: String) {
        for view in rivals { view.halt("replaced") }
        Self.log.notice("\(self.number) begins: \(why, privacy: .public)")
        began = CACurrentMediaTime()
        reported = began!
        work.withLock { ($0.pictures, $0.gpu) = (0, 0) }
    }

    private func halt(_ why: String) {
        guard began != nil else { return }
        report(why)
        began = nil
        picture.drawableSize = CGSize(width: 1, height: 1)  // gives back the pictures' memory
    }

    /// Every ten seconds: is anyone still meant to see this?
    private func check(after seconds: Double) {
        let idle = CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: CGEventType(rawValue: ~0)!)
        if small ? seconds > 60 : idle < 10 { halt(small ? "preview is over" : "someone is back") } else { report("moving") }
    }

    private func report(_ why: String) {
        let now = CACurrentMediaTime(), seconds = now - reported
        let (pictures, gpu) = work.withLock { work in defer { (work.pictures, work.gpu) = (0, 0) }; return (work.pictures, work.gpu) }
        reported = now
        Self.log.notice("""
            \(self.number) \(why, privacy: .public): \(pictures) pictures in \(seconds, format: .fixed(precision: 1)) s, gpu \
            \(pictures > 0 ? gpu / Double(pictures) * 1000 : 0, format: .fixed(precision: 1)) ms each, size \
            \(Int(self.picture.drawableSize.width))x\(Int(self.picture.drawableSize.height)), visible=\(self.window?.occlusionState.contains(.visible) ?? false), \
            \(Footprint.now, format: .fixed(precision: 0)) MB
            """)
    }

    // MARK: Drawing

    override func animateOneFrame() {
        guard let live, let began, let window, bounds.width > 1 else { return }
        // Two pictures on the way are enough. Waiting for a third would only add delay.
        guard work.withLock({ $0.onTheWay < 2 }) else { return }
        let scale = window.backingScaleFactor, pixels = bounds.width * bounds.height * scale * scale
        let fit = scale * min(1, (Self.mostPixels / pixels).squareRoot())
        let size = CGSize(width: (bounds.width * fit).rounded(), height: (bounds.height * fit).rounded())
        if picture.drawableSize != size { picture.drawableSize = size }
        guard let drawable = picture.nextDrawable() else { return }

        let seconds = CACurrentMediaTime() - began
        var moment = Moment(look: look, curve: curve, hour: curve.hour(at: .now))
        moment.moving = Self.movement(after: seconds)
        work.withLock { $0.onTheWay += 1 }
        do {
            try live.draw(moment, samples: WallpaperRenderer.samples, into: drawable.texture, show: drawable) { [work] gpu in
                work.withLock { ($0.onTheWay, $0.pictures, $0.gpu) = ($0.onTheWay - 1, $0.pictures + 1, $0.gpu + gpu) }
            }
        } catch {
            work.withLock { $0.onTheWay -= 1 }
            Self.log.error("\(self.number) picture failed: \(error.localizedDescription, privacy: .public)")
            halt("failed")
        }
        if CACurrentMediaTime() - reported > 10 { check(after: seconds) }
    }

    /// Starts from the still wallpaper and gathers speed over four seconds.
    static func movement(after seconds: Double) -> Double { seconds < 4 ? seconds * seconds / 8 : seconds - 2 }

    override func draw(_ rect: NSRect) {}
    override var isOpaque: Bool { true }
    override var hasConfigureSheet: Bool { false }
    override var configureSheet: NSWindow? { nil }
}
