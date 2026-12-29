import AVFAudio
import Foundation

// MARK: - Protocol

struct SpeechSegment {
    var text: String
    var isItalic: Bool
    // Inside parentheses or square brackets: spoken as an aside.
    var isAside = false
    // A quotation opens at the start / closes at the end of this segment;
    // engines that can pause per segment add a short pause there.
    var pauseBefore = false
    var pauseAfter = false
}

@MainActor
protocol TTSEngine: AnyObject {
    func speak(text: String, speed: Double) async throws
    func speak(segments: [SpeechSegment], speed: Double) async throws
    // Starts preparing the next phrase while the current one plays; engines
    // that synthesize instantly ignore it.
    func prefetch(segments: [SpeechSegment], speed: Double)
    func stop()
}

extension TTSEngine {
    func prefetch(segments: [SpeechSegment], speed: Double) {}

    // Default: concatenate segments into a single utterance. Engines that can
    // express per-segment prosody (e.g. macOS AVSpeech) override this.
    func speak(segments: [SpeechSegment], speed: Double) async throws {
        let joined = segments.map(\.text).joined()
        let trimmed = joined.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty else { return }
        try await speak(text: trimmed, speed: speed)
    }
}

// MARK: - Voice sample

// What a voice says when it is tried out, in its own language.
enum VoiceSample {
    private static let sentences: [String: String] = [
        "de": "So klinge ich, wenn ich dir vorlese. Die Abbildung zeigt einen Balken unter Last.",
        "en": "This is how I sound when I read to you. The figure shows a beam under load.",
        "fr": "Voici ma voix quand je vous fais la lecture. La figure montre une poutre sous charge.",
        "it": "Questa è la mia voce quando leggo per te. La figura mostra una trave sotto carico.",
        "es": "Así sueno cuando leo para ti. La figura muestra una viga sometida a carga.",
        "pt": "É assim que eu soo quando leio para você. A figura mostra uma viga sob carga.",
        "nl": "Zo klink ik als ik je voorlees. De afbeelding toont een belaste balk.",
        "hi": "जब मैं आपको पढ़कर सुनाता हूँ, तो मेरी आवाज़ ऐसी होती है।",
    ]

    // English for languages without a sentence of their own.
    static func text(for language: String) -> String {
        sentences[String(language.prefix(2))] ?? sentences["en", default: ""]
    }
}

// MARK: - Engine type

enum EngineType: String, CaseIterable, Identifiable, Codable {
    case macOS = "macOS"
    case kokoro = "Kokoro"
    var id: String { rawValue }
}

// MARK: - Voice quality tier (derived from identifier, not the unreliable .quality property)

enum VoiceTier: Int, Comparable {
    case premium = 0
    case enhanced = 1
    case compact = 2
    case other = 3

    static func < (lhs: VoiceTier, rhs: VoiceTier) -> Bool {
        lhs.rawValue < rhs.rawValue
    }

    var label: String {
        switch self {
        case .premium:  return String(localized: "Premium")
        case .enhanced: return String(localized: "Enhanced")
        case .compact:  return String(localized: "Standard")
        case .other:    return String(localized: "Basic")
        }
    }

    static func from(identifier: String) -> VoiceTier {
        if identifier.contains("premium") { return .premium }
        if identifier.contains("enhanced") { return .enhanced }
        if identifier.contains("compact") && !identifier.contains("super-compact") { return .compact }
        return .other
    }
}

// MARK: - Voice info

struct VoiceInfo: Identifiable, Hashable {
    let id: String
    let name: String
    let language: String
    let tier: VoiceTier

    var displayLanguage: String {
        Locale.current.localizedString(forIdentifier: language) ?? language
    }
}

extension VoiceInfo {
    static func loadAll() -> [VoiceInfo] {
        let systemLang = Locale.current.language.languageCode?.identifier ?? "de"

        return AVSpeechSynthesisVoice.speechVoices()
            // Exclude robotic eloquence voices and novelty/legacy voices
            .filter { v in
                !v.identifier.contains("eloquence")
                    && !v.identifier.contains("speech.synthesis.voice")
                    && !v.identifier.contains("super-compact")
            }
            .map { v in
                VoiceInfo(
                    id: v.identifier,
                    name: v.name,
                    language: v.language,
                    tier: VoiceTier.from(identifier: v.identifier)
                )
            }
            .sorted { lhs, rhs in
                // 1. System language first
                let lhsLang = lhs.language.hasPrefix(systemLang)
                let rhsLang = rhs.language.hasPrefix(systemLang)
                if lhsLang != rhsLang { return lhsLang }

                // 2. Then English
                let lhsEn = lhs.language.hasPrefix("en")
                let rhsEn = rhs.language.hasPrefix("en")
                if lhsEn != rhsEn { return lhsEn }

                // 3. Better tier first
                if lhs.tier != rhs.tier { return lhs.tier < rhs.tier }

                // 4. Alphabetical
                return lhs.name < rhs.name
            }
    }
}
