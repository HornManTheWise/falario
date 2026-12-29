import AVFoundation
import Foundation
@preconcurrency import SherpaOnnx

// Kokoro v1.0 (full precision) running locally through sherpa-onnx (ONNX
// Runtime, CPU).
// Audio is generated on a background queue; the next phrase is prefetched
// while the current one plays, so there is no gap between phrases.
@MainActor
final class KokoroTTSEngine: TTSEngine {
    // Kokoro voice code, e.g. "af_heart" (see KokoroVoice).
    var voice: String = KokoroVoice.defaultCode
    // ISO 639-1 code of the text; decides the pronunciation (see supports).
    var language: String = "en"

    private let model: KokoroModel
    private let queue = DispatchQueue(label: "net.senncloud.Falario.kokoro", qos: .userInitiated)
    private var engine: SherpaBox?
    private var loading: Task<SherpaBox?, Never>?
    // Audio being generated or ready, by request (text, voice, language, speed).
    private var prepared: [String: Task<[Float], Never>] = [:]
    private let player = PCMPlayer()

    init(model: KokoroModel) {
        self.model = model
    }

    // eSpeak voice per language; English uses Kokoro's own lexicon ("").
    private static let espeakVoices: [String: String] = [
        "en": "", "fr": "fr", "it": "it", "es": "es", "pt": "pt-br", "hi": "hi",
    ]

    static func supports(_ language: String?) -> Bool {
        guard let language else { return false }
        return espeakVoices[String(language.prefix(2))] != nil
    }

    func speak(text: String, speed: Double) async throws {
        try await speak(segments: [SpeechSegment(text: text, isItalic: false)], speed: speed)
    }

    func speak(segments: [SpeechSegment], speed: Double) async throws {
        let text = Self.text(of: segments)
        guard !text.isEmpty else { return }
        let samples = await audio(for: text, speed: speed)
        // Only the prefetched next phrase is worth keeping.
        prepared.removeValue(forKey: requestKey(text, speed))
        // Paused or stopped while the audio was being generated.
        if Task.isCancelled { return }
        guard !samples.isEmpty else {
            EventLog.shared.error("Kokoro generated no audio (voice \(voice), language \(language), "
                + "\(text.count) characters)")
            throw KokoroError.generationFailed
        }
        await player.play(samples: samples)
    }

    func prefetch(segments: [SpeechSegment], speed: Double) {
        let text = Self.text(of: segments)
        guard !text.isEmpty else { return }
        _ = audioTask(for: text, speed: speed)
    }

    func stop() {
        player.stop()
        prepared.removeAll()
    }

    // MARK: Generation

    private static func text(of segments: [SpeechSegment]) -> String {
        segments.map(Self.spoken).joined().trimmingCharacters(in: .whitespacesAndNewlines)
    }

    // Kokoro has no per-segment prosody and ignores brackets, so an aside is
    // set off with commas, which it phrases with a short pause and a dip.
    private static func spoken(_ segment: SpeechSegment) -> String {
        guard segment.isAside else { return segment.text }
        let inner = segment.text.filter { !"()[]".contains($0) }
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !inner.isEmpty else { return "" }
        let lead = segment.pauseBefore ? ", " : " "
        let trail = segment.pauseAfter ? ", " : " "
        return lead + inner + trail
    }

    private static func generationConfig(voice: String, language: String,
                                         speed: Double) -> SherpaOnnxGenerationConfigSwift {
        var config = SherpaOnnxGenerationConfigSwift(silenceScale: 0.2, speed: Float(speed),
                                                     sid: KokoroVoice.speakerID(for: voice))
        let lang = espeakVoices[String(language.prefix(2))] ?? ""
        if !lang.isEmpty { config.extra["lang"] = lang }
        return config
    }

    private func requestKey(_ text: String, _ speed: Double) -> String {
        "\(voice)|\(language)|\(speed)|\(text)"
    }

    private func audio(for text: String, speed: Double) async -> [Float] {
        await audioTask(for: text, speed: speed).value
    }

