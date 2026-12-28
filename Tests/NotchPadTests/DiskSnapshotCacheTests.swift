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

    func testOverwriteWithEmptyStatePersistsAcrossReload() {
        let tmp = FileManager.default.temporaryDirectory
            .appendingPathComponent("notchpad-reload-\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: tmp) }

        let writer = DiskSnapshotCache<[SamplePayload]>(fileURL: tmp)
        let t1 = Date(timeIntervalSince1970: 1_798_000_000)
        let t2 = Date(timeIntervalSince1970: 1_798_000_120)
        writer.save([SamplePayload(title: "stale", count: 1)], at: t1)
        writer.save([], at: t2)

        let reloaded = DiskSnapshotCache<[SamplePayload]>(fileURL: tmp).load()
        XCTAssertEqual(reloaded?.savedAt, t2)
        XCTAssertEqual(reloaded?.value, [])
    }

    func testSaveAsyncOrderedBeforeSubsequentSaveAndClear() {
        let tmp = FileManager.default.temporaryDirectory
            .appendingPathComponent("notchpad-serial-\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: tmp) }

        let cache = DiskSnapshotCache<SamplePayload>(fileURL: tmp)
        let t1 = Date(timeIntervalSince1970: 1_798_000_000)
        let t2 = Date(timeIntervalSince1970: 1_798_000_060)

        for i in 0..<40 {
            cache.saveAsync(SamplePayload(title: "stale-\(i)", count: i), at: t1)
        }
        cache.save(SamplePayload(title: "latest", count: 999), at: t2)

        let afterSave = cache.load()
        XCTAssertEqual(afterSave?.value, SamplePayload(title: "latest", count: 999))
        XCTAssertEqual(afterSave?.savedAt, t2)

        for i in 0..<40 {
            cache.saveAsync(SamplePayload(title: "resurrect-\(i)", count: i), at: t1)
        }
        cache.clear()
        XCTAssertNil(cache.load())
    }
}
