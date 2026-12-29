import Combine
import Sparkle
import SwiftUI

// In-app updates with Sparkle: a daily check, installation at the press of a
// button or, if chosen, automatically. The feed (SUFeedURL) is the appcast
// that CI publishes for every release; an update is only installed when its
// EdDSA signature matches SUPublicEDKey. While the repository is private the
// feed cannot be read: automatic checks stay quiet.
@MainActor
final class AppUpdater: ObservableObject {
    static let shared = AppUpdater()

    @Published private(set) var canCheckForUpdates = false
    @Published private(set) var installsAutomatically = false

    private let controller: SPUStandardUpdaterController

    private init() {
        // Without a public key Sparkle would refuse to start and say so in
        // an alert; leave it stopped, which disables the menu item.
        let key = Bundle.main.object(forInfoDictionaryKey: "SUPublicEDKey") as? String ?? ""
        controller = SPUStandardUpdaterController(
            startingUpdater: !key.isEmpty, updaterDelegate: nil, userDriverDelegate: nil)
        controller.updater.publisher(for: \.canCheckForUpdates)
            .assign(to: &$canCheckForUpdates)
        controller.updater.publisher(for: \.automaticallyDownloadsUpdates)
            .assign(to: &$installsAutomatically)
    }

    func checkForUpdates() {
        controller.updater.checkForUpdates()
    }

    func setInstallsAutomatically(_ on: Bool) {
        // Installing automatically needs the automatic check.
        if on { controller.updater.automaticallyChecksForUpdates = true }
        controller.updater.automaticallyDownloadsUpdates = on
    }
}

// Help > Check for Updates…; a view of its own so that the menu item is
// enabled and disabled as the updater changes.
struct CheckForUpdatesButton: View {
    @ObservedObject var updater: AppUpdater

    var body: some View {
        Button("Check for Updates…") { updater.checkForUpdates() }
            .disabled(!updater.canCheckForUpdates)
    }
}
