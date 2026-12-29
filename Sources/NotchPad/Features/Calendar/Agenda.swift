import Foundation
#if canImport(NotchPadCore)
import NotchPadCore
#endif

enum AgendaSource: CaseIterable {
    case all, events, reminders
    var title: String {
        switch self {
        case .all: return L.s("全部", "All")
        case .events: return L.s("日历", "Calendar")
        case .reminders: return L.s("提醒", "Reminders")
        }
    }
}

struct AgendaItems {
    var events: [CalendarEvent]
    var reminders: [TodoItem]
    var count: Int { events.count + reminders.count }

    init(events: [CalendarEvent], reminders: [TodoItem], source: AgendaSource, days: Int, now: Date, calendar: Calendar = .current) {
        let range = CalendarTimelineBuilder.dateRange(days: days, referenceDate: now, calendar: calendar)
        self.events = source == .reminders ? [] : events.filter {
            $0.startDate < range.end && ($0.endDate > range.start || $0.startDate >= range.start)
        }
        var seen = Set<String>()
        self.reminders = source == .events ? [] : reminders.filter {
            guard !$0.done, let due = $0.dueDate, due < range.end else { return false }
            return seen.insert($0.id).inserted
        }
    }

    func filtered(_ query: SearchQuery) -> Self {
        guard !query.isEmpty else { return self }
        var result = self
        result.events = events.filter { SearchMatcher.matches(event: $0, query: query) }
        result.reminders = reminders.filter { SearchMatcher.matches(reminder: $0, query: query) }
        return result
    }

    func timelines(days: Int, now: Date, cutoff: DayBoundary = .midnight, calendar: Calendar = .current) -> [AgendaDay] {
        let today = calendar.startOfDay(for: now)
        let byDay = Dictionary(grouping: reminders) { max(today, calendar.startOfDay(for: $0.dueDate ?? today)) }
        return CalendarTimelineBuilder.build(events: events, days: days, now: now, dayCutoff: cutoff, calendar: calendar).map {
            AgendaDay(timeline: $0, items: byDay[$0.day] ?? [], now: now)
        }
    }
}

struct AgendaDay: Identifiable {
    enum Entry: Identifiable {
        case calendar(CalendarTimelineEntry)
        case reminder(TodoItem)

        var id: String {
            switch self {
            case .calendar(let entry): return entry.id
            case .reminder(let item): return item.pinKey
            }
        }
        var date: Date {
            switch self {
            case .calendar(.event(let event, _, _)): return event.startDate
            case .calendar(.nowMarker(let time, _)), .calendar(.dayCutoff(let time)), .calendar(.gap(let time, _, _)): return time
            case .reminder(let item): return item.dueDate ?? .distantFuture
            }
        }
    }

    let timeline: CalendarDayTimeline
    let overdue: [TodoItem]
    let scheduled: [TodoItem]
    let entries: [Entry]
    var day: Date { timeline.day }
    var isToday: Bool { timeline.isToday }
    var id: String { timeline.id }
    var bodyCount: Int { timeline.totalEventCount + scheduled.count }
    var count: Int { bodyCount + overdue.count }

    init(timeline: CalendarDayTimeline, items: [TodoItem], now: Date) {
        self.timeline = timeline
        let sorted = items.sorted {
            if $0.dueDate == $1.dueDate { return $0.id < $1.id }
            return ($0.dueDate ?? .distantFuture) < ($1.dueDate ?? .distantFuture)
        }
        func late(_ item: TodoItem) -> Bool {
            (item.dueDate ?? .distantFuture) < (item.dateOnly ? timeline.day : now)
        }
        overdue = sorted.filter(late)
        scheduled = sorted.filter { !late($0) }
        let timed = scheduled.filter { !$0.dateOnly }
        var merged = timeline.entries.map(Entry.calendar)
        if timeline.isToday && !timed.isEmpty {
            let nextReminderMinutes = timed.first { ($0.dueDate ?? .distantPast) > now }
                .flatMap { $0.dueDate.map { max(1, Int(ceil($0.timeIntervalSince(now) / 60))) } }
            if let idx = merged.firstIndex(where: { if case .calendar(.nowMarker) = $0 { return true }; return false }),
               case .calendar(.nowMarker(let markerNow, let eventMinutes)) = merged[idx] {
                let nextMinutes: Int?
                switch (eventMinutes, nextReminderMinutes) {
                case (let e?, let r?): nextMinutes = min(e, r)
                case (let e?, nil): nextMinutes = e
                case (nil, let r?): nextMinutes = r
                case (nil, nil): nextMinutes = nil
                }
                merged[idx] = .calendar(.nowMarker(now: markerNow, nextEventInMinutes: nextMinutes))
            } else if timeline.timedEventCount == 0 {
                merged.append(.calendar(.nowMarker(now: now, nextEventInMinutes: nextReminderMinutes)))
            }
        }
        merged += timed.map(Entry.reminder)
        entries = scheduled.filter(\.dateOnly).map(Entry.reminder) + merged.sorted { $0.date < $1.date }
    }

    static func strip(_ days: [Self], matches: [Self]?, source: AgendaSource) -> HorizonStripSnapshot {
        let counts = days.map { $0.scheduled.count }
        return HorizonStripBuilder.buildCalendar(days.map(\.timeline), matches: matches?.map(\.timeline),
            reminderCounts: counts, overdue: days.first?.overdue.count ?? 0,
            reminderMatches: matches?.map { $0.scheduled.count + $0.overdue.count } ?? [], remindersOnly: source == .reminders)
    }
}

extension AppModel {
    func agendaItems(now: Date) -> AgendaItems {
        AgendaItems(events: calendar.state == .ready ? calendar.filteredEvents() : [],
                    reminders: reminders.state == .ready ? reminders.lists.values.flatMap { $0 } : [],
                    source: calendar.agendaSource, days: calendar.rangeDays, now: now)
    }
}

enum AgendaDelay: CaseIterable {
    case hour, day, morning

    func apply(to item: TodoItem, now: Date, calendar: Calendar = .current) -> TodoItem {
        var next = item
        let due = item.dueDate ?? now
        let tomorrow = calendar.date(byAdding: .day, value: 1, to: max(calendar.startOfDay(for: now), calendar.startOfDay(for: due))) ?? now
        next.dateOnly = false
        switch self {
        case .hour:
            let date = max(now, due).addingTimeInterval(3600)
            next.dueDate = calendar.dateInterval(of: .minute, for: date)?.start ?? date
        case .day:
            next.dateOnly = item.dateOnly
            next.dueDate = item.dateOnly ? tomorrow : calendar.date(bySettingHour: calendar.component(.hour, from: due),
                minute: calendar.component(.minute, from: due), second: 0, of: tomorrow)
        case .morning:
            next.dueDate = calendar.date(bySettingHour: 9, minute: 0, second: 0, of: tomorrow)
        }
        return next
    }
}
