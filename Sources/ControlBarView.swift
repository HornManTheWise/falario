import AppKit
import SwiftUI

struct ControlBarView: View {
    @ObservedObject var vm: PDFViewModel
    @State private var showSettings = false

    var body: some View {
        HStack(spacing: 16) {
            // Transport
            HStack(spacing: 8) {
                Button(action: vm.skipBack) {
                    Image(systemName: "backward.fill").font(.title3)
                }
                .buttonStyle(.plain)
                .disabled(vm.currentChunkIndex == 0)
                .keyboardShortcut(.leftArrow, modifiers: [])

                Button(action: vm.togglePlayPause) {
                    Image(systemName: vm.isPlaying ? "pause.circle.fill" : "play.circle.fill")
                        .font(.system(size: 38))
                        .symbolRenderingMode(.hierarchical)
                }
                .buttonStyle(.plain)
                .disabled(vm.chunks.isEmpty)
                .keyboardShortcut(.space, modifiers: [])

                Button(action: vm.stop) {
                    Image(systemName: "stop.fill").font(.title3)
                }
                .buttonStyle(.plain)
                .disabled(!vm.isPlaying && vm.currentChunkIndex == 0)

                Button(action: vm.skipForward) {
                    Image(systemName: "forward.fill").font(.title3)
                }
                .buttonStyle(.plain)
                .disabled(vm.currentChunkIndex >= vm.chunks.count - 1)
                .keyboardShortcut(.rightArrow, modifiers: [])

                Button { vm.zoomToText.toggle() } label: {
                    Image(systemName: "text.magnifyingglass").font(.title3)
                        .foregroundStyle(vm.zoomToText ? Color.accentColor : Color.secondary)
                }
                .buttonStyle(.plain)
                .padding(.leading, 6)
                .help("Zoom to Text")
            }

            Divider().frame(height: 28)

            // Speed
            HStack(spacing: 6) {
                Image(systemName: "gauge.with.dots.needle.0percent")
                    .foregroundStyle(.secondary).font(.caption)
                Slider(value: $vm.speed, in: 0.5...2.0, step: 0.25)
                    .frame(width: 100)
                Text(String(format: "%.2gx", vm.speed))
                    .monospacedDigit().font(.caption)
                    .frame(width: 28, alignment: .leading)
                    .foregroundStyle(.secondary)
            }

            // Pause between paragraphs
            HStack(spacing: 6) {
                Image(systemName: "paragraphsign")
                    .foregroundStyle(.secondary).font(.caption)
                Slider(value: $vm.paragraphPause, in: 0...2, step: 0.1)
                    .frame(width: 80)
                Text(String(format: "%.1f s", vm.paragraphPause))
                    .monospacedDigit().font(.caption)
                    .frame(width: 34, alignment: .leading)
                    .foregroundStyle(.secondary)
            }
            .help("Pause between paragraphs")

            Spacer()

            // Progress
            if !vm.chunks.isEmpty {
                Text("\(vm.currentChunkIndex + 1) / \(vm.chunks.count)")
                    .font(.caption).foregroundStyle(.secondary).monospacedDigit()
            }

            // Current voice label
            if let voiceID = vm.selectedVoiceID,
               let voice = vm.filteredVoices.first(where: { $0.id == voiceID }) {
                Text(voice.name)
                    .font(.caption).foregroundStyle(.secondary)
            }

            #if DEBUG
            Button(action: vm.copyPageDiagnostics) {
                Image(systemName: "ladybug")
            }
            .buttonStyle(.plain)
            .disabled(vm.pdfDocument == nil)
            .help(Text(verbatim: "Copy figure diagnostics for the current page"))

            if !vm.debugClickInfo.isEmpty {
                Text(vm.debugClickInfo)
                    .font(.caption2).foregroundStyle(.red)
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .frame(maxWidth: 300)
            }
            #endif

            // Settings
            Button { showSettings.toggle() } label: {
                Image(systemName: "gearshape")
            }
            .buttonStyle(.plain)
            .popover(isPresented: $showSettings, arrowEdge: .top) {
                SettingsPopoverView(vm: vm)
            }

            Text(verbatim: AppVersion.label)
                .font(.caption2)
                .foregroundStyle(.tertiary)
                .textSelection(.enabled)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
    }
}

// MARK: - Version

enum AppVersion {
    // "0.1 (5) · 0ac13a6 · 03.10.2026 10:42": version, build number (commit
    // count) and git commit (both embedded by a build script, "+" for
    // uncommitted changes), and build time of the executable.
    static let label: String = {
        let info = Bundle.main.infoDictionary ?? [:]
        let version = info["CFBundleShortVersionString"] as? String ?? "?"
        let build = info["CFBundleVersion"] as? String ?? "?"
        var parts = ["\(version) (\(build))"]
        if let commit = info["FalarioCommit"] as? String, !commit.isEmpty {
            parts.append(commit)
        }
        if let path = Bundle.main.executableURL?.path,
           let built = (try? FileManager.default.attributesOfItem(atPath: path))?[.modificationDate] as? Date {
            let formatter = DateFormatter()
            formatter.dateFormat = "dd.MM.yyyy HH:mm"
            parts.append(formatter.string(from: built))
        }
        return parts.joined(separator: " · ")
    }()
}

// MARK: - Settings Popover

struct SettingsPopoverView: View {
    @ObservedObject var vm: PDFViewModel

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Speech")
                .font(.headline)

