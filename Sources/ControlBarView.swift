import AppKit
import SwiftUI

struct ControlBarView: View {
    @ObservedObject var vm: PDFViewModel
    // Observed so the voice label follows the Kokoro download.
    @ObservedObject var model: KokoroModel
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
                .keyboardShortcut("z", modifiers: [])
                .help("Zoom to Text")

                sleepTimerMenu
            }

            Divider().frame(height: 28)

            // Speed
            HStack(spacing: 6) {
                Image(systemName: "gauge.with.dots.needle.0percent")
                    .foregroundStyle(.secondary).font(.caption)
                Slider(value: $vm.speed, in: 0.5...2.0, step: 0.25)
                    .frame(width: 100)
                    .background {
                        // Keyboard shortcuts: ⌥↓ slower, ⌥↑ faster. Arrow keys
                        // exist on every layout; [ and ] need ⌥ on Swiss
                        // and German keyboards and would never fire.
                        Button { vm.speed = max(0.5, vm.speed - 0.25) } label: { EmptyView() }
                            .keyboardShortcut(.downArrow, modifiers: .option)
                            .opacity(0)
                        Button { vm.speed = min(2.0, vm.speed + 0.25) } label: { EmptyView() }
                            .keyboardShortcut(.upArrow, modifiers: .option)
                            .opacity(0)
                    }
                    .help("Speed (⌥↑ faster, ⌥↓ slower)")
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
            if vm.usesKokoro {
                Text(verbatim: "Kokoro · " + KokoroVoice.displayName(vm.effectiveKokoroVoice))
                    .font(.caption).foregroundStyle(.secondary)
            } else if let voiceID = vm.selectedVoiceID,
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
                SettingsPopoverView(vm: vm, model: vm.kokoroModel)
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
    // "0.1 beta (5) · 0ac13a6 · 03.10.2026 10:42": version, build number (commit
    // count) and git commit (both embedded by a build script, "+" for
    // uncommitted changes), and build time of the executable.
    static let label: String = {
        let info = Bundle.main.infoDictionary ?? [:]
        let version = info["CFBundleShortVersionString"] as? String ?? "?"
        let build = info["CFBundleVersion"] as? String ?? "?"
        // 0.x releases are public betas.
        let stage = version.hasPrefix("0.") ? " beta" : ""
        var parts = ["\(version)\(stage) (\(build))"]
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

extension ControlBarView {
    // Stops reading after a set time or at the end of the chapter; shows the
    // time left while running.
    var sleepTimerMenu: some View {
        HStack(spacing: 4) {
            Menu {
                Picker("Sleep Timer", selection: $vm.sleepTimer) {
                    Text("Off").tag(SleepTimer.off)
                    Text("End of Chapter").tag(SleepTimer.endOfChapter)
                    ForEach([15, 30, 45, 60], id: \.self) { minutes in
                        Text("\(minutes) Minutes").tag(SleepTimer.minutes(minutes))
                    }
                }
                .pickerStyle(.inline)
            } label: {
                Image(systemName: vm.sleepTimer == .off ? "moon" : "moon.fill")
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize()
            .help("Sleep Timer")

            if let deadline = vm.sleepDeadline {
                Text(deadline, style: .timer)
                    .font(.caption).monospacedDigit()
                    .foregroundStyle(.secondary)
            } else if vm.sleepTimer == .endOfChapter {
                Text("End of Chapter")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.leading, 6)
    }
}

// MARK: - Settings Popover

struct SettingsPopoverView: View {
    @ObservedObject var vm: PDFViewModel
    // Observed so the popover updates when the Kokoro download finishes.
    @ObservedObject var model: KokoroModel
    @ObservedObject private var updater = AppUpdater.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Speech")
                .font(.headline)

            Picker("Engine", selection: $vm.engineType) {
                Text(verbatim: "macOS").tag(EngineType.macOS)
                Text(verbatim: "Kokoro").tag(EngineType.kokoro)
            }
            .pickerStyle(.segmented)

            if vm.engineType == .kokoro {
                KokoroSettingsView(vm: vm, model: model)
            }

            Toggle("Read chapter numbers", isOn: $vm.readChapterNumbers)
            Toggle("Skip citations such as [12] or (Smith, 2020)", isOn: $vm.skipCitations)
            Toggle("Say units and abbreviations in full (kN, e.g.)", isOn: $vm.expandAbbreviations)
            Picker("Footnotes", selection: $vm.footnoteMode) {
                Text("Read after the paragraph").tag(FootnoteMode.afterParagraph)
                Text("Skip").tag(FootnoteMode.skip)
            }
            .pickerStyle(.menu)
            .frame(maxWidth: 300)
            Button("Pronunciation…") {
                NotificationCenter.default.post(name: .showPronunciation, object: nil)
            }
            Toggle("Install updates automatically", isOn: Binding(
                get: { updater.installsAutomatically },
                set: { updater.setInstallsAutomatically($0) }
            ))

            Group {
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

                if !vm.usesKokoro {
                    Divider()

                    // macOS voice, also used when Kokoro cannot speak the language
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

                            VoiceSampleButton(vm: vm)

                            Button(action: vm.refreshVoices) {
                                Image(systemName: "arrow.clockwise")
                            }
                            .buttonStyle(.plain)
                            .help("Reload voices")
                        }
                    }
                }
            }
        }
        .padding(20)
        .frame(minWidth: 320)
        .onDisappear { vm.stopSample() }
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

// MARK: - Voice sample

// Next to a voice picker: plays or stops a sample of the chosen voice.
struct VoiceSampleButton: View {
    @ObservedObject var vm: PDFViewModel

    var body: some View {
        Button(action: vm.toggleVoiceSample) {
            Image(systemName: vm.isPlayingSample ? "stop.circle" : "play.circle")
        }
        .buttonStyle(.plain)
        .help(vm.isPlayingSample ? Text("Stop Sample") : Text("Play Sample"))
    }
}

// MARK: - Kokoro

// Download, voice for the document's language and storage of the local
// Kokoro model.
struct KokoroSettingsView: View {
    @ObservedObject var vm: PDFViewModel
    @ObservedObject var model: KokoroModel

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            switch model.state {
            case .notInstalled:
                downloadPrompt(error: nil)
            case .failed(let message):
                downloadPrompt(error: message)
            case .downloading(let fraction):
                ProgressView(value: fraction) {
                    Text("Downloading Kokoro…").font(.caption)
                }
                Button("Cancel") { model.cancelDownload() }
                    .font(.caption)
            case .extracting:
                ProgressView {
                    Text("Installing…").font(.caption)
                }
            case .installed:
                if KokoroTTSEngine.supports(vm.effectiveLanguage ?? "en") {
                    HStack {
                        Picker("Voice", selection: Binding(
                            get: { vm.effectiveKokoroVoice },
                            set: { vm.kokoroVoice = $0 }
                        )) {
                            ForEach(vm.kokoroVoicesForLanguage, id: \.self) { code in
                                Text(verbatim: KokoroVoice.displayName(code)).tag(code)
                            }
                        }
                        .pickerStyle(.menu)
                        .frame(maxWidth: 280)

                        VoiceSampleButton(vm: vm)
                    }
                } else {
                    Text("Kokoro does not speak \(languageName); the macOS voice below is used.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                HStack {
                    Text("Model size: \(Self.size(model.installedBytes))")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Spacer()
                    Button("Remove", role: .destructive) { vm.removeKokoroModel() }
                        .font(.caption)
                }
            }
        }
    }

    @ViewBuilder
    private func downloadPrompt(error: String?) -> some View {
        Text("Kokoro is a natural-sounding voice model that runs on this Mac. It needs a one-time download.")
            .font(.caption)
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
        if let error {
            Text(verbatim: error)
                .font(.caption)
                .foregroundStyle(.red)
        }
        Button("Download Kokoro (\(Self.size(KokoroModel.downloadBytes)))") { model.download() }
    }

    private var languageName: String {
        let code = vm.effectiveLanguage ?? "en"
        return Locale.current.localizedString(forLanguageCode: code) ?? code
    }

    private static func size(_ bytes: Int64) -> String {
        ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
    }
}
