import Foundation
#if canImport(NotchPadCore)
import NotchPadCore
#endif

@MainActor
final class DemoCalendar: CalendarBackend {
    private let calendars: [CalendarSourceInfo] = [
        CalendarSourceInfo(id: "cal-main", title: L.s("日历", "Calendar"), accountTitle: "iCloud", colorHex: "#6D8EB8"),
        CalendarSourceInfo(id: "cal-work", title: L.s("工作", "Work"), accountTitle: "iCloud", colorHex: "#B589BF"),
        CalendarSourceInfo(id: "cal-personal", title: L.s("个人", "Personal"), accountTitle: "iCloud", colorHex: "#6FB6CC"),
        CalendarSourceInfo(id: "cal-family", title: L.s("家庭", "Family"), accountTitle: "iCloud", colorHex: "#68C28E"),
        CalendarSourceInfo(id: "cal-holiday", title: L.s("中国大陆节假日", "China Holidays"), accountTitle: L.s("订阅", "Subscribed"), colorHex: "#CF966B", isSubscribed: true, isWritable: false),
    ]

    private var events: [CalendarEvent] = {
        let cal = Calendar.current
        let now = Date()
        let today = cal.startOfDay(for: now)
        let tomorrow = cal.date(byAdding: .day, value: 1, to: today) ?? today
        let dayAfter = cal.date(byAdding: .day, value: 2, to: today) ?? today

        func at(_ day: Date, _ h: Int, _ m: Int) -> Date {
            cal.date(bySettingHour: h, minute: m, second: 0, of: day) ?? day
        }

        // Ensure timeline looks vivid regardless of demo run hour
        let currentHour = cal.component(.hour, from: now)
        let isLateNight = currentHour < 7

        let primaryDay = today
        let e1Start = isLateNight ? at(primaryDay, 0, 15) : at(primaryDay, 9, 30)
        let e1End = isLateNight ? at(primaryDay, 0, 45) : at(primaryDay, 10, 15)

        let e2Start = now.addingTimeInterval(-12 * 60)
        let e2End = now.addingTimeInterval(33 * 60)

        let e3Start = isLateNight ? at(primaryDay, 10, 0) : at(primaryDay, 14, 0)
        let e3End = isLateNight ? at(primaryDay, 11, 30) : at(primaryDay, 15, 0)

        let e4Start = isLateNight ? at(primaryDay, 10, 45) : at(primaryDay, 14, 30)
        let e4End = isLateNight ? at(primaryDay, 11, 15) : at(primaryDay, 15, 30)

        let e5Start = isLateNight ? at(primaryDay, 15, 0) : at(primaryDay, 19, 0)
        let e5End = isLateNight ? at(primaryDay, 16, 30) : at(primaryDay, 20, 30)

        var samples = [
            CalendarEvent(
                id: "demo-all-day", eventIdentifier: "demo-all-day",
                title: L.s("年度总结材料准备", "Year-end summary prep"),
                startDate: primaryDay, endDate: tomorrow, isAllDay: true,
                calendarID: "cal-main", calendarTitle: L.s("日历", "Calendar"), calendarColorHex: "#6D8EB8"
            ),
            CalendarEvent(
                id: "demo-1", eventIdentifier: "demo-1",
                title: L.s("晨间计划与邮箱清理", "Morning plan & inbox zero"),
                startDate: e1Start, endDate: e1End, isAllDay: false,
                calendarID: "cal-main", calendarTitle: L.s("日历", "Calendar"), calendarColorHex: "#6D8EB8",
                location: L.s("书房", "Home office")
            ),
            CalendarEvent(
                id: "demo-2", eventIdentifier: "demo-2",
                title: L.s("深度专注：刘海记时间轴改造", "Deep focus: NotchPad timeline"),
                startDate: e2Start, endDate: e2End, isAllDay: false,
                calendarID: "cal-main", calendarTitle: L.s("日历", "Calendar"), calendarColorHex: "#6D8EB8",
                urlString: "https://meet.google.com/abc-defg-hij",
                notesPreview: L.s("收口 EventKitHub 与纵向时间轴 UI", "Unify EventKitHub and vertical timeline UI")
            ),
            CalendarEvent(
                id: "demo-3", eventIdentifier: "demo-3",
                title: L.s("录制 Outline Sidebar 介绍视频", "Record Outline Sidebar intro video"),
                startDate: e3Start, endDate: e3End, isAllDay: false,
                calendarID: "cal-main", calendarTitle: L.s("日历", "Calendar"), calendarColorHex: "#6D8EB8",
                location: L.s("录制间", "Studio")
            ),
            CalendarEvent(
                id: "demo-4", eventIdentifier: "demo-4",
                title: L.s("与剪辑同步封面方案", "Sync cover drafts with editor"),
                startDate: e4Start, endDate: e4End, isAllDay: false,
                calendarID: "cal-main", calendarTitle: L.s("日历", "Calendar"), calendarColorHex: "#6D8EB8"
            ),
            CalendarEvent(
                id: "demo-5", eventIdentifier: "demo-5",
                title: L.s("健身房力量训练", "Gym strength session"),
                startDate: e5Start, endDate: e5End, isAllDay: false,
                calendarID: "cal-main", calendarTitle: L.s("日历", "Calendar"), calendarColorHex: "#6D8EB8",
                location: "Pure Fitness"
            ),
            CalendarEvent(
                id: "demo-tmr-1", eventIdentifier: "demo-tmr-1",
                title: L.s("周会：产品路线图评审", "Weekly product roadmap review"),
                startDate: at(tomorrow, 10, 0), endDate: at(tomorrow, 11, 0), isAllDay: false,
                calendarID: "cal-main", calendarTitle: L.s("日历", "Calendar"), calendarColorHex: "#6D8EB8",
                urlString: "https://meeting.tencent.com/dm/demo"
            ),
            CalendarEvent(
                id: "demo-day2-1", eventIdentifier: "demo-day2-1",
                title: L.s("整理 12.31~1.1 行程", "Finalize New Year trip"),
                startDate: at(dayAfter, 14, 0), endDate: at(dayAfter, 15, 30), isAllDay: false,
                calendarID: "cal-main", calendarTitle: L.s("日历", "Calendar"), calendarColorHex: "#6D8EB8"
            ),
            CalendarEvent(
                id: "demo-work-1", eventIdentifier: "demo-work-1",
                title: L.s("季度 OKR 对齐会", "Quarterly OKR alignment"),
                startDate: at(primaryDay, 16, 0), endDate: at(primaryDay, 17, 0), isAllDay: false,
                calendarID: "cal-work", calendarTitle: L.s("工作", "Work"), calendarColorHex: "#B589BF"
            ),
        ]
        let reviews = [5, 12, 19, 26]
        for offset in 3..<30 where offset % 7 != 4 {
            let day = cal.date(byAdding: .day, value: offset, to: today) ?? today
            let start = at(day, 9, 0)
            let trip = offset == 3
            let hours = trip ? 26 : [2, 5, 3, 1, 4, 8, 4][offset % 7]
            let title = reviews.contains(offset) ? L.s("课程方案评审", "Course plan review")
                : (trip ? L.s("跨年出行", "Overnight trip") : L.s("备课与阅读", "Lesson planning and reading"))
            samples.append(CalendarEvent(
                id: "sample-\(offset)", eventIdentifier: "sample-\(offset)", title: title,
                startDate: start, endDate: start.addingTimeInterval(Double(hours * 3600)), isAllDay: false,
                calendarID: "cal-main", calendarTitle: L.s("日历", "Calendar"), calendarColorHex: "#6D8EB8"
            ))
        }
        return samples
    }()

