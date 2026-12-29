import Foundation

public enum HorizonStripBuilder {
    /// Reuse the timeline's natural-day buckets and chronological order. Matches use the same window.
    public static func buildCalendar(
        _ days: [CalendarDayTimeline], matches: [CalendarDayTimeline]? = nil, calendar: Calendar = .current,
        reminderCounts: [Int] = [], overdue: Int = 0, reminderMatches: [Int] = [], remindersOnly: Bool = false
    ) -> HorizonStripSnapshot {
        var bins: [HorizonDayBin] = []
        bins.reserveCapacity(days.count)
        var spans: [String: HorizonAnchorSpan] = [:]
        for (i, day) in days.enumerated() {
            let end = i + 1 < days.count ? days[i + 1].day : DayBoundary.midnight.interval(forLogicalDay: day.day, calendar: calendar).end
            func markAnchor(_ event: CalendarEvent) {
                spans[event.id] = HorizonAnchorSpan(first: spans[event.id]?.first ?? i, last: i)
            }
            for event in day.allDayEvents { markAnchor(event) }
            var busy = 0.0
            var through = day.day
            var hasTimed = false
            for entry in day.entries {
                guard case .event(let event, _, _) = entry else { continue }
                if event.durationMinutes >= 720 && (event.startDate < day.day || event.endDate > end) {
                    markAnchor(event)
                    continue
                }
                hasTimed = true
                let stop = min(end, event.endDate)
                busy += max(0, stop.timeIntervalSince(max(through, event.startDate)))
                through = max(through, stop)
            }
            let ratio = busy / max(1, end.timeIntervalSince(day.day))
            let hits = matches.map { $0.indices.contains(i) && $0[i].id == day.id ? $0[i].totalEventCount : 0 }
            let reminders = reminderCounts.indices.contains(i) ? reminderCounts[i] : 0
            let matched = hits.map { $0 + (reminderMatches.indices.contains(i) ? reminderMatches[i] : 0) }
            let height = remindersOnly ? min(1, Double(reminders) / 5) : (hasTimed ? max(0.14, ratio) : 0)
            bins.append(HorizonDayBin(day: day.day, id: day.id, count: day.totalEventCount, matches: matched,
                                      busyMinutes: Int(busy / 60), heightRatio: height, reminderCount: reminders,
                                      overdue: i == 0 ? overdue : 0, remindersOnly: remindersOnly))
        }
        return HorizonStripSnapshot(bins: bins, anchors: Array(spans.values))
    }

    /// The caller groups diary dates and reminder timestamps using their respective logical-day rules.
    public static func buildDone(
        counts: [Date: Int], matches: [Date: Int]? = nil, days: Int, spanDays: Int? = nil,
        boundary: DayBoundary, now: Date = Date(), calendar: Calendar = .current
    ) -> HorizonStripSnapshot {
        let count = spanDays.map { min(max($0, 1), 365) } ?? DayRangePolicy.diary.clamp(days)
        let today = boundary.logicalDay(for: now, calendar: calendar)
        let scale = log1p(Double(max(4, counts.values.max() ?? 0)))
        let bins = (0..<count).map { i in
            let day = calendar.date(byAdding: .day, value: i + 1 - count, to: today) ?? today
            let total = counts[day] ?? 0
            return HorizonDayBin(day: day, id: DayKeyPolicy.canonicalDayKey(day, calendar: calendar),
                                 count: total, matches: matches.map { $0[day] ?? 0 }, busyMinutes: nil,
                                 heightRatio: log1p(Double(total)) / scale)
        }
        return HorizonStripSnapshot(bins: bins, anchors: [])
    }
}
