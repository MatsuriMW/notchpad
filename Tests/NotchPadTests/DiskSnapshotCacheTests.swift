import XCTest
@testable import NotchPadCore

final class DiskSnapshotCacheTests: XCTestCase {
    private struct SamplePayload: Codable, Equatable, Sendable {
        var title: String
        var count: Int
    }

    func testSaveAndLoadRoundTrip() {
        let tmp = FileManager.default.temporaryDirectory
            .appendingPathComponent("notchpad-cache-\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: tmp) }

        let cache = DiskSnapshotCache<SamplePayload>(fileURL: tmp)
        let now = Date(timeIntervalSince1970: 1_798_000_000)
        let sample = SamplePayload(title: "hello", count: 42)

        cache.save(sample, at: now)
        let loaded = cache.load()
        XCTAssertNotNil(loaded)
        XCTAssertEqual(loaded?.savedAt, now)
        XCTAssertEqual(loaded?.value, sample)

        cache.clear()
        XCTAssertNil(cache.load())
    }

    func testMissingAndCorruptReturnNil() {
        let tmp = FileManager.default.temporaryDirectory
            .appendingPathComponent("notchpad-corrupt-\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: tmp) }

        let cache = DiskSnapshotCache<SamplePayload>(fileURL: tmp)
        XCTAssertNil(cache.load())

        try? Data("{not valid json".utf8).write(to: tmp)
        XCTAssertNil(cache.load())
    }
}
