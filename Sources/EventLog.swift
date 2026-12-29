import Foundation
import MetricKit

// A small activity log on this Mac, for problem reports. It is only sent when
// the user sends a report. Reports can end up in public issues, so entries
// must never contain file names, paths or document text: log counts, page
// numbers, settings and error codes (describe(_:)) only.
final class EventLog: @unchecked Sendable {
    static let shared = EventLog()

    // The last start found no clean quit before it: crash, hang or force quit.
    let previousSessionEndedUnexpectedly: Bool

    let fileURL: URL
    private let previousFileURL: URL
    private let markerURL: URL
    private static let maxBytes = 200_000
    private let lock = NSLock()
    private var lastMessage = ""
    private let formatter: DateFormatter

    private init() {
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        let folder = support.appendingPathComponent("Falario/Logs", isDirectory: true)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        fileURL = folder.appendingPathComponent("falario.log")
        previousFileURL = folder.appendingPathComponent("falario.previous.log")
        markerURL = folder.appendingPathComponent("running")
        formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd HH:mm:ss.SSS"

        previousSessionEndedUnexpectedly = FileManager.default.fileExists(atPath: markerURL.path)
        FileManager.default.createFile(atPath: markerURL.path, contents: nil)

        info("Started Falario \(AppVersion.label), macOS \(ProcessInfo.processInfo.operatingSystemVersionString)")
        if previousSessionEndedUnexpectedly {
            error("The previous session did not quit normally (crash, hang or force quit)")
        }
    }

    func info(_ message: String) { write("INFO ", message) }
    func error(_ message: String) { write("ERROR", message) }

    // Call when the app quits normally.
    func markCleanExit() {
        info("Quit")
        try? FileManager.default.removeItem(at: markerURL)
    }

    // Domain and code only: localized descriptions often name the file.
    static func describe(_ error: Error) -> String {
        let error = error as NSError
        return "\(error.domain) \(error.code)"
    }

    // The newest lines, oldest first.
    func recentLines(_ count: Int = 200) -> [String] {
        lock.lock()
        defer { lock.unlock() }
        var lines: [String] = []
        for url in [previousFileURL, fileURL] {
            guard let data = try? Data(contentsOf: url) else { continue }
            lines += String(decoding: data, as: UTF8.self).split(separator: "\n").map(String.init)
        }
        return Array(lines.suffix(count))
    }

    private func write(_ level: String, _ message: String) {
        lock.lock()
        defer { lock.unlock() }
        // A failure that repeats with every phrase is noted once.
        guard message != lastMessage else { return }
        lastMessage = message
        let data = Data("\(formatter.string(from: Date())) \(level) \(message)\n".utf8)
        let size = (try? FileManager.default.attributesOfItem(atPath: fileURL.path))?[.size] as? Int ?? 0
        if size > Self.maxBytes {
            try? FileManager.default.removeItem(at: previousFileURL)
            try? FileManager.default.moveItem(at: fileURL, to: previousFileURL)
        }
        if let handle = try? FileHandle(forWritingTo: fileURL) {
            defer { try? handle.close() }
            _ = try? handle.seekToEnd()
            try? handle.write(contentsOf: data)
        } else {
            try? data.write(to: fileURL)
        }
    }
}

// Crash and hang diagnostics that macOS collects itself (MetricKit) and hands
// over at a later start. Only codes and call stack addresses go into the log.
final class CrashDiagnostics: NSObject, MXMetricManagerSubscriber, @unchecked Sendable {
    static let shared = CrashDiagnostics()

    func start() {
        MXMetricManager.shared.add(self)
    }

    func didReceive(_ payloads: [MXDiagnosticPayload]) {
        for payload in payloads {
            for crash in payload.crashDiagnostics ?? [] {
                EventLog.shared.error("Crash report (\(crash.applicationVersion)): "
                    + "exception \(crash.exceptionType?.stringValue ?? "-"), "
                    + "code \(crash.exceptionCode?.stringValue ?? "-"), "
                    + "signal \(crash.signal?.stringValue ?? "-")"
                    + Self.stack(crash.callStackTree))
            }
            for hang in payload.hangDiagnostics ?? [] {
                let seconds = hang.hangDuration.converted(to: .seconds).value
                EventLog.shared.error("Hang report (\(hang.applicationVersion)): "
                    + String(format: "%.1f s", seconds) + Self.stack(hang.callStackTree))
            }
        }
    }

    // The top frames of the crashing (or first) thread as "binary+offset".
    // Function names come from atos with the released binary.
    private static func stack(_ tree: MXCallStackTree) -> String {
        guard let json = try? JSONSerialization.jsonObject(with: tree.jsonRepresentation()) as? [String: Any],
              let stacks = json["callStacks"] as? [[String: Any]],
              let stack = stacks.first(where: { $0["threadAttributed"] as? Bool == true }) ?? stacks.first
        else { return "" }
        var frame = (stack["callStackRootFrames"] as? [[String: Any]])?.first
        var frames: [String] = []
        while let current = frame, frames.count < 20 {
            let binary = current["binaryName"] as? String ?? "?"
            let offset = (current["offsetIntoBinaryTextSegment"] as? NSNumber)?.intValue ?? 0
            frames.append("\(binary)+\(offset)")
            frame = (current["subFrames"] as? [[String: Any]])?.first
        }
        return frames.isEmpty ? "" : "; stack: " + frames.joined(separator: " < ")
    }
}
