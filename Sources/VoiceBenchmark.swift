import AVFAudio
import Foundation

// Measures how fast the installed voices speak on this Mac and recommends one
// per language (Help > Voice Benchmark…). Nothing is played; the audio is only
// generated and thrown away.

// One generated piece of speech.
struct RenderTiming {
    // Seconds until the first audio was available.
    var firstAudio: Double
    // Seconds until all audio was available.
    var elapsed: Double
    // Length of the audio in seconds.
    var audio: Double
}

struct VoiceBenchmarkResult: Codable, Identifiable {
    // The next phrase is prepared while the current one plays, so what counts
    // is generation time against playing time. Phrases differ in length (a
    // long one can follow a short one), hence the margin.
    enum Rating: String {
        case smooth = "smooth"
        case gaps = "gaps possible"
        case tooSlow = "too slow"
    }

    var language: String
    var engine: EngineType
    var voiceID: String
    var voiceName: String
    // Quality tier of a macOS voice (VoiceTier.rawValue).
    var tier: Int?
    // Wait before the first sentence, model already loaded.
    var startDelay: Double?
    // Generation time divided by audio length; nil when nothing was measured.
    var realTimeFactor: Double?

    var id: String { "\(language)|\(engine.rawValue)|\(voiceID)" }

    var rating: Rating? {
        guard let realTimeFactor else { return nil }
        if realTimeFactor <= 0.5 { return .smooth }
        return realTimeFactor <= 0.8 ? .gaps : .tooSlow
    }
}

struct VoiceBenchmarkReport: Codable {
    var date: Date
    var appVersion: String
    var machine: String
    var system: String
    // Thermal state before and after, and low power mode: both slow a Mac down.
    var conditions: String
    var kokoroThreads: Int
    var kokoroLoadSeconds: Double?
    var results: [VoiceBenchmarkResult]

    // Kokoro when it keeps up; when it may stutter, only in place of a basic
    // macOS voice. Results are in order of preference within an engine.
    func recommended(for language: String) -> VoiceBenchmarkResult? {
        let candidates = results.filter { $0.language == language && $0.rating != .tooSlow }
        // A macOS voice that could not be measured still works.
        let macOS = candidates.first { $0.engine == .macOS }
        guard let kokoro = candidates.first(where: { $0.engine == .kokoro && $0.rating != nil }) else { return macOS }
        if kokoro.rating == .smooth { return kokoro }
        guard let macOS, let tier = macOS.tier, tier <= VoiceTier.enhanced.rawValue else { return kokoro }
        return macOS
    }

    // For the clipboard, in English whatever the UI language.
    var text: String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "dd.MM.yyyy HH:mm"
        func number(_ value: Double?, _ format: String) -> String {
            value.map { String(format: format, $0) } ?? "–"
        }
        var lines = [
            "Falario voice benchmark, \(formatter.string(from: date))",
            "Falario \(appVersion)",
            "Mac: \(machine)",
            "macOS: \(system)",
            "Conditions: \(conditions)",
            kokoroLoadSeconds.map { "Kokoro: loaded in \(number($0, "%.1f")) s, \(kokoroThreads) threads" }
                ?? "Kokoro: not measured",
            "",
            "| Language | Engine | Voice | First sentence (s) | Real-time factor | Rating | Recommended |",
            "|---|---|---|---|---|---|---|",
        ]
        for result in results {
            let isRecommended = recommended(for: result.language)?.id == result.id
            lines.append("| \(result.language) | \(result.engine.rawValue) | \(result.voiceID) "
                         + "| \(number(result.startDelay, "%.2f")) | \(number(result.realTimeFactor, "%.3f")) "
                         + "| \(result.rating?.rawValue ?? "not measured") | \(isRecommended ? "yes" : "") |")
        }
        lines.append("")
        lines.append("Real-time factor: generation time divided by audio length; below 1 is faster than playback.")
        return lines.joined(separator: "\n") + "\n"
    }
}

// MARK: - Running

