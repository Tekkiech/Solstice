import Foundation

/// Memory for one frame's pixels, backed by a temporary file with no name.
///
/// ImageIO keeps every frame's pixels until the whole wallpaper is written: 16 frames at 6K are 1.3 GB.
/// Pages of a file mapping can be written out and dropped when memory is short, so they do not count
/// towards the app's footprint, and the contents stay valid for as long as ImageIO holds the pointer.
/// The file is unlinked at once, so nothing is left behind whatever happens to the app.
final class MappedFrame {
    let pointer: UnsafeMutableRawPointer
    let length: Int

    init(length: Int) throws {
        self.length = length
        let folder = FileManager.default.temporaryDirectory
        var path = Array(folder.appendingPathComponent("frame.XXXXXX").path.utf8CString)
        let fd = mkstemp(&path)
        guard fd >= 0 else { throw PackError.writing(to: folder, POSIXError(.init(rawValue: errno) ?? .EIO)) }
        defer { close(fd) }
        unlink(path)
        // Reserve the space now. Without it a full disk would only show up as a crash, when the kernel
        // first tries to write a page out.
        var reservation = fstore_t(fst_flags: UInt32(F_ALLOCATEALL), fst_posmode: F_PEOFPOSMODE, fst_offset: 0, fst_length: off_t(length), fst_bytesalloc: 0)
        if fcntl(fd, F_PREALLOCATE, &reservation) != 0, errno == ENOSPC {
            throw PackError.diskFull(needed: Int64(length), free: folder.freeBytes ?? 0)
        }
        guard ftruncate(fd, off_t(length)) == 0,
              let pointer = mmap(nil, length, PROT_READ | PROT_WRITE, MAP_SHARED, fd, 0), pointer != MAP_FAILED
        else { throw PackError.writing(to: folder, POSIXError(.init(rawValue: errno) ?? .EIO)) }
        self.pointer = pointer
    }

    deinit { munmap(pointer, length) }
}

extension URL {
    /// Space on this volume that macOS would make available for something the user asked for. Volumes that
    /// cannot tell report 0 there, so the plain number counts too.
    var freeBytes: Int64? {
        guard let values = try? resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey, .volumeAvailableCapacityKey]) else { return nil }
        return max(values.volumeAvailableCapacityForImportantUsage ?? 0, Int64(values.volumeAvailableCapacity ?? 0))
    }
}
