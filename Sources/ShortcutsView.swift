import SwiftUI

extension Notification.Name {
    // Posted by Help > Keyboard Shortcuts; ContentView shows the overview.
    static let showShortcuts = Notification.Name("FalarioShowShortcuts")
}

// Overview of keyboard shortcuts and other controls (Help menu). The full
// user guide is docs/USER_GUIDE.md; keep both in sync. Use only keys that
// exist on every keyboard layout (no [ ] { } etc., which need ⌥ on Swiss and
// German keyboards).
struct ShortcutsView: View {
    @Environment(\.dismiss) private var dismiss

    private let shortcuts: [(key: String, action: LocalizedStringKey)] = [
        ("Space", "Play / pause"),
        ("←", "Previous section"),
        ("→", "Next section"),
        ("⌥↑", "Faster"),
        ("⌥↓", "Slower"),
        ("Z", "Zoom to text on / off"),
        ("⌘O", "Open a PDF"),
    ]

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Keyboard Shortcuts")
                .font(.headline)
            Grid(alignment: .leading, horizontalSpacing: 16, verticalSpacing: 6) {
                ForEach(shortcuts, id: \.key) { shortcut in
                    GridRow {
                        Text(verbatim: shortcut.key)
                            .font(.system(.body, design: .monospaced))
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(Color.secondary.opacity(0.15), in: RoundedRectangle(cornerRadius: 4))
                        Text(shortcut.action)
                    }
                }
            }
            Divider()
            Text("Media keys, headphone buttons, Control Centre and the Touch Bar also control playback. Click into the text to start reading there.")
                .font(.callout)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            HStack {
                Spacer()
                Button("OK") { dismiss() }
                    .keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(width: 400)
    }
}
