import XCTest
@testable import NotchPadCore

final class DayBoundaryTests: XCTestCase {
    private var shanghaiCalendar: Calendar {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "Asia/Shanghai")!
        return cal
    }

    private func makeDate(_ y: Int, _ m: Int, _ d: Int, _ h: Int, _ min: Int, calendar: Calendar) -> Date {
        calendar.date(from: DateComponents(year: y, month: m, day: d, hour: h, minute: min, second: 0))!
    }

    func testTimeStringParsingAndFormatting() {
        XCTAssertEqual(DayBoundary(timeString: "07:00"), DayBoundary(hour: 7, minute: 0))
        XCTAssertEqual(DayBoundary(timeString: "7:30")?.formatted, "07:30")
        XCTAssertEqual(DayBoundary(timeString: "7")?.formatted, "07:00")
        XCTAssertEqual(DayBoundary(timeString: "07：15")?.formatted, "07:15")
        XCTAssertEqual(DayBoundary(timeString: "00:00"), .midnight)
        XCTAssertNil(DayBoundary(timeString: ""))
        XCTAssertNil(DayBoundary(timeString: "24:00"))
        XCTAssertNil(DayBoundary(timeString: "07:60"))
        XCTAssertNil(DayBoundary(timeString: "07:123"))
        XCTAssertNil(DayBoundary(timeString: "abc"))
    }

    func testLogicalDayAndBoundaryRolloverAt0700() {
        let cal = shanghaiCalendar
        let boundary = DayBoundary(hour: 7, minute: 0)

        let dec23Start = makeDate(2026, 12, 23, 0, 0, calendar: cal)
        let dec24Start = makeDate(2026, 12, 24, 0, 0, calendar: cal)

        let dec23Night = makeDate(2026, 12, 23, 23, 59, calendar: cal)
        let dec24LateNight = makeDate(2026, 12, 24, 0, 48, calendar: cal)
        let dec24BeforeCutoff = makeDate(2026, 12, 24, 6, 59, calendar: cal)
        let dec24AtCutoff = makeDate(2026, 12, 24, 7, 0, calendar: cal)

        XCTAssertEqual(boundary.logicalDay(for: dec23Night, calendar: cal), dec23Start)
        XCTAssertEqual(boundary.logicalDay(for: dec24LateNight, calendar: cal), dec23Start)
        XCTAssertEqual(boundary.logicalDay(for: dec24BeforeCutoff, calendar: cal), dec23Start)
        XCTAssertEqual(boundary.logicalDay(for: dec24AtCutoff, calendar: cal), dec24Start)

        XCTAssertTrue(boundary.isLogicalToday(dec23Start, relativeTo: dec24LateNight, calendar: cal))
        XCTAssertTrue(boundary.isLogicalYesterday(makeDate(2026, 12, 22, 0, 0, calendar: cal), relativeTo: dec24LateNight, calendar: cal))
        XCTAssertFalse(boundary.isLogicalToday(dec24Start, relativeTo: dec24LateNight, calendar: cal))

        let interval = boundary.interval(forLogicalDay: dec23Start, calendar: cal)
        XCTAssertEqual(interval.start, makeDate(2026, 12, 23, 7, 0, calendar: cal))
        XCTAssertEqual(interval.end, makeDate(2026, 12, 24, 7, 0, calendar: cal))

        XCTAssertEqual(boundary.nextRolloverDate(after: dec24LateNight, calendar: cal), makeDate(2026, 12, 24, 7, 0, calendar: cal))
        XCTAssertEqual(boundary.nextRolloverDate(after: dec24AtCutoff, calendar: cal), makeDate(2026, 12, 25, 7, 0, calendar: cal))
    }

    func testLookbackIntervalWithCustomBoundary() {
        let cal = shanghaiCalendar
        let boundary = DayBoundary(hour: 7, minute: 0)
        let ref = makeDate(2026, 12, 24, 2, 15, calendar: cal)

        let bounds1 = boundary.lookbackInterval(days: 1, referenceDate: ref, calendar: cal)
        XCTAssertEqual(bounds1.logicalToday, makeDate(2026, 12, 23, 0, 0, calendar: cal))
        XCTAssertEqual(bounds1.oldestLogicalDay, makeDate(2026, 12, 23, 0, 0, calendar: cal))
        XCTAssertEqual(bounds1.realStart, makeDate(2026, 12, 23, 7, 0, calendar: cal))

        let bounds3 = boundary.lookbackInterval(days: 3, referenceDate: ref, calendar: cal)
        XCTAssertEqual(bounds3.oldestLogicalDay, makeDate(2026, 12, 21, 0, 0, calendar: cal))
        XCTAssertEqual(bounds3.realStart, makeDate(2026, 12, 21, 7, 0, calendar: cal))
    }

    func testDSTTransitionRemainsWallClockAccurate() {
        var nyCal = Calendar(identifier: .gregorian)
        nyCal.timeZone = TimeZone(identifier: "America/New_York")!
        let boundary = DayBoundary(hour: 7, minute: 0)

        // 2026-11-01 is fall-back DST day in America/New_York
        let ref = nyCal.date(from: DateComponents(year: 2026, month: 11, day: 1, hour: 6, minute: 30))!
        XCTAssertEqual(
            boundary.logicalDay(for: ref, calendar: nyCal),
            nyCal.date(from: DateComponents(year: 2026, month: 10, day: 31, hour: 0, minute: 0))!
        )
        let after = nyCal.date(from: DateComponents(year: 2026, month: 11, day: 1, hour: 7, minute: 0))!
        XCTAssertEqual(
            boundary.logicalDay(for: after, calendar: nyCal),
            nyCal.date(from: DateComponents(year: 2026, month: 11, day: 1, hour: 0, minute: 0))!
        )
    }

    func testTimestampForLogicalDayAndTimePrefix() {
        let cal = shanghaiCalendar
        let dec23 = makeDate(2026, 12, 23, 0, 0, calendar: cal)

        let midnight = DayBoundary.midnight
        XCTAssertEqual(midnight.timestamp(forLogicalDay: dec23, timePrefix: nil, calendar: cal), dec23)
        XCTAssertEqual(midnight.timestamp(forLogicalDay: dec23, timePrefix: "02:15", calendar: cal), makeDate(2026, 12, 23, 2, 15, calendar: cal))
        XCTAssertEqual(midnight.timestamp(forLogicalDay: dec23, timePrefix: "14：30", calendar: cal), makeDate(2026, 12, 23, 14, 30, calendar: cal))
        XCTAssertEqual(midnight.timestamp(forLogicalDay: dec23, timePrefix: "25:99", calendar: cal), dec23)

        let boundary7 = DayBoundary(hour: 7, minute: 0)
        XCTAssertEqual(boundary7.timestamp(forLogicalDay: dec23, timePrefix: nil, calendar: cal), makeDate(2026, 12, 23, 7, 0, calendar: cal))
        XCTAssertEqual(boundary7.timestamp(forLogicalDay: dec23, timePrefix: "07:00", calendar: cal), makeDate(2026, 12, 23, 7, 0, calendar: cal))
        XCTAssertEqual(boundary7.timestamp(forLogicalDay: dec23, timePrefix: "23:45", calendar: cal), makeDate(2026, 12, 23, 23, 45, calendar: cal))
        XCTAssertEqual(boundary7.timestamp(forLogicalDay: dec23, timePrefix: "01:30", calendar: cal), makeDate(2026, 12, 24, 1, 30, calendar: cal))
        XCTAssertEqual(boundary7.timestamp(forLogicalDay: dec23, timePrefix: "06：59", calendar: cal), makeDate(2026, 12, 24, 6, 59, calendar: cal))
        XCTAssertEqual(boundary7.timestamp(forLogicalDay: dec23, timePrefix: "99:00", calendar: cal), makeDate(2026, 12, 23, 7, 0, calendar: cal))
    }

    func testTimestampDuringSpringForwardDSTGapUsesNextValidTime() {
        var nyCal = Calendar(identifier: .gregorian)
        nyCal.timeZone = TimeZone(identifier: "America/New_York")!
        let boundary = DayBoundary(hour: 7, minute: 0)
        // 2026-03-08 02:00-02:59 does not exist in America/New_York (spring-forward to 03:00 EDT).
        let logicalMar7 = makeDate(2026, 3, 7, 0, 0, calendar: nyCal)
        let resolved = boundary.timestamp(forLogicalDay: logicalMar7, timePrefix: "02:30", calendar: nyCal)
        let comps = nyCal.dateComponents([.year, .month, .day, .hour, .minute], from: resolved)
        XCTAssertEqual(comps.year, 2026)
        XCTAssertEqual(comps.month, 3)
        XCTAssertEqual(comps.day, 8)
        XCTAssertEqual(comps.hour, 3)
        XCTAssertEqual(comps.minute, 0)
    }

    func testCachedWindowDoesNotCorruptDSTFallBackOrAdjacentDays() {
        var nyCal = Calendar(identifier: .gregorian)
        nyCal.timeZone = TimeZone(identifier: "America/Los_Angeles")!
        let boundary = DayBoundary(hour: 7, minute: 0)
        let nov1 = makeDate(2026, 11, 1, 0, 0, calendar: nyCal)
        let oct31 = makeDate(2026, 10, 31, 0, 0, calendar: nyCal)
        let nov2 = makeDate(2026, 11, 2, 0, 0, calendar: nyCal)

        // Warm cache across normal, transition-adjacent, and DST days
        let stableTs = boundary.timestamp(forLogicalDay: nov2, timePrefix: "09:30", calendar: nyCal)
        let stableComps = nyCal.dateComponents([.year, .month, .day, .hour, .minute], from: stableTs)
        XCTAssertEqual([stableComps.year, stableComps.month, stableComps.day, stableComps.hour, stableComps.minute], [2026, 11, 2, 9, 30])

        let adjTs = boundary.timestamp(forLogicalDay: oct31, timePrefix: "02:30", calendar: nyCal)
        let adjComps = nyCal.dateComponents([.year, .month, .day, .hour, .minute], from: adjTs)
        XCTAssertEqual([adjComps.year, adjComps.month, adjComps.day, adjComps.hour, adjComps.minute], [2026, 11, 1, 2, 30])

        let dstTs = boundary.timestamp(forLogicalDay: nov1, timePrefix: "06:15", calendar: nyCal)
        let dstComps = nyCal.dateComponents([.year, .month, .day, .hour, .minute], from: dstTs)
        XCTAssertEqual([dstComps.year, dstComps.month, dstComps.day, dstComps.hour, dstComps.minute], [2026, 11, 2, 6, 15])
    }
}