    var authorized: Bool { true }
    func start(onChange: @escaping () -> Void) async -> SourceState { .ready }
    func availableCalendars() -> [CalendarSourceInfo] { calendars }

    func fetchEvents(calendarSelectors: [String], start: Date, end: Date) async -> [CalendarEvent] {
        let matchedIDs = Set(CalendarTimelineBuilder.filterCalendars(calendars, selectedSelectors: calendarSelectors).map(\.id))
        guard !matchedIDs.isEmpty else { return [] }
        return events.filter { ev in
            matchedIDs.contains(ev.calendarID) && ev.startDate < end && ev.endDate > start
        }
    }

    func addEvent(_ draft: CalendarEventDraft, calendarID: String?) async -> Result<CalendarEvent, BackendError> {
        let target = calendars.first { $0.id == calendarID } ?? calendars.first(where: \.isWritable)
        guard let target else {
            return .failure(BackendError(message: L.s("没有可写的日历分类", "No writable calendar")))
        }
        guard target.isWritable else {
            return .failure(BackendError(message: L.s("「\(target.title)」是只读日历，无法添加事件", "“\(target.title)” is read-only")))
        }
        let id = "demo-new-\(UUID().uuidString)"
        let created = CalendarEvent(
            id: id,
            eventIdentifier: id,
            title: draft.title,
            startDate: draft.startDate,
            endDate: draft.endDate,
            isAllDay: draft.isAllDay,
            calendarID: target.id,
            calendarTitle: target.title,
            calendarColorHex: target.colorHex
        )
        events.append(created)
        return .success(created)
    }

    func undoAddition(_ event: CalendarEvent) async -> Bool {
        guard let index = events.firstIndex(of: event) else { return false }
        events.remove(at: index)
        return true
    }

    func openEvent(_ event: CalendarEvent) {}
}
