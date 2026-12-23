import CoreGraphics
import Foundation
import WallpaperEngine

/// Draws previews off the main thread, always the latest one asked for. While one is being drawn only
/// the newest request waits, so a slider stays live however fast it moves.
final class PreviewRenderer: @unchecked Sendable {
    typealias Completion = @MainActor @Sendable (Result<(image: CGImage, stats: RenderStats), Error>) -> Void

    static let size = PixelSize(1280, 720)

    private struct Request {
        let moment: Moment
        let done: Completion
    }

    private let renderer: WallpaperRenderer
    private let queue = DispatchQueue(label: "tech.tekkiech.horizonglass.preview", qos: .userInitiated)
    private let lock = NSLock()
    private var waiting: Request?
    private var busy = false

    init(_ renderer: WallpaperRenderer) { self.renderer = renderer }

    func draw(_ moment: Moment, done: @escaping Completion) {
        let start = lock.withLock {
            waiting = Request(moment: moment, done: done)
            defer { busy = true }
            return !busy
        }
        if start { queue.async { self.work() } }
    }

    /// Whether a newer picture is on its way.
    var isBusy: Bool { lock.withLock { waiting != nil } }

    private func work() {
        while true {
            let next: Request? = lock.withLock {
                defer { waiting = nil }
                if waiting == nil { busy = false }
                return waiting
            }
            guard let next else { return }
            let result = autoreleasepool { Result { try renderer.image(next.moment, size: Self.size) } }
            DispatchQueue.main.async { MainActor.assumeIsolated { next.done(result) } }
        }
    }
}

/// Small pictures of looks (families, presets), drawn once each.
@MainActor
final class Thumbnails {
    nonisolated static let size = PixelSize(256, 144)

    private let queue = DispatchQueue(label: "tech.tekkiech.horizonglass.thumbnails", qos: .utility)
    private var images: [Moment: CGImage] = [:]
    private var asked: Set<Moment> = []

    /// The picture if it is there. Otherwise starts drawing it, and `ready` is called when it is.
    func image(_ moment: Moment, _ renderer: WallpaperRenderer?, ready: @escaping @MainActor @Sendable () -> Void) -> CGImage? {
        if let image = images[moment] { return image }
        guard let renderer, asked.insert(moment).inserted else { return nil }
        if images.count > 200 { images.removeAll() }
        queue.async {
            let image = try? renderer.image(moment, size: Self.size).image
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    self.asked.remove(moment)
                    if let image { self.images[moment] = image; ready() }
                }
            }
        }
        return nil
    }
}
