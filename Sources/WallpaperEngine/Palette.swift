import Foundation
import WallpaperConfig
import simd

/// A colour as lightness, strength and hue angle (OKLCH). The palettes are written in these.
struct LCh: Sendable {
    let l, c, h: Double
    init(_ l: Double, _ c: Double, _ h: Double) { self.l = l; self.c = c; self.h = h }
    var lab: SIMD3<Double> { SIMD3(l, c * cos(h.radians), c * sin(h.radians)) }
}

/// The eight colours a shader works with, as Oklab, for one position of the sun.
struct Palette: Sendable {
    enum Slot: Int, CaseIterable { case zenith, upper, lower, glow, far, mid, near, accent }

    var colours: [SIMD3<Double>]
    /// How much light the sun adds.
    var glow: Double

    subscript(slot: Slot) -> SIMD4<Float> { SIMD4(SIMD3<Float>(colours[slot.rawValue]), 0) }

    /// A family's colours while the sun is at `altitude`. Colours follow the order of `Slot`.
    struct Key: Sendable {
        let altitude: Double
        let glow: Double
        let colours: [LCh]
    }

    /// `evening` is 0 at sunrise, 1 at sunset and in between at noon and midnight.
    static func at(altitude: Double, evening: Double, look: Look) -> Palette {
        let keys = Self.keys(look.family)
        let i = keys.partitioningIndex { $0.altitude > altitude }
        let low = keys[max(i - 1, 0)], high = keys[min(i, keys.count - 1)]
        let span = high.altitude - low.altitude
        let t = span > 0 ? min(max((altitude - low.altitude) / span, 0), 1) : 0

        // Dawn is pinker and paler than dusk.
        let dawn = (1 - evening) * exp(-pow(altitude / 11, 2))
        var palette = Palette(colours: [], glow: low.glow + (high.glow - low.glow) * t)
        for slot in Slot.allCases {
            let a = low.colours[slot.rawValue].lab, b = high.colours[slot.rawValue].lab
            var colour = a + (b - a) * t
            if slot == .lower || slot == .glow || slot == .upper || slot == .accent {
                colour = turned(colour, by: -22 * dawn, strength: 1 - 0.18 * dawn)
            }
            palette.colours.append(fitted(turned(colour, by: look.hue, strength: look.vividness)))
        }
        return palette
    }

    private static func turned(_ lab: SIMD3<Double>, by degrees: Double, strength: Double) -> SIMD3<Double> {
        let c = cos(degrees.radians) * strength, s = sin(degrees.radians) * strength
        return SIMD3(lab.x, lab.y * c - lab.z * s, lab.y * s + lab.z * c)
    }

    /// Weakens a colour just enough for Display P3 to show it, keeping its hue and lightness.
    private static func fitted(_ lab: SIMD3<Double>) -> SIMD3<Double> {
        func fits(_ v: SIMD3<Double>) -> Bool {
            let rgb = OklabP3.linear(v)
            return rgb.min() >= -0.0005 && rgb.max() <= 1.0005
        }
        guard !fits(lab) else { return lab }
        var low = 0.0, high = 1.0
        for _ in 0..<18 {
            let mid = (low + high) / 2
            if fits(SIMD3(lab.x, lab.y * mid, lab.z * mid)) { low = mid } else { high = mid }
        }
        return SIMD3(lab.x, lab.y * low, lab.z * low)
    }
}

/// Oklab to linear Display P3, the same numbers as in Common.metal.
enum OklabP3 {
    static func linear(_ lab: SIMD3<Double>) -> SIMD3<Double> {
        var lms = SIMD3(lab.x + 0.3963377774 * lab.y + 0.2158037573 * lab.z,
                        lab.x - 0.1055613458 * lab.y - 0.0638541728 * lab.z,
                        lab.x - 0.0894841775 * lab.y - 1.2914855480 * lab.z)
        lms = lms * lms * lms
        return SIMD3(simd_dot(SIMD3(3.12776896, -2.25713577, 0.12936681), lms),
                     simd_dot(SIMD3(-1.09100902, 2.41333171, -0.32232270), lms),
                     simd_dot(SIMD3(-0.02601081, -0.50804132, 1.53405213), lms))
    }

    /// Display P3 as it is stored, 0 to 1 per channel.
    static func encoded(_ lab: SIMD3<Double>) -> SIMD3<Double> {
        let c = linear(lab)
        func curve(_ v: Double) -> Double {
            let v = min(max(v, 0), 1)
            return v <= 0.0031308 ? v * 12.92 : 1.055 * pow(v, 1 / 2.4) - 0.055
        }
        return SIMD3(curve(c.x), curve(c.y), curve(c.z))
    }
}