@MainActor
final class VoiceBenchmark: ObservableObject {
    enum Step: Equatable {
        case loadingKokoro
        case voice(String)
    }

    @Published private(set) var report: VoiceBenchmarkReport?
    @Published private(set) var step: Step?  // nil while idle
    @Published private(set) var progress = 0.0
    private var task: Task<Void, Never>?

    private static let reportKey = "voiceBenchmark"

    init() {
        if let data = UserDefaults.standard.data(forKey: Self.reportKey) {
            report = try? JSONDecoder().decode(VoiceBenchmarkReport.self, from: data)
        }
    }

    var isRunning: Bool { step != nil }

    func start(with vm: PDFViewModel) {
        guard !isRunning, !vm.isBenchmarking else { return }
        vm.pause()
        // Playback would share the processor and Kokoro's queue.
        vm.isBenchmarking = true
        progress = 0
        step = .loadingKokoro
        task = Task {
            // Keeps the Mac awake and App Nap away while measuring.
            let activity = ProcessInfo.processInfo.beginActivity(options: .userInitiated, reason: "Voice benchmark")
            if let report = await self.measure(vm) {
                self.report = report
                if let data = try? JSONEncoder().encode(report) {
                    UserDefaults.standard.set(data, forKey: Self.reportKey)
                }
            }
            ProcessInfo.processInfo.endActivity(activity)
            self.step = nil
            self.task = nil
            vm.isBenchmarking = false
        }
    }

    // Takes effect after the sentence being generated.
    func cancel() { task?.cancel() }

    // nil when cancelled.
    private func measure(_ vm: PDFViewModel) async -> VoiceBenchmarkReport? {
        let thermalBefore = Self.thermalState
        var loadSeconds: Double?
        if vm.kokoroModel.state == .installed {
            loadSeconds = await vm.kokoroEngine.measureLoad()
        }

        var results = Self.candidates(vm, kokoro: loadSeconds != nil)
        for index in results.indices {
            if Task.isCancelled { return nil }
            step = .voice(results[index].voiceName)
            progress = Double(index) / Double(results.count)
            let sentences = Self.sentences.first { $0.language == results[index].language }?.sentences ?? []
            await Self.measure(&results[index], sentences: sentences, kokoro: vm.kokoroEngine)
        }
        if Task.isCancelled { return nil }

        let info = ProcessInfo.processInfo
        return VoiceBenchmarkReport(
            date: Date(),
            appVersion: AppVersion.label,
            machine: MachineInfo.summary,
            system: info.operatingSystemVersionString,
            conditions: "thermal state \(thermalBefore) before, \(Self.thermalState) after; "
                + "low power mode \(info.isLowPowerModeEnabled ? "on" : "off")",
            kokoroThreads: KokoroTTSEngine.threadCount,
            kokoroLoadSeconds: loadSeconds,
            results: results
        )
    }

    // Per language Kokoro (one voice: all share the same network, so they are
    // equally fast), the best installed macOS voice and the chosen one.
    private static func candidates(_ vm: PDFViewModel, kokoro: Bool) -> [VoiceBenchmarkResult] {
        var list: [VoiceBenchmarkResult] = []
        for (language, _) in sentences {
            if kokoro, KokoroTTSEngine.supports(language) {
                let voices = KokoroVoice.voices(for: language)
                if let code = voices.contains(vm.kokoroVoice) ? vm.kokoroVoice : voices.first {
                    list.append(VoiceBenchmarkResult(language: language, engine: .kokoro, voiceID: code,
                                                     voiceName: "Kokoro · " + KokoroVoice.displayName(code)))
                }
            }
            let installed = vm.allVoices.filter { $0.language.hasPrefix(language) }
            for voice in installed where voice.id == installed.first?.id || voice.id == vm.selectedVoiceID {
                list.append(VoiceBenchmarkResult(language: language, engine: .macOS, voiceID: voice.id,
                                                 voiceName: "\(voice.name) – \(voice.tier.label)",
                                                 tier: voice.tier.rawValue))
            }
        }
        return list
    }

