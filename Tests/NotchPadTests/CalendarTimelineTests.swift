import XCTest
@testable import NotchPadCore

final class CalendarTimelineTests: XCTestCase {
    private var shanghaiCalendar: Calendar {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "Asia/Shanghai")!
        return cal
    }

    private func makeDate(_ y: Int, _ m: Int, _ d: Int, _ h: Int, _ min: Int, calendar: Calendar) -> Date {
        calendar.date(from: DateComponents(year: y, month: m, day: d, hour: h, minute: min, second: 0))!
    }

    private func makeEvent(
        id: String,
        title: String,
        start: Date,
        end: Date,
        allDay: Bool = false,
        calID: String = "cal-1",
        calTitle: String = "日历",
        location: String? = nil,
        urlString: String? = nil,
        notes: String? = nil
    ) -> CalendarEvent {
        CalendarEvent(
            id: id,
            eventIdentifier: id,
            title: title,
            startDate: start,
            endDate: end,
            isAllDay: allDay,
            calendarID: calID,
            calendarTitle: calTitle,
            calendarColorHex: "#3B82F6",
            location: location,
            urlString: urlString,
            notesPreview: notes
        )
    }

    func testFilterCalendarsMatchesExactlyAndRejectsEmptySelectors() {
        let all = [
            CalendarSourceInfo(id: "id-1", title: "日历", accountTitle: "iCloud", colorHex: "#3B82F6"),
            CalendarSourceInfo(id: "id-2", title: "工作", accountTitle: "iCloud", colorHex: "#E879F9"),
            CalendarSourceInfo(id: "id-3", title: "日历备份", accountTitle: "Local", colorHex: "#999999"),
        ]
        XCTAssertTrue(CalendarTimelineBuilder.filterCalendars(all, selectedSelectors: []).isEmpty)
        XCTAssertEqual(CalendarTimelineBuilder.filterCalendars(all, selectedSelectors: ["日历"]).map(\.id), ["id-1"])
        XCTAssertEqual(CalendarTimelineBuilder.filterCalendars(all, selectedSelectors: ["id-2"]).map(\.id), ["id-2"])
        XCTAssertTrue(CalendarTimelineBuilder.filterCalendars(all, selectedSelectors: ["不存在"]).isEmpty)
    }

    func testDateRangeAlwaysUsesNaturalCalendarDay() {
        let cal = shanghaiCalendar
        let lateNight = makeDate(2026, 12, 24, 0, 48, calendar: cal)
        let range = CalendarTimelineBuilder.dateRange(days: 1, referenceDate: lateNight, calendar: cal)
        XCTAssertEqual(range.start, makeDate(2026, 12, 24, 0, 0, calendar: cal))
        XCTAssertEqual(range.end, makeDate(2026, 12, 25, 0, 0, calendar: cal))
    }

    func testBuildOrdersEventsDetectsOverlapInsertsNowMarkerAndGaps() {
        let cal = shanghaiCalendar
        let now = makeDate(2026, 12, 24, 11, 0, calendar: cal)

        let events = [
            makeEvent(id: "allday", title: "全天事件", start: makeDate(2026, 12, 24, 0, 0, calendar: cal), end: makeDate(2026, 12, 25, 0, 0, calendar: cal), allDay: true),
            makeEvent(id: "e1", title: "晨会", start: makeDate(2026, 12, 24, 9, 0, calendar: cal), end: makeDate(2026, 12, 24, 9, 30, calendar: cal)),
            makeEvent(id: "e2", title: "评审", start: makeDate(2026, 12, 24, 14, 0, calendar: cal), end: makeDate(2026, 12, 24, 15, 0, calendar: cal)),
            makeEvent(id: "e3", title: "重叠讨论", start: makeDate(2026, 12, 24, 14, 30, calendar: cal), end: makeDate(2026, 12, 24, 15, 30, calendar: cal)),
            makeEvent(id: "e4", title: "晚间复盘", start: makeDate(2026, 12, 24, 17, 0, calendar: cal), end: makeDate(2026, 12, 24, 18, 0, calendar: cal)),
            makeEvent(id: "tmr", title: "明天晨会", start: makeDate(2026, 12, 25, 9, 0, calendar: cal), end: makeDate(2026, 12, 25, 10, 0, calendar: cal)),
        ]

        let timelines = CalendarTimelineBuilder.build(events: events, days: 2, now: now, gapThresholdMinutes: 45, calendar: cal)
        XCTAssertEqual(timelines.count, 2)

        let today = timelines[0]
        XCTAssertTrue(today.isToday)
        XCTAssertEqual(today.allDayEvents.map(\.id), ["allday"])
        XCTAssertEqual(today.timedEventCount, 4)
        XCTAssertEqual(today.totalEventCount, 5)

        // Expected: e1 (past) -> nowMarker (180m to e2) -> e2 -> e3 (overlapping) -> gap (90m) -> e4
        XCTAssertEqual(today.entries.count, 6)
        if case .event(let ev, let status, let overlap) = today.entries[0] {
            XCTAssertEqual(ev.id, "e1")
            XCTAssertEqual(status, .past)
            XCTAssertFalse(overlap)
        } else { XCTFail("Expected e1") }

        if case .nowMarker(_, let nextMins) = today.entries[1] {
            XCTAssertEqual(nextMins, 180)
        } else { XCTFail("Expected nowMarker") }

        if case .event(let ev, let status, let overlap) = today.entries[2] {
            XCTAssertEqual(ev.id, "e2")
            XCTAssertEqual(status, .upcoming(startsInMinutes: 180))
            XCTAssertFalse(overlap)
        } else { XCTFail("Expected e2") }

        if case .event(let ev, _, let overlap) = today.entries[3] {
            XCTAssertEqual(ev.id, "e3")
            XCTAssertTrue(overlap)
        } else { XCTFail("Expected overlapping e3") }

        if case .gap(_, _, let mins) = today.entries[4] {
            XCTAssertEqual(mins, 90)
        } else { XCTFail("Expected 90m gap") }

        if case .event(let ev, _, let overlap) = today.entries[5] {
            XCTAssertEqual(ev.id, "e4")
            XCTAssertFalse(overlap)
        } else { XCTFail("Expected e4") }

        XCTAssertEqual(timelines[1].entries.count, 1)
    }

    func testOngoingEventSuppressesNowMarkerAndSetsSummaryAttention() {
        let cal = shanghaiCalendar
        let now = makeDate(2026, 12, 24, 10, 30, calendar: cal)
        let events = [
            makeEvent(id: "live", title: "进行中会议", start: makeDate(2026, 12, 24, 10, 0, calendar: cal), end: makeDate(2026, 12, 24, 11, 0, calendar: cal)),
        ]
        let timelines = CalendarTimelineBuilder.build(events: events, days: 1, now: now, calendar: cal)
        XCTAssertEqual(timelines[0].entries.count, 1)
        if case .event(_, let status, _) = timelines[0].entries[0] {
            if case .ongoing(let progress, let remaining) = status {
                XCTAssertEqual(progress, 0.5, accuracy: 0.01)
                XCTAssertEqual(remaining, 30)
            } else { XCTFail("Expected ongoing status") }
        } else { XCTFail("Expected event entry") }

        let summary = CalendarTimelineBuilder.summary(events: events, now: now, calendar: cal)
        XCTAssertEqual(summary.ongoing?.id, "live")
        XCTAssertTrue(summary.needsAttentionDot)
        XCTAssertEqual(summary.remainingCount, 1)
    }

    func testExtractMeetingURLAndFormatDuration() {
        XCTAssertEqual(
            CalendarTimelineBuilder.extractMeetingURL(urlString: nil, location: nil, notes: "Join https://meet.google.com/abc-defg-hij now")?.host,
            "meet.google.com"
        )
        XCTAssertEqual(
            CalendarTimelineBuilder.extractMeetingURL(urlString: "https://example.com/room", location: nil, notes: nil)?.absoluteString,
            "https://example.com/room"
        )
        XCTAssertNil(
            CalendarTimelineBuilder.extractMeetingURL(urlString: "ftp://invalid.example.com", location: "Room 301", notes: "Bring laptop")
        )
        XCTAssertEqual(CalendarTimelineBuilder.formatDuration(minutes: 45, zh: true), "45m")
        XCTAssertEqual(CalendarTimelineBuilder.formatDuration(minutes: 120, zh: true), "2h")
        XCTAssertEqual(CalendarTimelineBuilder.formatDuration(minutes: 90, zh: true), "1h30m")
        XCTAssertEqual(CalendarTimelineBuilder.formatDuration(minutes: 90, zh: false), "1h 30m")
    }
}
