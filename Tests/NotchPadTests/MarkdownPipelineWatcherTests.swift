import XCTest
@testable import NotchPad

@MainActor
final class MarkdownPipelineWatcherTests: XCTestCase {
    private var tempDir: URL!

    override func setUp() {
        super.setUp()
        tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("notchpad-watcher-tests-\(UUID().uuidString)", isDirectory: true)
        try? FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
    }

    override func tearDown() {
        try? FileManager.default.removeItem(at: tempDir)
        super.tearDown()
    }

    func testDirectWriteAndAtomicReplaceTriggerDebouncedCallback() async throws {
        let fileURL = tempDir.appendingPathComponent("pipeline.md")
        try "## Draft\n- Initial\n".write(to: fileURL, atomically: false, encoding: .utf8)

        let directExp = expectation(description: "direct write triggers callback")
        let atomicExp = expectation(description: "atomic replace triggers callback")
        var hits = 0

        let watcher = MarkdownPipelineWatcher(debounce: .milliseconds(80)) { changedPath in
            XCTAssertEqual(changedPath, fileURL.standardizedFileURL.path)
            hits += 1
            if hits == 1 {
                directExp.fulfill()
            } else if hits == 2 {
                atomicExp.fulfill()
            }
        }
        watcher.update(filePaths: [fileURL.path])

        // Rapid direct writes should coalesce cleanly.
        try "## Draft\n- Edit 1\n".write(to: fileURL, atomically: false, encoding: .utf8)
        try "## Draft\n- Edit 2\n".write(to: fileURL, atomically: false, encoding: .utf8)
        await fulfillment(of: [directExp], timeout: 2.0)

        // Atomic replace renames a temp file over the target path.
        try "## Draft\n- Atomic Edit\n".write(to: fileURL, atomically: true, encoding: .utf8)
        await fulfillment(of: [atomicExp], timeout: 2.0)

        watcher.stop()
    }

    func testStopPreventsFurtherCallbacks() async throws {
        let fileURL = tempDir.appendingPathComponent("stopped.md")
        try "## Draft\n- Start\n".write(to: fileURL, atomically: false, encoding: .utf8)

        var callCount = 0
        let watcher = MarkdownPipelineWatcher(debounce: .milliseconds(50)) { _ in
            callCount += 1
        }
        watcher.update(filePaths: [fileURL.path])
        watcher.stop()

        try "## Draft\n- After stop\n".write(to: fileURL, atomically: true, encoding: .utf8)
        try? await Task.sleep(for: .milliseconds(200))
        XCTAssertEqual(callCount, 0)
    }
}
