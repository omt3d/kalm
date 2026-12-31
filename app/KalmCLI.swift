import Foundation

struct CLIResult {
    enum Kind { case ran, missing, launchFailed, timedOut }
    var kind: Kind
    var code: Int32
    var out: Data
    var err: String

    var ok: Bool { kind == .ran && code == 0 }
    var cancelled: Bool { kind == .ran && code == 3 }
    var outText: String { String(decoding: out, as: UTF8.self) }

    /// One human-readable line for the user.
    var errorLine: String {
        switch kind {
        case .missing: return L10n.cliMissing
        case .launchFailed: return L10n.cliLaunchFailed
        case .timedOut: return L10n.cliTimeout
        case .ran:
            let line = err.split(whereSeparator: \.isNewline)
                .map { $0.trimmingCharacters(in: .whitespaces) }
                .last { !$0.isEmpty }
            return line ?? L10n.cliFailed(code)
        }
    }
}

private final class Box: @unchecked Sendable {
    private let lock = NSLock()
    private var _out = Data()
    private var _err = Data()
    private var _timedOut = false
    var out: Data { lock.lock(); defer { lock.unlock() }; return _out }
    var err: Data { lock.lock(); defer { lock.unlock() }; return _err }
    var timedOut: Bool { lock.lock(); defer { lock.unlock() }; return _timedOut }
    func setOut(_ d: Data) { lock.lock(); _out = d; lock.unlock() }
    func setErr(_ d: Data) { lock.lock(); _err = d; lock.unlock() }
    func markTimedOut() { lock.lock(); _timedOut = true; lock.unlock() }
}

enum KalmCLI {
    static var executableURL: URL? {
        let path: String
        if let env = ProcessInfo.processInfo.environment["KALM_CLI"], !env.isEmpty {
            path = env
        } else {
            path = Bundle.main.bundleURL.appendingPathComponent("Contents/Helpers/kalm").path
        }
        return FileManager.default.isExecutableFile(atPath: path) ? URL(fileURLWithPath: path) : nil
    }

    /// Runs the CLI off the main thread. `timeout == nil` waits forever (setup, uninstall).
    static func run(_ args: [String], timeout: TimeInterval? = 20) async -> CLIResult {
        await withCheckedContinuation { cont in
            DispatchQueue.global(qos: .userInitiated).async {
                cont.resume(returning: runSync(args, timeout: timeout))
            }
        }
    }

    private static func runSync(_ args: [String], timeout: TimeInterval?) -> CLIResult {
        guard let url = executableURL else {
            return CLIResult(kind: .missing, code: -1, out: Data(), err: "")
        }
        let process = Process()
        process.executableURL = url
        process.arguments = args
        process.standardInput = FileHandle.nullDevice
        let outPipe = Pipe()
        let errPipe = Pipe()
        process.standardOutput = outPipe
        process.standardError = errPipe

        do { try process.run() } catch {
            return CLIResult(kind: .launchFailed, code: -1, out: Data(), err: "")
        }

        let box = Box()
        let group = DispatchGroup()
        group.enter()
        DispatchQueue.global().async {
            box.setOut(outPipe.fileHandleForReading.readDataToEndOfFile())
            group.leave()
        }
        group.enter()
        DispatchQueue.global().async {
            box.setErr(errPipe.fileHandleForReading.readDataToEndOfFile())
            group.leave()
        }

        var watchdog: DispatchWorkItem?
        if let timeout {
            let pid = process.processIdentifier
            let item = DispatchWorkItem {
                guard process.isRunning else { return }
                box.markTimedOut()
                process.terminate()
                DispatchQueue.global().asyncAfter(deadline: .now() + 2) {
                    if process.isRunning { kill(pid, SIGKILL) }
                }
            }
            watchdog = item
            DispatchQueue.global().asyncAfter(deadline: .now() + timeout, execute: item)
        }

        process.waitUntilExit()
        watchdog?.cancel()
        // A grandchild could keep a pipe open; do not wait forever once the process is gone.
        _ = group.wait(timeout: .now() + (box.timedOut ? 2 : 5))

        let errText = String(decoding: box.err, as: UTF8.self)
        if box.timedOut {
            return CLIResult(kind: .timedOut, code: process.terminationStatus, out: box.out, err: errText)
        }
        return CLIResult(kind: .ran, code: process.terminationStatus, out: box.out, err: errText)
    }
}
