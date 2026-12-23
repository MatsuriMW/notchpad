import XCTest
@testable import NotchPadCore

final class DayRangePolicyTests: XCTestCase {
    func testDefaultsAndClamping() {
        XCTAssertEqual(DayRangePolicy.diary.defaultPresets, [1, 3, 7])
        XCTAssertEqual(DayRangePolicy.diary.allowedRange, 1...90)
        XCTAssertEqual(DayRangePolicy.diary.clamp(0), 1)
        XCTAssertEqual(DayRangePolicy.diary.clamp(120), 90)
        XCTAssertEqual(DayRangePolicy.diary.clamp(14), 14)

        XCTAssertEqual(DayRangePolicy.calendar.defaultPresets, [1, 3, 7, 30])
        XCTAssertEqual(DayRangePolicy.calendar.allowedRange, 1...365)
        XCTAssertEqual(DayRangePolicy.calendar.clamp(-5), 1)
        XCTAssertEqual(DayRangePolicy.calendar.clamp(999), 365)
        XCTAssertEqual(DayRangePolicy.calendar.clamp(45), 45)
    }

    func testNormalizePresetsDeduplicatesSortsAndFilters() {
        XCTAssertEqual(
            DayRangePolicy.calendar.normalizePresets([30, 7, 0, 7, 999, 3, 1]),
            [1, 3, 7, 30]
        )
        XCTAssertEqual(DayRangePolicy.calendar.normalizePresets([]), [1, 3, 7, 30])
        XCTAssertEqual(DayRangePolicy.diary.normalizePresets([0, 999]), [1, 3, 7])
        XCTAssertEqual(DayRangePolicy.diary.normalizePresets(nil), [1, 3, 7])
    }

    func testResolveInitialPreservesValidCustomDays() {
        XCTAssertEqual(DayRangePolicy.calendar.resolveInitial(saved: 14, configured: 1), 14)
        XCTAssertEqual(DayRangePolicy.calendar.resolveInitial(saved: 0, configured: 30), 30)
        XCTAssertEqual(DayRangePolicy.calendar.resolveInitial(saved: 500, configured: nil), 1)
        XCTAssertEqual(DayRangePolicy.diary.resolveInitial(saved: 21, configured: 1), 21)
        XCTAssertEqual(DayRangePolicy.diary.resolveInitial(saved: 120, configured: 3), 3)

        XCTAssertTrue(DayRangePolicy.calendar.isCustom(14, presets: [1, 3, 7, 30]))
        XCTAssertFalse(DayRangePolicy.calendar.isCustom(30, presets: [1, 3, 7, 30]))
    }
}
