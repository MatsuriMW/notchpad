import Foundation

public enum DayAmbientTimelineBuilder {
    public static func cutoff(on day: Date, boundary: DayBoundary, calendar: Calendar = .current) -> Date? {
        guard boundary.isCustom else { return nil }
        return boundary.interval(forLogicalDay: day, calendar: calendar).start
    }

    public static func build(
        today: CalendarDayTimeline, now: Date, boundary: DayBoundary, calendar: Calendar = .current
    ) -> DayAmbientSnapshot {
        let day = DayBoundary.midnight.interval(forLogicalDay: today.day, calendar: calendar)
        var busy: [DateInterval] = []
        var best: DateInterval?
        var cursor = max(now, day.start)
        func considerGap(until end: Date) {
            if end.timeIntervalSince(cursor) > (best?.duration ?? 0) {
                best = DateInterval(start: cursor, end: end)
            }
        }
        // Timed events are chronological. Long overnight events still block focus time.
        for entry in today.entries {
            guard case .event(let event, _, _) = entry else { continue }
            let start = max(day.start, event.startDate)
            let end = min(day.end, event.endDate)
            guard end > start else { continue }
            considerGap(until: start)
            cursor = max(cursor, end)
            if let last = busy.last, start <= last.end {
                busy[busy.count - 1] = DateInterval(start: last.start, end: max(last.end, end))
            } else {
                busy.append(DateInterval(start: start, end: end))
            }
        }
        considerGap(until: day.end)
        return DayAmbientSnapshot(day: day, now: now, cutoff: cutoff(on: today.day, boundary: boundary, calendar: calendar),
                                  busy: busy, longestFree: best)
    }
}
