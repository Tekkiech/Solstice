import Foundation

public enum PresetError: LocalizedError, Equatable {
    case nameTaken(String)
    case unreadable(String)

    public var errorDescription: String? {
        switch self {
        case .nameTaken(let name): "There is already a preset named “\(name)”."
        case .unreadable(let name): "The preset “\(name)” could not be read."
        }
    }
}

/// Named looks, one file each, in the settings file's format. Loading one copies it over the settings
/// file, so it reaches the app the way any other edit does.
public final class PresetStore: Sendable {
    public let folder: URL
    private let settings: LookStore
    private var record: URL { settings.folder.appendingPathComponent("offered-presets.txt") }

    public init(settings: LookStore) {
        self.settings = settings
        folder = settings.folder.appendingPathComponent("presets", isDirectory: true)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }

    /// Names and looks, sorted as Finder sorts.
    public func list() -> [(name: String, look: Look)] {
        names(in: folder).compactMap { name in
            guard let text = try? String(contentsOf: url(name), encoding: .utf8) else { return nil }
            var issues: [String] = []
            return (name, Look(ConfFile(text: text), issues: &issues))
        }
    }

    public func exists(_ name: String) -> Bool { FileManager.default.fileExists(atPath: url(Self.clean(name)).path) }

    /// Saves the current settings under a name, replacing a preset that has it. Ask before replacing.
    @discardableResult
    public func save(as name: String) throws -> String {
        settings.flush()
        let name = Self.clean(name)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try Data(contentsOf: settings.url).write(to: url(name), options: .atomic)
        return name
    }

    /// Makes a preset the current settings.
    public func load(_ name: String) throws {
        settings.flush()
        guard let text = try? String(contentsOf: url(name), encoding: .utf8) else { throw PresetError.unreadable(name) }
        try text.write(to: settings.url, atomically: true, encoding: .utf8)
    }

    /// Never replaces another preset. Returns the name used.
    @discardableResult
    public func rename(_ old: String, to new: String) throws -> String {
        let new = Self.clean(new)
        guard new != old else { return old }
        if new.lowercased() == old.lowercased() {
            // Most Mac disks ignore case, so this is the same file. It needs a name in between.
            let step = folder.appendingPathComponent(UUID().uuidString)
            try FileManager.default.moveItem(at: url(old), to: step)
            try FileManager.default.moveItem(at: step, to: url(new))
        } else {
            guard !exists(new) else { throw PresetError.nameTaken(new) }
            try FileManager.default.moveItem(at: url(old), to: url(new))
        }
        return new
    }

    @discardableResult
    public func duplicate(_ name: String) throws -> String {
        let copy = freeName("\(name) copy")
        try FileManager.default.copyItem(at: url(name), to: url(copy))
        return copy
    }

    public func trash(_ name: String) throws {
        try FileManager.default.trashItem(at: url(name), resultingItemURL: nil)
    }

    // MARK: Presets that come with the app

    /// Copies the app's own presets in, each one once. A preset the user has is never replaced, and
    /// one they deleted stays deleted. Returns the names copied.
    @discardableResult
    public func offer(from source: URL) -> [String] {
        var offered = Set(((try? String(contentsOf: record, encoding: .utf8)) ?? "").split(separator: "\n").map(String.init))
        let new = names(in: source).filter { !offered.contains($0) }
        guard !new.isEmpty else { return [] }
        let copied = copy(new, from: source)
        offered.formUnion(new.filter(exists))
        try? (offered.sorted().joined(separator: "\n") + "\n").write(to: record, atomically: true, encoding: .utf8)
        return copied
    }

    /// The app's own presets that are no longer in the folder.
    public func missing(from source: URL) -> [String] { names(in: source).filter { !exists($0) } }

    /// Brings deleted ones back.
    @discardableResult
    public func restore(from source: URL) -> [String] { copy(missing(from: source), from: source) }

    private func copy(_ names: [String], from source: URL) -> [String] {
        names.filter { name in
            guard !exists(name) else { return false }
            do {
                try FileManager.default.copyItem(at: source.appendingPathComponent(name + ".conf"), to: url(name))
                return true
            } catch {
                Log.write("presets: could not copy \(name): \(error)")
                return false
            }
        }
    }

    // MARK: Names

    private func url(_ name: String) -> URL { folder.appendingPathComponent(name + ".conf") }

    private func names(in folder: URL) -> [String] {
        ((try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? [])
            .filter { $0.pathExtension == "conf" && !$0.lastPathComponent.hasPrefix(".") }
            .map { $0.deletingPathExtension().lastPathComponent }
            .sorted { $0.localizedStandardCompare($1) == .orderedAscending }
    }

    private func freeName(_ name: String) -> String {
        var candidate = name, n = 2
        while exists(candidate) { candidate = "\(name) \(n)"; n += 1 }
        return candidate
    }

    /// A name that works as a file name.
    public static func clean(_ name: String) -> String {
        let cleaned = name.trimmingCharacters(in: .whitespacesAndNewlines)
            .components(separatedBy: CharacterSet(charactersIn: "/:").union(.controlCharacters)).joined(separator: "-")
            .drop { $0 == "." }.prefix(80)
        return cleaned.isEmpty ? "Untitled" : String(cleaned)
    }
}
