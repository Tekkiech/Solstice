import AppKit
import Observation
import ServiceManagement
import SwiftUI
import UniformTypeIdentifiers
import WallpaperConfig
import WallpaperEngine
import WallpaperPacker

/// The state of the app and everything that changes it. Drawing and encoding run on their own queues and
/// report back here.
@MainActor
@Observable
final class AppController {
    // MARK: State the interface shows

    /// What the wallpaper looks like. Change it through `edit`.
    private(set) var look = Look()
    /// Time of day shown in the preview.
    var hour: Double { didSet { if hour != oldValue { drawPreview() } } }
    var preferences: Preferences {
        didSet {
            if !options.rendersOnly { preferences.save(to: defaults, changedFrom: oldValue) }
            if preferences.latitude != oldValue.latitude { lookChanged() }
            if preferences.outputFolder != oldValue.outputFolder { exportFailure = nil }
            if preferences.checksForUpdates, !oldValue.checksForUpdates { updates.checkIfDue() }
        }
    }
    private(set) var preview: CGImage?
    /// The sky's colour every half hour, for painting the time scrubber.
    private(set) var skyColours: [Color] = []
    private(set) var presets: [(name: String, look: Look)] = []
    private(set) var opensAtLogin = SMAppService.Status.notRegistered
    /// What the installed screen saver shows, nil if there is none.
    var saver: SaverSettings?
    /// Changes whenever a thumbnail arrives, so views that show one draw again.
    private(set) var thumbnailCount = 0

    /// What is happening to the current export, nil if there is none.
    var exporting: ExportStatus?
    var lastExport: ExportResult?
    var exportFailure: Problem?
    /// Set when the shaders or the GPU cannot be used.
    var renderFailure: String?
    /// What is wrong with the settings file.
    var settingsIssues: [String] = []
    private(set) var notices: [Notice] = []

    let updates: UpdateCheck
    let options: LaunchOptions
    /// Whether the GPU is set up. Nothing can be exported before.
    private(set) var isReady = false

    // MARK: Parts

    @ObservationIgnored let defaults: UserDefaults
    /// Folder of a render-only run, removed when it ends. Its defaults suite is only read, so it never
    /// becomes a file.
    @ObservationIgnored private let scratch: URL?
    @ObservationIgnored let store: LookStore
    @ObservationIgnored let presetStore: PresetStore
    @ObservationIgnored private let saverInstaller: SaverInstaller
    @ObservationIgnored let bundledPresets = Bundle.main.url(forResource: "Presets", withExtension: nil)
    @ObservationIgnored private var renderer: WallpaperRenderer?
    @ObservationIgnored private var previews: PreviewRenderer?
    @ObservationIgnored private let thumbnails = Thumbnails()
    @ObservationIgnored private let exportQueue = DispatchQueue(label: "tech.tekkiech.solstice.export", qos: .userInitiated)
    @ObservationIgnored private let exportGroup = DispatchGroup()
    @ObservationIgnored private var control: ExportControl?
    @ObservationIgnored private let handover: Handover
    @ObservationIgnored private var activity: NSObjectProtocol?
    @ObservationIgnored private var signalSources: [DispatchSourceSignal] = []
    @ObservationIgnored private var observers: [NSObjectProtocol] = []
    @ObservationIgnored private var cyclesLeft = 0

    static let appName = Bundle.main.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String ?? "Solstice"
    static let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0"
    static let build = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "0"

