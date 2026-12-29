import SwiftUI

/// Falario has a single window, so closing it quits the app.
final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationWillFinishLaunching(_ notification: Notification) {
        _ = EventLog.shared
        CrashDiagnostics.shared.start()
    }

    func applicationWillTerminate(_ notification: Notification) {
        EventLog.shared.markCleanExit()
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        true
    }
}

@main
struct FalarioApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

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
                Button("Show Log in Finder") {
                    NSWorkspace.shared.activateFileViewerSelecting([EventLog.shared.fileURL])
                }
                CheckForUpdatesButton(updater: updater)
            }
        }
    }
}
