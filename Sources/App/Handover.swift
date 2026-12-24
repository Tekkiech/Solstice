import AppKit
import QuartzCore
import WallpaperConfig
import WallpaperEngine
import WallpaperPacker
import os

/// Lets the wallpaper come to rest when the screen saver ends, as macOS's own moving wallpapers do.
///
/// The HorizonGlass screen saver tells when it began to move. When macOS ends it, windows between the wallpaper
/// and the desktop icons carry on with the same movement, let it settle and fade to the wallpaper, which is the
/// same picture at rest. At any other time nothing is drawn and there is no window.
@MainActor
final class Handover: NSObject {
    /// Sent by SaverView. The object is the time it began, on the Mac's clock.
    private static let moving = Notification.Name("\(Bundle.main.bundleIdentifier ?? "").saver.moving")

    /// Where the screen saver reads what to show.
    private let support: URL
    private var isWanted: @MainActor () -> Bool = { false }
    private var motion: Motion?
    private var shows: [Show] = []
    /// When the screen saver ended, if macOS counted the screen as locked then.
    private var endedLocked: Double?

    init(support: URL) { self.support = support }

    /// `isWanted` is asked at every start of the screen saver.
    func watch(_ isWanted: @escaping @MainActor () -> Bool) {
        self.isWanted = isWanted
        let centre = DistributedNotificationCenter.default()
        for (name, action) in [(Self.moving, #selector(saverMoves(_:))), (.init("com.apple.screensaver.willstop"), #selector(saverEnds)),
                               (.init("com.apple.screenIsUnlocked"), #selector(unlocked))] {
            centre.addObserver(self, selector: action, name: name, object: nil, suspensionBehavior: .deliverImmediately)
        }
    }

    @objc private func saverMoves(_ note: Notification) {
        guard isWanted(), let began = (note.object as? String).flatMap(Double.init), began <= CACurrentMediaTime() else { return }
        motion = Motion(began: began)
        endedLocked = nil
        // Done now, while the screen saver covers everything, so that the takeover itself is instant.
        getReady()
    }

    /// One window per display that shows the same wallpaper as the screen saver. The saver tells more than once per run, so
    /// windows that are ready stay. Those still settling from the run before are covered by now and make way.
    private func getReady() {
        let settling = shows.filter(\.isRunning)
        shows.removeAll(where: \.isRunning)
        for show in settling { show.stop() }
        guard shows.isEmpty, let settings = SaverSettings(in: support) else { return }
        shows = NSScreen.screens.filter { Self.look(on: $0)?.movesLike(settings.look) ?? false }.compactMap { Show($0, settings) }
        Log.write("handover: ready displays=\(shows.count) of \(NSScreen.screens.count) family=\(settings.look.family.rawValue)")
    }

    @objc private func saverEnds() {
        guard motion != nil else { return }
        let now = CACurrentMediaTime(), session = CGSessionCopyCurrentDictionary() as? [String: Any]
        endedLocked = session?["CGSSessionScreenIsLocked"] as? Bool == true ? now : nil
        takeOver(now)
    }

    /// macOS counts the screen as locked during every screen saver. If it asks for no password, it unlocks in the moment
    /// the screen saver ends, and there is nothing to do. If this comes later, the lock screen was there in between. It
    /// shows the still wallpaper, so the movement starts from rest: a short wave.
    @objc private func unlocked() {
        guard let ended = endedLocked else { return }
        endedLocked = nil
        let now = CACurrentMediaTime()
        guard now - ended > 1 else { return }
        motion = Motion(began: now)
        getReady()
        takeOver(now + 2.5)
    }

    private func takeOver(_ ended: Double) {
        guard var motion else { return }
        motion.ended = ended
        self.motion = nil
        Log.write(String(format: "handover: takes over life=%.2f after %.1f s", motion.life(at: ended), ended - motion.began))
        for show in shows {
            show.run(motion) { [weak self] show in self?.shows.removeAll { $0 === show } }
        }
    }

    // MARK: Is it the same picture?

    /// What a display's wallpaper was made from, if HorizonGlass made it.
    private static func look(on screen: NSScreen) -> Look? {
        guard let file = NSWorkspace.shared.desktopImageURL(for: screen),
              let manifest = try? Manifest(contentsOf: file.deletingLastPathComponent().appendingPathComponent("manifest.json")),
              manifest.file == file.lastPathComponent else { return nil }
        return manifest.look
    }

    // MARK: Test (LaunchOptions)

    /// Plays a takeover behind the wallpaper, where nobody sees it, and saves what its window shows on the way.
    func test(_ look: Look, pictures folder: URL) async {
        let settings = SaverSettings(look: look, latitude: HomeLatitude.estimate())
        guard let screen = NSScreen.main, let show = Show(screen, settings, hidden: true) else { return Log.write("handover: no display") }
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        // The screen saver ends and starts again while the picture is still settling.
        if let first = Show(screen, settings, hidden: true) {
            (shows, motion) = ([first], Motion(began: CACurrentMediaTime() - 60))
            takeOver(CACurrentMediaTime())
            try? await Task.sleep(for: .seconds(1))
            getReady()
            Log.write("handover: started again, first window visible=\(first.window.isVisible)")
        }
        (shows, motion) = ([show], Motion(began: CACurrentMediaTime() - 60))
        try? await Task.sleep(for: .seconds(1))  // the screen saver runs meanwhile
        takeOver(CACurrentMediaTime())
        let pictures = [("start", 0.3), ("middle", 1.5), ("rest", Motion.settling - 0.3)].map { name, at in
            Task {  // side by side, because taking one takes a while
                try? await Task.sleep(for: .seconds(at))
                guard let image = try? await Snapshots.capture(show.window) else { return Log.write("handover: no picture of \(name)") }
                try? NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])?.write(to: folder.appendingPathComponent("handover-\(name).png"))
            }
        }
        for picture in pictures { await picture.value }
        try? await Task.sleep(for: .seconds(Show.fading + 1.5))
        Log.write("handover: test over windows=\(shows.count) visible=\(show.window.isVisible)")
    }
}

