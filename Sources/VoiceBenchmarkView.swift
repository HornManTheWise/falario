import AppKit
import SwiftUI

extension Notification.Name {
    // Posted by Help > Voice Benchmark…; ContentView shows the sheet.
    static let showVoiceBenchmark = Notification.Name("FalarioShowVoiceBenchmark")
}

// Runs the voice benchmark and shows the last result on this Mac.
struct VoiceBenchmarkView: View {
    @ObservedObject var vm: PDFViewModel
    // Observed so the sheet follows the Kokoro download.
    @ObservedObject var model: KokoroModel
    @StateObject private var benchmark = VoiceBenchmark()
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Voice Benchmark")
                .font(.headline)
            Text("Measures how fast the voices speak on this Mac and recommends one for each language. Nothing is played, and it can take a few minutes. For a fair result, close other demanding apps and plug in a MacBook.")
                .font(.callout)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            if let step = benchmark.step {
                ProgressView(value: benchmark.progress) {
                    switch step {
                    case .loadingKokoro: Text("Preparing…").font(.caption)
                    case .voice(let name): Text("Measuring \(name)…").font(.caption)
                    }
                }
            } else if model.state != .installed {
                // Download prompt and progress; without it only the macOS
                // voices are measured.
                KokoroSettingsView(vm: vm, model: model)
            }

            if let report = benchmark.report, !benchmark.isRunning {
                Divider()
                results(report)
            }

            HStack {
                if benchmark.isRunning {
                    Button("Cancel") { benchmark.cancel() }
                } else {
                    Button("Start") { benchmark.start(with: vm) }
                        .disabled(isInstallingKokoro)
                    if let report = benchmark.report {
                        Button("Copy Results") {
                            NSPasteboard.general.clearContents()
                            NSPasteboard.general.setString(report.text, forType: .string)
                        }
                    }
                }
                Spacer()
                Button("Close") { dismiss() }
                    .keyboardShortcut(.cancelAction)
            }
        }
        .padding(20)
        .frame(width: 600)
        .onDisappear { benchmark.cancel() }
    }

    // A download or extraction would distort the measurement.
    private var isInstallingKokoro: Bool {
        switch model.state {
        case .downloading, .extracting: return true
        case .notInstalled, .installed, .failed: return false
        }
    }

    @ViewBuilder
    private func results(_ report: VoiceBenchmarkReport) -> some View {
        Text(verbatim: report.machine + " · " + report.date.formatted(date: .numeric, time: .shortened))
            .font(.caption)
            .foregroundStyle(.secondary)
        ScrollView {
            Grid(alignment: .leading, horizontalSpacing: 14, verticalSpacing: 6) {
                GridRow {
                    Text(verbatim: "")
                    Text("Language")
                    Text("Voice")
                    Text("First sentence")
                    Text("Speed")
                    Text("Rating")
                }
                .font(.caption)
                .foregroundStyle(.secondary)
                ForEach(report.results) { result in
                    row(result, isRecommended: report.recommended(for: result.language)?.id == result.id)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .frame(height: 260)
        Text("✓ marks the recommended voice. First sentence: the wait before reading starts. Speed: how many times faster than playback the voice is generated; below 2× there can be gaps between sentences.")
            .font(.caption)
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
    }

    private func row(_ result: VoiceBenchmarkResult, isRecommended: Bool) -> some View {
        GridRow {
            Image(systemName: "checkmark.circle.fill")
                .foregroundStyle(.green)
                .opacity(isRecommended ? 1 : 0)
                .accessibilityLabel(Text("Recommended"))
                .accessibilityHidden(!isRecommended)
            Text(verbatim: Locale.current.localizedString(forLanguageCode: result.language) ?? result.language)
            Text(verbatim: result.voiceName)
                .lineLimit(1)
            Text(verbatim: Self.number(result.startDelay, "%.1f s"))
                .monospacedDigit()
            Text(verbatim: Self.number(result.realTimeFactor.map { 1 / max($0, 0.001) }, "%.1f×"))
                .monospacedDigit()
            rating(result.rating)
        }
        .fontWeight(isRecommended ? .semibold : .regular)
    }

    private func rating(_ rating: VoiceBenchmarkResult.Rating?) -> some View {
        switch rating {
        case .smooth: return Text("Smooth").foregroundColor(.green)
        case .gaps: return Text("Gaps possible").foregroundColor(.orange)
        case .tooSlow: return Text("Too slow").foregroundColor(.red)
        case nil: return Text("Not measured").foregroundColor(.secondary)
        }
    }

    private static func number(_ value: Double?, _ format: String) -> String {
        value.map { String(format: format, locale: .current, $0) } ?? "–"
    }
}