extension Palette {
    /// From deep night to high sun, in the order zenith, upper, lower, glow, far, mid, near, accent.
    /// Neighbouring keys stay within about 90 degrees of hue: colours are blended in a straight line,
    /// and a line between opposite hues runs through grey.
    static func keys(_ family: Family) -> [Key] {
        switch family {
        case .horizon:
            [Key(altitude: -18, glow: 0.10, colours: [
                LCh(0.13, 0.045, 272), LCh(0.19, 0.060, 268), LCh(0.31, 0.070, 252), LCh(0.55, 0.060, 240),
                LCh(0.23, 0.050, 262), LCh(0.165, 0.042, 264), LCh(0.105, 0.030, 266), LCh(0.92, 0.030, 250)]),
             Key(altitude: -7, glow: 0.42, colours: [
                LCh(0.22, 0.085, 272), LCh(0.37, 0.105, 282), LCh(0.60, 0.115, 25), LCh(0.70, 0.150, 42),
                LCh(0.37, 0.080, 300), LCh(0.26, 0.065, 285), LCh(0.145, 0.040, 278), LCh(0.88, 0.060, 50)]),
             Key(altitude: 0, glow: 0.85, colours: [
                LCh(0.37, 0.105, 268), LCh(0.60, 0.105, 312), LCh(0.82, 0.135, 58), LCh(0.86, 0.150, 62),
                LCh(0.57, 0.095, 345), LCh(0.38, 0.085, 312), LCh(0.195, 0.055, 290), LCh(0.93, 0.090, 72)]),
             Key(altitude: 9, glow: 0.62, colours: [
                LCh(0.52, 0.115, 254), LCh(0.71, 0.080, 244), LCh(0.89, 0.062, 82), LCh(0.95, 0.085, 86),
                LCh(0.70, 0.055, 262), LCh(0.49, 0.065, 258), LCh(0.27, 0.050, 252), LCh(0.96, 0.050, 88)]),
             Key(altitude: 32, glow: 0.34, colours: [
                LCh(0.56, 0.130, 250), LCh(0.74, 0.095, 238), LCh(0.92, 0.035, 220), LCh(0.98, 0.030, 95),
                LCh(0.74, 0.052, 236), LCh(0.53, 0.066, 234), LCh(0.31, 0.055, 232), LCh(0.98, 0.020, 95)])]
        case .ridges:
            [Key(altitude: -18, glow: 0.10, colours: [
                LCh(0.12, 0.050, 285), LCh(0.17, 0.070, 288), LCh(0.25, 0.090, 295), LCh(0.55, 0.120, 310),
                LCh(0.34, 0.135, 305), LCh(0.24, 0.115, 282), LCh(0.13, 0.065, 272), LCh(0.62, 0.150, 325)]),
             Key(altitude: -7, glow: 0.35, colours: [
                LCh(0.20, 0.090, 285), LCh(0.31, 0.125, 300), LCh(0.48, 0.160, 345), LCh(0.70, 0.170, 25),
                LCh(0.55, 0.190, 5), LCh(0.38, 0.165, 325), LCh(0.21, 0.105, 285), LCh(0.76, 0.160, 40)]),
             Key(altitude: 0, glow: 0.60, colours: [
                LCh(0.40, 0.125, 290), LCh(0.60, 0.150, 335), LCh(0.80, 0.140, 45), LCh(0.88, 0.140, 65),
                LCh(0.74, 0.175, 45), LCh(0.55, 0.205, 10), LCh(0.31, 0.150, 300), LCh(0.92, 0.120, 75)]),
             Key(altitude: 9, glow: 0.45, colours: [
                LCh(0.56, 0.130, 262), LCh(0.74, 0.100, 290), LCh(0.89, 0.080, 40), LCh(0.96, 0.080, 80),
                LCh(0.81, 0.140, 55), LCh(0.62, 0.200, 15), LCh(0.41, 0.175, 295), LCh(0.96, 0.080, 80)]),
             Key(altitude: 32, glow: 0.30, colours: [
                LCh(0.62, 0.130, 245), LCh(0.79, 0.090, 235), LCh(0.92, 0.050, 210), LCh(0.98, 0.040, 95),
                LCh(0.86, 0.115, 68), LCh(0.67, 0.185, 25), LCh(0.48, 0.180, 278), LCh(0.98, 0.050, 90)])]
        case .depth:
            [Key(altitude: -18, glow: 0.12, colours: [
                LCh(0.10, 0.035, 250), LCh(0.17, 0.055, 235), LCh(0.40, 0.085, 210), LCh(0.62, 0.100, 200),
                LCh(0.33, 0.085, 215), LCh(0.21, 0.065, 240), LCh(0.105, 0.040, 262), LCh(0.70, 0.090, 195)]),
             Key(altitude: -7, glow: 0.35, colours: [
                LCh(0.17, 0.065, 275), LCh(0.29, 0.095, 290), LCh(0.62, 0.130, 20), LCh(0.80, 0.130, 50),
                LCh(0.52, 0.130, 350), LCh(0.33, 0.105, 300), LCh(0.17, 0.065, 275), LCh(0.82, 0.110, 45)]),
             Key(altitude: 0, glow: 0.60, colours: [
                LCh(0.31, 0.080, 280), LCh(0.48, 0.110, 320), LCh(0.86, 0.120, 72), LCh(0.95, 0.090, 88),
                LCh(0.74, 0.140, 45), LCh(0.50, 0.130, 5), LCh(0.27, 0.090, 300), LCh(0.94, 0.100, 80)]),
             Key(altitude: 4, glow: 0.56, colours: [
                LCh(0.38, 0.085, 268), LCh(0.55, 0.100, 292), LCh(0.90, 0.100, 84), LCh(0.97, 0.070, 94),
                LCh(0.79, 0.120, 68), LCh(0.56, 0.120, 338), LCh(0.32, 0.095, 285), LCh(0.96, 0.085, 88)]),
             Key(altitude: 11, glow: 0.50, colours: [
                LCh(0.46, 0.095, 250), LCh(0.63, 0.095, 235), LCh(0.93, 0.075, 102), LCh(0.98, 0.045, 100),
                LCh(0.82, 0.095, 105), LCh(0.62, 0.105, 262), LCh(0.38, 0.095, 262), LCh(0.97, 0.060, 100)]),
             Key(altitude: 32, glow: 0.42, colours: [
                LCh(0.55, 0.095, 225), LCh(0.70, 0.095, 200), LCh(0.95, 0.050, 130), LCh(0.99, 0.020, 110),
                LCh(0.85, 0.095, 150), LCh(0.68, 0.110, 178), LCh(0.46, 0.095, 215), LCh(0.98, 0.040, 120)])]
        case .crests:
            [Key(altitude: -18, glow: 0.12, colours: [
                LCh(0.11, 0.045, 268), LCh(0.17, 0.075, 262), LCh(0.29, 0.105, 255), LCh(0.55, 0.110, 235),
                LCh(0.25, 0.100, 280), LCh(0.17, 0.080, 265), LCh(0.10, 0.050, 262), LCh(0.82, 0.070, 225)]),
             Key(altitude: -7, glow: 0.38, colours: [
                LCh(0.19, 0.090, 275), LCh(0.33, 0.125, 280), LCh(0.55, 0.130, 320), LCh(0.74, 0.140, 30),
                LCh(0.46, 0.140, 300), LCh(0.31, 0.125, 275), LCh(0.18, 0.085, 268), LCh(0.90, 0.060, 330)]),
             Key(altitude: 0, glow: 0.60, colours: [
                LCh(0.38, 0.120, 265), LCh(0.60, 0.120, 285), LCh(0.84, 0.100, 40), LCh(0.92, 0.110, 62),
                LCh(0.68, 0.130, 330), LCh(0.50, 0.140, 280), LCh(0.31, 0.120, 265), LCh(0.96, 0.040, 60)]),
             Key(altitude: 5, glow: 0.52, colours: [
                LCh(0.48, 0.130, 260), LCh(0.68, 0.110, 268), LCh(0.88, 0.075, 345), LCh(0.95, 0.080, 62),
                LCh(0.74, 0.115, 290), LCh(0.56, 0.140, 270), LCh(0.37, 0.130, 262), LCh(0.97, 0.030, 20)]),
             Key(altitude: 13, glow: 0.44, colours: [
                LCh(0.57, 0.135, 254), LCh(0.76, 0.100, 245), LCh(0.92, 0.050, 265), LCh(0.98, 0.045, 85),
                LCh(0.80, 0.100, 240), LCh(0.62, 0.140, 252), LCh(0.44, 0.140, 257), LCh(0.98, 0.020, 240)]),
             Key(altitude: 32, glow: 0.34, colours: [
                LCh(0.63, 0.145, 248), LCh(0.80, 0.100, 228), LCh(0.94, 0.045, 200), LCh(0.99, 0.020, 100),
                LCh(0.84, 0.095, 205), LCh(0.68, 0.145, 238), LCh(0.50, 0.160, 252), LCh(0.99, 0.015, 210)])]
        }
    }
}
