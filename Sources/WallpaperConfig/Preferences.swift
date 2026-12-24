import Foundation

/// How a wallpaper changes by itself.
public enum DynamicKind: String, CaseIterable, Codable, Sendable, Identifiable {
    case solar, appearance
    public var id: String { rawValue }
}

public enum ExportSize: String, CaseIterable, Codable, Sendable, Identifiable {
    case fiveK = "5k", sixK = "6k"
    public var id: String { rawValue }
}

/// What belongs to this Mac or this person, kept in UserDefaults. Loading a preset changes none of it.
public struct Preferences: Equatable, Sendable {
    public var kind = DynamicKind.solar
    public var size = ExportSize.fiveK
    public var frames = 16
    public var quality = 0.9
    /// Whole degrees. The sun positions written into a wallpaper reveal it, so it is no finer.
    public var latitude: Double
    public var outputFolder: URL
    public var checksForUpdates = true
    /// Whether the wallpaper comes to rest on the desktop when the screen saver ends.
    public var settlesOnDesktop = true

    public static let frameCounts = 8...24
    /// Not up to 1: the last 5% makes the file 60% larger, and with it the memory an export needs
    /// (docs/findings.md), for no visible difference.
    public static let qualities = 0.5...0.95
    public static let latitudes = -66.0...66.0

    private enum Key: String { case exportKind, exportSize, exportFrames, exportQuality, latitude, outputFolder, checksForUpdates, settlesOnDesktop }

    public init(_ defaults: UserDefaults, latitude home: Double = HomeLatitude.estimate(),
                pictures: URL = FileManager.default.urls(for: .picturesDirectory, in: .userDomainMask)[0]) {
        func value<T>(_ key: Key, _ type: T.Type = T.self) -> T? { defaults.object(forKey: key.rawValue) as? T }
        latitude = home
        outputFolder = pictures.appendingPathComponent("HorizonGlass", isDirectory: true)
        if let kind = DynamicKind(rawValue: value(.exportKind) ?? "") { self.kind = kind }
        if let size = ExportSize(rawValue: value(.exportSize) ?? "") { self.size = size }
        if let frames: Int = value(.exportFrames) { self.frames = min(max(frames, Self.frameCounts.lowerBound), Self.frameCounts.upperBound) }
        if let quality: Double = value(.exportQuality) { self.quality = min(max(quality, Self.qualities.lowerBound), Self.qualities.upperBound) }
        if let latitude: Double = value(.latitude) { self.latitude = min(max(latitude.rounded(), Self.latitudes.lowerBound), Self.latitudes.upperBound) }
        if let path: String = value(.outputFolder), path.hasPrefix("/") { outputFolder = URL(fileURLWithPath: path, isDirectory: true) }
        if let checks: Bool = value(.checksForUpdates) { checksForUpdates = checks }
        if let settles: Bool = value(.settlesOnDesktop) { settlesOnDesktop = settles }
    }

    /// Stores what differs from `old`, so a value the user never touched keeps following its default.
    public func save(to defaults: UserDefaults, changedFrom old: Preferences) {
        func store<T: Equatable>(_ key: Key, _ path: KeyPath<Preferences, T>, _ stored: Any) {
            if self[keyPath: path] != old[keyPath: path] { defaults.set(stored, forKey: key.rawValue) }
        }
        store(.exportKind, \.kind, kind.rawValue)
        store(.exportSize, \.size, size.rawValue)
        store(.exportFrames, \.frames, frames)
        store(.exportQuality, \.quality, quality)
        store(.latitude, \.latitude, latitude)
        store(.outputFolder, \.outputFolder, outputFolder.path)
        store(.checksForUpdates, \.checksForUpdates, checksForUpdates)
        store(.settlesOnDesktop, \.settlesOnDesktop, settlesOnDesktop)
    }
}

/// A first guess at the user's latitude without asking for their location: that of the city their time
/// zone is named after, from the table macOS ships with its time zones.
public enum HomeLatitude {
    public static let fallback = 40.0

    public static func estimate(zone: String = TimeZone.current.identifier,
                                table: URL = URL(fileURLWithPath: "/usr/share/zoneinfo/zone.tab")) -> Double {
        guard let text = try? String(contentsOf: table, encoding: .utf8) else { return fallback }
        for line in text.split(separator: "\n") where !line.hasPrefix("#") {
            let fields = line.split(separator: "\t")
            guard fields.count >= 3, fields[2] == zone, let degrees = latitude(fields[1]) else { continue }
            return min(max(degrees.rounded(), Preferences.latitudes.lowerBound), Preferences.latitudes.upperBound)
        }
        return fallback
    }

    /// Reads the first half of an ISO 6709 position: ±DDMM or ±DDMMSS, then the longitude's sign.
    static func latitude(_ position: Substring) -> Double? {
        guard let sign = position.first, sign == "+" || sign == "-" else { return nil }
        let digits = position.dropFirst().prefix { $0.isNumber }
        guard digits.count == 4 || digits.count == 6, let degrees = Double(digits.prefix(2)),
              let minutes = Double(digits.dropFirst(2).prefix(2)) else { return nil }
        return (sign == "-" ? -1 : 1) * (degrees + minutes / 60)
    }
}
