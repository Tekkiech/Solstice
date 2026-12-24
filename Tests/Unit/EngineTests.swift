import Metal
import XCTest
import simd
@testable import WallpaperConfig
@testable import WallpaperEngine

final class SolarCurveTests: XCTestCase {
    /// Published values: at the equinox the sun rises due east at 6, stands at 90 minus the latitude at
    /// noon, and sets due west at 18.
    func testEquinox() {
        for latitude in [0.0, 40, 52, -34, 66] {
            let curve = SolarCurve(latitude: latitude)
            XCTAssertEqual(curve.declination, 0, accuracy: 0.1)
            XCTAssertEqual(curve.sun(at: 12).altitude, 90 - abs(latitude), accuracy: 0.1)
            XCTAssertEqual(curve.sun(at: 6).altitude, 0, accuracy: 0.1)
            XCTAssertEqual(curve.sun(at: 6).azimuth, 90, accuracy: 0.1)
            XCTAssertEqual(curve.sun(at: 18).azimuth, 270, accuracy: 0.1)
            XCTAssertEqual(curve.sun(at: 0).altitude, abs(latitude) - 90, accuracy: 0.1)
        }
        XCTAssertEqual(SolarCurve(latitude: 40).sun(at: 12).azimuth, 180, accuracy: 0.1)
        let south = SolarCurve(latitude: -34).sun(at: 12).azimuth
        XCTAssertLessThan(min(south, 360 - south), 0.1, "the noon sun is in the north down there")
    }

    /// Greenwich at the June solstice: noon altitude 90 - 51.5 + 23.4, about 16.6 hours of daylight.
    func testSolstice() throws {
        let curve = SolarCurve(latitude: 51.5, dayOfYear: 172)
        XCTAssertEqual(curve.sun(at: 12).altitude, 61.9, accuracy: 0.2)
        let day = try XCTUnwrap(curve.daylight)
        XCTAssertEqual(day.upperBound - day.lowerBound, 16.4, accuracy: 0.3)
    }

    /// In late December macOS showed, at 10:40, the picture for 6:46 with the sun 7 degrees up, not the one for 10:30.
    func testTheRealSunDecides() throws {
        let curve = SolarCurve(latitude: 52)
        for hour in [0.5, 6.0, 9.25, 11.9, 12.1, 17.6, 23] { XCTAssertEqual(curve.hour(matching: curve.sun(at: hour)), hour, accuracy: 0.01) }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try XCTUnwrap(TimeZone(identifier: "Europe/London"))
        func hour(_ month: Int, _ day: Int, _ hour: Int, _ minute: Int = 0) throws -> Double {
            curve.hour(at: try XCTUnwrap(calendar.date(from: .init(year: 2026, month: month, day: day, hour: hour, minute: minute))), in: calendar)
        }
        XCTAssertEqual(curve.sun(at: try hour(12, 24, 10, 40)).altitude, 12.6, accuracy: 0.3)
        XCTAssertLessThan(try hour(12, 24, 10, 40), 8)
        XCTAssertEqual(try hour(3, 21, 9), 9, accuracy: 0.1, "on the day the curve is drawn for, it is the clock")
        XCTAssertGreaterThan(try hour(6, 21, 13), 11.9, "noon in summer time")
        XCTAssertGreaterThan(try hour(12, 24, 15), 16, "afternoon stays afternoon")
    }

    func testFramesCoverTheDay() {
        for latitude in [0.0, 45, 66, -34] {
            for count in 8...24 {
                for (light, dark) in [(10.5, 22.0), (12, 0), (9, 21.25), (0, 24)] {
                    let (frames, darkIndex) = SolarCurve(latitude: latitude).frames(count: count, light: light, dark: dark)
                    XCTAssertEqual(frames.count, count)
                    XCTAssertEqual(frames.map(\.index), Array(0..<count))
                    XCTAssertEqual(frames[0].hour, light.wrapped(24), "the light still is the first picture")
                    XCTAssertEqual(frames[darkIndex].hour, dark.wrapped(24), "the dark still is exact")
                    XCTAssertNotEqual(darkIndex, 0)
                    XCTAssertTrue(frames.allSatisfy { (0..<24).contains($0.hour) })
                }
            }
        }
    }

