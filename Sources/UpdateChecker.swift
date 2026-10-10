import AppKit
import Foundation

extension Notification.Name {
    // Posted by Help > Check for Updates…; ContentView runs the check.
    static let checkForUpdates = Notification.Name("FalarioCheckForUpdates")
}

// Looks for a newer release on GitHub (the releases CI publishes), once a
// day quietly and on request. It only points at the download: installing
// in the app needs signed builds (Sparkle, roadmap 0.9). While the
// repository is private the API answers 404 and the check stays quiet.
@MainActor
final class UpdateChecker: ObservableObject {
    // A newer release than the running one.
    @Published private(set) var available: UpdateRelease?
    // Outcome of a manual check that shows no banner, for an alert.
    @Published var message: String?

    nonisolated static let releasesURL = URL(string:
        "https://api.github.com/repos/\(ProblemReport.repository)/releases?per_page=10")!
    private static let lastCheckKey = "lastUpdateCheck"
    private static let dismissedKey = "dismissedUpdateVersion"

    static var currentVersion: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0"
    }

    // Quiet check at most once a day; a release the user put off stays
    // hidden until the next one.
    func checkIfDue() {
        let last = UserDefaults.standard.object(forKey: Self.lastCheckKey) as? Date ?? .distantPast
        guard Date().timeIntervalSince(last) > 20 * 3600 else { return }
        Task { await check(manual: false) }
    }

    func check(manual: Bool) async {
        UserDefaults.standard.set(Date(), forKey: Self.lastCheckKey)
        let current = Self.currentVersion
        do {
            guard let latest = try await Self.latestRelease() else { throw UpdateError.unavailable }
            if Self.isNewer(latest.version, than: current) {
                let dismissed = UserDefaults.standard.string(forKey: Self.dismissedKey)
                if manual || dismissed != latest.version { available = latest }
            } else {
                available = nil
                if manual { message = String(localized: "Falario \(current) is up to date.") }
            }
        } catch {
            if manual { message = String(localized: "Could not check for updates.") }
        }
    }

    // Hides the banner for this release.
    func dismiss() {
        if let version = available?.version {
            UserDefaults.standard.set(version, forKey: Self.dismissedKey)
        }
        available = nil
    }

    func open(_ release: UpdateRelease) {
        NSWorkspace.shared.open(release.download ?? release.page)
    }

    // "0.3" is newer than "0.2.1"; compared number by number.
    nonisolated static func isNewer(_ version: String, than current: String) -> Bool {
        let a = version.split(separator: ".").map { Int($0) ?? 0 }
        let b = current.split(separator: ".").map { Int($0) ?? 0 }
        for i in 0..<max(a.count, b.count) {
            let x = i < a.count ? a[i] : 0
            let y = i < b.count ? b[i] : 0
            if x != y { return x > y }
        }
        return false
    }

    // The newest published release (prereleases included: that is what the
    // CI makes while the app is in development); nil without one.
    private nonisolated static func latestRelease() async throws -> UpdateRelease? {
        var request = URLRequest(url: releasesURL)
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        let (data, response) = try await URLSession.shared.data(for: request)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw UpdateError.unavailable }
        let releases = try JSONDecoder().decode([GitHubRelease].self, from: data)
        guard let latest = releases.first(where: { !$0.draft }) else { return nil }
        let version = latest.tagName.hasPrefix("v") ? String(latest.tagName.dropFirst()) : latest.tagName
        let dmg = latest.assets.first { $0.name.lowercased().hasSuffix(".dmg") }?.browserDownloadURL
        return UpdateRelease(version: version, page: latest.htmlURL, download: dmg)
    }
}

struct UpdateRelease: Sendable {
    let version: String
    let page: URL
    let download: URL?
}

private enum UpdateError: Error {
    case unavailable
}

// The fields used from GitHub's releases API.
private struct GitHubRelease: Decodable {
    struct Asset: Decodable {
        let name: String
        let browserDownloadURL: URL
        enum CodingKeys: String, CodingKey {
            case name
            case browserDownloadURL = "browser_download_url"
        }
    }
    let tagName: String
    let htmlURL: URL
    let draft: Bool
    let assets: [Asset]
    enum CodingKeys: String, CodingKey {
        case tagName = "tag_name"
        case htmlURL = "html_url"
        case draft, assets
    }
}
