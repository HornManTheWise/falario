import AVFoundation
import Foundation

@MainActor
final class KokoroTTSEngine: NSObject, TTSEngine {
    let baseURL: String
    private var player: AVAudioPlayer?
    private var continuation: CheckedContinuation<Void, Never>?
    var voice: String = "af_sky"

    init(baseURL: String = "http://192.168.0.19:8880") {
        self.baseURL = baseURL
    }

    func speak(text: String, speed: Double) async throws {
        stop()
        let data = try await fetchAudio(text: text, speed: speed)
        try await playAudio(data: data)
    }

    func stop() {
        player?.stop()
        player = nil
        let c = continuation
        continuation = nil
        c?.resume()
    }

    func isReachable() async -> Bool {
        guard let url = URL(string: "\(baseURL)/health") else { return false }
        var req = URLRequest(url: url)
        req.timeoutInterval = 3
        return (try? await URLSession.shared.data(for: req).1 as? HTTPURLResponse)?.statusCode == 200
    }

    func fetchAvailableVoices() async -> [String] {
        guard let url = URL(string: "\(baseURL)/v1/audio/voices") else { return [] }
        var req = URLRequest(url: url)
        req.timeoutInterval = 5
        guard let (data, response) = try? await URLSession.shared.data(for: req),
              (response as? HTTPURLResponse)?.statusCode == 200,
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let voices = obj["voices"] as? [String]
        else { return [] }
        return voices.sorted()
    }

    // MARK: - Private

    private func fetchAudio(text: String, speed: Double) async throws -> Data {
        guard let url = URL(string: "\(baseURL)/v1/audio/speech") else {
            throw URLError(.badURL)
        }
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.timeoutInterval = 30

        let body = SpeechRequest(model: "kokoro", input: text,
                                 voice: voice, speed: speed,
                                 response_format: "wav")
        req.httpBody = try JSONEncoder().encode(body)

        let (data, response) = try await URLSession.shared.data(for: req)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else {
            throw KokoroError.serverError
        }
        return data
    }

    private func playAudio(data: Data) async throws {
        player = try AVAudioPlayer(data: data)
        player?.delegate = self
        player?.play()
        await withCheckedContinuation { c in
            self.continuation = c
        }
    }
}

extension KokoroTTSEngine: @preconcurrency AVAudioPlayerDelegate {
    func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
        let c = continuation
        continuation = nil
        c?.resume()
    }
}

// MARK: - Types

private struct SpeechRequest: Encodable {
    let model: String
    let input: String
    let voice: String
    let speed: Double
    let response_format: String
}

enum KokoroError: Error {
    case serverError
}