    /// Dawn and dusk change fastest, so they get most pictures. By day the sun still moves across the
    /// picture, so no gap is long. A night picture can stay for hours.
    func testPicturesAreClosestTogetherAtDawnAndDusk() {
        for (light, dark) in [(12.0, 0.0), (10.5, 22), (9, 21)] {
            let frames = SolarCurve(latitude: 45).frames(count: 16, light: light, dark: dark).frames
            XCTAssertGreaterThanOrEqual(frames.filter { abs($0.sun.altitude) < 12 }.count, 7)
            let hours = frames.map(\.hour).sorted()
            for (a, b) in zip(hours, hours.dropFirst()) {
                let day = (6.5...17.5).contains(a) && (6.5...17.5).contains(b)
                XCTAssertLessThan(b - a, day ? 3.2 : 8, "from \(a) to \(b)")
            }
        }
    }
}

final class MotionTests: XCTestCase {
    func testWakesAndSettlesWithoutAJolt() {
        let motion = Motion(began: 10, ended: 40)
        XCTAssertEqual(motion.life(at: 10), 0)
        XCTAssertEqual(motion.life(at: 30), 1)
        XCTAssertEqual(motion.life(at: 40), 1)
        XCTAssertEqual(motion.life(at: 40 + Motion.settling), 0)
        XCTAssertFalse(motion.isAtRest(at: 44))
        XCTAssertTrue(motion.isAtRest(at: 40 + Motion.settling))
        // Told to stop before it was fully awake: it goes back from where it was.
        let short = Motion(began: 10, ended: 13)
        XCTAssertEqual(short.life(at: 13), Motion(began: 10).life(at: 13))
        for motion in [motion, short] {
            var last = 0.0, flow = 0.0
            for now in stride(from: 10.0, through: 50, by: 1.0 / 60) {
                XCTAssertLessThan(abs(motion.life(at: now) - last), 0.007, "at \(now)")
                XCTAssertEqual((motion.flow(at: now) - flow) * 60, last, accuracy: 0.008, "water flows as fast as there is life in the picture")
                (last, flow) = (motion.life(at: now), motion.flow(at: now))
            }
        }
    }
}

final class PaletteTests: XCTestCase {
    func testColoursFitDisplayP3() {
        for family in Family.allCases {
            for hue in [-180.0, -60, 0, 90] {
                var look = Look()
                look.family = family
                look.hue = hue
                look.vividness = 1.5
                for altitude in stride(from: -60.0, through: 60, by: 3) {
                    for colour in Palette.at(altitude: altitude, evening: 0.3, look: look).colours {
                        let rgb = OklabP3.linear(colour)
                        XCTAssertGreaterThan(rgb.min(), -0.002, "\(family) \(altitude)")
                        XCTAssertLessThan(rgb.max(), 1.002, "\(family) \(altitude)")
                    }
                }
            }
        }
    }

    /// Colours are blended in a straight line. Two strong colours of opposite hue would meet in grey.
    func testNeighbouringKeysDoNotCrossGrey() {
        for family in Family.allCases {
            let keys = Palette.keys(family)
            XCTAssertEqual(keys.map(\.altitude), keys.map(\.altitude).sorted())
            for (a, b) in zip(keys, keys.dropFirst()) {
                for slot in [Palette.Slot.far, .mid, .near] {
                    let p = a.colours[slot.rawValue], q = b.colours[slot.rawValue]
                    let middle = (p.lab + q.lab) / 2
                    let strength = (middle.y * middle.y + middle.z * middle.z).squareRoot()
                    XCTAssertGreaterThan(strength, 0.5 * min(p.c, q.c), "\(family) \(slot) between \(a.altitude) and \(b.altitude)")
                }
            }
        }
    }

