import Foundation
import SwiftUI
import XCTest
@testable import NotchPad
@testable import NotchPadCore

final class AgendaTests: XCTestCase {
    private var cal: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Asia/Shanghai")!
        return calendar
    }

    private func at(_ dayOffset: Int, _ hour: Int, _ minute: Int = 0) -> Date {
        let base = cal.date(from: DateComponents(year: 2026, month: 12, day: 29))!
        let day = cal.date(byAdding: .day, value: dayOffset, to: base)!
        return cal.date(bySettingHour: hour, minute: minute, second: 0, of: day)!
    }

    private func makeEvent(_ id: String, _ title: String, day: Int, startHour: Int, durationMinutes: Int = 60) -> CalendarEvent {
        let start = at(day, startHour)
        return CalendarEvent(
            id: id, eventIdentifier: id, title: title,
            startDate: start, endDate: start.addingTimeInterval(Double(durationMinutes * 60)),
            isAllDay: false, calendarID: "c", calendarTitle: "Calendar", calendarColorHex: ""
        )
    }

    private func makeReminder(_ id: String, _ title: String, due: Date?, dateOnly: Bool = false, done: Bool = false, list: String = "Todo") -> TodoItem {
        TodoItem(id: id, title: title, done: done, created: at(-2, 9), completed: done ? at(0, 9) : nil,
                 list: list, priority: nil, dueDate: due, dateOnly: dateOnly)
    }

    func testAgendaItemsSourceFilteringDeduplicationRangeAndSearch() {
        let now = at(0, 10)
        let events = [
            makeEvent("e1", "课程评审", day: 0, startHour: 11),
            makeEvent("e2", "远期会议", day: 5, startHour: 11),
        ]
        let reminders = [
            makeReminder("r1", "提交评审材料", due: at(0, 14)),
            makeReminder("r1", "提交评审材料（重复）", due: at(0, 14)),
            makeReminder("r2", "已完成任务", due: at(0, 15), done: true),
            makeReminder("r3", "无日期任务", due: nil),
            makeReminder("r4", "超范围任务", due: at(4, 10)),
            makeReminder("r5", "逾期任务", due: at(-1, 18)),
        ]

        let all = AgendaItems(events: events, reminders: reminders, source: .all, days: 3, now: now, calendar: cal)
        XCTAssertEqual(all.events.map(\.id), ["e1"])
        XCTAssertEqual(all.reminders.map(\.id), ["r1", "r5"])

        let onlyEvents = AgendaItems(events: events, reminders: reminders, source: .events, days: 3, now: now, calendar: cal)
        XCTAssertEqual(onlyEvents.events.map(\.id), ["e1"])
        XCTAssertTrue(onlyEvents.reminders.isEmpty)

        let onlyReminders = AgendaItems(events: events, reminders: reminders, source: .reminders, days: 3, now: now, calendar: cal)
        XCTAssertTrue(onlyReminders.events.isEmpty)
        XCTAssertEqual(onlyReminders.reminders.map(\.id), ["r1", "r5"])

        let searched = all.filtered(SearchQuery("评审"))
        XCTAssertEqual(searched.events.map(\.id), ["e1"])
        XCTAssertEqual(searched.reminders.map(\.id), ["r1"])
    }

    func testAgendaDayOverdueClassificationOrderingAndBodyCount() {
        let now = at(0, 12)
        let items = AgendaItems(
            events: [],
            reminders: [
                makeReminder("late-timed", "上午到期", due: at(0, 10)),
                makeReminder("late-date", "昨天纯日期", due: at(-1, 0), dateOnly: true),
                makeReminder("today-date", "今天纯日期", due: at(0, 0), dateOnly: true),
                makeReminder("afternoon", "下午两点", due: at(0, 14)),
            ],
            source: .reminders, days: 1, now: now, calendar: cal
        )
        let day = items.timelines(days: 1, now: now, calendar: cal)[0]
        XCTAssertEqual(day.overdue.map(\.id), ["late-date", "late-timed"])
        XCTAssertEqual(day.scheduled.map(\.id), ["today-date", "afternoon"])
        XCTAssertEqual(day.entries.map(\.id), ["rem:today-date", "now", "rem:afternoon"])
        XCTAssertEqual(day.bodyCount, 2)
        XCTAssertEqual(day.count, 4)

        let overdueOnly = AgendaItems(
            events: [],
            reminders: [makeReminder("late", "逾期项", due: at(-1, 18))],
            source: .reminders, days: 1, now: now, calendar: cal
        ).timelines(days: 1, now: now, calendar: cal)[0]
        XCTAssertEqual(overdueOnly.bodyCount, 0)
        XCTAssertEqual(overdueOnly.count, 1)

        // Mixed day: reminder earlier than next event -> nowMarker takes minimum countdown
        let mixedEarlierReminder = AgendaItems(
            events: [makeEvent("later-ev", "晚间会议", day: 0, startHour: 15)],
            reminders: [makeReminder("earlier-rem", "午后提醒", due: at(0, 12, 30))],
            source: .all, days: 1, now: now, calendar: cal
        ).timelines(days: 1, now: now, calendar: cal)[0]
        if let marker = mixedEarlierReminder.entries.first(where: { $0.id == "now" }),
           case .calendar(.nowMarker(_, let mins)) = marker {
            XCTAssertEqual(mins, 30)
        } else {
            XCTFail("expected nowMarker with 30m countdown")
        }

        // Mixed day: all events ended earlier, timed reminder remains -> nowMarker points to reminder
        let afterEventsReminder = AgendaItems(
            events: [makeEvent("past-ev", "早会", day: 0, startHour: 9)],
            reminders: [makeReminder("later-rem", "下午提醒", due: at(0, 13, 15))],
            source: .all, days: 1, now: now, calendar: cal
        ).timelines(days: 1, now: now, calendar: cal)[0]
        if let marker = afterEventsReminder.entries.first(where: { $0.id == "now" }),
           case .calendar(.nowMarker(_, let mins)) = marker {
            XCTAssertEqual(mins, 75)
        } else {
            XCTFail("expected nowMarker with 75m countdown")
        }
    }

    func testAgendaDelayRules() {
        let now = at(0, 10, 30)

        let timedToday = makeReminder("t1", "写周报", due: at(0, 14, 15))
        let plusHour = AgendaDelay.hour.apply(to: timedToday, now: now, calendar: cal)
        XCTAssertEqual(plusHour.dueDate, at(0, 15, 15))
        XCTAssertFalse(plusHour.dateOnly)

        let overdueTimed = makeReminder("t2", "补交", due: at(-1, 9, 0))
        let overduePlusHour = AgendaDelay.hour.apply(to: overdueTimed, now: now, calendar: cal)
        XCTAssertEqual(overduePlusHour.dueDate, at(0, 11, 30))
        XCTAssertFalse(overduePlusHour.dateOnly)

        let dateOnlyToday = makeReminder("d1", "缴电费", due: at(0, 0), dateOnly: true)
        let nextDayDateOnly = AgendaDelay.day.apply(to: dateOnlyToday, now: now, calendar: cal)
        XCTAssertEqual(nextDayDateOnly.dueDate, at(1, 0))
        XCTAssertTrue(nextDayDateOnly.dateOnly)

        let nextDayMorning = AgendaDelay.morning.apply(to: dateOnlyToday, now: now, calendar: cal)
        XCTAssertEqual(nextDayMorning.dueDate, at(1, 9, 0))
        XCTAssertFalse(nextDayMorning.dateOnly)

        let futureTimed = makeReminder("f1", "未来提醒", due: at(3, 16, 45))
        let futurePlusDay = AgendaDelay.day.apply(to: futureTimed, now: now, calendar: cal)
        XCTAssertEqual(futurePlusDay.dueDate, at(4, 16, 45))
        XCTAssertFalse(futurePlusDay.dateOnly)
    }

    func testHorizonStripCalendarWithRemindersAndRemindersOnly() {
        let now = at(0, 9)
        let events = [makeEvent("e1", "评审", day: 0, startHour: 10, durationMinutes: 120)]
        let baseDays = CalendarTimelineBuilder.build(events: events, days: 3, now: now, calendar: cal)
        let matchDays = CalendarTimelineBuilder.build(events: events, days: 3, now: now, calendar: cal)

        let mixed = HorizonStripBuilder.buildCalendar(
            baseDays, matches: matchDays, calendar: cal,
            reminderCounts: [2, 3, 0], overdue: 1, reminderMatches: [1, 2, 0], remindersOnly: false
        )
        XCTAssertEqual(mixed.bins.map(\.reminderCount), [2, 3, 0])
        XCTAssertEqual(mixed.bins.map(\.overdue), [1, 0, 0])
        XCTAssertEqual(mixed.bins.map(\.matches), [2, 2, 0])
        XCTAssertFalse(mixed.bins[0].remindersOnly)

        let remOnly = HorizonStripBuilder.buildCalendar(
            baseDays, matches: nil, calendar: cal,
            reminderCounts: [2, 5, 0], overdue: 1, reminderMatches: [], remindersOnly: true
        )
        XCTAssertEqual(remOnly.bins.map(\.heightRatio), [0.4, 1.0, 0.0])
        XCTAssertTrue(remOnly.bins.allSatisfy(\.remindersOnly))
    }

    @MainActor
    func testRemindersStateAddCallbackAndUndoAfterReloadStripsCompletedItem() async {
        let backend = MockTodoBackend()
        let state = RemindersState(backend: backend)
        await state.connect()

        // 1. Successful add invokes onAdded with created item
        let addedExp = expectation(description: "add success")
        var created: TodoItem?
        state.add("买咖啡", list: "Todo") { item in
            created = item
            addedExp.fulfill()
        }
        await fulfillment(of: [addedExp], timeout: 2)
        XCTAssertNotNil(created)
        XCTAssertEqual(state.items("Todo").map(\.title), ["买咖啡"])

        // 2. Failed add invokes onAdded(nil)
        backend.failAdd = true
        let failExp = expectation(description: "add fail")
        var failedResult: TodoItem? = created
        state.add("不会保存", list: "Todo") { item in
            failedResult = item
            failExp.fulfill()
        }
        await fulfillment(of: [failExp], timeout: 2)
        XCTAssertNil(failedResult)

        // 3. Undo completion after reload stripped completed item from lists (includeDone == false)
        guard let original = created else { return XCTFail("missing created item") }
        var completed = original
        completed.done = true
        state.lists["Todo"] = []
        let undoExp = expectation(description: "undo saved")
        state.update(original, from: completed) {
            undoExp.fulfill()
        }
        await fulfillment(of: [undoExp], timeout: 2)
        XCTAssertEqual(state.items("Todo").map(\.id), [original.id])
        XCTAssertFalse(state.items("Todo")[0].done)
        XCTAssertEqual(backend.lastUpdatedItem?.done, false)
    }
}

