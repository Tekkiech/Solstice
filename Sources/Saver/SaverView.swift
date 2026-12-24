import Metal
import QuartzCore
import ScreenSaver
import WallpaperConfig
import WallpaperEngine
import os

/// A HorizonGlass wallpaper that moves. macOS loads this bundle into a sandboxed process of its own
/// (legacyScreenSaver) and makes one view per display, and one for the preview in System Settings.
#if DEBUG
@objc(HorizonGlassDevSaverView)  // macOS may load a release and a Debug build into one process
#else
@objc(HorizonGlassSaverView)
#endif
final class SaverView: ScreenSaverView {
    /// Read them with: log show --last 10m --predicate 'subsystem == "tech.tekkiech.horizonglass.saver"'
    private static let log = Logger(subsystem: "tech.tekkiech.horizonglass.saver", category: "saver")
    private static var made = 0
    private static let views = NSHashTable<SaverView>.weakObjects()
    /// The movement of this run, the same for all displays.
    private static var motion = Motion(began: 0, ended: 0)
    /// The app listens to this (Handover.swift) and goes on with the same movement when macOS ends the screen saver.
    private static let moving = Notification.Name("\(bundle.bundleIdentifier ?? "").moving")
    private static let bundle = Bundle(for: SaverView.self)

    private struct Work { var onTheWay = 0, pictures = 0, gpu = 0.0 }

    private let number: Int
    private var settings: SaverSettings
    private var picture = CAMetalLayer()
    private var live: LiveRenderer?
    private let work = OSAllocatedUnfairLock(initialState: Work())
    /// Nil while the picture does not move.
    private var began: CFTimeInterval?
    private var showsStill = false
    /// How many checks in a row found someone at the Mac.
    private var busy = 0
    private var reported = CACurrentMediaTime()

