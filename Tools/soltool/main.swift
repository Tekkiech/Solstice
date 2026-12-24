import CoreGraphics
import Foundation
import ImageIO
import Metal
import SwiftUI
import WallpaperConfig
import WallpaperEngine
import WallpaperPacker
import os

// Development tool: draws, exports and inspects wallpapers with the app's own libraries.

func fail(_ message: String) -> Never {
    FileHandle.standardError.write(Data((message + "\n").utf8))
    exit(1)
}

/// `--name value` options after the command.
struct Options {
    private var values: [String: String] = [:]
    private(set) var plain: [String] = []

    init(_ arguments: [String]) {
        var rest = arguments[...]
        while let a = rest.popFirst() {
            if a.hasPrefix("--") { values[String(a.dropFirst(2))] = rest.popFirst() ?? "" } else { plain.append(a) }
        }
    }
    func with(_ name: String, _ value: String) -> Options {
        var copy = self
        copy.values[name] = value
        return copy
    }
    func string(_ name: String) -> String? { values[name] }
    func double(_ name: String) -> Double? { values[name].flatMap(Double.init) }
    func int(_ name: String) -> Int? { values[name].flatMap(Int.init) }

    func size(_ name: String, _ fallback: PixelSize) -> PixelSize {
        switch values[name] {
        case nil: return fallback
        case "5k": return .fiveK
        case "6k": return .sixK
        case let text?:
            let parts = text.split(separator: "x").compactMap { Int($0) }
            guard parts.count == 2 else { fail("--\(name) must be 5k, 6k or WIDTHxHEIGHT") }
            return PixelSize(parts[0], parts[1])
        }
    }

    /// The look these options describe, starting from `base`.
    func look(_ base: Look = Look()) -> Look {
        var look = base
        if let name = string("family") {
            guard let family = Family(rawValue: name) else { fail("no family \(name)") }
            look.family = family
        }
        if let v = int("seed") { look.seed = v }
        if let v = double("horizon") { look.horizon = v }
        if let v = double("relief") { look.relief = v }
        if let v = int("layers") { look.layers = v }
        if let v = double("softness") { look.softness = v }
        if let v = double("hue") { look.hue = v }
        if let v = double("vividness") { look.vividness = v }
        if let v = double("grain") { look.grain = v }
        return look
    }
    /// `--look <file.conf>` reads a settings file or a preset; the other options are applied on top.
    var look: Look { look(string("look").map(readLook) ?? Look()) }
    var curve: SolarCurve { SolarCurve(latitude: double("latitude") ?? 45) }
    /// `--clock <seconds>` shows the picture in full movement at that time.
    func moment(_ look: Look, hour: Double) -> Moment {
        let still = Moment(look: look, curve: curve, hour: double("hour") ?? hour)
        return double("clock").map { still.moving(Motion(began: $0 - 1000), at: $0) } ?? still
    }
}

func readLook(_ path: String) -> Look {
    guard let text = try? String(contentsOfFile: path, encoding: .utf8) else { fail("cannot read \(path)") }
    var issues: [String] = []
    let look = Look(ConfFile(text: text), issues: &issues)
    if !issues.isEmpty { fail("\(path): \(issues.joined(separator: "; "))") }
    return look
}

func writePNG(_ image: CGImage, to path: String) {
    let url = URL(fileURLWithPath: path)
    guard let destination = CGImageDestinationCreateWithURL(url as CFURL, "public.png" as CFString, 1, nil) else { fail("cannot write \(path)") }
    CGImageDestinationAddImage(destination, image, nil)
    guard CGImageDestinationFinalize(destination) else { fail("cannot write \(path)") }
}

