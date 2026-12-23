import Foundation

/// The four kinds of picture. Original abstract designs; each takes a mood from an era of macOS.
public enum Family: String, CaseIterable, Codable, Sendable, Identifiable {
    case horizon, ridges, depth, crests

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .horizon: "Horizon Light"
        case .ridges: "Ribbons & Ridges"
        case .depth: "Depth Gradient"
        case .crests: "Glass Crests"
        }
    }
}

/// Everything that decides what a wallpaper looks like. The settings file and presets hold exactly
/// this. How it is exported (size, frames, folder) belongs to the Mac and lives in `Preferences`.
public struct Look: Equatable, Sendable, Codable {
    public var family = Family.horizon
    /// Picks the shapes. The same number always gives the same picture.
    public var seed = 7
    /// Height of the horizon line, 0 at the bottom of the picture and 1 at the top.
    public var horizon = 0.42
    /// How tall the shapes are.
    public var relief = 0.5
    public var layers = 5
    /// Haze, rounding and blur.
    public var softness = 0.5
    /// Degrees every colour is turned around the colour wheel.
    public var hue = 0.0
    /// Colour strength: 0 is grey, 1 as designed.
    public var vividness = 1.0
    public var grain = 0.15
    /// Solar time of the still used in Light mode, and of the one used in Dark mode.
    public var lightHour = 10.5
    public var darkHour = 22.0

    public init() {}

    public enum Limits {
        public static let seed = 0...9999
        public static let horizon = 0.15...0.85
        public static let relief = 0.0...1.0
        public static let layers = 2...12
        public static let softness = 0.0...1.0
        public static let hue = -180.0...180.0
        public static let vividness = 0.0...1.5
        public static let grain = 0.0...1.0
        public static let hour = 0.0...24.0
    }
}
