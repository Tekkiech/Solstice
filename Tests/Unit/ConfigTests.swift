import XCTest
@testable import WallpaperConfig

/// A folder that is removed when the test ends.
func temporaryFolder(_ test: XCTestCase) -> URL {
    let url = FileManager.default.temporaryDirectory.appendingPathComponent("hg-test-\(UUID().uuidString)", isDirectory: true)
    try! FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    test.addTeardownBlock { try? FileManager.default.removeItem(at: url) }
    return url
}

final class ConfFileTests: XCTestCase {
    func testUntouchedTextIsKeptExactly() {
        for text in ["", "\n", "a=1", "a=1\n", "# x\r\na = 1 # y\r\n\r\n", "  a  =  two words  # c=3\nnonsense\n[section]\n=5\n", "ключ=значение\n"] {
            XCTAssertEqual(ConfFile(text: text).text, text)
        }
    }

    func testOnlyTheValueChanges() {
        var conf = ConfFile(text: "# note\n  relief =  0.5   # tall\nother=1\r\n\nrelief2=9")
        XCTAssertEqual(conf["relief"], "0.5")
        XCTAssertEqual(conf["other"], "1")
        conf.set("relief", "0.75")
        conf.set("other", "2")
        XCTAssertEqual(conf.text, "# note\n  relief =  0.75   # tall\nother=2\r\n\nrelief2=9")
        conf.set("new", "x")
        XCTAssertEqual(conf["new"], "x")
        XCTAssertTrue(conf.text.hasSuffix("relief2=9\nnew=x\n"))
    }

    func testLastValueWins() {
        var conf = ConfFile(text: "a=1\na=2\n")
        XCTAssertEqual(conf["a"], "2")
        conf.set("a", "3")
        XCTAssertEqual(conf.text, "a=1\na=3\n")
        XCTAssertNil(conf["b"])
    }

    func testEmptyValue() {
        var conf = ConfFile(text: "a=\nb= # none\n")
        XCTAssertEqual(conf["a"], "")
        XCTAssertEqual(conf["b"], "")
        conf.set("a", "1")
        XCTAssertEqual(conf["a"], "1")
        XCTAssertTrue(conf.text.hasPrefix("a=1\n"))
    }
}

final class LookFileTests: XCTestCase {
    func testTemplateIsTheDefaultLook() {
        var issues: [String] = []
        XCTAssertEqual(Look(ConfFile(text: Look.template), issues: &issues), Look())
        XCTAssertEqual(issues, [])
        for key in Look.Key.allCases { XCTAssertNotNil(ConfFile(text: Look.template)[key.rawValue], key.rawValue) }
    }

    func testRoundTrip() {
        var look = Look()
        look.family = .crests
        look.seed = 4242
        look.horizon = 0.123456789
        look.relief = 1.0 / 3
        look.layers = 11
        look.hue = -179.99999
        look.vividness = 1.23456
        look.darkHour = 23.75
        look = look.normalized()
        var conf = ConfFile(text: Look.template), issues: [String] = []
        look.write(into: &conf)
        XCTAssertEqual(Look(conf, issues: &issues), look)
        XCTAssertEqual(issues, [])
        XCTAssertEqual(look.horizon, 0.15, "clamped to its limit")
    }

    func testBadValuesAreReplacedAndNamed() {
        var issues: [String] = []
        let look = Look(ConfFile(text: "family=mountains\nhorizon=9\nlayers=many\nrelief=nan\nseed=7.5\ngrain=0.3\n"), issues: &issues)
        XCTAssertEqual(look.family, .horizon)
        XCTAssertEqual(look.horizon, 0.85)
        XCTAssertEqual(look.layers, 5)
        XCTAssertEqual(look.relief, 0.5)
        XCTAssertEqual(look.seed, 7)
        XCTAssertEqual(look.grain, 0.3)
        XCTAssertEqual(issues.count, 5, "\(issues)")
        XCTAssertEqual(issues[1], "seed=7.5 is not a whole number, so 7 is used")
        XCTAssertEqual(issues[2], "horizon=9 is outside 0.15 to 0.85, so 0.85 is used")
    }
}

