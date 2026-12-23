import Foundation
import os

/// Text log, one line per event with its numbers: ~/Library/Logs/HorizonGlass/live.log. Any thread.
/// Until `open` is called (tools and tests never do) lines go to standard error.
public enum Log {
    private static let file = OSAllocatedUnfairLock<URL?>(initialState: nil)
    private static let stamp = Date.ISO8601FormatStyle(includingFractionalSeconds: true)

    public static var url: URL? { file.withLock { $0 } }

    /// Starts writing to `folder`/live.log. A log over 2 MB is set aside as live.old.log first.
    public static func open(folder: URL) {
        let url = folder.appendingPathComponent("live.log"), old = folder.appendingPathComponent("live.old.log")
        let manager = FileManager.default
        try? manager.createDirectory(at: folder, withIntermediateDirectories: true)
        if let size = try? manager.attributesOfItem(atPath: url.path)[.size] as? Int, size > 2_000_000 {
            try? manager.removeItem(at: old)
            try? manager.moveItem(at: url, to: old)
        }
        file.withLock { $0 = url }
    }

    public static func write(_ message: String) {
        let line = Date.now.formatted(stamp) + " " + message + "\n"
        file.withLock { url in
            let fd = url.map { Darwin.open($0.path, O_WRONLY | O_APPEND | O_CREAT, 0o644) } ?? STDERR_FILENO
            guard fd >= 0 else { return }
            _ = line.withCString { Darwin.write(fd, $0, strlen($0)) }
            if fd != STDERR_FILENO { close(fd) }
        }
    }
}

/// This process's memory, the number Activity Monitor calls Memory, in megabytes.
public enum Footprint {
    public static var now: Double { read().now }
    /// Highest value since the process started.
    public static var peak: Double { read().peak }

    private static func read() -> (now: Double, peak: Double) {
        var info = task_vm_info_data_t()
        var count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<natural_t>.size)
        let result = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count)
            }
        }
        guard result == KERN_SUCCESS else { return (0, 0) }
        return (Double(info.phys_footprint) / 1e6, Double(info.ledger_phys_footprint_peak) / 1e6)
    }
}
