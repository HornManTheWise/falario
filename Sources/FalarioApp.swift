import SwiftUI

@main
struct FalarioApp: App {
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
                Button("Report a Problem…") {
                    NotificationCenter.default.post(name: .reportProblem, object: nil)
                }
            }
        }
    }
}