final class LookStoreTests: XCTestCase {
    /// Collects updates and waits for them.
    private final class Inbox: @unchecked Sendable {
        private let condition = NSCondition()
        private var updates: [LookStore.Update] = []
        func add(_ update: LookStore.Update) { condition.withLock { updates.append(update); condition.broadcast() } }
        func wait(seconds: Double = 2, _ matches: (LookStore.Update) -> Bool) -> LookStore.Update? {
            let deadline = Date.now.addingTimeInterval(seconds)
            return condition.withLock {
                while true {
                    if let found = updates.last(where: matches) { return found }
                    if !condition.wait(until: deadline) { return updates.last(where: matches) }
                }
            }
        }
        var count: Int { condition.withLock { updates.count } }
    }

    private func store() -> (LookStore, Inbox) {
        let store = LookStore(folder: temporaryFolder(self)), inbox = Inbox()
        XCTAssertEqual(store.load(), .init(look: Look(), issues: []))
        store.watch { inbox.add($0) }
        store.flush()  // the watch is registered once this returns
        return (store, inbox)
    }

    func testAtomicSaveIsSeen() throws {
        let (store, inbox) = store()
        for seed in [11, 12, 13] {  // each replaces the file, so the watcher has to follow it
            try "family=depth\nseed=\(seed)\n".write(to: store.url, atomically: true, encoding: .utf8)
            XCTAssertNotNil(inbox.wait { $0.look.seed == seed && $0.look.family == .depth })
        }
    }

    /// TextEdit and other document apps write a new file elsewhere on the volume and swap it in.
    func testEditorSaveIsSeen() throws {
        let (store, inbox) = store()
        for seed in [31, 32, 33] {
            let elsewhere = try FileManager.default.url(for: .itemReplacementDirectory, in: .userDomainMask, appropriateFor: store.url, create: true)
            addTeardownBlock { try? FileManager.default.removeItem(at: elsewhere) }
            let new = elsewhere.appendingPathComponent(store.url.lastPathComponent)
            try "family=ridges\nseed=\(seed)\n".write(to: new, atomically: false, encoding: .utf8)
            _ = try FileManager.default.replaceItemAt(store.url, withItemAt: new)
            XCTAssertNotNil(inbox.wait { $0.look.seed == seed && $0.look.family == .ridges })
        }
    }

    func testInPlaceWriteIsSeen() throws {
        let (store, inbox) = store()
        for seed in [21, 22] {
            let handle = try FileHandle(forWritingTo: store.url)
            try handle.truncate(atOffset: 0)
            try handle.write(contentsOf: Data("seed=\(seed)\n".utf8))
            try handle.close()
            XCTAssertNotNil(inbox.wait { $0.look.seed == seed })
        }
    }

    func testOwnWritesAreNotReportedAndKeepComments() throws {
        let (store, inbox) = store()
        try (Look.template + "\n# mine\nfuture_key = 3 # keep\n").write(to: store.url, atomically: true, encoding: .utf8)
        XCTAssertNil(inbox.wait(seconds: 0.4) { _ in false })
        let before = inbox.count
        var look = Look()
        look.relief = 0.8
        store.save(look)
        store.flush()
        let text = try String(contentsOf: store.url, encoding: .utf8)
        XCTAssertTrue(text.contains("relief=0.8\n"))
        XCTAssertTrue(text.hasSuffix("\n# mine\nfuture_key = 3 # keep\n"))
        XCTAssertNil(inbox.wait(seconds: 0.4) { _ in false })
        XCTAssertEqual(inbox.count, before)
    }