/// The app icon: part of a sunset, in the shape macOS expects (824 of 1024 px, continuous corners).
func icon(_ renderer: WallpaperRenderer) throws -> CGImage {
    let canvas = 1024.0, body = CGRect(x: 100, y: 100, width: 824, height: 824)
    var look = Look()
    (look.seed, look.horizon, look.relief, look.layers, look.grain, look.vividness) = (4, 0.42, 0.9, 3, 0, 1.2)
    // Drawn larger than needed and cropped, so that the sun still shows at 32 px.
    let zoom = 1.2, side = body.width * zoom
    let picture = try renderer.image(Moment(look: look, curve: SolarCurve(latitude: 45), hour: 17.6), size: PixelSize(Int(side), Int(side))).image
    let context = CGContext(data: nil, width: Int(canvas), height: Int(canvas), bitsPerComponent: 8, bytesPerRow: 0,
                            space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    let shape = RoundedRectangle(cornerRadius: 185, style: .continuous).path(in: body).cgPath
    context.saveGState()
    context.setShadow(offset: CGSize(width: 0, height: -10), blur: 24, color: CGColor(gray: 0, alpha: 0.35))
    context.addPath(shape)
    context.fillPath()
    context.restoreGState()
    context.addPath(shape)
    context.clip()
    context.draw(picture, in: CGRect(x: body.maxX - side * 0.93, y: body.minY - side * 0.08, width: side, height: side))
    // A rim of light, brightest at the top, as on a pane of glass.
    context.addPath(shape)
    context.setLineWidth(10)
    context.replacePathWithStrokedPath()
    context.clip()
    let light = [CGColor(gray: 1, alpha: 0.55), CGColor(gray: 1, alpha: 0.08)] as CFArray
    context.drawLinearGradient(CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.extendedGray), colors: light, locations: [0, 1])!,
                               start: CGPoint(x: 0, y: body.maxY), end: CGPoint(x: 0, y: body.minY), options: [])
    return context.makeImage()!
}

