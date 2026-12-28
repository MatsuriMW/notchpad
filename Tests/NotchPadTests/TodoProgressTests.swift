import Foundation
import XCTest
@testable import NotchPadCore

final class TodoProgressTests: XCTestCase {
    func testClampBounds() {
        XCTAssertEqual(TodoProgress.clamp(-42), 0)
        XCTAssertEqual(TodoProgress.clamp(0), 0)
        XCTAssertEqual(TodoProgress.clamp(65), 65)
        XCTAssertEqual(TodoProgress.clamp(100), 100)
        XCTAssertEqual(TodoProgress.clamp(250), 100)
    }

    func testParseValidAndFullWidthInputs() {
        XCTAssertEqual(TodoProgress.parse("0"), 0)
        XCTAssertEqual(TodoProgress.parse("25"), 25)
        XCTAssertEqual(TodoProgress.parse(" 65 % "), 65)
        XCTAssertEqual(TodoProgress.parse("100%"), 100)
        XCTAssertEqual(TodoProgress.parse("+40%"), 40)
        XCTAssertEqual(TodoProgress.parse("-5%"), 0)
        XCTAssertEqual(TodoProgress.parse("120"), 100)
        XCTAssertEqual(TodoProgress.parse("７５％"), 75)
        XCTAssertEqual(TodoProgress.parse("－１０％"), 0)
        XCTAssertEqual(TodoProgress.parse("　50　%"), 50)
    }

    func testParseRejectsInvalidInputs() {
        XCTAssertNil(TodoProgress.parse(""))
        XCTAssertNil(TodoProgress.parse("   "))
        XCTAssertNil(TodoProgress.parse("%"))
        XCTAssertNil(TodoProgress.parse("abc"))
        XCTAssertNil(TodoProgress.parse("50a"))
        XCTAssertNil(TodoProgress.parse("12.5"))
        XCTAssertNil(TodoProgress.parse("50%%"))
        XCTAssertNil(TodoProgress.parse("--5"))
    }

    func testFormattingFractionAndTone() {
        XCTAssertEqual(TodoProgress.formatted(-10), "0%")
        XCTAssertEqual(TodoProgress.formatted(65), "65%")
        XCTAssertEqual(TodoProgress.formatted(130), "100%")

        XCTAssertEqual(TodoProgress.fraction(-10), 0.0, accuracy: 0.0001)
        XCTAssertEqual(TodoProgress.fraction(25), 0.25, accuracy: 0.0001)
        XCTAssertEqual(TodoProgress.fraction(140), 1.0, accuracy: 0.0001)

        XCTAssertEqual(TodoProgress.tone(for: 0), .zero)
        XCTAssertEqual(TodoProgress.tone(for: 1), .inProgress)
        XCTAssertEqual(TodoProgress.tone(for: 99), .inProgress)
        XCTAssertEqual(TodoProgress.tone(for: 100), .complete)
    }

    func testPercentFromFraction() {
        XCTAssertEqual(TodoProgress.percent(fromFraction: 0.0), 0)
        XCTAssertEqual(TodoProgress.percent(fromFraction: 0.3), 30)
        XCTAssertEqual(TodoProgress.percent(fromFraction: 0.654), 65)
        XCTAssertEqual(TodoProgress.percent(fromFraction: 0.655), 66)
        XCTAssertEqual(TodoProgress.percent(fromFraction: 1.0), 100)
        XCTAssertEqual(TodoProgress.percent(fromFraction: -0.5), 0)
        XCTAssertEqual(TodoProgress.percent(fromFraction: 1.8), 100)
        XCTAssertEqual(TodoProgress.percent(fromFraction: .nan), 0)
        XCTAssertEqual(TodoProgress.percent(fromFraction: .infinity), 0)
        XCTAssertEqual(TodoProgress.percent(fromFraction: -.infinity), 0)
    }

    func testSanitizedMapAndDiskCacheRoundTrip() throws {
        let dirty: [String: Int] = [
            "  ": 50,
            "obs:/demo/a.md|Task": 140,
            " rem:123 ": -20,
        ]
        XCTAssertEqual(TodoProgress.sanitizedMap(dirty), [
            "obs:/demo/a.md|Task": 100,
            "rem:123": 0,
        ])

        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("notchpad-progress-test-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: dir) }

        let cache = DiskSnapshotCache<[String: Int]>(fileURL: dir.appendingPathComponent("todo-progress.json"))
        let payload = ["obs:/demo/a.md|Task": 65, "rem:1": 100]
        cache.save(payload)
        let loaded = cache.load()?.value
        XCTAssertEqual(loaded, payload)
    }

    func testObsidianTaskMakePinKeyMatchesInstancePinKey() {
        let task = ObsidianTask(
            id: "/demo/2026_12_23.md:1",
            filePath: "/demo/2026_12_23.md",
            fileName: "2026_12_23.md",
            day: Date(timeIntervalSince1970: 0),
            dayKey: "2026_12_23",
            lineIndex: 1,
            keyword: "TODO",
            isCheckbox: false,
            isDone: false,
            title: "Ship v1.11.0",
            timePrefix: nil,
            rawLine: "- TODO Ship v1.11.0"
        )
        let key = ObsidianTask.makePinKey(filePath: "/demo/2026_12_23.md", title: "Ship v1.11.0")
        XCTAssertEqual(key, "obs:/demo/2026_12_23.md|Ship v1.11.0")
        XCTAssertEqual(key, task.pinKey)
    }
}
