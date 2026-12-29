import XCTest
@testable import NotchPadCore

final class ReminderScheduleParserTests: XCTestCase {
    private var calendar: Calendar {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "Asia/Shanghai")!
        return cal
    }

    private func makeDate(year: Int = 2026, month: Int = 12, day: Int = 29, hour: Int, minute: Int) -> Date {
        calendar.date(from: DateComponents(year: year, month: month, day: day, hour: hour, minute: minute))!
    }

    func testParseTimeOnlyRelativeExpressions() {
        let now = makeDate(hour: 10, minute: 0)

        XCTAssertEqual(
            ReminderScheduleParser.parseTimeOnly("30分钟后", now: now, calendar: calendar),
            makeDate(hour: 10, minute: 30)
        )
        XCTAssertEqual(
            ReminderScheduleParser.parseTimeOnly("半小时后", now: now, calendar: calendar),
            makeDate(hour: 10, minute: 30)
        )
        XCTAssertEqual(
            ReminderScheduleParser.parseTimeOnly("2小时后", now: now, calendar: calendar),
            makeDate(hour: 12, minute: 0)
        )
        XCTAssertEqual(
            ReminderScheduleParser.parseTimeOnly("45m", now: now, calendar: calendar),
            makeDate(hour: 10, minute: 45)
        )
        XCTAssertEqual(
            ReminderScheduleParser.parseTimeOnly("1h", now: now, calendar: calendar),
            makeDate(hour: 11, minute: 0)
        )
        XCTAssertNil(ReminderScheduleParser.parseTimeOnly("买咖啡豆", now: now, calendar: calendar))
    }

    func testParseTimeOnlyAbsoluteAndRollover() {
        let morning = makeDate(hour: 10, minute: 0)
        XCTAssertEqual(
            ReminderScheduleParser.parseTimeOnly("18:30", now: morning, calendar: calendar),
            makeDate(hour: 18, minute: 30)
        )
        XCTAssertEqual(
            ReminderScheduleParser.parseTimeOnly("下午3点半", now: morning, calendar: calendar),
            makeDate(hour: 15, minute: 30)
        )
        XCTAssertEqual(
            ReminderScheduleParser.parseTimeOnly("明天 9:00", now: morning, calendar: calendar),
            makeDate(day: 30, hour: 9, minute: 0)
        )
        XCTAssertEqual(
            ReminderScheduleParser.parseTimeOnly("12/31 10:00", now: morning, calendar: calendar),
            makeDate(day: 31, hour: 10, minute: 0)
        )

        // Typing bare "9点" at 21:00 rolls forward to tomorrow 09:00
        let night = makeDate(hour: 21, minute: 0)
        XCTAssertEqual(
            ReminderScheduleParser.parseTimeOnly("9点", now: night, calendar: calendar),
            makeDate(day: 30, hour: 9, minute: 0)
        )
    }

    func testExtractInlineSchedulePreservesUnscheduledTitles() {
        let now = makeDate(hour: 10, minute: 0)

        let plain = ReminderScheduleParser.extractInlineSchedule(from: "买咖啡豆", now: now, calendar: calendar)
        XCTAssertEqual(plain.title, "买咖啡豆")
        XCTAssertNil(plain.dueDate)
        XCTAssertFalse(plain.hasExplicitSchedule)

        let timed = ReminderScheduleParser.extractInlineSchedule(from: "明天 10:00 沟通上课时间", now: now, calendar: calendar)
        XCTAssertEqual(timed.title, "沟通上课时间")
        XCTAssertEqual(timed.dueDate, makeDate(day: 30, hour: 10, minute: 0))
        XCTAssertTrue(timed.hasExplicitSchedule)

        let relPrefix = ReminderScheduleParser.extractInlineSchedule(from: "30分钟后 给妈妈回电话", now: now, calendar: calendar)
        XCTAssertEqual(relPrefix.title, "给妈妈回电话")
        XCTAssertEqual(relPrefix.dueDate, makeDate(hour: 10, minute: 30))
        XCTAssertTrue(relPrefix.hasExplicitSchedule)

        let relSuffix = ReminderScheduleParser.extractInlineSchedule(from: "关火 半小时后", now: now, calendar: calendar)
        XCTAssertEqual(relSuffix.title, "关火")
        XCTAssertEqual(relSuffix.dueDate, makeDate(hour: 10, minute: 30))
        XCTAssertTrue(relSuffix.hasExplicitSchedule)
    }

    func testAvailablePresetsHidesTonightAfterCutoff() {
        let afternoon = makeDate(hour: 15, minute: 0)
        XCTAssertTrue(ReminderPreset.availablePresets(now: afternoon, calendar: calendar).contains(.tonight))

        let lateEvening = makeDate(hour: 19, minute: 50)
        XCTAssertFalse(ReminderPreset.availablePresets(now: lateEvening, calendar: calendar).contains(.tonight))
    }

    func testScheduleFormatterDisplaysAllStates() {
        let now = makeDate(hour: 10, minute: 0)

        let overdue = ReminderScheduleFormatter.display(for: makeDate(hour: 9, minute: 30), now: now, zh: true, calendar: calendar)
        XCTAssertEqual(overdue.text, "逾期 09:30")
        XCTAssertTrue(overdue.isOverdue)
        XCTAssertFalse(overdue.isSoon)

        let overdueEn = ReminderScheduleFormatter.display(for: makeDate(day: 28, hour: 18, minute: 0), now: now, zh: false, calendar: calendar)
        XCTAssertEqual(overdueEn.text, "Overdue Yest 18:00")
        XCTAssertTrue(overdueEn.isOverdue)

        let soon = ReminderScheduleFormatter.display(for: makeDate(hour: 10, minute: 45), now: now, zh: true, calendar: calendar)
        XCTAssertEqual(soon.text, "45m 后")
        XCTAssertFalse(soon.isOverdue)
        XCTAssertTrue(soon.isSoon)

        let today = ReminderScheduleFormatter.display(for: makeDate(hour: 18, minute: 30), now: now, zh: true, calendar: calendar)
        XCTAssertEqual(today.text, "今天 18:30")
        XCTAssertFalse(today.isOverdue)
        XCTAssertFalse(today.isSoon)

        let tomorrow = ReminderScheduleFormatter.display(for: makeDate(day: 30, hour: 9, minute: 0), now: now, zh: false, calendar: calendar)
        XCTAssertEqual(tomorrow.text, "Tmr 09:00")

        let future = ReminderScheduleFormatter.display(for: makeDate(day: 31, hour: 14, minute: 15), now: now, zh: true, calendar: calendar)
        XCTAssertEqual(future.text, "12/31 14:15")
    }

    func testScheduleFormatterDateOnlyDoesNotShowMidnightOrFalseOverdue() {
        let lateNight = makeDate(day: 29, hour: 23, minute: 0)

        let todayZh = ReminderScheduleFormatter.display(for: makeDate(day: 29, hour: 0, minute: 0), now: lateNight, zh: true, calendar: calendar, dateOnly: true)
        XCTAssertEqual(todayZh.text, "今天")
        XCTAssertFalse(todayZh.isOverdue)
        XCTAssertFalse(todayZh.isSoon)

        let todayEn = ReminderScheduleFormatter.display(for: makeDate(day: 29, hour: 0, minute: 0), now: lateNight, zh: false, calendar: calendar, dateOnly: true)
        XCTAssertEqual(todayEn.text, "Today")
        XCTAssertFalse(todayEn.isOverdue)

        let tomorrowZh = ReminderScheduleFormatter.display(for: makeDate(day: 30, hour: 0, minute: 0), now: lateNight, zh: true, calendar: calendar, dateOnly: true)
        XCTAssertEqual(tomorrowZh.text, "明天")
        XCTAssertFalse(tomorrowZh.isOverdue)

        let tomorrowEn = ReminderScheduleFormatter.display(for: makeDate(day: 30, hour: 0, minute: 0), now: lateNight, zh: false, calendar: calendar, dateOnly: true)
        XCTAssertEqual(tomorrowEn.text, "Tmr")
        XCTAssertFalse(tomorrowEn.isOverdue)

        let yesterdayZh = ReminderScheduleFormatter.display(for: makeDate(day: 28, hour: 0, minute: 0), now: lateNight, zh: true, calendar: calendar, dateOnly: true)
        XCTAssertEqual(yesterdayZh.text, "逾期 昨天")
        XCTAssertTrue(yesterdayZh.isOverdue)

        let yesterdayEn = ReminderScheduleFormatter.display(for: makeDate(day: 28, hour: 0, minute: 0), now: lateNight, zh: false, calendar: calendar, dateOnly: true)
        XCTAssertEqual(yesterdayEn.text, "Overdue Yest")
        XCTAssertTrue(yesterdayEn.isOverdue)

        let pastZh = ReminderScheduleFormatter.display(for: makeDate(day: 20, hour: 0, minute: 0), now: lateNight, zh: true, calendar: calendar, dateOnly: true)
        XCTAssertEqual(pastZh.text, "逾期 12/20")
        XCTAssertTrue(pastZh.isOverdue)

        let pastEn = ReminderScheduleFormatter.display(for: makeDate(day: 20, hour: 0, minute: 0), now: lateNight, zh: false, calendar: calendar, dateOnly: true)
        XCTAssertEqual(pastEn.text, "Overdue 12/20")
        XCTAssertTrue(pastEn.isOverdue)

        let future = ReminderScheduleFormatter.display(for: makeDate(day: 31, hour: 0, minute: 0), now: lateNight, zh: true, calendar: calendar, dateOnly: true)
        XCTAssertEqual(future.text, "12/31")
        XCTAssertFalse(future.isOverdue)
        XCTAssertFalse(future.isSoon)
    }
}
