import WallpaperConfig
import XCTest

final class LaunchTests: XCTestCase {
    func testNoOptionsChangeNothing() {
        let options = LaunchOptions([])
        XCTAssertNil(options.supportFolder)
        XCTAssertNil(options.outputFolder)
        XCTAssertNil(options.kind)
        XCTAssertNil(options.checksForUpdates)
        XCTAssertFalse(options.export)
        XCTAssertFalse(options.rendersOnly)
    }

    func testOptions() {
        let options = LaunchOptions(["--support-dir", "/tmp/a b", "--export-kind", "appearance", "--export-size", "6k", "--frames", "12",
                                     "--latitude", "-33", "--no-updates", "--export", "--export-name", "Test", "--test-fail-frame", "3", "--saver-dir", "/tmp/s", "--test-use-saver"])
        XCTAssertEqual(options.saverFolder?.path, "/tmp/s")
        XCTAssertTrue(options.testUseSaver && !options.testRemoveSaver)
        XCTAssertEqual(options.supportFolder?.path, "/tmp/a b")
        XCTAssertEqual(options.kind, .appearance)
        XCTAssertEqual(options.size, .sixK)
        XCTAssertEqual(options.frames, 12)
        XCTAssertEqual(options.latitude, -33)
        XCTAssertEqual(options.checksForUpdates, false)
        XCTAssertTrue(options.export)
        XCTAssertEqual(options.exportName, "Test")
        XCTAssertEqual(options.failFrame, 3)
        XCTAssertTrue(options.unknown.isEmpty)
    }

    /// Xcode and macOS add options like -NSDocumentRevisionsDebugMode YES. A typo in ours is reported.
    func testForeignAndMisspeltOptions() {
        let options = LaunchOptions(["-NSDocumentRevisionsDebugMode", "YES", "--exprot", "--export-kind", "lunar", "--export"])
        XCTAssertEqual(options.unknown, ["--exprot"])
        XCTAssertNil(options.kind)
        XCTAssertTrue(options.export)
    }

    func testVersions() {
        XCTAssertTrue(Version.isNewer("0.10.0", than: "0.9.1"))
        XCTAssertTrue(Version.isNewer("1.0.1", than: "1.0"))
        XCTAssertFalse(Version.isNewer("1.0", than: "1.0.0"))
        XCTAssertFalse(Version.isNewer("0.9.9", than: "1.0"))
        XCTAssertFalse(Version.isNewer("", than: "0.1.0"))
    }
}
