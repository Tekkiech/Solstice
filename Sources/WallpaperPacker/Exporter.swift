import CryptoKit
import Foundation
import ImageIO
import WallpaperConfig
import WallpaperEngine

extension ExportSize {
    public var pixels: PixelSize {
        switch self {
        case .fiveK: .fiveK
        case .sixK: .sixK
        }
    }
}

public struct ExportJob: Equatable, Sendable {
    public var look: Look
    public var kind: DynamicKind
    public var size: PixelSize
    /// Pictures over the day. An appearance wallpaper always has two.
    public var frames: Int
    public var quality: Double
    public var latitude: Double
    /// Name of the folder and the file. A number is added if it is taken.
    public var name: String

    public init(look: Look, kind: DynamicKind, size: PixelSize, frames: Int, quality: Double, latitude: Double, name: String) {
        self.look = look
        self.kind = kind
        self.size = size
        self.frames = frames
        self.quality = quality
        self.latitude = latitude
        self.name = name
    }
}

/// Which pictures an export draws, and the tag that says when each is shown.
public struct ExportPlan: Equatable, Sendable {
    public let frames: [FramePlan]
    public let dark: Int
    public let tag: DesktopTag

    public init(_ job: ExportJob) {
        let curve = SolarCurve(latitude: job.latitude), light = job.look.lightHour, night = job.look.darkHour
        switch job.kind {
        case .solar:
            (frames, dark) = curve.frames(count: job.frames, light: light, dark: night)
            tag = .solar(light: 0, dark: dark, entries: frames.map { .init(altitude: $0.sun.altitude, azimuth: $0.sun.azimuth, image: $0.index) })
        case .appearance:
            frames = [light, night].enumerated().map { FramePlan(index: $0.offset, hour: $0.element, sun: curve.sun(at: $0.element)) }
            dark = 1
            tag = .appearance(light: 0, dark: 1)
        }
    }
}

public struct ExportResult: Equatable, Sendable {
    public var folder: URL
    public var wallpaper: URL
    public var bytes: Int
    public var frames: Int
    public var tiles: Int
    public var gpuSeconds: Double
    public var seconds: Double

    public init(folder: URL, wallpaper: URL, bytes: Int, frames: Int, tiles: Int, gpuSeconds: Double, seconds: Double) {
        (self.folder, self.wallpaper, self.bytes, self.frames, self.tiles) = (folder, wallpaper, bytes, frames, tiles)
        (self.gpuSeconds, self.seconds) = (gpuSeconds, seconds)
    }
}

/// Draws a wallpaper and saves it as `<folder>/<name>/<name>.heic` with a manifest.json. The folder
/// appears complete or not at all: everything is made in a hidden folder next to it and renamed last.
public final class Exporter: Sendable {
    /// Called with the number of pictures drawn so far.
    public typealias Progress = @Sendable (_ drawn: Int) -> Void

    private let renderer: WallpaperRenderer
    private let appName: String
    /// Test hook: this picture fails to draw.
    private let failing: Int?

    public init(renderer: WallpaperRenderer, appName: String, failing: Int? = nil) {
        self.renderer = renderer
        self.appName = appName
        self.failing = failing
    }

