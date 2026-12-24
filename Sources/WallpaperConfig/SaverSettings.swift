import Foundation

/// What the screen saver shows, in a file of its own next to the settings file. The app writes it when the user asks for
/// it. The screen saver runs in a process of macOS's that may read any file but write none here, and reads this one
/// each time it starts.
public struct SaverSettings: Equatable, Sendable {
    public var look: Look
    /// Where the sun is worked out for, as in the wallpapers.
    public var latitude: Double

    public init(look: Look, latitude: Double) { (self.look, self.latitude) = (look, latitude) }

    public static func file(in folder: URL) -> URL { folder.appendingPathComponent("Screen Saver.conf") }

    /// nil if there is no file. A value that cannot be used is replaced, as in the settings file.
    public init?(in folder: URL) {
        guard let text = try? String(contentsOf: Self.file(in: folder), encoding: .utf8) else { return nil }
        let conf = ConfFile(text: text)
        var issues: [String] = []
        look = Look(conf, issues: &issues)
        latitude = conf["latitude"].flatMap(Double.init).map { min(max($0, Preferences.latitudes.lowerBound), Preferences.latitudes.upperBound) }
            ?? HomeLatitude.estimate()
    }

    public func write(in folder: URL) throws {
        var conf = ConfFile(text: "# What the HorizonGlass screen saver shows. The app replaces this file when you click “Use as Screen Saver”.\n")
        look.write(into: &conf)
        conf.set("latitude", String(Int(latitude.rounded())))
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try conf.text.write(to: Self.file(in: folder), atomically: true, encoding: .utf8)
    }
}

extension Look {
    /// Whether two looks give the same moving picture. The hours of the Light and Dark stills play no part in it.
    public func movesLike(_ other: Look) -> Bool {
        var other = other
        (other.lightHour, other.darkHour) = (lightHour, darkHour)
        return self == other
    }
}