    // The first sentence gives the wait before reading starts (including what
    // the voice sets up once), the others the sustained speed.
    private static func measure(_ result: inout VoiceBenchmarkResult, sentences: [String],
                                kokoro: KokoroTTSEngine) async {
        var elapsed = 0.0
        var audio = 0.0
        for (index, sentence) in sentences.enumerated() {
            if Task.isCancelled { return }
            let timing: RenderTiming?
            switch result.engine {
            case .kokoro:
                timing = await kokoro.measure(text: sentence, voice: result.voiceID, language: result.language)
            case .macOS:
                timing = await MacOSVoiceRender().run(text: sentence, voiceID: result.voiceID)
            }
            guard let timing else { return }
            if index == 0 {
                result.startDelay = timing.firstAudio
            } else {
                elapsed += timing.elapsed
                audio += timing.audio
            }
        }
        if audio > 0 { result.realTimeFactor = elapsed / audio }
    }

    private static var thermalState: String {
        switch ProcessInfo.processInfo.thermalState {
        case .nominal: return "nominal"
        case .fair: return "fair"
        case .serious: return "serious"
        case .critical: return "critical"
        @unknown default: return "unknown"
        }
    }

    // The same short passage in every language, in the style of a textbook.
    private static let sentences: [(language: String, sentences: [String])] = [
        ("de", [
            "Ein Balken trägt Lasten quer zu seiner Achse.",
            "Unter der Last biegt er sich durch, sodass die obere Seite gedrückt und die untere Seite gezogen wird.",
            "Dazwischen liegt eine Schicht, deren Länge sich nicht ändert; sie heisst neutrale Faser.",
            "Je weiter ein Punkt von dieser Schicht entfernt ist, desto grösser ist dort die Spannung im Material.",
        ]),
        ("en", [
            "A beam carries loads across its axis.",
            "Under the load it bends, so that the upper side is compressed and the lower side is stretched.",
            "Between them lies a layer whose length does not change; it is called the neutral axis.",
            "The further a point is from this layer, the greater the stress in the material at that point.",
        ]),
        ("fr", [
            "Une poutre porte des charges perpendiculaires à son axe.",
            "Sous la charge, elle fléchit, de sorte que la face supérieure est comprimée et la face inférieure est tendue.",
            "Entre les deux se trouve une couche dont la longueur ne change pas ; on l'appelle la fibre neutre.",
            "Plus un point est éloigné de cette couche, plus la contrainte dans le matériau y est élevée.",
        ]),
        ("it", [
            "Una trave porta carichi perpendicolari al suo asse.",
            "Sotto il carico si inflette, così che il lato superiore è compresso e quello inferiore è teso.",
            "In mezzo si trova uno strato la cui lunghezza non cambia; si chiama asse neutro.",
            "Più un punto è lontano da questo strato, maggiore è la tensione nel materiale in quel punto.",
        ]),
        ("es", [
            "Una viga soporta cargas perpendiculares a su eje.",
            "Bajo la carga se flexiona, de modo que la cara superior se comprime y la cara inferior se estira.",
            "Entre ambas hay una capa cuya longitud no cambia; se llama fibra neutra.",
            "Cuanto más lejos está un punto de esta capa, mayor es la tensión en el material en ese punto.",
        ]),
        ("pt", [
            "Uma viga suporta cargas perpendiculares ao seu eixo.",
            "Sob a carga ela flete, de modo que o lado superior é comprimido e o lado inferior é esticado.",
            "Entre os dois há uma camada cujo comprimento não muda; chama-se linha neutra.",
            "Quanto mais longe um ponto está dessa camada, maior é a tensão no material nesse ponto.",
        ]),
    ]
}

// MARK: - macOS voices