func scaled(_ image: CGImage, to side: Int) -> CGImage {
    let context = CGContext(data: nil, width: side, height: side, bitsPerComponent: 8, bytesPerRow: 0,
                            space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    context.interpolationQuality = .high
    context.draw(image, in: CGRect(x: 0, y: 0, width: side, height: side))
    return context.makeImage()!
}

let options = Options(Array(CommandLine.arguments.dropFirst(2)))
do {
    switch CommandLine.arguments.dropFirst().first {
    case "render":
        guard let out = options.plain.first else { fail("soltool render <out.png> [--family f] [--hour h] [--size WxH] …") }
        let renderer = try WallpaperRenderer()
        let moment = options.moment(options.look, hour: 18)
        let (image, stats) = try renderer.image(moment, size: options.size("size", PixelSize(1600, 900)))
        writePNG(image, to: out)
        print(String(format: "%@ hour %.2f altitude %.1f: gpu %.1f ms, %d tiles, longest %.1f ms, setup %.0f ms", moment.look.family.rawValue,
                     moment.hour, moment.sun.altitude, stats.gpu * 1000, stats.tiles, stats.longestTile * 1000, renderer.setupSeconds * 1000))
    case "live":
        // Draws as a screen saver does, without a display, and says what that costs.
        let size = options.size("size", PixelSize(3024, 1964)), rate = options.double("rate") ?? 60, samples = options.int("samples") ?? 2
        let live = try LiveRenderer(options.look.family), count = Int((options.double("seconds") ?? 2) * rate)
        let description = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgr10a2Unorm, width: size.width, height: size.height, mipmapped: false)
        (description.usage, description.storageMode) = (.shaderWrite, .private)
        let texture = live.device.makeTexture(descriptor: description)!, times = OSAllocatedUnfairLock(initialState: [Double]())
        let start = ContinuousClock.now
        for i in 0..<count {
            let moment = Moment(look: options.look, curve: options.curve, hour: options.double("hour") ?? 10.5)
                .moving(Motion(began: 0), at: 100 + Double(i) / rate)
            try live.draw(moment, samples: samples, into: texture) { seconds in times.withLock { $0.append(seconds) } }
            Thread.sleep(until: .now + max(Double(i + 1) / rate - start.duration(to: .now).seconds, 0))
        }
        Thread.sleep(forTimeInterval: 0.2)
        let sorted = times.withLock { $0.dropFirst(count / 4).sorted() }
        print(String(format: "%@ %@ %d samples %.0f a second: gpu %.1f ms a picture, longest %.1f, busy %.0f%%", options.look.family.rawValue, size.description,
                     samples, rate, sorted[sorted.count / 2] * 1000, sorted.last! * 1000, sorted[sorted.count / 2] * rate * 100))
    case "sheet":
        // Families, or looks from files, down; one option varied across.
        guard let out = options.plain.first else { fail("soltool sheet <out.png> [look.conf …] [--families a,b] [--vary hour=6,12,18] …") }
        let renderer = try WallpaperRenderer()
        let families = options.string("families")?.split(separator: ",").compactMap { Family(rawValue: String($0)) } ?? Family.allCases
        let rows = options.plain.count > 1 ? options.plain.dropFirst().map(readLook) : families.map { var look = Look(); look.family = $0; return look }
        let parts = (options.string("vary") ?? "hour=1,5.4,6.2,9,12,17.7,18.5,22").split(separator: "=", maxSplits: 1).map(String.init)
        guard parts.count == 2 else { fail("--vary takes name=value,value,…") }
        let values = parts[1].split(separator: ",").map(String.init)
        let cell = options.size("size", PixelSize(480, 270)), gap = 6
        let context = CGContext(data: nil, width: values.count * (cell.width + gap) - gap, height: rows.count * (cell.height + gap) - gap,
                                bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.displayP3)!,
                                bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
        for (row, base) in rows.enumerated() {
            for (column, value) in values.enumerated() {
                let varied = options.with(parts[0], value)
                let moment = varied.moment(varied.look(base), hour: 18)
                let image = try renderer.image(moment, size: cell).image
                context.draw(image, in: CGRect(x: column * (cell.width + gap), y: (rows.count - 1 - row) * (cell.height + gap),
                                               width: cell.width, height: cell.height))
            }
        }
        writePNG(context.makeImage()!, to: out)
    case "export":
        guard let out = options.plain.first else {
            fail("soltool export <folder> [--name n] [--kind solar|appearance] [--size 5k|6k|WxH] [--frames n] [--quality q] …")
        }
        guard let kind = DynamicKind(rawValue: options.string("kind") ?? "solar") else { fail("--kind must be solar or appearance") }
        let job = ExportJob(look: options.look, kind: kind, size: options.size("size", .fiveK), frames: options.int("frames") ?? 16,
                            quality: options.double("quality") ?? 0.9, latitude: options.double("latitude") ?? 45, name: options.string("name") ?? "Test")
        let exporter = Exporter(renderer: try WallpaperRenderer(), appName: "soltool", failing: options.int("fail-frame"))
        let trace = options.string("trace") != nil
        let result = try exporter.export(job, to: URL(fileURLWithPath: out)) { drawn in
            if trace { print(String(format: "  drawn %2d  footprint %4.0f MB  peak %4.0f MB", drawn, Footprint.now, Footprint.peak)) }
        }
        print(String(format: "%@ %@ %d frames: %.1f s, gpu %.2f s, %d tiles, %.1f MB, peak %.0f MB", kind.rawValue, job.size.description,
                     result.frames, result.seconds, result.gpuSeconds, result.tiles, Double(result.bytes) / 1e6, Footprint.peak))
        print(result.wallpaper.path)
    case "inspect":
        guard let path = options.plain.first else { fail("soltool inspect <file.heic>") }
        guard let source = CGImageSourceCreateWithURL(URL(fileURLWithPath: path) as CFURL, nil), CGImageSourceGetCount(source) > 0 else {
            fail("not an image: \(path)")
        }
        let first = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any] ?? [:]
        func property(_ key: CFString) -> String { first[key].map { "\($0)" } ?? "?" }
        print("frames \(CGImageSourceGetCount(source))  size \(property(kCGImagePropertyPixelWidth))x\(property(kCGImagePropertyPixelHeight))"
            + "  depth \(property(kCGImagePropertyDepth))  profile \(property(kCGImagePropertyProfileName))")
        switch DesktopTag(source) {
        case .appearance(let light, let dark):
            print("tag apr  light \(light)  dark \(dark)")
        case .solar(let light, let dark, let entries):
            print("tag solar  light \(light)  dark \(dark)  entries \(entries.count)")
            for e in entries { print(String(format: "  %2d  altitude %6.2f  azimuth %6.2f", e.image, e.altitude, e.azimuth)) }
        case nil:
            fail("no dynamic wallpaper tag")
        }
    case "icon":
        guard let out = options.plain.first else { fail("soltool icon <AppIcon.appiconset>") }
        let master = try icon(try WallpaperRenderer())
        var entries: [String] = []
        for points in [16, 32, 128, 256, 512] {
            for scale in [1, 2] {
                let name = "icon-\(points)@\(scale)x.png"
                writePNG(scaled(master, to: points * scale), to: "\(out)/\(name)")
                entries.append("    { \"filename\" : \"\(name)\", \"idiom\" : \"mac\", \"scale\" : \"\(scale)x\", \"size\" : \"\(points)x\(points)\" }")
            }
        }
        let contents = "{\n  \"images\" : [\n\(entries.joined(separator: ",\n"))\n  ],\n  \"info\" : { \"author\" : \"xcode\", \"version\" : 1 }\n}\n"
        try contents.write(toFile: "\(out)/Contents.json", atomically: true, encoding: .utf8)
    default:
        fail("usage: soltool render|live|sheet|export|inspect|icon …")
    }
} catch {
    fail(error.localizedDescription)
}