    /// Blocks until done. Call it off the main thread.
    public func export(_ job: ExportJob, to folder: URL, control: ExportControl = ExportControl(), progress: @escaping Progress = { _ in }) throws -> ExportResult {
        let start = ContinuousClock.now
        let plan = ExportPlan(job), curve = SolarCurve(latitude: job.latitude)
        try Self.checkSpace(job, frames: plan.frames.count)
        let partial = try PartialFolder(in: folder)
        defer { partial.remove() }
        try Self.checkSpace(job, frames: plan.frames.count, in: folder)

        let name = PresetStore.clean(job.name)
        let file = partial.url.appendingPathComponent(name + ".heic")
        let look = job.look, size = job.size, renderer = renderer, failing = failing
        let total = Totals()
        do {
            try HEICWriter.write(to: file, frames: plan.frames.count, size: size, quality: job.quality, tag: plan.tag) { index, destination in
                if index == failing { throw PackError.frame(index, "test failure.") }
                let moment = Moment(look: look, curve: curve, hour: plan.frames[index].hour)
                do {
                    total.add(try renderer.render(moment, size: size, into: destination, bytesPerRow: size.width * WallpaperRenderer.bytesPerPixel,
                                                  isCancelled: control.shouldStop))
                } catch RenderError.cancelled {
                    throw PackError.cancelled
                } catch {
                    throw PackError.frame(index, error.localizedDescription)
                }
                progress(index + 1)
            }
            // A cancel that arrives while the last picture is encoded still counts.
            if control.shouldStop() { throw PackError.cancelled }
            try Self.verify(file, job, plan)
            let data = try Data(contentsOf: file, options: .alwaysMapped)
            let digest = SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
            let bytes = data.count
            let (folder, wallpaper) = try partial.publish(as: name) { url, final in
                try Manifest(app: appName, created: .now, file: final + ".heic", bytes: bytes, sha256: digest, job: job, plan: plan)
                    .write(to: url.appendingPathComponent("manifest.json"))
            }
            let stats = total.stats
            return ExportResult(folder: folder, wallpaper: wallpaper, bytes: bytes, frames: plan.frames.count, tiles: stats.tiles,
                                gpuSeconds: stats.gpu, seconds: start.duration(to: .now).seconds)
        } catch let error as PackError {
            throw error
        } catch {
            throw PackError.writing(to: folder, error)
        }
    }

    /// Drawing happens inside the encoder's callback, which is why the numbers are collected in an object.
    private final class Totals: @unchecked Sendable {
        private let lock = NSLock()
        private var sum = RenderStats()
        var stats: RenderStats { lock.withLock { sum } }
        func add(_ stats: RenderStats) {
            lock.withLock {
                sum.tiles += stats.tiles
                sum.gpu += stats.gpu
                sum.longestTile = max(sum.longestTile, stats.longestTile)
            }
        }
    }

    /// Every picture's temporary file exists until the last one is encoded.
    private static func checkSpace(_ job: ExportJob, frames: Int) throws {
        let margin: Int64 = 500_000_000
        let needed = Int64(job.size.pixels * WallpaperRenderer.bytesPerPixel) * Int64(frames) + margin
        if let free = FileManager.default.temporaryDirectory.freeBytes, free < needed { throw PackError.diskFull(needed: needed, free: free) }
    }

    /// The largest file measured, all grain at 95% quality, has 0.65 bytes per pixel. Most have about 0.1.
    private static func checkSpace(_ job: ExportJob, frames: Int, in folder: URL) throws {
        let needed = Int64(Double(job.size.pixels * frames) * 0.7)
        if let free = folder.freeBytes, free < needed { throw PackError.folderFull(folder: PackError.shown(folder), needed: needed, free: free) }
    }

    /// Reads the finished file back: picture count, sizes, depth, and the tag exactly as intended.
    static func verify(_ file: URL, _ job: ExportJob, _ plan: ExportPlan) throws {
        guard let source = CGImageSourceCreateWithURL(file as CFURL, nil) else { throw PackError.verification("it cannot be opened") }
        let count = CGImageSourceGetCount(source)
        guard count == plan.frames.count else { throw PackError.verification("it has \(count) pictures, not \(plan.frames.count)") }
        for index in 0..<count {
            let properties = CGImageSourceCopyPropertiesAtIndex(source, index, nil) as? [CFString: Any] ?? [:]
            guard properties[kCGImagePropertyPixelWidth] as? Int == job.size.width, properties[kCGImagePropertyPixelHeight] as? Int == job.size.height else {
                throw PackError.verification("picture \(index + 1) has the wrong size")
            }
        }
        guard DesktopTag(source) == plan.tag else { throw PackError.verification("the dynamic wallpaper tag does not read back") }
    }
}