    /// The user edits one value in a text editor while the app is about to write another.
    func testBothSidesOfARaceSurvive() throws {
        let (store, inbox) = store()
        var look = Look()
        look.relief = 0.9
        store.save(look)
        try Look.template.replacingOccurrences(of: "seed=7", with: "seed=99").write(to: store.url, atomically: true, encoding: .utf8)
        let merged = inbox.wait { $0.look.seed == 99 && $0.look.relief == 0.9 }
        XCTAssertNotNil(merged)
        store.flush()
        var issues: [String] = []
        let onDisk = Look(ConfFile(text: try String(contentsOf: store.url, encoding: .utf8)), issues: &issues)
        XCTAssertEqual(onDisk.seed, 99)
        XCTAssertEqual(onDisk.relief, 0.9)
    }

    func testDeletedFileComesBackWithTheCurrentLook() throws {
        let (store, _) = store()
        var look = Look()
        look.family = .ridges
        look.seed = 55
        store.save(look)
        store.flush()
        try FileManager.default.removeItem(at: store.url)
        look.seed = 56
        store.save(look)
        store.flush()
        XCTAssertEqual(store.load(), .init(look: look, issues: []))
    }

    func testUnwritableFolderIsReported() throws {
        let folder = temporaryFolder(self).appendingPathComponent("file")
        try Data().write(to: folder)
        let update = LookStore(folder: folder.appendingPathComponent("below")).load()
        XCTAssertEqual(update.issues.count, 1)
        XCTAssertTrue(update.issues[0].hasPrefix("Settings cannot be saved in"), update.issues[0])
    }
}

final class PresetStoreTests: XCTestCase {
    private func stores() -> (LookStore, PresetStore) {
        let settings = LookStore(folder: temporaryFolder(self))
        _ = settings.load()
        return (settings, PresetStore(settings: settings))
    }

    func testSaveIncludesAnUnwrittenChangeAndLoadIsNotUndone() throws {
        let (settings, presets) = stores()
        var look = Look()
        look.seed = 100
        settings.save(look)
        XCTAssertEqual(try presets.save(as: " Dusk/one "), "Dusk-one")
        XCTAssertEqual(presets.list().map(\.name), ["Dusk-one"])
        XCTAssertEqual(presets.list()[0].look.seed, 100)
        look.seed = 101
        settings.save(look)
        try presets.load("Dusk-one")
        Thread.sleep(forTimeInterval: 0.3)  // longer than the write-behind
        XCTAssertEqual(settings.load().look.seed, 100)
    }

    func testRename() throws {
        let (_, presets) = stores()
        try presets.save(as: "One")
        try presets.save(as: "Two")
        XCTAssertThrowsError(try presets.rename("One", to: "two")) { XCTAssertEqual($0 as? PresetError, .nameTaken("two")) }
        XCTAssertEqual(try presets.rename("One", to: "ONE"), "ONE")
        XCTAssertEqual(presets.list().map(\.name), ["ONE", "Two"])
        XCTAssertEqual(try presets.rename("ONE", to: "Three"), "Three")
        XCTAssertEqual(try presets.duplicate("Three"), "Three copy")
        XCTAssertEqual(try presets.duplicate("Three"), "Three copy 2")
        XCTAssertEqual(presets.list().map(\.name), ["Three", "Three copy", "Three copy 2", "Two"])
    }

    func testBundledPresetsAreOfferedOnce() throws {
        let (_, presets) = stores()
        let source = temporaryFolder(self)
        for name in ["A", "B"] { try "seed=1\n".write(to: source.appendingPathComponent(name + ".conf"), atomically: true, encoding: .utf8) }
        XCTAssertEqual(presets.offer(from: source), ["A", "B"])
        try FileManager.default.removeItem(at: presets.folder.appendingPathComponent("A.conf"))
        try "seed=2\n".write(to: presets.folder.appendingPathComponent("B.conf"), atomically: true, encoding: .utf8)
        try "seed=3\n".write(to: source.appendingPathComponent("C.conf"), atomically: true, encoding: .utf8)
        XCTAssertEqual(presets.offer(from: source), ["C"], "a deleted preset stays deleted, a new one arrives")
        XCTAssertEqual(presets.missing(from: source), ["A"])
        XCTAssertEqual(presets.restore(from: source), ["A"])
        XCTAssertEqual(presets.list().map(\.look.seed), [1, 2, 3], "the user's B is untouched")
    }