/// The moving picture on one display.
@MainActor
private final class Show: NSObject {
    static let fading = 1.0

    private struct Work { var onTheWay = 0, pictures = 0, gpu = 0.0 }

    let window: NSWindow
    private let screen: NSScreen
    private let settings: SaverSettings
    private let picture = CAMetalLayer()
    private let live: LiveRenderer
    private let work = OSAllocatedUnfairLock(initialState: Work())
    private var link: CADisplayLink?
    private(set) var isRunning = false
    private var motion = Motion(began: 0)
    private var done: (Show) -> Void = { _ in }

    init?(_ screen: NSScreen, _ settings: SaverSettings, hidden: Bool = false) {
        guard let live = try? LiveRenderer(settings.look.family) else { return nil }
        (self.screen, self.settings, self.live) = (screen, settings, live)
        live.set(up: picture, points: screen.frame.size, scale: screen.backingScaleFactor)
        let view = NSView(frame: NSRect(origin: .zero, size: screen.frame.size))
        view.layer = picture
        view.wantsLayer = true
        window = NSWindow(contentRect: screen.frame, styleMask: .borderless, backing: .buffered, defer: false)
        window.level = NSWindow.Level(Int(CGWindowLevelForKey(.desktopWindow)) - (hidden ? 10 : 0))  // over the wallpaper, under the icons
        window.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenNone]
        window.isReleasedWhenClosed = false
        window.ignoresMouseEvents = true
        window.hasShadow = false
        window.canHide = false
        window.animationBehavior = .none
        window.contentView = view
        super.init()
        // The first picture takes longest. macOS starts to remove the screen saver 15 ms after saying so.
        draw()
    }

    /// Shows the first picture as soon as it is drawn, then goes on until the movement is at rest.
    func run(_ motion: Motion, done: @escaping (Show) -> Void) {
        (self.motion, self.done, isRunning) = (motion, done, true)
        let asked = CACurrentMediaTime()
        draw { [weak self] in
            guard let self, isRunning else { return }
            window.orderFrontRegardless()
            Log.write(String(format: "handover: first picture after %.0f ms", (CACurrentMediaTime() - asked) * 1000))
            let link = screen.displayLink(target: self, selector: #selector(tick))
            let rate = Float(LiveRenderer.rate(settings.look.family))
            link.preferredFrameRateRange = CAFrameRateRange(minimum: 30, maximum: rate, preferred: rate)
            link.add(to: .main, forMode: .common)
            self.link = link
        }
    }

    /// Gone at once, for when the screen saver is back in front of it.
    func stop() {
        link?.invalidate()
        (link, done, isRunning) = (nil, { _ in }, false)
        window.close()
    }

    @objc private func tick() {
        if motion.isAtRest(at: CACurrentMediaTime()) { return finish() }
        if work.withLock({ $0.onTheWay < 2 }) { draw() }
    }

    private func draw(shown: (@MainActor @Sendable () -> Void)? = nil) {
        guard let drawable = picture.nextDrawable() else { return finish() }
        let curve = SolarCurve(latitude: settings.latitude)
        let moment = Moment(look: settings.look, curve: curve, hour: curve.hour(at: .now)).moving(motion, at: CACurrentMediaTime())
        work.withLock { $0.onTheWay += 1 }
        do {
            try live.draw(moment, samples: WallpaperRenderer.samples, into: drawable.texture, show: drawable) { [work] gpu in
                work.withLock { ($0.onTheWay, $0.pictures, $0.gpu) = ($0.onTheWay - 1, $0.pictures + 1, $0.gpu + gpu) }
                if let shown { DispatchQueue.main.async { MainActor.assumeIsolated { shown() } } }
            }
        } catch {
            Log.write("handover: \(error.localizedDescription)")
            finish()
        }
    }

    /// The window now shows the still picture. The wallpaper behind it is the same one, except that macOS chooses
    /// the nearest of its pictures for the sun, so a fade hides the small difference in light.
    private func finish() {
        link?.invalidate()
        link = nil
        let (pictures, gpu) = work.withLock { ($0.pictures, $0.gpu) }
        guard window.isVisible else { return done(self) }
        Log.write(String(format: "handover: at rest pictures=%d gpu=%.1f ms each", pictures, pictures > 0 ? gpu / Double(pictures) * 1000 : 0))
        NSAnimationContext.runAnimationGroup { $0.duration = Self.fading; window.animator().alphaValue = 0 } completionHandler: { [self] in
            MainActor.assumeIsolated {
                window.close()
                done(self)
            }
        }
    }
}
