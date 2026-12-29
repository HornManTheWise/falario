import AppKit
import PDFKit
import SwiftUI

extension Notification.Name {
    // Posted by Help > Report a Problem; ContentView shows the report sheet.
    static let reportProblem = Notification.Name("FalarioReportProblem")
}

// Problem reports become a pre-filled new GitHub issue that the user reviews
// and submits in the browser, so the app holds no token.
enum ProblemReport {
    // Issues here are public: a report must never carry document files.
    static let repository = "HornManTheWise/falario"
    // Longer links risk being rejected; the diagnostics then go via the
    // clipboard.
    private static let maxURLLength = 7000

    static func title(for comment: String) -> String {
        let firstLine = comment.split(whereSeparator: \.isNewline).first.map(String.init) ?? ""
        let summary = firstLine.count > 60 ? String(firstLine.prefix(60)) + "…" : firstLine
        return "Problem report: " + (summary.isEmpty ? AppVersion.label : summary)
    }

    // Issue text, in English whatever the UI language.
    static func body(comment: String, environment: String, diagnostics: String?) -> String {
        let trimmed = comment.trimmingCharacters(in: .whitespacesAndNewlines)
        var body = "### What happened\n\n" + (trimmed.isEmpty ? "_No comment._" : trimmed) + "\n\n"
        body += "### Environment\n\n```text\n" + environment + "\n```\n"
        if let diagnostics {
            body += "\n" + diagnosticsSection(diagnostics)
        }
        return body
    }

    private static func diagnosticsSection(_ diagnostics: String) -> String {
        "### Diagnostics\n\n```text\n" + diagnostics + "```\n"
    }

    // Opens the new-issue page in the browser.
    @MainActor
    static func open(comment: String, environment: String, diagnostics: String?) {
        let issueTitle = title(for: comment)
        if let url = issueURL(title: issueTitle, body: body(comment: comment, environment: environment,
                                                     diagnostics: diagnostics)),
           url.absoluteString.count <= maxURLLength {
            NSWorkspace.shared.open(url)
            return
        }
        // Too long for a link: the diagnostics go to the clipboard and the
        // issue asks for them to be pasted.
        var short = body(comment: String(comment.prefix(2000)), environment: environment, diagnostics: nil)
        if let diagnostics {
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(diagnosticsSection(diagnostics), forType: .string)
            short += "\n_Falario copied the diagnostics to the clipboard: replace this line with them (⌘V)._\n"
        }
        if let url = issueURL(title: issueTitle, body: short) {
            NSWorkspace.shared.open(url)
        }
    }

    private static func issueURL(title: String, body: String) -> URL? {
        // Encode everything but unreserved ASCII; URLComponents would leave
        // "+" (read as a space) and non-ASCII letters alone.
        let unreserved = CharacterSet(charactersIn:
            "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-._~")
        guard let t = title.addingPercentEncoding(withAllowedCharacters: unreserved),
              let b = body.addingPercentEncoding(withAllowedCharacters: unreserved) else { return nil }
        return URL(string: "https://github.com/\(repository)/issues/new?title=\(t)&body=\(b)")
    }
}

struct ProblemReportView: View {
    @ObservedObject var vm: PDFViewModel
    @Environment(\.dismiss) private var dismiss
    @State private var comment = ""
    @State private var includeDiagnostics = true
    // Page text may be copyrighted or personal: off unless the user opts in.
    @AppStorage("reportIncludesPageText") private var includePageText = false
    // Computed once per toggle change, not per keystroke.
    @State private var diagnostics: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Report a Problem")
                .font(.headline)
            Text("What happened, and what did you expect?")
                .font(.subheadline)
                .foregroundStyle(.secondary)
            TextEditor(text: $comment)
                .font(.body)
                .frame(minHeight: 100)
                .overlay(RoundedRectangle(cornerRadius: 4).stroke(Color.secondary.opacity(0.3)))

            Toggle("Include diagnostics for the current page", isOn: $includeDiagnostics)
                .disabled(vm.pdfDocument == nil)
            Toggle("Include page text", isOn: $includePageText)
                .disabled(!includeDiagnostics || vm.pdfDocument == nil)
                .padding(.leading, 20)

            DisclosureGroup("Preview") {
                ScrollView {
                    Text(verbatim: ProblemReport.body(comment: comment, environment: vm.environmentSummary,
                                                      diagnostics: diagnostics))
                        .font(.system(.caption, design: .monospaced))
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .frame(height: 180)
            }

            Text("The report opens as a new issue on GitHub, where everyone can read it, so leave out anything private. Nothing is sent until you submit it there; you need a GitHub account.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            HStack {
                Spacer()
                Button("Cancel") { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button("Open on GitHub") {
                    ProblemReport.open(comment: comment, environment: vm.environmentSummary,
                                       diagnostics: diagnostics)
                    dismiss()
                }
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(width: 520)
        .onAppear(perform: refreshDiagnostics)
        .onChange(of: includeDiagnostics) { _ in refreshDiagnostics() }
        .onChange(of: includePageText) { _ in refreshDiagnostics() }
    }

    private func refreshDiagnostics() {
        diagnostics = includeDiagnostics && vm.pdfDocument != nil
            ? vm.pageDiagnostics(includeText: includePageText)
            : nil
    }
}
