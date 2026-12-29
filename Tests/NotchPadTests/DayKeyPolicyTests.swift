import Foundation
import XCTest
@testable import NotchPadCore

final class DayKeyPolicyTests: XCTestCase {
    func testDayKeysKeepSavedFoldsAndScrollTargetsDistinct() {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(secondsFromGMT: 8 * 3600)!
        let date = cal.date(from: DateComponents(year: 2027, month: 1, day: 3, hour: 1))!
        XCTAssertEqual(DayKeyPolicy.canonicalDayKey(date, calendar: cal), "2027-01-03")
        XCTAssertEqual(DayKeyPolicy.legacyFoldDayKey(date, calendar: cal), "2027-01-3")
        let last = cal.date(byAdding: .day, value: -3, to: date)!
        XCTAssertEqual(DayKeyPolicy.legacyFoldDayKey(last, calendar: cal), "2026-12-31")
        let days = CalendarTimelineBuilder.build(events: [], days: 4, now: last, calendar: cal)
        XCTAssertEqual(days.map(\.id), ["2026-12-31", "2027-01-01", "2027-01-02", "2027-01-03"])
    }
}
