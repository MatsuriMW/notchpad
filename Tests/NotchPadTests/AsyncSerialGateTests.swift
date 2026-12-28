import XCTest
@testable import NotchPadCore

final class AsyncSerialGateTests: XCTestCase {
    private actor CounterBox {
        private var value = 0
        private var events: [String] = []

        func read() -> Int { value }
        func write(_ next: Int) { value = next }
        func record(_ event: String) { events.append(event) }
        func snapshot() -> (value: Int, events: [String]) { (value, events) }
    }

    func testSerializesConcurrentReadModifyWriteAndPreservesFIFO() async {
        let gate = AsyncSerialGate()
        let box = CounterBox()
        let count = 20

        await withTaskGroup(of: Void.self) { group in
            for idx in 0..<count {
                group.addTask {
                    await gate.run {
                        await box.record("start-\(idx)")
                        let current = await box.read()
                        try? await Task.sleep(for: .milliseconds(2))
                        await box.write(current + 1)
                        await box.record("end-\(idx)")
                    }
                }
            }
        }

        let snap = await box.snapshot()
        XCTAssertEqual(snap.value, count)
        XCTAssertEqual(snap.events.count, count * 2)
        for pair in stride(from: 0, to: snap.events.count, by: 2) {
            let start = snap.events[pair]
            let end = snap.events[pair + 1]
            XCTAssertTrue(start.hasPrefix("start-"))
            XCTAssertEqual(end, start.replacingOccurrences(of: "start-", with: "end-"))
        }
    }
}
