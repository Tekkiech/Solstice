import Foundation

/// The HorizonGlass screen saver comes inside the app and is copied to where macOS looks for screen savers. The user
/// chooses it in System Settings. The app cannot do that, and does not try to.
struct SaverInstaller {
    private let bundled = Bundle.main.builtInPlugInsURL?.appendingPathComponent("HorizonGlass.saver")
    let installed: URL

    /// `name` is what macOS lists it as. `folder` is ~/Library/Screen Savers, except in tests.
    init(name: String, folder: URL?) {
        let folder = folder ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Screen Savers", isDirectory: true)
        installed = folder.appendingPathComponent("\(name).saver", isDirectory: true)
    }

    var isInstalled: Bool { FileManager.default.fileExists(atPath: installed.path) }
    /// Whether the installed copy is the one that came with this version of the app.
    var isCurrent: Bool { bundled.map { FileManager.default.contentsEqual(atPath: $0.path, andPath: installed.path) } ?? false }

    /// Installs or updates it. Complete or not at all: it is copied to the side first and then swapped.
    func install() throws {
        guard let bundled else { throw CocoaError(.fileNoSuchFile) }
        let manager = FileManager.default, folder = installed.deletingLastPathComponent()
        try manager.createDirectory(at: folder, withIntermediateDirectories: true)
        let side = try manager.url(for: .itemReplacementDirectory, in: .userDomainMask, appropriateFor: folder, create: true)
        defer { try? manager.removeItem(at: side) }
        let copy = side.appendingPathComponent(installed.lastPathComponent, isDirectory: true)
        try manager.copyItem(at: bundled, to: copy)
        removeQuarantine(copy)
        if isInstalled { _ = try manager.replaceItemAt(installed, withItemAt: copy) } else { try manager.moveItem(at: copy, to: installed) }
    }

    func remove() throws { if isInstalled { try FileManager.default.removeItem(at: installed) } }
}

/// Files that come out of a download keep its quarantine flag, and macOS would block them one by one. For parts of
/// this app that the user has already allowed to open, or whose signature has been checked.
func removeQuarantine(_ bundle: URL) {
    removexattr(bundle.path, "com.apple.quarantine", XATTR_NOFOLLOW)
    for case let file as String in FileManager.default.enumerator(atPath: bundle.path) ?? .init() {
        removexattr(bundle.appendingPathComponent(file).path, "com.apple.quarantine", XATTR_NOFOLLOW)
    }
}