    func testNames() {
        XCTAssertEqual(PresetStore.clean("  a/b:c\n"), "a-b-c")
        XCTAssertEqual(PresetStore.clean("...hidden"), "hidden")
        XCTAssertEqual(PresetStore.clean(" / "), "-")
        XCTAssertEqual(PresetStore.clean(""), "Untitled")
        XCTAssertEqual(PresetStore.clean(String(repeating: "x", count: 300)).count, 80)
    }
}

final class SaverSettingsTests: XCTestCase {
    func testRoundTrip() throws {
        let folder = temporaryFolder(self).appendingPathComponent("not there yet")
        XCTAssertNil(SaverSettings(in: folder))
        var look = Look()
        (look.family, look.seed, look.relief, look.hue, look.lightHour) = (.crests, 2756, 0.78, -17, 9)
        let settings = SaverSettings(look: look, latitude: -34)
        try settings.write(in: folder)
        XCTAssertEqual(SaverSettings(in: folder), settings)
        look.seed = 1
        try SaverSettings(look: look, latitude: 70).write(in: folder)
        XCTAssertEqual(SaverSettings(in: folder)?.look.seed, 1)
        XCTAssertEqual(SaverSettings(in: folder)?.latitude, Preferences.latitudes.upperBound, "kept within the limits")
    }

    /// The hours of the Light and Dark stills are not part of the movement.
    func testMovesLike() {
        var a = Look(), b = Look()
        (a.lightHour, b.darkHour) = (8, 21)
        XCTAssertNotEqual(a, b)
        XCTAssertTrue(a.movesLike(b))
        b.seed += 1
        XCTAssertFalse(a.movesLike(b))
    }
}

final class PreferencesTests: XCTestCase {
    func testOnlyChangesAreStored() {
        let suite = "hg-test-\(UUID().uuidString)", defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let pictures = URL(fileURLWithPath: "/pictures")
        let old = Preferences(defaults, latitude: 52, pictures: pictures)
        XCTAssertEqual(old.outputFolder.path, "/pictures/HorizonGlass")
        var new = old
        new.frames = 12
        new.size = .sixK
        new.save(to: defaults, changedFrom: old)
        let read = Preferences(defaults, latitude: 10, pictures: pictures)
        XCTAssertEqual(read.frames, 12)
        XCTAssertEqual(read.size, .sixK)
        XCTAssertEqual(read.latitude, 10, "a value never set follows its default")
        defaults.set(99, forKey: "exportFrames")
        defaults.set("8k", forKey: "exportSize")
        XCTAssertEqual(Preferences(defaults, latitude: 0, pictures: pictures).frames, 24)
        XCTAssertEqual(Preferences(defaults, latitude: 0, pictures: pictures).size, .fiveK)
    }

    func testSwitchesAreRemembered() {
        let suite = "hg-test-\(UUID().uuidString)", defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let old = Preferences(defaults)
        XCTAssertTrue(old.settlesOnDesktop && old.checksForUpdates, "both are on until someone turns them off")
        var new = old
        new.settlesOnDesktop = false
        new.save(to: defaults, changedFrom: old)
        XCTAssertFalse(Preferences(defaults).settlesOnDesktop)
        XCTAssertTrue(Preferences(defaults).checksForUpdates)
    }

    func testLatitudeFromTheTimeZone() {
        XCTAssertEqual(HomeLatitude.estimate(zone: "Europe/London"), 52)
        XCTAssertEqual(HomeLatitude.estimate(zone: "Australia/Sydney"), -34)
        XCTAssertEqual(HomeLatitude.estimate(zone: "America/New_York"), 41)
        XCTAssertEqual(HomeLatitude.estimate(zone: "Nowhere/Place"), HomeLatitude.fallback)
        XCTAssertEqual(HomeLatitude.latitude("+0627+00324"), 6.45)
        XCTAssertNil(HomeLatitude.latitude("0627"))
    }
}
