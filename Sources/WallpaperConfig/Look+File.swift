import Foundation

extension Look {
    /// The keys of the settings file.
    enum Key: String, CaseIterable {
        case family, seed, horizon, relief, layers, softness, hue, vividness, grain
        case lightHour = "light_hour", darkHour = "dark_hour"
    }

    /// Values within their limits and rounded to what the file stores, so a look read back from the
    /// file equals the one written.
    public func normalized() -> Look {
        func fit(_ value: Double, _ range: ClosedRange<Double>) -> Double {
            (min(max(value.isFinite ? value : range.lowerBound, range.lowerBound), range.upperBound) * 10_000).rounded() / 10_000
        }
        func fit(_ value: Int, _ range: ClosedRange<Int>) -> Int { min(max(value, range.lowerBound), range.upperBound) }
        var look = self
        look.seed = fit(seed, Limits.seed)
        look.horizon = fit(horizon, Limits.horizon)
        look.relief = fit(relief, Limits.relief)
        look.layers = fit(layers, Limits.layers)
        look.softness = fit(softness, Limits.softness)
        look.hue = fit(hue, Limits.hue)
        look.vividness = fit(vividness, Limits.vividness)
        look.grain = fit(grain, Limits.grain)
        look.lightHour = fit(lightHour, Limits.hour)
        look.darkHour = fit(darkHour, Limits.hour)
        return look
    }

    /// A key's value as the file stores it.
    func text(_ key: Key) -> String {
        func number(_ v: Double) -> String { v == v.rounded() ? String(Int(v)) : String(v) }
        return switch key {
        case .family: family.rawValue
        case .seed: String(seed)
        case .horizon: number(horizon)
        case .relief: number(relief)
        case .layers: String(layers)
        case .softness: number(softness)
        case .hue: number(hue)
        case .vividness: number(vividness)
        case .grain: number(grain)
        case .lightHour: number(lightHour)
        case .darkHour: number(darkHour)
        }
    }

    /// Reads a look. A missing key keeps its default. A value that cannot be used is replaced, and
    /// `issues` says which and by what.
    public init(_ conf: ConfFile, issues: inout [String]) {
        self.init()
        func read(_ key: Key, _ path: WritableKeyPath<Look, Double>, _ range: ClosedRange<Double>, _ look: inout Look) {
            guard let text = conf[key.rawValue] else { return }
            guard let value = Double(text), value.isFinite else {
                issues.append("\(key.rawValue)=\(text) is not a number, so \(look.text(key)) is used")
                return
            }
            look[keyPath: path] = value
            let kept = look.normalized()
            if !range.contains(value) {
                issues.append("\(key.rawValue)=\(text) is outside \(Self.plain(range.lowerBound)) to \(Self.plain(range.upperBound)), so \(kept.text(key)) is used")
            }
            look = kept
        }
        func read(_ key: Key, _ path: WritableKeyPath<Look, Int>, _ range: ClosedRange<Int>, _ look: inout Look) {
            guard let text = conf[key.rawValue] else { return }
            guard let value = Int(text) else {
                issues.append("\(key.rawValue)=\(text) is not a whole number, so \(look.text(key)) is used")
                return
            }
            look[keyPath: path] = value
            let kept = look.normalized()
            if !range.contains(value) {
                issues.append("\(key.rawValue)=\(text) is outside \(range.lowerBound) to \(range.upperBound), so \(kept.text(key)) is used")
            }
            look = kept
        }
        if let text = conf[Key.family.rawValue] {
            if let family = Family(rawValue: text.lowercased()) {
                self.family = family
            } else {
                issues.append("family=\(text) is not one of \(Family.allCases.map(\.rawValue).joined(separator: ", ")), so \(family.rawValue) is used")
            }
        }
        read(.seed, \.seed, Limits.seed, &self)
        read(.horizon, \.horizon, Limits.horizon, &self)
        read(.relief, \.relief, Limits.relief, &self)
        read(.layers, \.layers, Limits.layers, &self)
        read(.softness, \.softness, Limits.softness, &self)
        read(.hue, \.hue, Limits.hue, &self)
        read(.vividness, \.vividness, Limits.vividness, &self)
        read(.grain, \.grain, Limits.grain, &self)
        read(.lightHour, \.lightHour, Limits.hour, &self)
        read(.darkHour, \.darkHour, Limits.hour, &self)
    }

    private static func plain(_ v: Double) -> String { v == v.rounded() ? String(Int(v)) : String(v) }

    /// Writes the values that differ from `base` (all of them without one), touching no other line.
    func write(into conf: inout ConfFile, changedFrom base: Look? = nil) {
        for key in Key.allCases where text(key) != base?.text(key) { conf.set(key.rawValue, text(key)) }
    }

    /// A new settings file, with an explanation of every key.
    static let template = """
        # HorizonGlass: what the wallpaper looks like.
        # The app watches this file. Save it and the preview follows.
        # Presets, in the folder next to it, have the same format. Lines the app does not know are kept.

        # horizon, ridges, depth or crests
        family=horizon
        # Picks the shapes, 0 to 9999. The same number always gives the same picture.
        seed=7

        # Height of the horizon, 0.15 (low) to 0.85 (high)
        horizon=0.42
        # Height of the shapes, 0 (flat) to 1 (tall)
        relief=0.5
        # 2 to 12
        layers=5
        # Haze, rounding and blur, 0 (crisp) to 1 (soft)
        softness=0.5

        # Turns every colour around the colour wheel, -180 to 180 degrees
        hue=0
        # Colour strength, 0 (grey) to 1.5. 1 is as designed.
        vividness=1
        # Film grain, 0 to 1
        grain=0.15

        # Time of day of the Light and the Dark picture, 0 to 24. The sun is highest at 12.
        light_hour=10.5
        dark_hour=22

        """
}
