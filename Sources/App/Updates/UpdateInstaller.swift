import AppKit
import CryptoKit
import Security
import WallpaperConfig

/// Installs a release over the running app: downloads the zip, checks it against its .sha256, unpacks it
/// on the app's own volume, checks that it is signed with the same certificate as this copy, swaps it in
/// and starts it. Files an app downloads itself carry no quarantine flag, so the new version opens
/// without Open Anyway.
enum UpdateInstaller {
    typealias Failure = UpdateCheck.Failure

    /// Why this copy cannot replace itself, or nil if it can.
    static let blocker: String? = {
        let app = Bundle.main.bundleURL, manager = FileManager.default
        if app.path.contains("/AppTranslocation/") { return "Move HorizonGlass to Applications to install updates from here." }
        guard ownRequirement() != nil else { return "This copy is signed ad-hoc, so it cannot check an update’s signature." }
        guard manager.isWritableFile(atPath: app.deletingLastPathComponent().path), manager.isWritableFile(atPath: app.path) else {
            return "HorizonGlass has no permission to replace itself in \(app.deletingLastPathComponent().path)."
        }
        return nil
    }()

    static func install(version: String, zip: URL, checksum: URL, status: @MainActor (String) -> Void) async throws {
        let app = Bundle.main.bundleURL, manager = FileManager.default
        // A folder on the app's volume, so that the swap is a rename.
        let work = try manager.url(for: .itemReplacementDirectory, in: .userDomainMask, appropriateFor: app, create: true)
        defer { try? manager.removeItem(at: work) }

        await status("Downloading \(version)…")
        let (downloaded, response) = try await URLSession.shared.download(from: zip)
        try check(response)
        let archive = work.appendingPathComponent("update.zip")
        try manager.moveItem(at: downloaded, to: archive)
        let (sum, sumResponse) = try await URLSession.shared.data(from: checksum)
        try check(sumResponse)
        let expected = String(decoding: sum, as: UTF8.self).split(separator: " ").first.map { $0.lowercased() } ?? ""
        let actual = SHA256.hash(data: try Data(contentsOf: archive, options: .mappedIfSafe)).map { String(format: "%02x", $0) }.joined()
        guard actual == expected else { throw Failure("The download does not match its checksum.") }

        await status("Installing \(version)…")
        let new = try await Task.detached { try unpackAndVerify(archive, into: work, version: version) }.value
        _ = try manager.replaceItemAt(app, withItemAt: new)
        Log.write("update: installed \(version), starting it")
    }

    /// Waits for this process to end, then opens the app again with the options this copy was started with.
    /// A normal launch has none. A test keeps its own folders that way.
    @MainActor static func relaunch() {
        let shell = Process()
        shell.executableURL = URL(fileURLWithPath: "/bin/sh")
        shell.arguments = ["-c", "while kill -0 \(getpid()) 2>/dev/null; do sleep 0.2; done; exec /usr/bin/open \"$0\" --args \"$@\"", Bundle.main.bundlePath]
            + CommandLine.arguments.dropFirst()
        do { try shell.run() } catch { Log.write("update: could not start the new version: \(error.localizedDescription)") }
        NSApp.terminate(nil)
    }

    private static func unpackAndVerify(_ archive: URL, into work: URL, version: String) throws -> URL {
        let folder = work.appendingPathComponent("unpacked")
        let ditto = Process()
        ditto.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
        ditto.arguments = ["-x", "-k", archive.path, folder.path]
        try ditto.run()
        ditto.waitUntilExit()
        // The user may have renamed their copy, so take the name from the archive's contents.
        let app = try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil).first { $0.pathExtension == "app" }
        guard ditto.terminationStatus == 0, let app, let info = Bundle(url: app)?.infoDictionary else {
            throw Failure("The download has no app in it.")
        }
        guard info["CFBundleIdentifier"] as? String == Bundle.main.bundleIdentifier, info["CFBundleShortVersionString"] as? String == version else {
            throw Failure("The download is not HorizonGlass \(version).")
        }
        guard let requirement = ownRequirement() else { throw Failure("This copy cannot check signatures.") }
        var code: SecStaticCode?
        var status = SecStaticCodeCreateWithPath(app as CFURL, [], &code)
        if status == errSecSuccess, let code {
            let flags = SecCSFlags(rawValue: kSecCSCheckAllArchitectures | kSecCSStrictValidate | kSecCSCheckNestedCode)
            status = SecStaticCodeCheckValidity(code, flags, requirement)
        }
        guard status == errSecSuccess else {
            Log.write("update: signature check failed: \(status)")
            throw Failure("The download is not signed with the HorizonGlass release certificate.")
        }
        // Unpacked files inherit the archive's quarantine flag. Ours has none, but make sure.
        removexattr(app.path, "com.apple.quarantine", XATTR_NOFOLLOW)
        for case let file as String in FileManager.default.enumerator(atPath: app.path) ?? .init() {
            removexattr(app.appendingPathComponent(file).path, "com.apple.quarantine", XATTR_NOFOLLOW)
        }
        return app
    }

    /// This app's designated requirement. nil if it is signed ad-hoc: the requirement is then its own
    /// hash, which no other build can meet.
    private static func ownRequirement() -> SecRequirement? {
        var code: SecCode?
        var staticCode: SecStaticCode?
        var info: CFDictionary?
        var requirement: SecRequirement?
        guard SecCodeCopySelf([], &code) == errSecSuccess, let code,
              SecCodeCopyStaticCode(code, [], &staticCode) == errSecSuccess, let staticCode,
              SecCodeCopySigningInformation(staticCode, SecCSFlags(rawValue: kSecCSSigningInformation), &info) == errSecSuccess,
              let flags = (info as? [String: Any])?[kSecCodeInfoFlags as String] as? UInt32,
              flags & SecCodeSignatureFlags.adhoc.rawValue == 0,
              SecCodeCopyDesignatedRequirement(staticCode, [], &requirement) == errSecSuccess
        else { return nil }
        return requirement
    }

    private static func check(_ response: URLResponse) throws {
        if let http = response as? HTTPURLResponse, http.statusCode != 200 { throw Failure("The download failed (HTTP \(http.statusCode)).") }
    }
}
