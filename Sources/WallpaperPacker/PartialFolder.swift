import Foundation

/// A hidden folder inside the output folder where a wallpaper is made. Its name holds this process's
/// number, so one left by a crash can be told from one in use.
public struct PartialFolder: Sendable {
    static let prefix = ".HorizonGlass-partial-"

    let parent: URL
    let url: URL

    init(in parent: URL) throws {
        self.parent = parent
        url = parent.appendingPathComponent("\(Self.prefix)\(getpid())-\(UUID().uuidString)", isDirectory: true)
        do {
            try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        } catch {
            throw PackError.writing(to: parent, error)
        }
    }

    /// Does nothing once published.
    func remove() { try? FileManager.default.removeItem(at: url) }

    /// Moves the folder to its final name, or the first free one after it: “Dusk”, “Dusk 2” and so on.
    /// `finish` adds what depends on that name. Nothing is ever replaced.
    func publish(as name: String, finish: (_ folder: URL, _ name: String) throws -> Void) throws -> (folder: URL, wallpaper: URL) {
        let manager = FileManager.default
        var made = name, n = 1
        while true {
            let candidate = n == 1 ? name : "\(name) \(n)"
            let target = parent.appendingPathComponent(candidate, isDirectory: true)
            n += 1
            guard !manager.fileExists(atPath: target.path) else { continue }
            if candidate != made {
                try manager.moveItem(at: url.appendingPathComponent(made + ".heic"), to: url.appendingPathComponent(candidate + ".heic"))
                made = candidate
            }
            try finish(url, candidate)
            do {
                try manager.moveItem(at: url, to: target)
            } catch CocoaError.fileWriteFileExists {
                continue  // someone took the name in the last instant
            }
            return (target, target.appendingPathComponent(candidate + ".heic"))
        }
    }

    /// Removes what crashed or killed exports left in a folder. Returns how many there were.
    @discardableResult
    public static func sweep(_ folder: URL) -> Int {
        let names = (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []
        var removed = 0
        for name in names where name.hasPrefix(prefix) {
            guard let pid = pid_t(name.dropFirst(prefix.count).prefix { $0.isNumber }), !isExporting(pid) else { continue }
            if (try? FileManager.default.removeItem(at: folder.appendingPathComponent(name))) != nil { removed += 1 }
        }
        return removed
    }

    /// Whether a process is alive and one of ours. Numbers are reused, so being alive is not enough.
    private static func isExporting(_ pid: pid_t) -> Bool {
        guard pid != getpid() else { return true }
        var path = [CChar](repeating: 0, count: 4096)
        guard proc_pidpath(pid, &path, UInt32(path.count)) > 0 else { return false }
        let executable = String(decoding: path.prefix { $0 != 0 }.map(UInt8.init(bitPattern:)), as: UTF8.self)
        return executable.hasSuffix("/HorizonGlass") || executable.hasSuffix("/hgtool")
    }
}
