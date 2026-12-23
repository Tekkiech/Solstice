import CryptoKit
import ImageIO
import XCTest
@testable import WallpaperConfig
@testable import WallpaperEngine
@testable import WallpaperPacker

final class DesktopTagTests: XCTestCase {
    /// Through ImageIO's own metadata, without encoding a picture.
    private func roundTrip(_ tag: DesktopTag) throws -> DesktopTag? {
        let data = NSMutableData()
        let context = CGContext(data: nil, width: 8, height: 8, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                                bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
        let destination = CGImageDestinationCreateWithData(data, "public.jpeg" as CFString, 1, nil)!
        CGImageDestinationAddImageAndMetadata(destination, context.makeImage()!, try tag.metadata(), nil)
        XCTAssertTrue(CGImageDestinationFinalize(destination))
        return DesktopTag(CGImageSourceCreateWithData(data, nil)!)
    }

    func testRoundTrip() throws {
        let appearance = DesktopTag.appearance(light: 0, dark: 1)
        XCTAssertEqual(try roundTrip(appearance), appearance)
        let solar = DesktopTag.solar(light: 0, dark: 2, entries: [.init(altitude: -12.345678901234, azimuth: 359.999, image: 0), .init(altitude: 0, azimuth: 0, image: 1)])
        XCTAssertEqual(try roundTrip(solar), solar)
    }

    /// The names and keys macOS looks for (docs/dynamic-tags.md).
    func testFormat() throws {
        let metadata = try DesktopTag.solar(light: 0, dark: 1, entries: [.init(altitude: 1.5, azimuth: 2.5, image: 1)]).metadata()
        let tag = try XCTUnwrap(CGImageMetadataCopyTagWithPath(metadata, nil, "apple_desktop:solar" as CFString))
        XCTAssertEqual(CGImageMetadataTagCopyNamespace(tag) as String?, "http://ns.apple.com/namespace/1.0/")
        XCTAssertEqual(CGImageMetadataTagGetType(tag), .string)
        let data = try XCTUnwrap(Data(base64Encoded: CGImageMetadataTagCopyValue(tag) as! String))
        XCTAssertTrue(data.starts(with: Data("bplist00".utf8)))
        let list = try XCTUnwrap(PropertyListSerialization.propertyList(from: data, format: nil) as? NSDictionary)
        XCTAssertEqual(list, ["ap": ["l": 0, "d": 1], "si": [["a": 1.5, "z": 2.5, "i": 1]]] as NSDictionary)
    }
}

final class ExporterTests: XCTestCase {
    private func job(_ kind: DynamicKind = .solar, name: String = "Test") -> ExportJob {
        ExportJob(look: Look(), kind: kind, size: PixelSize(640, 360), frames: 8, quality: 0.8, latitude: 45, name: name)
    }

    /// GitHub's virtual Macs have listed a HEIC encoder that refuses every picture
    /// (actions/runner-images#9791). There, one small picture is tried first, without our own writer.
    /// Anywhere else a missing encoder is a failure, because the app cannot work without it.
    private static let isVirtualMacWithoutEncoder: Bool = {
        guard ProcessInfo.processInfo.environment["CI"] != nil else { return false }
        let size = PixelSize(640, 360), pixels = Data(count: size.pixels * WallpaperRenderer.bytesPerPixel) as CFData
        guard let image = WallpaperRenderer.wrap(CGDataProvider(data: pixels)!, size: size),
              let destination = CGImageDestinationCreateWithData(NSMutableData(), "public.heic" as CFString, 1, nil) else { return true }
        CGImageDestinationAddImage(destination, image, nil)
        return !CGImageDestinationFinalize(destination)
    }()

    private func exporter(failing: Int? = nil) throws -> Exporter {
        try XCTSkipIf(Self.isVirtualMacWithoutEncoder, "this virtual Mac cannot encode 10-bit HEIC")
        return Exporter(renderer: try RendererTests.renderer.get(), appName: "Tests 1.0", failing: failing)
    }

