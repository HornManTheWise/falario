import Foundation

// The Kokoro voice model (sherpa-onnx build of Kokoro v1.0, 54 voices, full
// precision: the int8 build sounds muffled with a high-pitched hiss).
// Downloaded once into Application Support and extracted there; nothing
// leaves the Mac when it speaks.
@MainActor
final class KokoroModel: ObservableObject {
    enum State: Equatable {
        case notInstalled
        case downloading(Double)  // fraction 0...1
        case extracting
        case installed
        case failed(String)
    }

    static let archiveURL = URL(string:
        "https://github.com/k2-fsa/sherpa-onnx/releases/download/tts-models/kokoro-multi-lang-v1_0.tar.bz2")!
    static let downloadBytes: Int64 = 349_906_910
    private static let folderName = "kokoro-multi-lang-v1_0"
    // Earlier builds used the int8 model; it is deleted to free the space.
    private static let obsoleteFolders = ["kokoro-int8-multi-lang-v1_0"]

    @Published private(set) var state: State = .notInstalled
    // Lives as long as the app (owned by PDFViewModel), so closures capture it strongly.

    let modelsDirectory: URL
    let directory: URL
    private var task: URLSessionDownloadTask?
    private var observation: NSKeyValueObservation?

    init() {
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        modelsDirectory = support.appendingPathComponent("Falario/Models", isDirectory: true)
        directory = modelsDirectory.appendingPathComponent(Self.folderName, isDirectory: true)
        for folder in Self.obsoleteFolders {
            try? FileManager.default.removeItem(at: modelsDirectory.appendingPathComponent(folder, isDirectory: true))
        }
        state = isComplete ? .installed : .notInstalled
    }

    var modelFile: URL { directory.appendingPathComponent("model.onnx") }
    var voicesFile: URL { directory.appendingPathComponent("voices.bin") }
    var tokensFile: URL { directory.appendingPathComponent("tokens.txt") }
    var lexiconFile: URL { directory.appendingPathComponent("lexicon-us-en.txt") }
    var dataDirectory: URL { directory.appendingPathComponent("espeak-ng-data", isDirectory: true) }

    var isComplete: Bool {
        [modelFile, voicesFile, tokensFile, lexiconFile, dataDirectory]
            .allSatisfy { FileManager.default.fileExists(atPath: $0.path) }
    }

    var installedBytes: Int64 {
        guard let files = FileManager.default.enumerator(at: directory, includingPropertiesForKeys: [.fileSizeKey])
        else { return 0 }
        var total: Int64 = 0
        for case let url as URL in files {
            total += Int64((try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0)
        }
        return total
    }

    func download() {
        guard task == nil else { return }
        state = .downloading(0)
        EventLog.shared.info("Kokoro download started")
        let modelsDirectory = self.modelsDirectory
        let task = URLSession.shared.downloadTask(with: Self.archiveURL) { location, response, error in
            // The temporary file is deleted when this handler returns.
            var archive: URL?
            var failure: String?
            if let location, (response as? HTTPURLResponse)?.statusCode == 200 {
                do {
                    try FileManager.default.createDirectory(at: modelsDirectory, withIntermediateDirectories: true)
                    let target = modelsDirectory.appendingPathComponent("kokoro.tar.bz2")
                    try? FileManager.default.removeItem(at: target)
                    try FileManager.default.moveItem(at: location, to: target)
                    archive = target
                } catch {
                    EventLog.shared.error("Kokoro download: file not moved, \(EventLog.describe(error))")
                    failure = error.localizedDescription
                }
            } else {
                EventLog.shared.error("Kokoro download failed: HTTP \((response as? HTTPURLResponse)?.statusCode ?? 0), "
                    + (error.map(EventLog.describe) ?? "no error code"))
                failure = error?.localizedDescription ?? "HTTP \((response as? HTTPURLResponse)?.statusCode ?? 0)"
            }
            let downloaded = archive
            let message = failure
            Task { @MainActor in self.downloadFinished(archive: downloaded, failure: message) }
        }
        observation = task.progress.observe(\.fractionCompleted) { progress, _ in
            let fraction = progress.fractionCompleted
            Task { @MainActor in self.updateProgress(fraction) }
        }
        self.task = task
        task.resume()
    }

    func cancelDownload() {
        task?.cancel()
    }

    func remove() {
        try? FileManager.default.removeItem(at: directory)
        state = .notInstalled
    }

    private func updateProgress(_ fraction: Double) {
        guard case .downloading(let current) = state, fraction - current >= 0.01 || fraction >= 1 else { return }
        state = .downloading(fraction)
    }

    private func downloadFinished(archive: URL?, failure: String?) {
        task = nil
        observation = nil
        guard let archive else {
            state = failure.map { .failed($0) } ?? .notInstalled
            return
        }
        state = .extracting
        let modelsDirectory = self.modelsDirectory
        let directory = self.directory
        Task.detached(priority: .userInitiated) {
            let failure = KokoroModel.extract(archive, into: modelsDirectory, replacing: directory)
            await self.extractionFinished(failure: failure)
        }
    }

    private func extractionFinished(failure: String?) {
        if let failure {
            state = .failed(failure)
        } else {
            state = isComplete ? .installed : .failed("The model archive is incomplete.")
        }
        if state == .installed {
            EventLog.shared.info("Kokoro model installed")
        } else {
            EventLog.shared.error(failure == nil ? "Kokoro model incomplete after extraction"
                                                 : "Kokoro model extraction failed")
        }
    }

    // Unpacks with the system tar (bzip2 archive), then deletes the archive.
    // Returns an error message on failure.
    private nonisolated static func extract(_ archive: URL, into folder: URL, replacing directory: URL) -> String? {
        defer { try? FileManager.default.removeItem(at: archive) }
        try? FileManager.default.removeItem(at: directory)
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/tar")
        process.arguments = ["-xjf", archive.path, "-C", folder.path]
        do {
            try process.run()
        } catch {
            return error.localizedDescription
        }
        process.waitUntilExit()
        return process.terminationStatus == 0 ? nil : "tar exited with status \(process.terminationStatus)"
    }
}
