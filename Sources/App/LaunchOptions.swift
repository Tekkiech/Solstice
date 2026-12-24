import Foundation
import WallpaperConfig

/// Everything the command line can change, parsed here and nowhere else. For gates and snapshots; a
/// normal launch has no options. Saved preferences can be pinned, so a test never depends on them.
struct LaunchOptions: Sendable {
    // Where things live. A test run given all four touches nothing of the user's.
    var supportFolder: URL?
    var logFolder: URL?
    var outputFolder: URL?
    var defaultsSuite: String?
    /// Marks this run's lines in the log.
    var runID = String(UUID().uuidString.prefix(8))

    // Pinned preferences.
    var kind: DynamicKind?
    var size: ExportSize?
    var frames: Int?
    var quality: Double?
    var latitude: Double?
    var checksForUpdates: Bool?
    /// Time shown in the preview.
    var hour: Double?

    /// Where the screen saver is installed, instead of ~/Library/Screen Savers.
    var saverFolder: URL?

    // Things to do.
    var export = false
    var exportName: String?
    var quitAfterExport = false
    /// Draw every state of the interface to PNG files here, then quit. Starts nothing else.
    var snapshots: URL?
    /// Drag the custom controls with synthetic mouse events, log the values, then quit.
    var testDrags = false
    /// Play the takeover from the screen saver behind the wallpaper, save pictures of it here, then quit.
    var testHandover: URL?
    /// Open and close the studio, log what becomes of the Dock icon and the menus, then quit.
    var testStudio = false
    /// Click "Use as Screen Saver" or "Remove". Only with a folder of their own.
    var testUseSaver = false, testRemoveSaver = false

    // Faults and fakes.
    var failFrame: Int?
    var cancelAfter: Double?
    var sleepAfter: Double?
    var cycles: Int?
    var updateFeed: URL?
    var updateVersion: String?
    var installUpdate = false

    /// Options that were not understood, for the log.
    var unknown: [String] = []

    /// Nothing is watched, exported, checked or saved; the interface only shows prepared states.
    var rendersOnly: Bool { snapshots != nil || testDrags }

    init(_ arguments: [String] = Array(CommandLine.arguments.dropFirst())) {
        var rest = arguments[...]
        func folder(_ path: String?) -> URL? { path.map { URL(fileURLWithPath: ($0 as NSString).expandingTildeInPath, isDirectory: true) } }
        while let option = rest.popFirst() {
            func value() -> String? { rest.popFirst() }
            func number() -> Double? { value().flatMap(Double.init) }
            func whole() -> Int? { value().flatMap(Int.init) }
            switch option {
            case "--support-dir": supportFolder = folder(value())
            case "--log-dir": logFolder = folder(value())
            case "--output-dir": outputFolder = folder(value())
            case "--saver-dir": saverFolder = folder(value())
            case "--defaults-suite": defaultsSuite = value()
            case "--run-id": runID = value() ?? runID
            case "--export-kind": kind = value().flatMap(DynamicKind.init)
            case "--export-size": size = value().flatMap(ExportSize.init)
            case "--frames": frames = whole()
            case "--quality": quality = number()
            case "--latitude": latitude = number()
            case "--no-updates": checksForUpdates = false
            case "--hour": hour = number()
            case "--export": export = true
            case "--export-name": exportName = value()
            case "--quit-after-export": quitAfterExport = true
            case "--snapshots": snapshots = folder(value())
            case "--test-drags": testDrags = true
            case "--test-studio": testStudio = true
            case "--test-handover": testHandover = folder(value())
            case "--test-use-saver": testUseSaver = true
            case "--test-remove-saver": testRemoveSaver = true
            case "--test-fail-frame": failFrame = whole()
            case "--test-cancel-after": cancelAfter = number()
            case "--test-sleep-after": sleepAfter = number()
            case "--test-cycles": cycles = whole()
            case "--test-update-feed": updateFeed = value().flatMap(URL.init(string:))
            case "--test-update-version": updateVersion = value()
            case "--test-install-update": installUpdate = true
            default:
                // macOS and Xcode pass options of their own: -Name value.
                if option.hasPrefix("--") { unknown.append(option) } else if option.hasPrefix("-") { _ = value() }
            }
        }
    }
}
