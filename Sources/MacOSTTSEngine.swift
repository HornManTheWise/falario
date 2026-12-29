import AVFAudio
import Foundation

@MainActor
final class MacOSTTSEngine: NSObject, TTSEngine {
    private let synthesizer = AVSpeechSynthesizer()
    private var continuation: CheckedContinuation<Void, Never>?
    private var pendingUtterances: [AVSpeechUtterance] = []
    var voiceIdentifier: String?
    // Around a quotation inside a sentence.
    private static let quotePause: TimeInterval = 0.15

    override init() {
        super.init()
        synthesizer.delegate = self
    }

    func speak(text: String, speed: Double) async throws {
        try await speak(segments: [SpeechSegment(text: text, isItalic: false)], speed: speed)
    }

    func speak(segments: [SpeechSegment], speed: Double) async throws {
        stop()
        let nonEmpty = segments.filter { !$0.text.isEmpty }
        guard !nonEmpty.isEmpty else { return }

        let rate = Float(speed * 0.5).clamped(to: 0.1...1.0)
        let utterances = nonEmpty.map { seg -> AVSpeechUtterance in
            let u = AVSpeechUtterance(string: seg.text)
            u.voice = resolveVoice()
            u.rate = rate
            if seg.isItalic {
                u.pitchMultiplier = 1.08
                u.preUtteranceDelay = 0.06
                u.postUtteranceDelay = 0.06
            } else {
                u.pitchMultiplier = 1.0
            }
            if seg.isAside {
                // An aside: a little lower and quicker, as people speak in brackets.
                u.pitchMultiplier *= 0.92
                u.rate = (rate * 1.05).clamped(to: 0.1...1.0)
            }
            if seg.pauseBefore { u.preUtteranceDelay += Self.quotePause }
            if seg.pauseAfter { u.postUtteranceDelay += Self.quotePause }
            return u
        }

        pendingUtterances = utterances
        for u in utterances { synthesizer.speak(u) }

        await withCheckedContinuation { c in
            self.continuation = c
        }
    }

    func stop() {
        pendingUtterances.removeAll()
        synthesizer.stopSpeaking(at: .immediate)
        let c = continuation
        continuation = nil
        c?.resume()
    }

    private func resolveVoice() -> AVSpeechSynthesisVoice? {
        if let id = voiceIdentifier,
           let voice = AVSpeechSynthesisVoice(identifier: id) {
            return voice
        }
        if voiceIdentifier != nil {
            EventLog.shared.error("Chosen macOS voice is not available, using another one")
        }
        let all = AVSpeechSynthesisVoice.speechVoices()
        return all.first(where: { $0.quality == .premium })
            ?? all.first(where: { $0.quality == .enhanced })
            ?? AVSpeechSynthesisVoice(language: Locale.current.language.languageCode?.identifier ?? "en")
    }
}

extension MacOSTTSEngine: @preconcurrency AVSpeechSynthesizerDelegate {
    func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer,
                           didFinish utterance: AVSpeechUtterance) {
        pendingUtterances.removeAll { $0 === utterance }
        guard pendingUtterances.isEmpty else { return }
        let c = continuation
        continuation = nil
        c?.resume()
    }

    func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer,
                           didCancel utterance: AVSpeechUtterance) {
        // Arrives late for utterances that stop() cancelled; those must not
        // end what was started since.
        guard pendingUtterances.contains(where: { $0 === utterance }) else { return }
        pendingUtterances.removeAll()
        let c = continuation
        continuation = nil
        c?.resume()
    }
}

// MARK: - Helpers

extension Float {
    func clamped(to range: ClosedRange<Float>) -> Float {
        Swift.min(Swift.max(self, range.lowerBound), range.upperBound)
    }
}
