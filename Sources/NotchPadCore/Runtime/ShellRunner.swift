import Foundation

public struct ShellResult: Equatable, Sendable {
    public let exitCode: Int32
    public let stdout: Data
    public let stderr: Data

    public init(exitCode: Int32, stdout: Data, stderr: Data) {
        self.exitCode = exitCode
        self.stdout = stdout
        self.stderr = stderr
    }

    public var stdoutString: String {
        String(decoding: stdout, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    public var stderrString: String {
        String(decoding: stderr, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

public enum ShellError: Error, Equatable, Sendable {
    case launchFailed(String)
    case timedOut(TimeInterval)
    case cancelled
}

/// Concurrent-pipe, timeout-safe, cancellation-safe Process runner.
public enum ShellRunner {
    private final class State: @unchecked Sendable {
        let lock = NSLock()
        var process: Process?
        var finished = false
        var didTimeout = false
        var didCancel = false
        var timeoutItem: DispatchWorkItem?
        var stdoutData = Data()
        var stderrData = Data()
    }

    public static func run(
        executable: String,
        arguments: [String],
        timeout: TimeInterval = 30,
        extraPathDirs: [String] = ["/opt/homebrew/bin", "/usr/local/bin"]
    ) async -> Result<ShellResult, ShellError> {
        let state = State()
        return await withTaskCancellationHandler {
            await withCheckedContinuation { cont in
                let process = Process()
                process.executableURL = URL(fileURLWithPath: executable)
                process.arguments = arguments

                var env = ProcessInfo.processInfo.environment
                var pathParts = (env["PATH"] ?? "/usr/bin:/bin").split(separator: ":").map(String.init)
                for dir in extraPathDirs.reversed() where !pathParts.contains(dir) {
                    pathParts.insert(dir, at: 0)
                }
                env["PATH"] = pathParts.joined(separator: ":")
                process.environment = env

                let outPipe = Pipe()
                let errPipe = Pipe()
                process.standardOutput = outPipe
                process.standardError = errPipe

                state.lock.lock()
                if state.didCancel {
                    state.finished = true
                    state.lock.unlock()
                    cont.resume(returning: .failure(.cancelled))
                    return
                }
                state.process = process
                state.lock.unlock()

                let finishGroup = DispatchGroup()
                finishGroup.enter() // stdout read
                finishGroup.enter() // stderr read
                finishGroup.enter() // process termination

                process.terminationHandler = { _ in
                    finishGroup.leave()
                }

                do {
                    try process.run()
                } catch {
                    state.lock.lock()
                    state.finished = true
                    state.process = nil
                    state.lock.unlock()
                    cont.resume(returning: .failure(.launchFailed(error.localizedDescription)))
                    return
                }

                // Read stdout and stderr concurrently to avoid 64KB pipe deadlock.
                DispatchQueue.global(qos: .utility).async {
                    let data = outPipe.fileHandleForReading.readDataToEndOfFile()
                    state.lock.lock()
                    state.stdoutData = data
                    state.lock.unlock()
                    finishGroup.leave()
                }
                DispatchQueue.global(qos: .utility).async {
                    let data = errPipe.fileHandleForReading.readDataToEndOfFile()
                    state.lock.lock()
                    state.stderrData = data
                    state.lock.unlock()
                    finishGroup.leave()
                }

                let timeoutItem = DispatchWorkItem {
                    state.lock.lock()
                    guard !state.finished else {
                        state.lock.unlock()
                        return
                    }
                    state.didTimeout = true
                    let proc = state.process
                    state.lock.unlock()
                    proc?.terminate()
                }
                state.lock.lock()
                state.timeoutItem = timeoutItem
                state.lock.unlock()
                DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + max(0.05, timeout), execute: timeoutItem)

                finishGroup.notify(queue: DispatchQueue.global(qos: .utility)) {
                    state.lock.lock()
                    state.finished = true
                    let item = state.timeoutItem
                    state.timeoutItem = nil
                    let timedOut = state.didTimeout
                    let cancelled = state.didCancel
                    let stdout = state.stdoutData
                    let stderr = state.stderrData
                    let code = process.terminationStatus
                    state.process = nil
                    state.lock.unlock()

                    item?.cancel()

                    if cancelled {
                        cont.resume(returning: .failure(.cancelled))
                    } else if timedOut {
                        cont.resume(returning: .failure(.timedOut(timeout)))
                    } else {
                        cont.resume(returning: .success(ShellResult(exitCode: code, stdout: stdout, stderr: stderr)))
                    }
                }
            }
        } onCancel: {
            state.lock.lock()
            state.didCancel = true
            let proc = state.finished ? nil : state.process
            let item = state.timeoutItem
            state.lock.unlock()
            item?.cancel()
            proc?.terminate()
        }
    }
}
