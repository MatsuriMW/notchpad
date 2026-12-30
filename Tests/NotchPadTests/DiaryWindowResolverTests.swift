import XCTest
@testable import NotchPadCore

final class DiaryWindowResolverTests: XCTestCase {
    private var calendar: Calendar {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(secondsFromGMT: 8 * 3600)!
        return cal
    }

    private func date(_ y: Int, _ m: Int, _ d: Int, _ h: Int = 12, _ min: Int = 0) -> Date {
        calendar.date(from: DateComponents(year: y, month: m, day: d, hour: h, minute: min))!
    }

    func testMissingTodayBackfillsThreeExistingDays() {
        let existing: Set<String> = ["2026_12_30.md", "2026_12_29.md", "2026_12_28.md", "2026_12_27.md"]
        let res = DiaryWindowResolver.resolve(
            requestedDays: 3,
            existingNames: existing,
            dateFormat: "YYYY_MM_DD",
            fileExtension: "md",
            referenceDate: date(2026, 12, 31, 10, 0),
            dayBoundary: .midnight,
            calendar: calendar
        )
        XCTAssertEqual(res.targets.map(\.dayKey), ["2026-12-30", "2026-12-29", "2026-12-28"])
        XCTAssertEqual(ObsidianLineScanner.formatDayKey(res.window.oldestLogicalDay, calendar: calendar), "2026-12-28")
        XCTAssertEqual(ObsidianLineScanner.formatDayKey(res.window.logicalToday, calendar: calendar), "2026-12-31")
        XCTAssertEqual(res.window.effectiveSpanDays, 4)
        XCTAssertTrue(res.window.isBackfilled)
    }

    func testTodayMissingWithRequestedOneDayBackfillsYesterday() {
        let existing: Set<String> = ["2026_12_30.md", "2026_12_29.md"]
        let res = DiaryWindowResolver.resolve(
            requestedDays: 1,
            existingNames: existing,
            dateFormat: "YYYY_MM_DD",
            fileExtension: "md",
            referenceDate: date(2026, 12, 31, 9, 0),
            calendar: calendar
        )
        XCTAssertEqual(res.targets.map(\.dayKey), ["2026-12-30"])
        XCTAssertEqual(res.window.effectiveSpanDays, 2)
        XCTAssertTrue(res.window.isBackfilled)
    }

    func testMidHistoryGapBackfillsUntilThreeExistingFound() {
        let existing: Set<String> = ["2026_12_30.md", "2026_12_28.md", "2026_12_27.md", "2026_12_26.md"]
        let res = DiaryWindowResolver.resolve(
            requestedDays: 3,
            existingNames: existing,
            dateFormat: "YYYY_MM_DD",
            fileExtension: "md",
            referenceDate: date(2026, 12, 31, 10, 0),
            calendar: calendar
        )
        XCTAssertEqual(res.targets.map(\.dayKey), ["2026-12-30", "2026-12-28", "2026-12-27"])
        XCTAssertEqual(res.window.effectiveSpanDays, 5)
        XCTAssertTrue(res.window.isBackfilled)
    }

    func testAllRecentDaysPresentDoesNotMarkBackfilled() {
        let existing: Set<String> = ["2026_12_31.md", "2026_12_30.md", "2026_12_29.md"]
        let res = DiaryWindowResolver.resolve(
            requestedDays: 3,
            existingNames: existing,
            dateFormat: "YYYY_MM_DD",
            fileExtension: "md",
            referenceDate: date(2026, 12, 31, 10, 0),
            calendar: calendar
        )
        XCTAssertEqual(res.targets.map(\.dayKey), ["2026-12-31", "2026-12-30", "2026-12-29"])
        XCTAssertEqual(res.window.effectiveSpanDays, 3)
        XCTAssertFalse(res.window.isBackfilled)
    }

    func testFutureDiaryIsNeverIncluded() {
        let existing: Set<String> = ["2027_01_01.md", "2026_12_30.md"]
        let res = DiaryWindowResolver.resolve(
            requestedDays: 1,
            existingNames: existing,
            dateFormat: "YYYY_MM_DD",
            fileExtension: "md",
            referenceDate: date(2026, 12, 31, 18, 0),
            calendar: calendar
        )
        XCTAssertEqual(res.targets.map(\.dayKey), ["2026-12-30"])
    }

    func testEmptyAndSparseVaultRespectsProbeCap() {
        let empty = DiaryWindowResolver.resolve(
            requestedDays: 3,
            existingNames: [],
            dateFormat: "YYYY-MM-DD",
            referenceDate: date(2026, 12, 31, 12, 0),
            calendar: calendar
        )
        XCTAssertTrue(empty.targets.isEmpty)
        XCTAssertEqual(empty.window.effectiveSpanDays, 3)
        XCTAssertFalse(empty.window.isBackfilled)

        let farOld: Set<String> = ["2025-01-01.md"]
        let capped = DiaryWindowResolver.resolve(
            requestedDays: 3,
            existingNames: farOld,
            dateFormat: "YYYY-MM-DD",
            fileExtension: "md",
            referenceDate: date(2026, 12, 31, 12, 0),
            calendar: calendar,
            maxProbeDays: 30
        )
        XCTAssertTrue(capped.targets.isEmpty)
        XCTAssertEqual(capped.window.effectiveSpanDays, 3)
        XCTAssertFalse(capped.window.isBackfilled)
    }

    func testCustomDayBoundaryAndNestedDateFormat() {
        let existing: Set<String> = ["2026/12/2026_12_29.md", "2026/12/2026_12_28.md"]
        // 02:30 AM on Dec 31 with 07:00 rollover belongs to logical day Dec 30.
        let res = DiaryWindowResolver.resolve(
            requestedDays: 2,
            existingNames: existing,
            dateFormat: "YYYY/MM/YYYY_MM_DD",
            fileExtension: "md",
            referenceDate: date(2026, 12, 31, 2, 30),
            dayBoundary: DayBoundary(hour: 7),
            calendar: calendar
        )
        XCTAssertEqual(ObsidianLineScanner.formatDayKey(res.window.logicalToday, calendar: calendar), "2026-12-30")
        XCTAssertEqual(res.targets.map(\.formattedName), ["2026/12/2026_12_29", "2026/12/2026_12_28"])
        XCTAssertEqual(res.window.effectiveSpanDays, 3)
        XCTAssertTrue(res.window.isBackfilled)
    }
}
