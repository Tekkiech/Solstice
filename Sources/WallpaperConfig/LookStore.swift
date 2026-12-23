import Foundation

/// The settings file, HorizonGlass.conf in the app's support folder. The app writes it a moment after
/// the last change; anyone else can write it too, and the app follows.
///
/// Two watchers are needed. The folder's sees atomic saves, where a new file is renamed over the old
/// one. The file's own sees in-place writes, which change no folder entry.
public final class LookStore: @unchecked Sendable {
    public struct Update: Equatable, Sendable {
        public var look: Look
        /// What is wrong with the file, in words for the user. Empty if nothing is.
        public var issues: [String]
    }

    public let folder: URL
    public let url: URL

    private let queue = DispatchQueue(label: "tech.tekkiech.horizonglass.settings")
    // Everything below is only used on `queue`.
    private var text: String?            // the file as last read or written
    private var known = Look()           // the look in that text
    private var pending: Look?           // changed in the app, not written yet
    private var write: DispatchWorkItem?
    private var read: DispatchWorkItem?
    private var folderSource: DispatchSourceFileSystemObject?
    private var fileSource: DispatchSourceFileSystemObject?
    private var onUpdate: (@Sendable (Update) -> Void)?

    public init(folder: URL) {
        self.folder = folder
        url = folder.appendingPathComponent("HorizonGlass.conf")
    }

    /// Reads the file, writing a commented one first if there is none.
    public func load() -> Update {
        queue.sync {
            if !FileManager.default.fileExists(atPath: url.path) {
                do {
                    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
                    try Look.template.write(to: url, atomically: true, encoding: .utf8)
                } catch {
                    return Update(look: known, issues: [writeProblem(error)])
                }
            }
            return readFile()
        }
    }

    /// Calls `onUpdate`, on a private queue, whenever the file holds something the app did not put there.
    public func watch(_ onUpdate: @escaping @Sendable (Update) -> Void) {
        queue.async {
            self.onUpdate = onUpdate
            self.folderSource = self.source(self.folder, [.write, .rename, .delete])
            self.watchFile()
        }
    }

    /// Remembers a look changed in the app and writes it 0.2 s after the last call.
    public func save(_ look: Look) {
        queue.async {
            self.pending = look
            self.write?.cancel()
            let item = DispatchWorkItem { self.writePending() }
            self.write = item
            self.queue.asyncAfter(deadline: .now() + 0.2, execute: item)
        }
    }

    /// Writes a waiting `save` now. Call before reading or replacing the file, so a late write neither
    /// goes missing nor undoes a preset that was just loaded.
    public func flush() {
        queue.sync {
            write?.cancel()
            writePending()
        }
    }

    // MARK: On `queue`

    private func readFile() -> Update {
        do {
            let text = try String(contentsOf: url, encoding: .utf8)
            self.text = text
            var issues: [String] = []
            known = Look(ConfFile(text: text), issues: &issues)
            return Update(look: known, issues: issues)
        } catch {
            return Update(look: known, issues: ["\(url.lastPathComponent) could not be read (\(error.localizedDescription)) The last settings are still in use."])
        }
    }

    /// Puts the values the app changed into whatever the file holds now. If someone else changed other
    /// values in the meantime, both survive and the app is told.
    private func writePending() {
        guard let look = pending else { return }
        pending = nil
        let current = try? String(contentsOf: url, encoding: .utf8)
        var conf = ConfFile(text: current ?? Look.template)
        look.write(into: &conf, changedFrom: current == nil ? nil : known)
        let new = conf.text
        do {
            if new != current {
                try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
                try new.write(to: url, atomically: true, encoding: .utf8)
            }
        } catch {
            Log.write("settings: could not write: \(error)")
            onUpdate?(Update(look: look, issues: [writeProblem(error)]))
            return
        }
        text = new
        var issues: [String] = []
        known = Look(conf, issues: &issues)
        if known != look { onUpdate?(Update(look: known, issues: issues)) }
    }

    private func writeProblem(_ error: Error) -> String {
        "Settings cannot be saved in \(folder.path) (\(error.localizedDescription))"
    }

    private func source(_ url: URL, _ events: DispatchSource.FileSystemEvent) -> DispatchSourceFileSystemObject? {
        let fd = open(url.path, O_EVTONLY)
        guard fd >= 0 else { return nil }
        let source = DispatchSource.makeFileSystemObjectSource(fileDescriptor: fd, eventMask: events, queue: queue)
        source.setEventHandler { [weak self] in self?.changed() }
        source.setCancelHandler { close(fd) }
        source.resume()
        return source
    }

    /// After an atomic save the old descriptor belongs to the replaced file, so this runs every time.
    /// `.attrib` is there because truncating a file raises nothing else.
    private func watchFile() {
        fileSource?.cancel()
        fileSource = source(url, [.write, .extend, .attrib, .delete, .rename])
    }

    /// Events come in bursts, and a file may be read half written, so wait for 50 ms of quiet.
    private func changed() {
        read?.cancel()
        let item = DispatchWorkItem { [weak self] in
            guard let self else { return }
            watchFile()
            // A deleted file is not an instruction: keep the settings, and write them back with the
            // next change.
            guard FileManager.default.fileExists(atPath: url.path) else { return }
            guard (try? String(contentsOf: url, encoding: .utf8)) != text else { return }
            if pending != nil {
                write?.cancel()
                writePending()
            } else {
                onUpdate?(readFile())
            }
        }
        read = item
        queue.asyncAfter(deadline: .now() + 0.05, execute: item)
    }
}
