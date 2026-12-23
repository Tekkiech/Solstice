import Foundation

/// Why an export did not happen, in words that say what to do.
public enum PackError: LocalizedError, Equatable {
    case cannotWrite(folder: String, reason: String)
    case notAllowed(folder: String)
    /// No room for the pictures while they are drawn (on the startup disk).
    case diskFull(needed: Int64, free: Int64)
    /// No room for the finished wallpaper where it should go.
    case folderFull(folder: String, needed: Int64, free: Int64)
    case frame(Int, String)
    case encoder(String)
    case verification(String)
    case cancelled

    public var errorDescription: String? {
        func size(_ bytes: Int64) -> String { ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file) }
        return switch self {
        case .cannotWrite(let folder, let reason):
            "Nothing can be saved in \(folder): \(reason) Choose another folder in Export."
        case .notAllowed(let folder):
            "macOS does not let HorizonGlass save in \(folder). Allow it in System Settings › Privacy & Security › Files & Folders, or choose another folder in Export."
        case .diskFull(let needed, let free):
            "Not enough disk space: drawing needs \(size(needed)) for a moment, and \(size(free)) is free. Choose fewer pictures or free some space."
        case .folderFull(let folder, let needed, let free):
            "Not enough space in \(folder): the wallpaper can take up to \(size(needed)), and \(size(free)) is free. Choose another folder in Export or free some space."
        case .frame(let index, let reason):
            "Picture \(index + 1) could not be drawn: \(reason) Nothing was saved."
        case .encoder(let reason):
            "macOS could not write the wallpaper file: \(reason). Nothing was saved."
        case .verification(let reason):
            "The finished file did not pass its check: \(reason). It was removed."
        case .cancelled:
            "Cancelled."
        }
    }

    /// What the app can open to help with it.
    public enum Remedy: Sendable { case chooseFolder, privacySettings }
    public var remedy: Remedy? {
        switch self {
        case .cannotWrite, .folderFull: .chooseFolder
        case .notAllowed: .privacySettings
        default: nil
        }
    }

    static func shown(_ folder: URL) -> String { (folder.path as NSString).abbreviatingWithTildeInPath }

    /// A file system error about `folder`, told apart by cause.
    static func writing(to folder: URL, _ error: Error) -> PackError {
        var codes: [Int32] = []
        var next: NSError? = error as NSError
        while let e = next {
            if e.domain == NSPOSIXErrorDomain { codes.append(Int32(e.code)) }
            next = e.userInfo[NSUnderlyingErrorKey] as? NSError
        }
        let path = shown(folder)
        // EPERM is macOS's privacy protection refusing; EACCES is ordinary file permissions.
        if codes.contains(EPERM) { return .notAllowed(folder: path) }
        if codes.contains(EACCES) { return .cannotWrite(folder: path, reason: "you do not have permission to change it.") }
        if codes.contains(EROFS) { return .cannotWrite(folder: path, reason: "the disk is read-only.") }
        if codes.contains(ENOTDIR) { return .cannotWrite(folder: path, reason: "part of that path is a file.") }
        return .cannotWrite(folder: path, reason: error.localizedDescription)
    }
}
