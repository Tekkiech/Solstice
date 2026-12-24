import Foundation
import ShaderSource
import WallpaperConfig
import simd

public struct PixelSize: Equatable, Hashable, Sendable, Codable, CustomStringConvertible {
    public var width: Int
    public var height: Int
    public init(_ width: Int, _ height: Int) { self.width = width; self.height = height }
    public var description: String { "\(width)x\(height)" }
    public var pixels: Int { width * height }

    public static let fiveK = PixelSize(5120, 2880)
    public static let sixK = PixelSize(6016, 3384)
}

/// A look at one time of day: everything a shader needs, for any size.
public struct Moment: Hashable, Sendable {
    public let look: Look
    public let hour: Double
    public let sun: SunPosition
    /// How much the picture moves: 0 is the still that an export saves, 1 full movement.
    public var life = 0.0
    /// The clock the movement follows, in seconds, and how long it has been moving.
    public var clock = 0.0
    public var moving = 0.0
    /// The sun crosses the picture from the side it rises on.
    private let mirrored: Bool

    public init(look: Look, curve: SolarCurve, hour: Double) {
        self.look = look
        self.hour = hour
        sun = curve.sun(at: hour)
        mirrored = curve.latitude < 0
    }

    /// 0 at sunrise, 1 at sunset, 0.5 at noon and midnight, with no jump anywhere.
    private var evening: Double { 0.5 + 0.5 * sin((hour - 12) * 15 * .pi / 180) }

    /// The same moment, `now` seconds on the clock into a movement.
    public func moving(_ motion: Motion, at now: Double) -> Moment {
        var moment = self
        (moment.life, moment.clock, moment.moving) = (motion.life(at: now), now, max(now - motion.began, 0))
        return moment
    }

    var palette: Palette { Palette.at(altitude: sun.altitude, evening: evening, look: look) }

    func scene(size: PixelSize, samples: Int) -> HGScene {
        let palette = palette
        let aspect = Double(size.width) / Double(size.height)
        let side = (mirrored ? -1.0 : 1.0) * (evening * 2 - 1)
        // Above the horizon the sun climbs towards the top of the picture; below it sinks quickly.
        let sunY = sun.altitude >= 0
            ? look.horizon + (1 - look.horizon) * min(sun.altitude / 52, 1.15)
            : look.horizon + sun.altitude / 36
        let night = min(max((-sun.altitude - 6) / 10, 0), 1)

        var scene = HGScene()
        scene.zenith = palette[.zenith]
        scene.upper = palette[.upper]
        scene.lower = palette[.lower]
        scene.glow = palette[.glow]
        scene.farBody = palette[.far]
        scene.midBody = palette[.mid]
        scene.nearBody = palette[.near]
        scene.accent = palette[.accent]
        scene.imageSize = SIMD2(Float(size.width), Float(size.height))
        scene.sun = SIMD2(Float(aspect * (0.5 + 0.34 * side)), Float(sunY))
        scene.horizon = Float(look.horizon)
        scene.relief = Float(look.relief)
        scene.softness = Float(look.softness)
        scene.grain = Float(look.grain)
        scene.glowStrength = Float(palette.glow)
        scene.night = Float(night * night * (3 - 2 * night))
        scene.layers = UInt32(look.layers)
        scene.seed = UInt32(look.seed)
        scene.samples = UInt32(samples)
        scene.drift = Float(moving)
        // Whole turns are left out here, in double precision: after hours a float would move in steps.
        scene.sway = SIMD2(Float((clock / 17).truncatingRemainder(dividingBy: 1) * 2 * .pi),
                           Float((clock / 29).truncatingRemainder(dividingBy: 1) * 2 * .pi))
        scene.life = Float(life)
        return scene
    }

    /// The sky just above the horizon, as Display P3 from 0 to 1. The time scrubber is painted with it.
    public var skyColour: SIMD3<Double> {
        let p = palette
        return OklabP3.encoded(p.colours[Palette.Slot.lower.rawValue] * 0.6 + p.colours[Palette.Slot.upper.rawValue] * 0.4)
    }
}