            // Engine picker — only show if Kokoro is reachable
            if vm.serverReachable {
                Picker("Engine", selection: $vm.engineType) {
                    ForEach(EngineType.allCases) { e in
                        Text(e.rawValue).tag(e)
                    }
                }
                .pickerStyle(.segmented)
            }

            if vm.engineType == .kokoro {
                Divider()

                VStack(alignment: .leading, spacing: 6) {
                    Text("Kokoro Voice").font(.subheadline).foregroundStyle(.secondary)
                    HStack {
                        Picker("Voice", selection: $vm.kokoroVoice) {
                            if vm.kokoroVoices.isEmpty {
                                Text(vm.kokoroVoice).tag(vm.kokoroVoice)
                            } else {
                                ForEach(vm.kokoroVoices, id: \.self) { v in
                                    Text(v).tag(v)
                                }
                            }
                        }
                        .pickerStyle(.menu)
                        .frame(maxWidth: 220)

                        Button {
                            Task { await vm.refreshKokoroVoices() }
                        } label: {
                            Image(systemName: "arrow.clockwise")
                        }
                        .buttonStyle(.plain)
                        .help("Reload voices")
                    }
                }
            }

            if vm.engineType == .macOS {
                Divider()

                // Language selection
                VStack(alignment: .leading, spacing: 6) {
                    Text("Language").font(.subheadline).foregroundStyle(.secondary)

                    Picker("Language", selection: Binding(
                        get: { vm.manualLanguage ?? "__auto__" },
                        set: { vm.manualLanguage = $0 == "__auto__" ? nil : $0 }
                    )) {
                        Text(autoLanguageLabel).tag("__auto__")
                        Divider()
                        ForEach(vm.availableLanguages, id: \.code) { lang in
                            Text(lang.name).tag(lang.code)
                        }
                    }
                    .pickerStyle(.menu)
                    .frame(maxWidth: 300)
                }

                Divider()

                // Voice selection (filtered by language)
                VStack(alignment: .leading, spacing: 6) {
                    Text("Voice").font(.subheadline).foregroundStyle(.secondary)

                    if !vm.filteredVoices.contains(where: { $0.tier == .premium }) {
                        HStack(spacing: 8) {
                            Image(systemName: "exclamationmark.triangle.fill")
                                .foregroundStyle(.orange)
                            VStack(alignment: .leading, spacing: 4) {
                                Text("No premium voices for this language")
                                    .font(.caption).bold()
                                Button("Download voices…") {
                                    openVoiceSettings()
                                }
                                .font(.caption)
                            }
                        }
                        .padding(8)
                        .background(.orange.opacity(0.1))
                        .cornerRadius(8)
                    }

                    HStack {
                        Picker("Voice", selection: $vm.selectedVoiceID) {
                            ForEach(vm.filteredVoices) { v in
                                Text("\(v.name) – \(v.tier.label)")
                                    .foregroundStyle(tierColor(v.tier))
                                    .tag(Optional(v.id))
                            }
                        }
                        .pickerStyle(.menu)
                        .frame(maxWidth: 280)

                        Button(action: vm.refreshVoices) {
                            Image(systemName: "arrow.clockwise")
                        }
                        .buttonStyle(.plain)
                        .help("Reload voices")
                    }
                }
            }
        }
        .padding(20)
        .frame(minWidth: 320)
    }

    private var autoLanguageLabel: String {
        if let lang = vm.detectedLanguage,
           let name = Locale.current.localizedString(forLanguageCode: lang) {
            return String(localized: "Automatic (\(name))")
        }
        return String(localized: "Automatic")
    }

    private func tierColor(_ tier: VoiceTier) -> Color {
        switch tier {
        case .premium:  return .green
        case .enhanced: return .blue
        case .compact:  return .orange
        case .other:    return .secondary
        }
    }

    private func openVoiceSettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.Accessibility-Settings.extension") {
            NSWorkspace.shared.open(url)
        }
    }
}