    private func contents(_ folder: URL) -> [String] { ((try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []).sorted() }

    func testSolarPack() throws {
        let folder = temporaryFolder(self), drawn = Counter()
        let result = try exporter().export(job(), to: folder) { drawn.set($0) }
        XCTAssertEqual(drawn.value, 8)
        XCTAssertEqual(contents(folder), ["Test"])
        XCTAssertEqual(contents(result.folder), ["Test.heic", "manifest.json"])
        let manifest = try Manifest(contentsOf: result.folder.appendingPathComponent("manifest.json"))
        let data = try Data(contentsOf: result.wallpaper)
        XCTAssertEqual(manifest.sha256, SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined())
        XCTAssertEqual(manifest.bytes, data.count)
        XCTAssertEqual(manifest.look, Look())
        XCTAssertEqual(manifest.tag, "apple_desktop:solar")
        XCTAssertEqual(manifest.frames.count, 8)
        let source = CGImageSourceCreateWithURL(result.wallpaper as CFURL, nil)!
        guard case .solar(0, let dark, let entries) = DesktopTag(source) else { return XCTFail("wrong tag") }
        XCTAssertEqual(dark, manifest.darkFrame)
        XCTAssertEqual(entries.map(\.altitude), manifest.frames.map(\.altitude))
        let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as! [CFString: Any]
        XCTAssertEqual(properties[kCGImagePropertyDepth] as? Int, 10)
        XCTAssertEqual(properties[kCGImagePropertyProfileName] as? String, "Display P3")
    }

    /// The picture in the file is the one that was drawn: compressed, but the same scene the right way up.
    func testPicturesSurviveEncoding() throws {
        let result = try exporter().export(job(.appearance), to: temporaryFolder(self))
        let source = CGImageSourceCreateWithURL(result.wallpaper as CFURL, nil)!
        for (index, hour) in [Look().lightHour, Look().darkHour].enumerated() {
            let drawn = try RendererTests.renderer.get().image(Moment(look: Look(), curve: SolarCurve(latitude: 45), hour: hour), size: PixelSize(640, 360)).image
            let difference = meanDifference(CGImageSourceCreateImageAtIndex(source, index, nil)!, drawn)
            XCTAssertLessThan(difference, 4, "picture \(index) differs by \(difference) of 255 on average")
        }
    }

    private func meanDifference(_ a: CGImage, _ b: CGImage) -> Double {
        func bytes(_ image: CGImage) -> [UInt8] {
            var out = [UInt8](repeating: 0, count: 160 * 90 * 4)
            let context = CGContext(data: &out, width: 160, height: 90, bitsPerComponent: 8, bytesPerRow: 640, space: CGColorSpace(name: CGColorSpace.displayP3)!,
                                    bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
            context.draw(image, in: CGRect(x: 0, y: 0, width: 160, height: 90))
            return out
        }
        return zip(bytes(a), bytes(b)).reduce(0.0) { $0 + abs(Double($1.0) - Double($1.1)) } / Double(160 * 90 * 3)
    }

    func testNamesAreNeverReused() throws {
        let folder = temporaryFolder(self), exporter = try exporter()
        for expected in ["Test", "Test 2", "Test 3"] {
            let result = try exporter.export(job(.appearance), to: folder)
            XCTAssertEqual(result.wallpaper.path, folder.appendingPathComponent("\(expected)/\(expected).heic").path)
            XCTAssertEqual(try Manifest(contentsOf: result.folder.appendingPathComponent("manifest.json")).file, "\(expected).heic")
        }
    }

    func testFailedPictureLeavesNothing() throws {
        let folder = temporaryFolder(self), exporter = try exporter(failing: 3)
        XCTAssertThrowsError(try exporter.export(job(), to: folder)) { XCTAssertEqual($0 as? PackError, .frame(3, "test failure.")) }
        XCTAssertEqual(contents(folder), [])
    }

    func testCancelLeavesNothing() throws {
        let folder = temporaryFolder(self), control = ExportControl(), exporter = try exporter()
        XCTAssertThrowsError(try exporter.export(job(), to: folder, control: control) { if $0 == 2 { control.cancel() } }) {
            XCTAssertEqual($0 as? PackError, .cancelled)
        }
        XCTAssertEqual(contents(folder), [])
    }

    func testPauseWaitsAndResumes() throws {
        let folder = temporaryFolder(self), control = ExportControl(), exporter = try exporter(), job = job(.appearance)
        control.pause()
        let done = expectation(description: "exported")
        DispatchQueue.global().async {
            if (try? exporter.export(job, to: folder, control: control)) != nil { done.fulfill() }
        }
        Thread.sleep(forTimeInterval: 0.3)
        XCTAssertFalse(contents(folder).contains("Test"), "it did not wait")
        control.resume()
        wait(for: [done], timeout: 20)
        XCTAssertEqual(contents(folder), ["Test"])
    }

    func testUnwritableFolder() throws {
        let folder = temporaryFolder(self), exporter = try exporter()
        try FileManager.default.setAttributes([.posixPermissions: 0o500], ofItemAtPath: folder.path)
        defer { try? FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: folder.path) }
        XCTAssertThrowsError(try exporter.export(job(), to: folder)) {
            guard case .cannotWrite(_, let reason)? = $0 as? PackError else { return XCTFail("\($0)") }
            XCTAssertEqual(reason, "you do not have permission to change it.")
        }
    }

    func testSweepRemovesOnlyWhatTheDeadLeft() throws {
        let folder = temporaryFolder(self), manager = FileManager.default
        func make(_ pid: Int32) throws -> URL {
            let url = folder.appendingPathComponent("\(PartialFolder.prefix)\(pid)-\(UUID().uuidString)")
            try manager.createDirectory(at: url, withIntermediateDirectories: true)
            try Data("x".utf8).write(to: url.appendingPathComponent("a.heic"))
            return url
        }
        let mine = try make(getpid()), dead = try make(99_999_999), other = try make(1)  // launchd is alive, but no exporter
        try manager.createDirectory(at: folder.appendingPathComponent("Dusk"), withIntermediateDirectories: true)
        XCTAssertEqual(PartialFolder.sweep(folder), 2)
        XCTAssertTrue(manager.fileExists(atPath: mine.path))
        XCTAssertFalse(manager.fileExists(atPath: dead.path) || manager.fileExists(atPath: other.path))
        XCTAssertTrue(manager.fileExists(atPath: folder.appendingPathComponent("Dusk").path))
    }

    func testMappedFrameHoldsItsContents() throws {
        let frame = try MappedFrame(length: 1 << 20)
        memset(frame.pointer, 0x5A, frame.length)
        XCTAssertEqual(frame.pointer.load(fromByteOffset: frame.length - 1, as: UInt8.self), 0x5A)
        XCTAssertThrowsError(try MappedFrame(length: 1 << 45)) {  // 35 TB
            guard case .diskFull? = $0 as? PackError else { return XCTFail("\($0)") }
        }
    }
}

final class Counter: @unchecked Sendable {
    private let lock = NSLock()
    private var last = 0
    var value: Int { lock.withLock { last } }
    func set(_ v: Int) { lock.withLock { last = v } }
}