    init(options: LaunchOptions = LaunchOptions()) {
        self.options = options
        let library = FileManager.default.urls(for: .libraryDirectory, in: .userDomainMask)[0]
        Log.open(folder: options.logFolder ?? library.appendingPathComponent("Logs/\(Self.appName)", isDirectory: true))
        let system = ProcessInfo.processInfo.operatingSystemVersion
        Log.write("launch run=\(options.runID) version=\(Self.version) build=\(Self.build) pid=\(getpid())"
            + " macOS=\(system.majorVersion).\(system.minorVersion).\(system.patchVersion)")
        for option in options.unknown { Log.write("launch: option \(option) is not known") }

        // Drawing the interface for snapshots must not read or change anything of the user's.
        scratch = options.rendersOnly ? FileManager.default.temporaryDirectory.appendingPathComponent("Solstice-\(getpid())", isDirectory: true) : nil
        let support = options.supportFolder ?? scratch ?? library.appendingPathComponent("Application Support/\(Self.appName)", isDirectory: true)
        let suite = options.defaultsSuite ?? scratch?.lastPathComponent
        defaults = suite.flatMap { UserDefaults(suiteName: $0) } ?? .standard
        var preferences = Preferences(defaults)
        if let kind = options.kind { preferences.kind = kind }
        if let size = options.size { preferences.size = size }
        if let frames = options.frames { preferences.frames = frames }
        if let quality = options.quality { preferences.quality = quality }
        if let latitude = options.latitude { preferences.latitude = latitude }
        if let folder = options.outputFolder { preferences.outputFolder = folder }
        if let checks = options.checksForUpdates { preferences.checksForUpdates = checks }
        self.preferences = preferences

        let clock = Calendar.current.dateComponents([.hour, .minute], from: .now)
        hour = options.hour ?? Double(clock.hour ?? 12) + Double(clock.minute ?? 0) / 60
        store = LookStore(folder: support)
        presetStore = PresetStore(settings: store)
        updates = UpdateCheck(options: options)
        saverInstaller = SaverInstaller(name: Self.appName, folder: options.saverFolder)
        handover = Handover(support: support)

        apply(store.load(), source: "launch")
        if let bundledPresets {
            let new = presetStore.offer(from: bundledPresets)
            if !new.isEmpty { Log.write("presets: added \(new.count) that come with the app") }
        }
        refreshPresets()
        startRenderer()
        if options.rendersOnly { return }

        opensAtLogin = SMAppService.mainApp.status
        store.watch { [weak self] update in
            DispatchQueue.main.async { MainActor.assumeIsolated { self?.apply(update, source: "file") } }
        }
        sweep()
        watchSystem()
        // Test runs leave the user's desktop and screen saver alone.
        if options.supportFolder == nil { handover.watch { [weak self] in self?.preferences.settlesOnDesktop ?? false } }
        if options.supportFolder == nil || options.saverFolder != nil { updateSaver() }
        let updates = updates
        updates.start { [weak self] in self?.preferences.checksForUpdates ?? false }
    }

    // MARK: The look

    /// Changes the look: the preview follows at once and the file a moment later.
    func edit(_ change: (inout Look) -> Void) {
        var new = look
        change(&new)
        new = new.normalized()
        guard new != look else { return }
        look = new
        settingsIssues = []  // whatever was wrong in the file is about to be overwritten
        if !options.rendersOnly { store.save(new) }
        lookChanged()
    }

    func binding<T>(_ path: WritableKeyPath<Look, T> & Sendable) -> Binding<T> where T: Sendable {
        Binding(get: { self.look[keyPath: path] }, set: { value in self.edit { $0[keyPath: path] = value } })
    }

    private func apply(_ update: LookStore.Update, source: String) {
        let changed = update.look != look
        look = update.look
        settingsIssues = update.issues
        Log.write("settings source=\(source) family=\(look.family.rawValue) seed=\(look.seed) horizon=\(look.horizon) relief=\(look.relief)"
            + " layers=\(look.layers) issues=\(update.issues.count)")
        if changed || source == "launch" { lookChanged() }
    }

    private func lookChanged() {
        let curve = curve
        skyColours = (0...48).map {
            let c = Moment(look: look, curve: curve, hour: Double($0) / 2).skyColour
            return Color(.displayP3, red: c.x, green: c.y, blue: c.z)
        }
        drawPreview()
    }

    var curve: SolarCurve { SolarCurve(latitude: preferences.latitude) }
    var moment: Moment { Moment(look: look, curve: curve, hour: hour) }

    // MARK: Drawing

