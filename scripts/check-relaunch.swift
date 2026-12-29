// CI check: starts Falario, quits it the way Cmd-Q does and starts it again.
// Fails when it does not start, shows no window or does not quit.
// Usage: swift scripts/check-relaunch.swift path/to/Falario.app
import AppKit

let appPath = CommandLine.arguments[1]
let bundleID = "net.senncloud.Falario"

// NSRunningApplication only updates while the run loop runs.
func wait(_ seconds: TimeInterval) {
    RunLoop.current.run(until: Date().addingTimeInterval(seconds))
}

func instances() -> [NSRunningApplication] {
    NSRunningApplication.runningApplications(withBundleIdentifier: bundleID)
        .filter { !$0.isTerminated }
}

func windowCount(of pid: pid_t) -> Int {
    let windows = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID)
        as? [[String: Any]] ?? []
    return windows.filter {
        ($0[kCGWindowOwnerPID as String] as? pid_t) == pid && ($0[kCGWindowLayer as String] as? Int) == 0
    }.count
}

@discardableResult
func run(_ tool: String, _ arguments: [String]) -> Int32 {
    let process = Process()
    process.executableURL = URL(fileURLWithPath: tool)
    process.arguments = arguments
    do { try process.run() } catch { return -1 }
    process.waitUntilExit()
    return process.terminationStatus
}

func fail(_ message: String) -> Never {
    print("::error::\(message)")
    // Stacks of a process that hangs.
    for app in instances() {
        run("/usr/bin/sample", ["\(app.processIdentifier)", "3"])
        app.forceTerminate()
    }
    exit(1)
}

for round in 1...3 {
    let status = run("/usr/bin/open", [appPath])
    if status != 0 { fail("Start \(round): open returned \(status)") }
    wait(10)
    guard let app = instances().first else { fail("Start \(round): Falario is not running") }
    let windows = windowCount(of: app.processIdentifier)
    print("Start \(round): pid \(app.processIdentifier), \(windows) window(s)")
    if windows == 0 { fail("Start \(round): Falario shows no window") }
    app.terminate()
    wait(10)
    if !instances().isEmpty { fail("Start \(round): Falario did not quit") }
}
print("Falario starts, quits and starts again")
