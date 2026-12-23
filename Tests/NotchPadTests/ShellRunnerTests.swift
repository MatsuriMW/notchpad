import XCTest
@testable import NotchPadCore

final class ShellRunnerTests: XCTestCase {
    func testCapturesStdoutAndStderr() async {
        let result = await ShellRunner.run(
            executable: "/bin/sh",
            arguments: ["-c", "printf hello; printf warn >&2"],
            timeout: 5
        )
        guard case .success(let out) = result else { return XCTFail("Expected success, got \(result)") }
        XCTAssertEqual(out.exitCode, 0)
        XCTAssertEqual(out.stdoutString, "hello")
        XCTAssertEqual(out.stderrString, "warn")
    }

    func testConcurrentLargeStdoutAndStderrDoesNotDeadlock() async {
        // Emit >128KB on both stdout and stderr to exceed the 64KB OS pipe buffer.
        let script = """
        import sys
        chunk = "A" * 1024
        for _ in range(150):
            sys.stdout.write(chunk)
            sys.stderr.write(chunk)
        sys.stdout.flush()
        sys.stderr.flush()
        """
        let result = await ShellRunner.run(
            executable: "/usr/bin/python3",
            arguments: ["-c", script],
            timeout: 5
        )
        guard case .success(let out) = result else { return XCTFail("Expected success, got \(result)") }
        XCTAssertEqual(out.exitCode, 0)
        XCTAssertEqual(out.stdout.count, 150 * 1024)
        XCTAssertEqual(out.stderr.count, 150 * 1024)
    }

    func testTimeoutTerminatesProcess() async {
        let start = Date()
        let result = await ShellRunner.run(
            executable: "/bin/sleep",
            arguments: ["10"],
            timeout: 0.3
        )
        let elapsed = Date().timeIntervalSince(start)
        XCTAssertLessThan(elapsed, 2.0)
        guard case .failure(.timedOut) = result else { return XCTFail("Expected timeout, got \(result)") }
    }

    func testTaskCancellationTerminatesProcess() async {
        let start = Date()
        let task = Task {
            await ShellRunner.run(
                executable: "/bin/sleep",
                arguments: ["10"],
                timeout: 10
            )
        }
        try? await Task.sleep(for: .milliseconds(150))
        task.cancel()
        let result = await task.value
        let elapsed = Date().timeIntervalSince(start)
        XCTAssertLessThan(elapsed, 2.0)
        guard case .failure(.cancelled) = result else { return XCTFail("Expected cancelled, got \(result)") }
    }
}