    override init?(frame: NSRect, isPreview: Bool) {
        Self.made += 1
        number = Self.made
        settings = Self.savedSettings()
        super.init(frame: frame, isPreview: isPreview)
        layer = picture
        wantsLayer = true
        getReady()
        Self.views.add(self)
        // From macOS 14 on stopAnimation is often not called when a screen saver ends, and views of earlier runs
        // stay behind. Without care they all go on drawing unseen. So a view stops on this notification, when
        // a newer one takes over its display, and when someone has been using the Mac for a while (see `check`).
        let centre = DistributedNotificationCenter.default()
        centre.addObserver(self, selector: #selector(ended), name: .init("com.apple.screensaver.willstop"), object: nil, suspensionBehavior: .deliverImmediately)
        centre.addObserver(self, selector: #selector(started), name: .init("com.apple.screensaver.didstart"), object: nil, suspensionBehavior: .deliverImmediately)
        Self.log.notice("\(self.number) made \(Int(frame.width))x\(Int(frame.height)) preview=\(isPreview) family=\(self.settings.look.family.rawValue, privacy: .public) seed=\(self.settings.look.seed)")
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError("not used by macOS") }

    /// What the app was last asked to show here. In the sandbox the home folder is a container, so it is looked up.
    private static func savedSettings() -> SaverSettings {
        let name = bundle.object(forInfoDictionaryKey: "HGSupportFolder") as? String ?? "HorizonGlass"
        let home = getpwuid(getuid()).map { String(cString: $0.pointee.pw_dir) } ?? NSHomeDirectory()
        let folder = name.hasPrefix("/") ? name : "\(home)/Library/Application Support/\(name)"
        return SaverSettings(in: URL(fileURLWithPath: folder)) ?? SaverSettings(look: Look(), latitude: HomeLatitude.estimate())
    }

    // MARK: Start and stop

    override func startAnimation() {
        getReady()
        animationTimeInterval = 1 / LiveRenderer.rate(settings.look.family)
        super.startAnimation()
        begin("start")
    }

    override func stopAnimation() {
        super.stopAnimation()
        halt("stop")
    }

    /// The screen saver starts now. Views may have been moving unseen since System Settings was opened, so the
    /// movement begins again from the still wallpaper, which is what the desktop shows.
    @objc private func started() {
        if !small, CACurrentMediaTime() - Self.motion.began > 0.1 || Self.motion.ended != nil { Self.motion = Motion(began: CACurrentMediaTime()) }
        if began != nil { tellApp() } else if window != nil, !rivals.contains(where: { $0.number > number }) { begin("didstart") }
    }
    /// macOS fades the screen saver out over the desktop, where the app shows the same movement coming to rest.
    /// So this one does the same for as long as it can still be seen.
    @objc private func ended() {
        guard began != nil else { return }
        if small { return halt("willstop") }
        if Self.motion.ended == nil { Self.motion.ended = CACurrentMediaTime() }
        let run = Self.motion
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { [weak self] in
            MainActor.assumeIsolated { if Self.motion == run { self?.halt("willstop") } }
        }
    }

    /// The preview in System Settings. `isPreview` is not used: some versions of macOS always say true.
    private var small: Bool { bounds.width < 600 }
    private var rivals: [SaverView] { Self.views.allObjects.filter { $0 !== self && $0.small == small && $0.window?.screen == window?.screen } }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if window == nil { halt("no window") } else { showStill() }
    }

    /// macOS makes the view, fades it in over the desktop, and says half a second later that it may begin. Without
    /// a picture by then the desktop would fade to black. The still is the picture on the desktop.
    private func showStill() {
        guard let window, !small, !showsStill, began == nil else { return }
        getReady()
        guard let live else { return }
        live.set(up: picture, points: bounds.size, scale: window.backingScaleFactor)
        let asked = CACurrentMediaTime()
        do {
            try live.drawFirst(still, samples: WallpaperRenderer.samples, on: picture)
        } catch { return Self.log.error("\(self.number) no still: \(error.localizedDescription, privacy: .public)") }
        showsStill = true
        Self.log.notice("\(self.number) shows the still after \((CACurrentMediaTime() - asked) * 1000, format: .fixed(precision: 0)) ms")
        // macOS also makes views it never uses. They give the memory back.
        DispatchQueue.main.asyncAfter(deadline: .now() + 10) { [weak self] in
            MainActor.assumeIsolated { if let self, self.began == nil { self.rest() } }
        }
    }

    /// Views outlive their run, so a view asks again what to show each time it starts.
    private func getReady() {
        let saved = Self.savedSettings()
        if saved != settings {
            if saved.look.family != settings.look.family { live = nil }
            settings = saved
        }
        guard live == nil else { return }
        do { live = try LiveRenderer(settings.look.family) } catch {
            Self.log.error("\(self.number) cannot draw: \(error.localizedDescription, privacy: .public)")
        }
    }

    /// macOS keeps the views of earlier runs, so each has to give back its memory. It may still be seen for a moment,
    /// which is why that waits.
    private func rest() {
        showsStill = false
        DispatchQueue.main.asyncAfter(deadline: .now() + 2) { [weak self] in
            MainActor.assumeIsolated {
                guard let self, self.began == nil, !self.showsStill else { return }
                self.live = nil
                self.picture = CAMetalLayer()  // only a new layer lets go of the old pictures
                self.layer = self.picture
            }
        }
    }

    private func tellApp() {
        // A sandboxed process may send a text, but no dictionary.
        DistributedNotificationCenter.default().postNotificationName(Self.moving, object: String(Self.motion.began), userInfo: nil, deliverImmediately: true)
    }

    private func begin(_ why: String) {
        for view in rivals { view.halt("replaced") }
        showStill()
        getReady()
        busy = 0
        Self.log.notice("\(self.number) begins: \(why, privacy: .public)")
        let now = CACurrentMediaTime()
        began = now
        reported = now
        if !small {
            // macOS starts an old view first and a new one half a second later. Both belong to one run.
            if Self.motion.ended != nil { Self.motion = Motion(began: now) }
            tellApp()
        }
        work.withLock { ($0.pictures, $0.gpu) = (0, 0) }
    }

    private func halt(_ why: String) {
        guard began != nil else { return }
        report(why)
        began = nil
        rest()
    }

    /// Every ten seconds: is anyone still meant to see this?
    private func check(after seconds: Double) {
        let idle = CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: CGEventType(rawValue: ~0)!)
        // Someone typing a password still sees the picture behind it, so once is not enough.
        busy = idle < 10 ? busy + 1 : 0
        if small ? seconds > 60 : busy >= 3 { halt(small ? "preview is over" : "someone is back") } else { report("moving") }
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

    /// The wallpaper as it looks at this moment.
    private var still: Moment {
        let curve = SolarCurve(latitude: settings.latitude)
        return Moment(look: settings.look, curve: curve, hour: curve.hour(at: .now))
    }

    override func animateOneFrame() {
        guard let live, let began, let window, bounds.width > 1 else { return }
        // Two pictures on the way are enough. Waiting for a third would only add delay.
        guard work.withLock({ $0.onTheWay < 2 }) else { return }
        live.set(up: picture, points: bounds.size, scale: window.backingScaleFactor)
        guard let drawable = picture.nextDrawable() else { return }

        let now = CACurrentMediaTime(), motion = small ? Motion(began: began) : Self.motion
        let moment = still.moving(motion, at: now)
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
        if CACurrentMediaTime() - reported > 10 { check(after: now - began) }
    }

    override func draw(_ rect: NSRect) {}
    override var isOpaque: Bool { true }
    override var hasConfigureSheet: Bool { false }
    override var configureSheet: NSWindow? { nil }
}
