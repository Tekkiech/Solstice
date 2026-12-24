import Foundation

/// How a picture comes to life and back to rest.
///
/// The screen saver and the app draw the same movement in two processes. Both follow the Mac's own clock
/// (`CACurrentMediaTime`) and these two times, so at any moment their pictures are the same, and one can take over
/// from the other unseen.
public struct Motion: Equatable, Sendable {
    /// When it began to move, and when it was told to come to rest.
    public var began: Double
    public var ended: Double?

    public static let waking = 6.0
    public static let settling = 5.0

    public init(began: Double, ended: Double? = nil) { (self.began, self.ended) = (began, ended) }

    /// 0 is the still wallpaper, 1 full movement.
    public func life(at now: Double) -> Double {
        let woken = Self.eased((min(now, ended ?? now) - began) / Self.waking)
        guard let ended, now > ended else { return woken }
        return woken * (1 - Self.eased((now - ended) / Self.settling))
    }

    /// How far things have flowed that move on and never return, water and clouds, in seconds at full speed. They gather
    /// speed and come to rest with everything else.
    public func flow(at now: Double) -> Double {
        let woken = Self.easedSum((min(now, ended ?? now) - began) / Self.waking) * Self.waking
        guard let ended, now > ended else { return woken }
        let t = min((now - ended) / Self.settling, 1)
        return woken + life(at: ended) * (t - Self.easedSum(t)) * Self.settling
    }

    public func isAtRest(at now: Double) -> Bool { ended.map { now >= $0 + Self.settling } ?? false }

    /// From 0 to 1, starting and stopping without a jolt.
    private static func eased(_ t: Double) -> Double {
        let t = min(max(t, 0), 1)
        return t * t * t * (t * (t * 6 - 15) + 10)
    }

    /// The area under `eased` up to t.
    private static func easedSum(_ t: Double) -> Double {
        let u = min(max(t, 0), 1)
        return u * u * u * u * (u * (u - 3) + 2.5) + max(t - 1, 0)
    }
}