    func testOklab() {
        let white = OklabP3.linear(SIMD3(1, 0, 0))
        for channel in [white.x, white.y, white.z] { XCTAssertEqual(channel, 1, accuracy: 0.001) }
        // sRGB red is Oklab (0.62796, 0.22486, 0.12585) and Display P3 linear (0.8225, 0.0332, 0.0171).
        let red = OklabP3.linear(SIMD3(0.62796, 0.22486, 0.12585))
        XCTAssertEqual(red.x, 0.8225, accuracy: 0.002)
        XCTAssertEqual(red.y, 0.0332, accuracy: 0.002)
        XCTAssertEqual(red.z, 0.0171, accuracy: 0.002)
    }
}

final class RendererTests: XCTestCase {
    /// Compiled once: this also proves that the embedded shaders compile here.
    static let renderer = Result { try WallpaperRenderer() }

    private func pixels(_ family: Family, _ size: PixelSize, tile: Int = WallpaperRenderer.defaultTile, seed: Int = 7, hour: Double = 17.6) throws -> [UInt32] {
        var look = Look()
        look.family = family
        look.seed = seed
        let moment = Moment(look: look, curve: SolarCurve(latitude: 45), hour: hour)
        var out = [UInt32](repeating: 0, count: size.pixels)
        try out.withUnsafeMutableBytes {
            _ = try Self.renderer.get().render(moment, size: size, into: $0.baseAddress!, bytesPerRow: size.width * 4, tile: tile)
        }
        return out
    }

    func testTilesMeetWithoutASeam() throws {
        let size = PixelSize(1111, 625)
        for family in Family.allCases {
            let whole = try pixels(family, size, tile: 2048)
            for tile in [256, 500] { XCTAssertEqual(try pixels(family, size, tile: tile), whole, "\(family) in tiles of \(tile)") }
        }
    }

    func testPicturesHaveContentAndDependOnTheSeed() throws {
        let size = PixelSize(320, 180)
        for family in Family.allCases {
            let a = try pixels(family, size)
            XCTAssertEqual(a, try pixels(family, size), "\(family) is not repeatable")
            XCTAssertNotEqual(a, try pixels(family, size, seed: 8), "\(family) ignores the seed")
            XCTAssertNotEqual(a, try pixels(family, size, hour: 12), "\(family) ignores the hour")
            XCTAssertGreaterThan(Set(a).count, 2000, "\(family) is nearly blank")
            XCTAssertTrue(a.allSatisfy { $0 >> 30 == 3 }, "\(family) left pixels undrawn")
        }
    }

    /// Every slider at both ends, day and night. NaN would come out as black.
    func testExtremesDraw() throws {
        let renderer = try Self.renderer.get(), size = PixelSize(160, 90)
        for family in Family.allCases {
            for (relief, layers, softness, horizon) in [(0.0, 2, 0.0, 0.15), (1, 12, 1, 0.85), (1, 2, 0, 0.85), (0, 12, 1, 0.15)] {
                for hour in [0.0, 6, 12, 18] {
                    var look = Look()
                    look.family = family
                    look.relief = relief
                    look.layers = layers
                    look.softness = softness
                    look.horizon = horizon
                    look.grain = 1
                    var out = [UInt32](repeating: 0, count: size.pixels)
                    try out.withUnsafeMutableBytes {
                        _ = try renderer.render(Moment(look: look, curve: SolarCurve(latitude: 45), hour: hour), size: size, into: $0.baseAddress!, bytesPerRow: size.width * 4)
                    }
                    let black = out.filter { $0 & 0x3FFF_FFFF == 0 }.count
                    XCTAssertLessThan(black, size.pixels / 50, "\(family) \(look) at \(hour)")
                }
            }
        }
    }

