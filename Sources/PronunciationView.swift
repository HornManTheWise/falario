import SwiftUI

extension Notification.Name {
    // Posted by the settings popover; ContentView shows the editor.
    static let showPronunciation = Notification.Name("FalarioShowPronunciation")
}

// Editor for the user's own spoken forms (settings > Pronunciation…).
struct PronunciationView: View {
    @ObservedObject var vm: PDFViewModel
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Pronunciation")
                .font(.headline)
            Text("Words are replaced before they are spoken; the highlight is not affected. Upper and lower case count. Units and common abbreviations are built in; your entries take precedence.")
                .font(.callout)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            List {
                ForEach($vm.pronunciationEntries) { $entry in
                    HStack(spacing: 8) {
                        TextField("Word", text: $entry.word)
                            .frame(width: 150)
                        Image(systemName: "arrow.right")
                            .foregroundStyle(.secondary)
                        TextField("Spoken as", text: $entry.spoken)
                        Button {
                            vm.pronunciationEntries.removeAll { $0.id == entry.id }
                        } label: {
                            Image(systemName: "minus.circle")
                        }
                        .buttonStyle(.plain)
                        .help("Remove")
                    }
                    .textFieldStyle(.roundedBorder)
                }
                if vm.pronunciationEntries.isEmpty {
                    Text("No entries yet.")
                        .foregroundStyle(.secondary)
                }
            }
            .frame(minHeight: 180)

            HStack {
                Button {
                    vm.pronunciationEntries.append(PronunciationEntry())
                } label: {
                    Label("Add a word", systemImage: "plus")
                }
                Spacer()
                Button("OK") { dismiss() }
                    .keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(width: 480, height: 380)
    }
}
