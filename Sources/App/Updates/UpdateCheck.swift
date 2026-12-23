import Foundation
import Observation
import WallpaperConfig

/// Asks GitHub for the latest release at launch and once a day, unless switched off. One request to the
/// public releases API, with nothing about the user or the Mac in it. Drafts and pre-releases are
/// ignored. Installing is UpdateInstaller's job.
@MainActor
@Observable
final class UpdateCheck {
    struct Release: Equatable {
        let version: String
        let page: URL
        /// The zip and its .sha256, if the release has them.
        let zip: URL?
        let checksum: URL?
    }

    enum Install: Equatable {
        case idle
        case working(String)
        case failed(String)
    }

    /// A newer release than this build, if the last check found one.
    var available: Release?
    private(set) var lastChecked: Date?
    private(set) var lastError: String?
    private(set) var checking = false
    var install = Install.idle
    /// Hides the panel's row until the next launch.
    var dismissed = false

    let currentVersion: String
    private let feed: URL?
    private let installsAtOnce: Bool
    @ObservationIgnored private var timer: Timer?
    @ObservationIgnored private var isEnabled: () -> Bool = { false }

    init(options: LaunchOptions) {
        let info = Bundle.main.infoDictionary ?? [:]
        currentVersion = options.updateVersion ?? info["CFBundleShortVersionString"] as? String ?? "0"
        let repository = info["HGUpdateRepository"] as? String ?? ""
        feed = options.updateFeed ?? URL(string: "https://api.github.com/repos/\(repository)/releases/latest")
        installsAtOnce = options.installUpdate
    }

    /// Checks now, then every hour whether a day has passed.
    func start(isEnabled: @escaping () -> Bool) {
        self.isEnabled = isEnabled
        checkIfDue()
        timer = Timer.scheduledTimer(withTimeInterval: 3600, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.checkIfDue() }
        }
    }

    func checkIfDue() {
        guard isEnabled() else { return }
        if let lastChecked, Date.now.timeIntervalSince(lastChecked) < 23 * 3600 { return }
        Task { await check() }
    }

    func check() async {
        guard !checking, let feed else { return }
        checking = true
        defer { checking = false }
        var request = URLRequest(url: feed, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 30)
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        do {
            let (data, response) = try await URLSession.shared.data(for: request)
            if let http = response as? HTTPURLResponse, http.statusCode != 200 {
                // GitHub answers 404 until a first release exists.
                throw Failure(http.statusCode == 404 ? "No release has been published yet." : "GitHub answered with error \(http.statusCode).")
            }
            struct Asset: Decodable { let name: String; let browser_download_url: URL }
            struct Latest: Decodable { let tag_name: String; let html_url: URL; let draft: Bool; let prerelease: Bool; let assets: [Asset] }
            let latest = try JSONDecoder().decode(Latest.self, from: data)
            lastChecked = .now
            lastError = nil
            let version = latest.tag_name.hasPrefix("v") ? String(latest.tag_name.dropFirst()) : latest.tag_name
            func asset(_ suffix: String) -> URL? { latest.assets.first { $0.name == "HorizonGlass-\(version)-arm64.zip\(suffix)" }?.browser_download_url }
            let isNew = !latest.draft && !latest.prerelease && Version.isNewer(version, than: currentVersion)
            available = isNew ? Release(version: version, page: latest.html_url, zip: asset(""), checksum: asset(".sha256")) : nil
            Log.write("update check: latest \(version), this build \(currentVersion), \(isNew ? "update available" : "up to date")")
            if isNew && installsAtOnce { installAvailable() }
        } catch {
            lastError = error.localizedDescription
            Log.write("update check failed: \(error.localizedDescription)")
        }
    }

    /// Whether Install can work. If not, the interface links to the release page.
    var canInstall: Bool {
        guard let available, available.zip != nil, available.checksum != nil, UpdateInstaller.blocker == nil else { return false }
        if case .failed = install { return false }
        return true
    }

    func installAvailable() {
        guard let available, let zip = available.zip, let checksum = available.checksum, install == .idle else { return }
        if let blocker = UpdateInstaller.blocker {
            Log.write("update: cannot install \(available.version): \(blocker)")
            install = .failed(blocker)
            return
        }
        Task {
            do {
                try await UpdateInstaller.install(version: available.version, zip: zip, checksum: checksum) { self.install = .working($0) }
                UpdateInstaller.relaunch()
            } catch {
                Log.write("update: install of \(available.version) failed: \(error.localizedDescription)")
                install = .failed(error.localizedDescription)
            }
        }
    }

    struct Failure: LocalizedError {
        let errorDescription: String?
        init(_ message: String) { errorDescription = message }
    }
}