    /// What the screen saver draws after `moving` seconds, as the values a still has.
    private func livePixels(_ live: LiveRenderer, _ look: Look, _ size: PixelSize, _ motion: Motion = Motion(began: 0), at now: Double = 0) throws -> [UInt32] {
        let description = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgr10a2Unorm, width: size.width, height: size.height, mipmapped: false)
        (description.usage, description.storageMode) = (.shaderWrite, .shared)
        let texture = try XCTUnwrap(live.device.makeTexture(descriptor: description)), drawn = expectation(description: "drawn")
        let moment = Moment(look: look, curve: SolarCurve(latitude: 45), hour: 17.6).moving(motion, at: now)
        try live.draw(moment, samples: 4, into: texture) { _ in drawn.fulfill() }
        wait(for: [drawn], timeout: 10)
        var out = [UInt32](repeating: 0, count: size.pixels)
        out.withUnsafeMutableBytes {
            texture.getBytes($0.baseAddress!, bytesPerRow: size.width * 4, from: MTLRegionMake2D(0, 0, size.width, size.height), mipmapLevel: 0)
        }
        return out
    }

    private func distance(_ a: UInt32, _ b: UInt32) -> Int {
        [0, 10, 20].map { abs(Int(a >> $0 & 1023) - Int(b >> $0 & 1023)) }.max()!
    }

    /// The screen saver starts from the picture on the desktop, so at rest it has to look the same. It takes
    /// fewer samples where nothing is sharp, which must not show.
    func testAtRestTheMovingPictureIsTheStill() throws {
        let size = PixelSize(640, 360), narrow = PixelSize(480, 360)
        for family in Family.allCases {
            var look = Look()
            look.family = family
            let live = try LiveRenderer(family), still = try pixels(family, size)
            let far = zip(still, try livePixels(live, look, size)).filter { distance($0, $1) > 12 }.count
            XCTAssertLessThan(far, 8, "\(family)")
            // A display of another shape shows the middle of the same picture.
            let middle = try livePixels(live, look, narrow)
            let off = (0..<narrow.pixels).filter { distance(middle[$0], still[$0 / 480 * 640 + 80 + $0 % 480]) > 12 }.count
            XCTAssertLessThan(off, 8, "\(family) on a narrower display")
        }
    }

    /// From one picture to the next everything moves a little and nothing jumps.
    func testItMovesWithoutJumps() throws {
        let size = PixelSize(300, 200)
        for family in Family.allCases {
            var look = Look()
            look.family = family
            let live = try LiveRenderer(family)
            let motion = Motion(began: 0)
            var last = try livePixels(live, look, size, motion, at: 100), changes: [Double] = []
            for i in 1...12 {
                let next = try livePixels(live, look, size, motion, at: 100 + Double(i) / 60)
                changes.append(zip(last, next).reduce(0.0) { $0 + Double(distance($1.0, $1.1)) } / Double(size.pixels))
                last = next
            }
            let middle = changes.sorted()[6]
            XCTAssertGreaterThan(middle, 0.01, "\(family) stands still")
            XCTAssertLessThan(try XCTUnwrap(changes.max()), middle * 2 + 0.2, "\(family) jumps")
        }
    }

    /// The app takes over from the screen saver in the middle of the movement and ends at the still wallpaper.
    func testItComesToRestAtTheStill() throws {
        let size = PixelSize(320, 180), motion = Motion(began: 50, ended: 90)
        for family in [Family.ridges, .depth, .crests] {  // water does not flow back, so Horizon Light ends with a fade
            var look = Look()
            look.family = family
            let live = try LiveRenderer(family), still = try livePixels(live, look, size)
            XCTAssertNotEqual(try livePixels(live, look, size, motion, at: 90), still, "\(family) is moving when it is told to stop")
            XCTAssertEqual(try livePixels(live, look, size, motion, at: 90 + Motion.settling), still, "\(family)")
        }
    }

    func testCancelStopsBetweenTiles() throws {
        var asked = 0
        var out = [UInt32](repeating: 0, count: 1024 * 1024)
        XCTAssertThrowsError(try out.withUnsafeMutableBytes {
            _ = try Self.renderer.get().render(Moment(look: Look(), curve: SolarCurve(latitude: 45), hour: 12), size: PixelSize(1024, 1024),
                                               into: $0.baseAddress!, bytesPerRow: 4096, tile: 256, isCancelled: { asked += 1; return asked > 3 })
        }) { XCTAssertEqual($0 as? RenderError, .cancelled) }
        XCTAssertEqual(asked, 4)
    }
}