// Renders one utterance of a macOS voice into memory. The system calls back on
// a thread of its choice, so the state is behind a lock.
private final class MacOSVoiceRender: NSObject, AVSpeechSynthesizerDelegate, @unchecked Sendable {
    private let synthesizer = AVSpeechSynthesizer()
    private let lock = NSLock()
    private var audio = 0.0
    private var firstAudio: UInt64?
    private var lastAudio: UInt64?
    private var ended = false

    private static let timeout = 60.0

    // nil when the voice is missing or delivers no audio.
    @MainActor
    func run(text: String, voiceID: String) async -> RenderTiming? {
        guard let voice = AVSpeechSynthesisVoice(identifier: voiceID) else { return nil }
        let utterance = AVSpeechUtterance(string: text)
        utterance.voice = voice
        synthesizer.delegate = self
        let start = DispatchTime.now().uptimeNanoseconds
        synthesizer.write(utterance) { @Sendable buffer in self.received(buffer) }

        // Neither end signal (an empty buffer, didFinish) is dependable across
        // macOS versions. The times come from the buffers themselves, so
        // waiting a little longer than needed does not distort them.
        while true {
            try? await Task.sleep(for: .milliseconds(100))
            let now = DispatchTime.now().uptimeNanoseconds
            let state = snapshot()
            if let first = state.first, let last = state.last {
                if Self.seconds(last, now) > (state.ended ? 0.3 : 3) {
                    return RenderTiming(firstAudio: Self.seconds(start, first),
                                        elapsed: Self.seconds(start, last), audio: state.audio)
                }
            }
            if Task.isCancelled || Self.seconds(start, now) > Self.timeout {
                synthesizer.stopSpeaking(at: .immediate)
                return nil
            }
        }
    }

    private func received(_ buffer: AVAudioBuffer) {
        guard let buffer = buffer as? AVAudioPCMBuffer else { return }
        let now = DispatchTime.now().uptimeNanoseconds
        lock.lock()
        defer { lock.unlock() }
        guard buffer.frameLength > 0 else {
            ended = true
            return
        }
        audio += Double(buffer.frameLength) / buffer.format.sampleRate
        if firstAudio == nil { firstAudio = now }
        lastAudio = now
    }

    private func snapshot() -> (audio: Double, first: UInt64?, last: UInt64?, ended: Bool) {
        lock.lock()
        defer { lock.unlock() }
        return (audio, firstAudio, lastAudio, ended)
    }

    private static func seconds(_ from: UInt64, _ to: UInt64) -> Double {
        to > from ? Double(to - from) / 1_000_000_000 : 0
    }

    func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
        lock.lock()
        defer { lock.unlock() }
        ended = true
    }
}

// MARK: - Mac

enum MachineInfo {
    // "Apple M1 (MacBookPro17,1), 8 cores, 16 GB RAM, arm64"
    static var summary: String {
        let info = ProcessInfo.processInfo
        #if arch(arm64)
        let architecture = "arm64"
        #else
        let architecture = integer("sysctl.proc_translated") == 1 ? "x86_64 (Rosetta)" : "x86_64"
        #endif
        let cores = integer("hw.physicalcpu").map(Int.init) ?? info.processorCount
        return "\(string("machdep.cpu.brand_string") ?? "unknown chip") (\(string("hw.model") ?? "unknown model")), "
            + "\(cores) cores, \(info.physicalMemory / 1_073_741_824) GB RAM, \(architecture)"
    }

    private static func string(_ name: String) -> String? {
        var size = 0
        guard sysctlbyname(name, nil, &size, nil, 0) == 0, size > 1 else { return nil }
        var bytes = [UInt8](repeating: 0, count: size)
        guard sysctlbyname(name, &bytes, &size, nil, 0) == 0 else { return nil }
        return String(decoding: bytes.prefix { $0 != 0 }, as: UTF8.self)
    }

    private static func integer(_ name: String) -> Int32? {
        var value: Int32 = 0
        var size = MemoryLayout<Int32>.size
        return sysctlbyname(name, &value, &size, nil, 0) == 0 ? value : nil
    }
}