    private func audioTask(for text: String, speed: Double) -> Task<[Float], Never> {
        let key = requestKey(text, speed)
        if let existing = prepared[key] { return existing }
        let config = Self.generationConfig(voice: voice, language: language, speed: speed)
        let task = Task { [queue] () -> [Float] in
            guard let box = await self.loadedEngine() else { return [] }
            return await withCheckedContinuation { (continuation: CheckedContinuation<[Float], Never>) in
                queue.async {
                    let audio = box.tts.generateWithConfig(text: text, config: config, callback: nil, arg: nil)
                    continuation.resume(returning: audio.samples)
                }
            }
        }
        prepared[key] = task
        return task
    }

    // One core stays free for the app itself.
    static var threadCount: Int { max(1, min(4, ProcessInfo.processInfo.activeProcessorCount - 1)) }

    // Loads the model once (takes a moment); nil when it is missing or broken.
    private func loadedEngine() async -> SherpaBox? {
        if let engine { return engine }
        if let loading { return await loading.value }
        guard model.isComplete else { return nil }
        let paths = (model: model.modelFile.path, voices: model.voicesFile.path,
                     tokens: model.tokensFile.path, data: model.dataDirectory.path,
                     lexicon: model.lexiconFile.path)
        let threads = Self.threadCount
        let task = Task { [queue] () -> SherpaBox? in
            await withCheckedContinuation { (continuation: CheckedContinuation<SherpaBox?, Never>) in
                queue.async {
                    let start = DispatchTime.now().uptimeNanoseconds
                    let kokoro = sherpaOnnxOfflineTtsKokoroModelConfig(
                        model: paths.model, voices: paths.voices, tokens: paths.tokens,
                        dataDir: paths.data, lexicon: paths.lexicon
                    )
                    var config = sherpaOnnxOfflineTtsConfig(
                        model: sherpaOnnxOfflineTtsModelConfig(kokoro: kokoro, numThreads: threads, debug: 0)
                    )
                    let tts = SherpaOnnxOfflineTtsWrapper(config: &config)
                    let seconds = Double(DispatchTime.now().uptimeNanoseconds - start) / 1_000_000_000
                    continuation.resume(returning: tts.tts == nil ? nil : SherpaBox(tts: tts, loadSeconds: seconds))
                }
            }
        }
        loading = task
        let box = await task.value
        loading = nil
        engine = box
        if let box {
            EventLog.shared.info("Kokoro loaded in " + String(format: "%.1f s", box.loadSeconds))
        } else {
            EventLog.shared.error("Kokoro model failed to load")
        }
        return box
    }

    // MARK: Benchmark

    // Loads the model afresh and returns how long that took; nil when it is
    // missing or broken.
    func measureLoad() async -> Double? {
        unload()
        return await loadedEngine()?.loadSeconds
    }

    // Generates audio without playing it. Kokoro delivers a phrase as a whole,
    // so its first audio is there when all of it is.
    func measure(text: String, voice: String, language: String) async -> RenderTiming? {
        guard let box = await loadedEngine() else { return nil }
        let config = Self.generationConfig(voice: voice, language: language, speed: 1)
        return await withCheckedContinuation { (continuation: CheckedContinuation<RenderTiming?, Never>) in
            queue.async {
                let start = DispatchTime.now().uptimeNanoseconds
                let audio = box.tts.generateWithConfig(text: text, config: config, callback: nil, arg: nil)
                let elapsed = Double(DispatchTime.now().uptimeNanoseconds - start) / 1_000_000_000
                guard audio.audio != nil, audio.n > 0, audio.sampleRate > 0 else {
                    continuation.resume(returning: nil)
                    return
                }
                let seconds = Double(audio.n) / Double(audio.sampleRate)
                continuation.resume(returning: RenderTiming(firstAudio: elapsed, elapsed: elapsed, audio: seconds))
            }
        }
    }

    // Frees the model, e.g. before it is deleted.
    func unload() {
        stop()
        engine = nil
    }
}

enum KokoroError: Error {
    case generationFailed
}

// The sherpa-onnx engine is only used on the serial generation queue.
private final class SherpaBox: @unchecked Sendable {
    let tts: SherpaOnnxOfflineTtsWrapper
    let loadSeconds: Double
    init(tts: SherpaOnnxOfflineTtsWrapper, loadSeconds: Double) {
        self.tts = tts
        self.loadSeconds = loadSeconds
    }
}

