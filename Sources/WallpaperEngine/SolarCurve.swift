import Foundation

/// Where the sun is, in degrees. Azimuth runs clockwise from north.
public struct SunPosition: Hashable, Sendable, Codable {
    public var altitude: Double
    public var azimuth: Double
    public init(altitude: Double, azimuth: Double) { self.altitude = altitude; self.azimuth = azimuth }
}

/// One picture of a wallpaper: when it is, and where the sun stands then.
public struct FramePlan: Equatable, Sendable, Codable {
    public var index: Int
    public var hour: Double
    public var sun: SunPosition
    public init(index: Int, hour: Double, sun: SunPosition) { self.index = index; self.hour = hour; self.sun = sun }
}

/// The sun's path over one day at one latitude, in solar time (at 12 it is highest).
public struct SolarCurve: Equatable, Sendable {
    public let latitude: Double
    /// The sun's angle north of the equator, degrees.
    public let declination: Double

    /// Beyond this the sun may not rise or set, and a day has no useful curve.
    public static let latitudes = -66.0...66.0

    /// `dayOfYear` 80 is the March equinox: day and night are equally long everywhere, so a wallpaper
    /// made for it has frames for every season.
    public init(latitude: Double, dayOfYear: Int = 80) {
        self.latitude = min(max(latitude, Self.latitudes.lowerBound), Self.latitudes.upperBound)
        // Spencer's series, the one NOAA's solar calculator uses. Good to a few hundredths of a degree.
        let g = 2 * Double.pi * Double(dayOfYear - 1) / 365
        declination = (0.006918 - 0.399912 * cos(g) + 0.070257 * sin(g) - 0.006758 * cos(2 * g) + 0.000907 * sin(2 * g)
            - 0.002697 * cos(3 * g) + 0.00148 * sin(3 * g)).degrees
    }

    public func sun(at hour: Double) -> SunPosition {
        let h = hourAngle(hour), phi = latitude.radians, delta = declination.radians
        let up = sin(phi) * sin(delta) + cos(phi) * cos(delta) * cos(h)
        let east = -cos(delta) * sin(h)
        let north = sin(delta) * cos(phi) - cos(delta) * cos(h) * sin(phi)
        var azimuth = atan2(east, north).degrees
        if azimuth < 0 { azimuth += 360 }
        return SunPosition(altitude: asin(min(max(up, -1), 1)).degrees, azimuth: azimuth)
    }

    /// The hour at which the sun stands this high here, on the same side of noon. Where it never gets that high
    /// or low, noon or midnight.
    ///
    /// macOS chooses a wallpaper's picture by the height of the real sun, not by the clock. In winter that
    /// makes a morning picture of late forenoon. Whatever wants to match the desktop has to do the same.
    public func hour(matching sun: SunPosition) -> Double {
        let phi = latitude.radians, delta = declination.radians
        let c = (sin(sun.altitude.radians) - sin(phi) * sin(delta)) / (cos(phi) * cos(delta))
        let away = acos(min(max(c, -1), 1)).degrees / 15
        return (sun.azimuth < 180 ? 12 - away : 12 + away).wrapped(24)
    }

    /// The hour a wallpaper drawn along this curve shows at a moment. Longitude is not known, so clocks are
    /// taken to follow the sun, apart from summer time.
    public func hour(at date: Date, in calendar: Calendar = .current) -> Double {
        let clock = date.timeIntervalSince(calendar.startOfDay(for: date)) - calendar.timeZone.daylightSavingTimeOffset(for: date)
        let today = SolarCurve(latitude: latitude, dayOfYear: calendar.ordinality(of: .day, in: .year, for: date) ?? 80)
        return hour(matching: today.sun(at: clock / 3600))
    }

    private func hourAngle(_ hour: Double) -> Double { ((hour - 12) * 15).radians }

    /// Sunrise and sunset, or nil if the sun does not cross the horizon that day.
    public var daylight: ClosedRange<Double>? {
        let c = -tan(latitude.radians) * tan(declination.radians)
        guard abs(c) < 1 else { return nil }
        let half = acos(c).degrees / 15
        return (12 - half)...(12 + half)
    }

    /// Spreads `count` pictures over the day, closest together where the light changes quickly (dawn and
    /// dusk) and farthest apart at night. The light still is always frame 0, because apps that know nothing of dynamic
    /// wallpapers show the first image, and the dark still is exactly one of the others.
    public func frames(count: Int, light: Double, dark: Double) -> (frames: [FramePlan], darkIndex: Int) {
        let steps = 24 * 60
        // Total change of light up to each minute of the day.
        var change = [0.0]
        change.reserveCapacity(steps + 1)
        for m in 0..<steps {
            let from = brightness(Double(m) / 60), to = brightness(Double(m + 1) / 60)
            // By day the sun moves across the picture even when the light stays the same.
            let steady = sun(at: Double(m) / 60).altitude > 0 ? 2.0 : 0.9
            change.append(change[m] + abs(to - from) + steady / Double(steps))
        }
        let total = change[steps]
        func position(_ hour: Double) -> Double {
            let m = hour.wrapped(24) * 60, i = min(Int(m), steps - 1)
            return change[i] + (change[i + 1] - change[i]) * (m - Double(i))
        }
        func hour(_ position: Double) -> Double {
            let p = position.wrapped(total)
            let i = max(change.partitioningIndex { $0 > p } - 1, 0)
            guard i < steps else { return 0 }
            return (Double(i) + (p - change[i]) / (change[i + 1] - change[i])) / 60
        }
        let start = position(light)
        var hours = (0..<max(count, 2)).map { hour(start + total * Double($0) / Double(max(count, 2))) }
        hours[0] = light.wrapped(24)
        // The frame nearest the dark still moves onto it. Frame 0 stays the light one.
        let target = (position(dark) - start).wrapped(total) / total * Double(hours.count)
        let darkIndex = min(max(Int(target.rounded()), 1), hours.count - 1)
        hours[darkIndex] = dark.wrapped(24)
        return (hours.enumerated().map { FramePlan(index: $0.offset, hour: $0.element, sun: sun(at: $0.element)) }, darkIndex)
    }

    /// How bright the sky looks, 0 deep night to 1 day. Most of the change is between 14 degrees below
    /// the horizon and 14 above.
    private func brightness(_ hour: Double) -> Double {
        0.5 + 0.5 * tanh((sun(at: hour).altitude + 1) / 8)
    }
}

extension Double {
    var radians: Double { self * .pi / 180 }
    var degrees: Double { self * 180 / .pi }

    /// The remainder, always from 0 up to `period`.
    func wrapped(_ period: Double) -> Double {
        let r = truncatingRemainder(dividingBy: period)
        return r < 0 ? r + period : r
    }
}

extension Array {
    /// First index whose element satisfies a condition that is false, then true, along the array.
    func partitioningIndex(_ belongsAfter: (Element) -> Bool) -> Int {
        var low = 0, high = count
        while low < high {
            let mid = (low + high) / 2
            if belongsAfter(self[mid]) { high = mid } else { low = mid + 1 }
        }
        return low
    }
}
