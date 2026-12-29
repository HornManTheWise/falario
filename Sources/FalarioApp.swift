import SwiftUI

@main
struct FalarioApp: App {
    // Created at launch, so that Sparkle starts its schedule right away.
    @StateObject private var updater = AppUpdater.shared

    var body: some Scene {
        WindowGroup {
            ContentView()
                .frame(minWidth: 700, minHeight: 500)
        }
        .commands {
            CommandGroup(replacing: .newItem) {}
            CommandGroup(after: .help) {
                Button("Keyboard Shortcuts") {
                    NotificationCenter.default.post(name: .showShortcuts, object: nil)
                }
                Button("Voice Benchmark…") {
                    NotificationCenter.default.post(name: .showVoiceBenchmark, object: nil)
                }
                Button("Report a Problem…") {
                    NotificationCenter.default.post(name: .reportProblem, object: nil)
                }
                CheckForUpdatesButton(updater: updater)
            }
        }
    }
}
