import Foundation
import WallpaperConfig
import WallpaperEngine

/// manifest.json, next to the wallpaper: what it was made from, enough to make it again.
public struct Manifest: Codable, Equatable, Sendable {
    public struct Frame: Codable, Equatable, Sendable {
        public var index: Int
        /// Solar time, 0 to 24.
        public var hour: Double
        public var altitude: Double
        public var azimuth: Double
    }

    public var app: String
    public var created: Date
    public var file: String
    public var bytes: Int
    public var sha256: String
    public var width: Int
    public var height: Int
    public var bitsPerChannel = 10
    public var colourSpace = "Display P3"
    public var quality: Double
    /// solar (follows the sun) or appearance (follows Light and Dark mode).
    public var kind: DynamicKind
    /// The metadata tag that tells macOS so.
    public var tag: String
    /// Latitude the sun's path was worked out for, whole degrees.
    public var latitude: Double
    public var lightFrame: Int
    public var darkFrame: Int
    public var frames: [Frame]
    public var look: Look

    public init(contentsOf url: URL) throws {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        self = try decoder.decode(Manifest.self, from: Data(contentsOf: url))
    }

    init(app: String, created: Date, file: String, bytes: Int, sha256: String, job: ExportJob, plan: ExportPlan) {
        self.app = app
        self.created = created
        self.file = file
        self.bytes = bytes
        self.sha256 = sha256
        width = job.size.width
        height = job.size.height
        quality = job.quality
        kind = job.kind
        tag = "\(DesktopTag.prefix):\(plan.tag.name)"
        latitude = job.latitude
        lightFrame = 0
        darkFrame = plan.dark
        frames = plan.frames.map { Frame(index: $0.index, hour: $0.hour, altitude: $0.sun.altitude, azimuth: $0.sun.azimuth) }
        look = job.look
    }

    func write(to url: URL) throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        encoder.dateEncodingStrategy = .iso8601
        try encoder.encode(self).write(to: url)
    }
}
