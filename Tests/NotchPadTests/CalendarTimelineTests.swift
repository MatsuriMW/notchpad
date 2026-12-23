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

    func testQuickParserDefaultsToNextHalfHourAndOneHourDuration() {
        let cal = shanghaiCalendar
        let now = makeDate(2026, 12, 24, 10, 12, calendar: cal)
        guard let draft = CalendarQuickParser.parse("去健身房", now: now, calendar: cal) else {
            return XCTFail("Expected draft")
        }
        XCTAssertEqual(draft.title, "去健身房")
        XCTAssertFalse(draft.isAllDay)
        XCTAssertFalse(draft.hasExplicitTime)
        XCTAssertFalse(draft.hasExplicitDate)
        XCTAssertEqual(draft.startDate, makeDate(2026, 12, 24, 10, 30, calendar: cal))
        XCTAssertEqual(draft.endDate, makeDate(2026, 12, 24, 11, 30, calendar: cal))
    }

    func testQuickParserSingleStartTimesAndChinesePeriods() {
        let cal = shanghaiCalendar
        let now = makeDate(2026, 12, 24, 8, 0, calendar: cal)

        let d1 = CalendarQuickParser.parse("14:30 评审设计", defaultDurationMinutes: 30, now: now, calendar: cal)
        XCTAssertEqual(d1?.title, "评审设计")
        XCTAssertEqual(d1?.startDate, makeDate(2026, 12, 24, 14, 30, calendar: cal))
        XCTAssertEqual(d1?.endDate, makeDate(2026, 12, 24, 15, 0, calendar: cal))
        XCTAssertTrue(d1?.hasExplicitTime == true)

        let d2 = CalendarQuickParser.parse("下午3点 健身", now: now, calendar: cal)
        XCTAssertEqual(d2?.title, "健身")
        XCTAssertEqual(d2?.startDate, makeDate(2026, 12, 24, 15, 0, calendar: cal))

        let d3 = CalendarQuickParser.parse("早上9点半 对齐", now: now, calendar: cal)
        XCTAssertEqual(d3?.title, "对齐")
        XCTAssertEqual(d3?.startDate, makeDate(2026, 12, 24, 9, 30, calendar: cal))
    }

    func testQuickParserTimeRangesAndOvernight() {
        let cal = shanghaiCalendar
        let now = makeDate(2026, 12, 24, 8, 0, calendar: cal)

        let r1 = CalendarQuickParser.parse("14:30-16:00 录视频", now: now, calendar: cal)
        XCTAssertEqual(r1?.title, "录视频")
        XCTAssertEqual(r1?.startDate, makeDate(2026, 12, 24, 14, 30, calendar: cal))
        XCTAssertEqual(r1?.endDate, makeDate(2026, 12, 24, 16, 0, calendar: cal))
        XCTAssertTrue(r1?.hasExplicitDuration == true)

        let r2 = CalendarQuickParser.parse("下午2点-4点半 讨论", now: now, calendar: cal)
        XCTAssertEqual(r2?.title, "讨论")
        XCTAssertEqual(r2?.startDate, makeDate(2026, 12, 24, 14, 0, calendar: cal))
        XCTAssertEqual(r2?.endDate, makeDate(2026, 12, 24, 16, 30, calendar: cal))

        let r3 = CalendarQuickParser.parse("23:00-01:00 维护", now: now, calendar: cal)
        XCTAssertEqual(r3?.title, "维护")
        XCTAssertEqual(r3?.startDate, makeDate(2026, 12, 24, 23, 0, calendar: cal))
        XCTAssertEqual(r3?.endDate, makeDate(2026, 12, 25, 1, 0, calendar: cal))
    }

    func testQuickParserDatesAndAllDayEndDateConvention() {
        let cal = shanghaiCalendar
        let now = makeDate(2026, 12, 24, 8, 0, calendar: cal)

        let tmr = CalendarQuickParser.parse("明天 10:00 例会", now: now, calendar: cal)
        XCTAssertEqual(tmr?.title, "例会")
        XCTAssertEqual(tmr?.startDate, makeDate(2026, 12, 25, 10, 0, calendar: cal))
        XCTAssertTrue(tmr?.hasExplicitDate == true)

        let day2 = CalendarQuickParser.parse("后天 15:00 体检", now: now, calendar: cal)
        XCTAssertEqual(day2?.title, "体检")
        XCTAssertEqual(day2?.startDate, makeDate(2026, 12, 26, 15, 0, calendar: cal))

        let allDay = CalendarQuickParser.parse("12月31日 全天 跨年旅行", now: now, calendar: cal)
        XCTAssertEqual(allDay?.title, "跨年旅行")
        XCTAssertTrue(allDay?.isAllDay == true)
        XCTAssertEqual(allDay?.startDate, makeDate(2026, 12, 31, 0, 0, calendar: cal))
        // Must end at 23:59:59 same day so EventKit stores a 1-day event
        XCTAssertEqual(
            allDay?.endDate,
            cal.date(from: DateComponents(year: 2026, month: 12, day: 31, hour: 23, minute: 59, second: 59))!
        )

        // Year rollover: "1/2" typed in late December resolves to 2027-01-02
        let jan = CalendarQuickParser.parse("1/2 09:30 新年计划", now: now, calendar: cal)
        XCTAssertEqual(jan?.title, "新年计划")
        XCTAssertEqual(jan?.startDate, makeDate(2027, 1, 2, 9, 30, calendar: cal))
    }

    func testQuickParserPreservesStandaloneNumbersAndRejectsEmpty() {
        let cal = shanghaiCalendar
        let now = makeDate(2026, 12, 24, 10, 0, calendar: cal)

        let d1 = CalendarQuickParser.parse("复习第 5 章", now: now, calendar: cal)
        XCTAssertEqual(d1?.title, "复习第 5 章")
        XCTAssertFalse(d1?.hasExplicitTime == true)

        let d2 = CalendarQuickParser.parse("整理 2026 总结", now: now, calendar: cal)
        XCTAssertEqual(d2?.title, "整理 2026 总结")
        XCTAssertFalse(d2?.hasExplicitTime == true)

        XCTAssertNil(CalendarQuickParser.parse("   ", now: now, calendar: cal))
        XCTAssertNil(CalendarQuickParser.parse("14:30", now: now, calendar: cal))
        XCTAssertNil(CalendarQuickParser.parse("明天 全天", now: now, calendar: cal))
    }

    func testBuildSupports30DayAndCustomRangesWithMultiDayBucketingAndClamping() {
        let cal = shanghaiCalendar
        let now = makeDate(2026, 12, 24, 9, 0, calendar: cal)
        let events = [
            makeEvent(id: "today", title: "今天会议", start: makeDate(2026, 12, 24, 10, 0, calendar: cal), end: makeDate(2026, 12, 24, 11, 0, calendar: cal)),
            makeEvent(id: "span", title: "跨三天行程", start: makeDate(2026, 12, 31, 0, 0, calendar: cal), end: makeDate(2027, 1, 3, 0, 0, calendar: cal), allDay: true),
            makeEvent(id: "far", title: "60天后复查", start: makeDate(2027, 2, 22, 14, 0, calendar: cal), end: makeDate(2027, 2, 22, 15, 0, calendar: cal)),
        ]

        let month = CalendarTimelineBuilder.build(events: events, days: 30, now: now, calendar: cal)
        XCTAssertEqual(month.count, 30)
        XCTAssertEqual(month[0].totalEventCount, 1)
        // Dec 31 = offset 7, Jan 1 = offset 8, Jan 2 = offset 9 (Jan 3 excluded since endDate == Jan 3 00:00)
        XCTAssertEqual(month[7].allDayEvents.map(\.id), ["span"])
        XCTAssertEqual(month[8].allDayEvents.map(\.id), ["span"])
        XCTAssertEqual(month[9].allDayEvents.map(\.id), ["span"])
        XCTAssertTrue(month[10].allDayEvents.isEmpty)

        let custom90 = CalendarTimelineBuilder.build(events: events, days: 90, now: now, calendar: cal)
        XCTAssertEqual(custom90.count, 90)
        XCTAssertEqual(custom90.first(where: { $0.dayKey == "2027-02-22" })?.timedEventCount, 1)

        // Clamped to maxDays (365)
        let clamped = CalendarTimelineBuilder.build(events: events, days: 999, now: now, calendar: cal)
        XCTAssertEqual(clamped.count, CalendarTimelineBuilder.maxDays)
        let clampedRange = CalendarTimelineBuilder.dateRange(days: 999, referenceDate: now, calendar: cal)
        XCTAssertEqual(cal.dateComponents([.day], from: clampedRange.start, to: clampedRange.end).day, CalendarTimelineBuilder.maxDays)
    }
}