@MainActor
private final class MockTodoBackend: TodoBackend {
    var authorized: Bool { true }
    var failAdd = false
    var lastUpdatedItem: TodoItem?
    private var storage: [TodoItem] = []

    func start(onChange: @escaping () -> Void) async -> SourceState { .ready }
    func ensureLists(_ lists: [(name: String, color: Color)]) {}
    func items(list: String, doneSince: Date, includeDone: Bool) async -> [TodoItem] {
        storage.filter { $0.list == list && (includeDone || !$0.done) }
    }

    func add(_ title: String, list: String, priority: TaskPriority?, dueDate: Date?, dateOnly: Bool, completed: Bool) async -> TodoItem? {
        guard !failAdd else { return nil }
        let item = TodoItem(id: UUID().uuidString, title: title, done: completed, created: Date(),
                            completed: completed ? Date() : nil, list: list, priority: priority, dueDate: dueDate, dateOnly: dateOnly)
        storage.append(item)
        return item
    }

    func update(_ item: TodoItem, from previous: TodoItem) async -> Bool {
        lastUpdatedItem = item
        if let i = storage.firstIndex(where: { $0.id == item.id }) {
            storage[i] = item
        }
        return true
    }

    func setPriority(id: String, _ priority: TaskPriority?) async {}
    func delete(_ item: TodoItem) async -> Bool {
        storage.removeAll { $0.id == item.id }
        return true
    }
    func move(id: String, toList list: String) async {}
}