    private func startRenderer() {
        let started = ContinuousClock.now
        DispatchQueue.global(qos: .userInitiated).async {
            let result = Result { try WallpaperRenderer() }
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    switch result {
                    case .success(let renderer):
                        self.renderer = renderer
                        self.previews = PreviewRenderer(renderer)
                        self.isReady = true
                        Log.write(String(format: "gpu %@ shaders=%.0f ms ready=%.0f ms footprint=%.0f MB", renderer.deviceName,
                                         renderer.setupSeconds * 1000, started.duration(to: .now).seconds * 1000, Footprint.now))
                        self.drawPreview()
                        self.thumbnailCount += 1
                        self.runLaunchTasks()
                    case .failure(let error):
                        self.renderFailure = error.localizedDescription
                        Log.write("gpu failed: \(error.localizedDescription)")
                    }
                }
            }
        }
    }

    private func drawPreview() {
        guard let previews else { return }
        let moment = moment
        previews.draw(moment) { result in
            switch result {
            case .success(let (image, stats)):
                self.preview = image
                self.renderFailure = nil
                // While a control moves there are dozens a second. Log the one it settles on.
                if moment == self.moment {
                    Log.write(String(format: "preview %@ hour=%.2f altitude=%.1f gpu=%.1f ms total=%.1f ms", moment.look.family.rawValue,
                                     moment.hour, moment.sun.altitude, stats.gpu * 1000, stats.seconds * 1000))
                }
            case .failure(let error):
                self.renderFailure = error.localizedDescription
                Log.write("preview failed: \(error.localizedDescription)")
            }
        }
    }

    /// A small picture of a look at its Light time, or at `hour`. nil until it is drawn.
    func thumbnail(_ look: Look, hour: Double? = nil) -> CGImage? {
        _ = thumbnailCount  // draw the view again when one arrives
        return thumbnails.image(Moment(look: look, curve: SolarCurve(latitude: 45), hour: hour ?? look.lightHour), renderer) { self.thumbnailCount += 1 }
    }

    // MARK: Export

    struct ExportStatus: Equatable {
        var name: String
        var drawn = 0
        var total: Int
        var paused = false
        var cancelling = false
    }

    func export(name: String? = nil) {
        guard exporting == nil, let renderer else { return }
        let preferences = preferences
        let job = ExportJob(look: look, kind: preferences.kind, size: preferences.size.pixels, frames: preferences.frames,
                            quality: preferences.quality, latitude: preferences.latitude, name: name ?? suggestedName)
        let total = ExportPlan(job).frames.count
        let control = ExportControl()
        self.control = control
        exportFailure = nil
        exporting = ExportStatus(name: job.name, total: total)
        Log.write("export start kind=\(job.kind.rawValue) size=\(job.size) frames=\(total) family=\(job.look.family.rawValue) folder=\(preferences.outputFolder.path)")
        // No App Nap, and no idle sleep in the middle of it. Closing the lid still sleeps.
        activity = ProcessInfo.processInfo.beginActivity(options: [.userInitiated, .idleSystemSleepDisabled], reason: "Drawing a wallpaper")
        let exporter = Exporter(renderer: renderer, appName: "\(Self.appName) \(Self.version)", failing: options.failFrame)
        let folder = preferences.outputFolder, started = ContinuousClock.now
        exportQueue.async(group: exportGroup) {
            let result = Result {
                try exporter.export(job, to: folder, control: control) { drawn in
                    Log.write(String(format: "export frame %d/%d footprint=%.0f MB", drawn, total, Footprint.now))
                    DispatchQueue.main.async { MainActor.assumeIsolated { self.exporting?.drawn = drawn } }
                }
            }
            DispatchQueue.main.async {
                MainActor.assumeIsolated { self.exportEnded(result, seconds: started.duration(to: .now).seconds) }
            }
        }
        if let delay = options.cancelAfter { after(delay) { $0.cancelExport() } }
    }

    func cancelExport() {
        guard let control, exporting != nil else { return }
        exporting?.cancelling = true
        control.cancel()
    }

    private func exportEnded(_ result: Result<ExportResult, Error>, seconds: Double) {
        exporting = nil
        control = nil
        if let activity { ProcessInfo.processInfo.endActivity(activity) }
        activity = nil
        switch result {
        case .success(let done):
            lastExport = done
            Log.write(String(format: "export done frames=%d seconds=%.2f gpu=%.2f tiles=%d MB=%.1f peak=%.0f MB path=%@", done.frames, done.seconds,
                             done.gpuSeconds, done.tiles, Double(done.bytes) / 1e6, Footprint.peak, done.wallpaper.path))
        case .failure(PackError.cancelled):
            Log.write(String(format: "export cancelled after %.2f s", seconds))
            notify("Export cancelled. Nothing was saved.")
        case .failure(let error):
            exportFailure = Self.problem(error)
            Log.write(String(format: "export failed after %.2f s: %@", seconds, error.localizedDescription))
        }
        if cyclesLeft > 0 { cyclesLeft -= 1; cyclesLeft > 0 ? cycle() : Log.write("cycles done") }
        if options.quitAfterExport { NSApp.terminate(nil) }
    }

    /// The preset's name if the look is one, otherwise the family's.
    var suggestedName: String { activePreset ?? look.family.title }

    /// Removes what a crash or a kill left in the output folder.
    private func sweep() {
        let folder = preferences.outputFolder
        exportQueue.async {
            let removed = PartialFolder.sweep(folder)
            if removed > 0 { Log.write("sweep removed=\(removed) folder=\(folder.path)") }
        }
    }

    func showInFinder(_ url: URL) { NSWorkspace.shared.activateFileViewerSelecting([url]) }

    /// Sets the last export as the wallpaper of every display. Only ever called by a click.
    func setAsWallpaper() {
        guard let file = lastExport?.wallpaper else { return }
        guard FileManager.default.fileExists(atPath: file.path) else {
            lastExport = nil
            return notify("That wallpaper is no longer in its folder. Export it again.", isError: true)
        }
        do {
            for screen in NSScreen.screens { try NSWorkspace.shared.setDesktopImageURL(file, for: screen) }
            Log.write("wallpaper set displays=\(NSScreen.screens.count) path=\(file.path)")
            notify("Set as the wallpaper of \(NSScreen.screens.count == 1 ? "this display" : "every display").")
        } catch {
            Log.write("wallpaper not set: \(error)")
            notify("macOS did not accept it as wallpaper: \(error.localizedDescription) Add it in System Settings › Wallpaper.", isError: true)
        }
    }

    func chooseOutputFolder() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.directoryURL = preferences.outputFolder
        panel.prompt = "Save Here"
        panel.message = "Choose where Solstice saves wallpapers."
        NSApp.activate(ignoringOtherApps: true)
        if panel.runModal() == .OK, let folder = panel.url { preferences.outputFolder = folder }
    }

    // MARK: Presets

    func refreshPresets() { presets = presetStore.list() }

    var activePreset: String? { presets.first { $0.look == look }?.name }

    /// The preset's name if a look is one, otherwise the family's.
    func name(of look: Look) -> String { presets.first { $0.look.movesLike(look) }?.name ?? look.family.title }

    func loadPreset(_ name: String) {
        attempt("load “\(name)”") {
            try presetStore.load(name)
            apply(store.load(), source: "preset")
        }
    }

    /// Runs something that can fail, then lists the presets again. A failure is shown, never swallowed.
    func attempt(_ what: String, _ body: () throws -> Void) {
        do { try body() } catch {
            Log.write("could not \(what): \(error)")
            notify("Could not \(what): \(error.localizedDescription)", isError: true)
        }
        refreshPresets()
    }

    // MARK: Messages

    /// Something that happened. It fades by itself. What is wrong right now belongs in `problems`.
    struct Notice: Identifiable, Equatable {
        let id = UUID()
        var text: String
        var isError = false
    }

    func notify(_ text: String, isError: Bool = false) {
        let notice = Notice(text: text, isError: isError)
        withAnimation { notices.append(notice) }
        guard !options.rendersOnly else { return }
        after(isError ? 8 : 4) { controller in withAnimation { controller.notices.removeAll { $0.id == notice.id } } }
    }

    func clearNotices() { notices = [] }

    struct Problem: Identifiable, Equatable {
        enum Fix: Equatable { case chooseFolder, openSettingsFile, openPrivacy, openLoginItems }
        let id: String
        let text: String
        var fix: Fix?
    }

    /// What is wrong now. Worked out from the state every time, so a problem that is fixed disappears.
    var problems: [Problem] {
        var list: [Problem] = []
        if let renderFailure { list.append(Problem(id: "gpu", text: renderFailure)) }
        if let exportFailure { list.append(exportFailure) }
        if !settingsIssues.isEmpty {
            let more = settingsIssues.count > 1 ? " (and \(settingsIssues.count - 1) more)" : ""
            list.append(Problem(id: "settings", text: "Settings file: \(settingsIssues[0])\(more)", fix: .openSettingsFile))
        }
        if opensAtLogin == .requiresApproval {
            list.append(Problem(id: "login", text: "macOS is waiting for you to allow Solstice in Login Items.", fix: .openLoginItems))
        }
        return list
    }

    static func problem(_ error: Error) -> Problem {
        let fix: Problem.Fix? = switch (error as? PackError)?.remedy {
        case .chooseFolder: .chooseFolder
        case .privacySettings: .openPrivacy
        case nil: nil
        }
        return Problem(id: "export", text: error.localizedDescription, fix: fix)
    }

    func fix(_ fix: Problem.Fix) {
        switch fix {
        case .chooseFolder: chooseOutputFolder()
        case .openSettingsFile: openSettingsFile()
        case .openPrivacy: openSystemSettings("com.apple.settings.PrivacySecurity.extension?Privacy_FilesAndFolders")
        case .openLoginItems: SMAppService.openSystemSettingsLoginItems()
        }
    }

    /// Opens the settings file in the user's text editor. macOS knows no app for .conf files, so opening the
    /// file by itself would only say that.
    func openSettingsFile() {
        store.flush()
        let file = store.url
        guard let editor = Self.editor(for: file) else { return showInFinder(file) }
        NSWorkspace.shared.open([file], withApplicationAt: editor, configuration: NSWorkspace.OpenConfiguration()) { _, error in
            guard let error else { return }
            DispatchQueue.main.async {
                MainActor.assumeIsolated { self.notify("Could not open the settings file: \(error.localizedDescription)", isError: true) }
            }
        }
    }

    static func editor(for file: URL) -> URL? {
        NSWorkspace.shared.urlForApplication(toOpen: file) ?? NSWorkspace.shared.urlForApplication(toOpen: .plainText)
    }

    func openSystemSettings(_ pane: String) {
        if let url = URL(string: "x-apple.systempreferences:\(pane)") { NSWorkspace.shared.open(url) }
    }

    var iconState: IconState { exporting != nil ? .exporting : problems.isEmpty ? .ready : .problem }

    // MARK: Screen saver

    /// Installs the screen saver if it is not there yet, and has it show the current look from its next start on.
    func useAsScreenSaver() {
        let first = !saverInstaller.isInstalled
        do {
            try SaverSettings(look: look, latitude: preferences.latitude).write(in: store.folder)
            if !saverInstaller.isCurrent { try saverInstaller.install() }
            Log.write("saver: \(first ? "installed" : "changed") family=\(look.family.rawValue) seed=\(look.seed)")
            notify(first ? "Installed. Now choose \(Self.appName) in System Settings." : "The screen saver shows this look from now on.")
        } catch {
            Log.write("saver: not installed: \(error)")
            notify("The screen saver could not be installed: \(error.localizedDescription)", isError: true)
        }
        refreshSaver()
    }

    func removeScreenSaver() {
        do {
            try saverInstaller.remove()
            try? FileManager.default.removeItem(at: SaverSettings.file(in: store.folder))
            Log.write("saver: removed")
        } catch {
            Log.write("saver: not removed: \(error)")
            notify("The screen saver could not be removed: \(error.localizedDescription)", isError: true)
        }
        refreshSaver()
    }

    /// The user may have deleted it in System Settings.
    func refreshSaver() {
        guard !options.rendersOnly else { return }
        saver = saverInstaller.isInstalled ? SaverSettings(in: store.folder) ?? SaverSettings(look: Look(), latitude: preferences.latitude) : nil
    }

    /// A new version of the app brings a new screen saver along.
    private func updateSaver() {
        if saverInstaller.isInstalled, !saverInstaller.isCurrent {
            do {
                try saverInstaller.install()
                Log.write("saver: updated")
            } catch { Log.write("saver: not updated: \(error)") }
        }
        refreshSaver()
    }

    /// Where the user chooses a screen saver.
    func openWallpaperSettings() { openSystemSettings("com.apple.Wallpaper-Settings.extension") }

    // MARK: Open at login

    func setOpensAtLogin(_ on: Bool) {
        do {
            if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
        } catch {
            Log.write("login item: \(error)")
            notify("macOS did not change the login item: \(error.localizedDescription)", isError: true)
        }
        opensAtLogin = SMAppService.mainApp.status
    }

    func refreshLoginItem() { if !options.rendersOnly { opensAtLogin = SMAppService.mainApp.status } }

    // MARK: Leaving, sleeping and waking

    private func watchSystem() {
        for number in [SIGTERM, SIGINT, SIGHUP] {
            signal(number, SIG_IGN)
            let source = DispatchSource.makeSignalSource(signal: number, queue: .main)
            source.setEventHandler { [weak self] in
                MainActor.assumeIsolated {
                    Log.write("signal \(number)")
                    self?.cleanUp()
                    exit(0)
                }
            }
            source.resume()
            signalSources.append(source)
        }
        let workspace = NSWorkspace.shared.notificationCenter
        observe(workspace, NSWorkspace.willSleepNotification) { controller in
            Log.write("sleep exporting=\(controller.exporting != nil)")
            controller.exporting?.paused = true
            controller.control?.pause()
        }
        observe(workspace, NSWorkspace.didWakeNotification) { controller in
            Log.write("wake exporting=\(controller.exporting != nil)")
            controller.after(0.2) { controller in
                controller.exporting?.paused = false
                controller.control?.resume()
            }
        }
        observe(.default, NSApplication.willTerminateNotification) { $0.cleanUp() }
    }

    private func observe(_ center: NotificationCenter, _ name: Notification.Name, _ body: @escaping @MainActor @Sendable (AppController) -> Void) {
        observers.append(center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { if let self { body(self) } }
        })
    }

    /// Stops an export, waits for its unfinished files to be removed, and writes unsaved settings.
    private func cleanUp() {
        let started = ContinuousClock.now
        control?.cancel()
        let clean = exportGroup.wait(timeout: .now() + 3) == .success
        store.flush()
        Log.write(String(format: "quit clean=%@ waited=%.0f ms", clean ? "yes" : "no", started.duration(to: .now).seconds * 1000))
    }

    private func after(_ seconds: Double, _ body: @escaping @MainActor @Sendable (AppController) -> Void) {
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds) { [weak self] in
            MainActor.assumeIsolated { if let self { body(self) } }
        }
    }

    // MARK: Tests (LaunchOptions)

    func removeScratch() {
        guard let scratch else { return }
        try? FileManager.default.removeItem(at: scratch)
    }

    private func runLaunchTasks() {
        if options.rendersOnly { return Snapshots.run(self) }
        if options.saverFolder != nil {
            if options.testUseSaver { useAsScreenSaver() }
            if options.testRemoveSaver { removeScreenSaver() }
        }
        if let folder = options.testHandover {
            Task { await handover.test(look, pictures: folder); NSApp.terminate(nil) }
        }
        if options.testStudio {
            Task { await StudioWindow.shared.test(self); NSApp.terminate(nil) }
        }
        if let cycles = options.cycles {
            cyclesLeft = cycles
            cycle()
        } else if options.export {
            export(name: options.exportName)
        }
        if let delay = options.sleepAfter {
            // The real notifications, posted by hand: the Mac stays awake.
            let workspace = NSWorkspace.shared.notificationCenter
            after(delay) { controller in
                workspace.post(name: NSWorkspace.willSleepNotification, object: nil)
                controller.after(2) { _ in workspace.post(name: NSWorkspace.didWakeNotification, object: nil) }
            }
        }
    }

    /// Starts an export and cancels it at a different moment each time.
    private func cycle() {
        export(name: options.exportName)
        after(0.04 + 0.07 * Double(cyclesLeft % 5)) { $0.cancelExport() }
    }
}