// MARK: - Playback

// Plays mono float samples and returns when they have finished or stop()
// was called.
@MainActor
private final class PCMPlayer {
    private let engine = AVAudioEngine()
    private let node = AVAudioPlayerNode()
    // Kokoro outputs 24 kHz mono.
    private let format = AVAudioFormat(standardFormatWithSampleRate: 24_000, channels: 1)
    private var continuation: CheckedContinuation<Void, Never>?
    private var generation = 0

    init() {
        engine.attach(node)
        engine.connect(node, to: engine.mainMixerNode, format: format)
    }

    func play(samples: [Float]) async {
        stop()
        guard let format, !samples.isEmpty,
              let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(samples.count))
        else { return }
        buffer.frameLength = AVAudioFrameCount(samples.count)
        samples.withUnsafeBufferPointer { source in
            if let target = buffer.floatChannelData?[0], let base = source.baseAddress {
                target.update(from: base, count: samples.count)
            }
        }
        do {
            if !engine.isRunning { try engine.start() }
        } catch {
            EventLog.shared.error("Audio engine did not start: \(EventLog.describe(error))")
            return
        }
        generation += 1
        let current = generation
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            self.continuation = continuation
            node.scheduleBuffer(buffer, completionCallbackType: .dataPlayedBack) { _ in
                Task { @MainActor in self.finished(current) }
            }
            node.play()
        }
    }

    func stop() {
        node.stop()
        resume()
    }

    private func finished(_ playback: Int) {
        guard playback == generation else { return }
        resume()
    }

    private func resume() {
        let c = continuation
        continuation = nil
        c?.resume()
    }
}

// MARK: - Voices

// Kokoro v1.0 voices in speaker-id order of the sherpa-onnx model.
enum KokoroVoice {
    static let defaultCode = "af_heart"

    static let codes = [
        "af_alloy", "af_aoede", "af_bella", "af_heart", "af_jessica", "af_kore", "af_nicole", "af_nova",
        "af_river", "af_sarah", "af_sky", "am_adam", "am_echo", "am_eric", "am_fenrir", "am_liam",
        "am_michael", "am_onyx", "am_puck", "am_santa", "bf_alice", "bf_emma", "bf_isabella", "bf_lily",
        "bm_daniel", "bm_fable", "bm_george", "bm_lewis", "ef_dora", "em_alex", "ff_siwis", "hf_alpha",
        "hf_beta", "hm_omega", "hm_psi", "if_sara", "im_nicola", "jf_alpha", "jf_gongitsune", "jf_nezumi",
        "jf_tebukuro", "jm_kumo", "pf_dora", "pm_alex", "pm_santa", "zf_xiaobei", "zf_xiaoni",
        "zf_xiaoxiao", "zf_xiaoyi", "zm_yunjian", "zm_yunxi", "zm_yunxia", "zm_yunyang", "em_santa",
    ]

    static func speakerID(for code: String) -> Int {
        codes.firstIndex(of: code) ?? codes.firstIndex(of: defaultCode) ?? 0
    }

    // Voices for a language (first letter of the code).
    static func voices(for language: String?) -> [String] {
        let prefix: Character
        switch language.map({ String($0.prefix(2)) }) {
        case "fr": prefix = "f"
        case "it": prefix = "i"
        case "es": prefix = "e"
        case "pt": prefix = "p"
        case "hi": prefix = "h"
        default: return codes.filter { $0.hasPrefix("a") || $0.hasPrefix("b") }
        }
        return codes.filter { $0.first == prefix }
    }

    // "Heart (American, female)"
    static func displayName(_ code: String) -> String {
        let parts = code.split(separator: "_")
        guard parts.count == 2, let tag = parts.first, tag.count == 2 else { return code }
        let name = parts[1].capitalized
        let accent: String
        switch tag.first {
        case "a": accent = String(localized: "American")
        case "b": accent = String(localized: "British")
        default: accent = ""
        }
        let gender = tag.last == "f" ? String(localized: "female") : String(localized: "male")
        return accent.isEmpty ? "\(name) (\(gender))" : "\(name) (\(accent), \(gender))"
    }
}
