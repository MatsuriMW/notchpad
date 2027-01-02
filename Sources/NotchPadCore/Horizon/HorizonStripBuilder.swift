import Foundation

public enum HorizonStripBuilder {
    /// Reuse the timeline's natural-day buckets and chronological order. Matches use the same window.
    public static func buildCalendar(
        _ days: [CalendarDayTimeline], matches: [CalendarDayTimeline]? = nil, calendar: Calendar = .current,
        reminderCounts: [Int] = [], overdue: Int = 0, reminderMatches: [Int] = [], remindersOnly: Bool = false
    ) -> HorizonStripSnapshot {
        let dayCount = days.count
        var bins: [HorizonDayBin] = []
        bins.reserveCapacity(dayCount)
        var spans: [String: HorizonAnchorSpan] = [:]
        let remCountLen = reminderCounts.count
        let remMatchLen = reminderMatches.count
        let matchCountLen = matches?.count ?? 0

        for i in 0..<dayCount {
            let day = days[i]
            let dayStartSec = day.day.timeIntervalSinceReferenceDate
            let dayEndSec = i + 1 < dayCount
                ? days[i + 1].day.timeIntervalSinceReferenceDate
                : DayBoundary.midnight.interval(forLogicalDay: day.day, calendar: calendar).end.timeIntervalSinceReferenceDate

            if !day.allDayEvents.isEmpty {
                for event in day.allDayEvents {
                    let id = event.id
                    if let existing = spans[id] {
                        spans[id] = HorizonAnchorSpan(first: existing.first, last: i)
                    } else {
                        spans[id] = HorizonAnchorSpan(first: i, last: i)
                    }
                }
            }

            var busy = 0.0
            var throughSec = dayStartSec
            var hasTimed = false
            if !day.entries.isEmpty {
                for entry in day.entries {
                    guard case .event(let event, _, _) = entry else { continue }
                    let evStartSec = event.startDate.timeIntervalSinceReferenceDate
                    let evEndSec = event.endDate.timeIntervalSinceReferenceDate
                    if evEndSec - evStartSec >= 43_200 && (evStartSec < dayStartSec || evEndSec > dayEndSec) {
                        let id = event.id
                        if let existing = spans[id] {
                            spans[id] = HorizonAnchorSpan(first: existing.first, last: i)
                        } else {
                            spans[id] = HorizonAnchorSpan(first: i, last: i)
                        }
                        continue
                    }
                    hasTimed = true
                    let stop = evEndSec < dayEndSec ? evEndSec : dayEndSec
                    let start = evStartSec > throughSec ? evStartSec : throughSec
                    if stop > start { busy += stop - start }
                    if stop > throughSec { throughSec = stop }
                }
            }

            let spanSec = dayEndSec - dayStartSec
            let ratio = busy / (spanSec > 1 ? spanSec : 1)
            let reminders = i < remCountLen ? reminderCounts[i] : 0
            let matched: Int?
            if let matches {
                let eventHits = (i < matchCountLen && matches[i].id == day.id) ? matches[i].totalEventCount : 0
                let remHits = i < remMatchLen ? reminderMatches[i] : 0
                matched = eventHits + remHits
            } else {
                matched = nil
            }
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
        let oldest = calendar.date(byAdding: .day, value: 1 - count, to: today) ?? today
        let todayEpoch = today.timeIntervalSince1970
        let windowEndApprox = today.addingTimeInterval(86_400)
        let nextDST = calendar.timeZone.nextDaylightSavingTimeTransition(after: oldest)
        let useFastStep = calendar.identifier == .gregorian && (nextDST == nil || nextDST! > windowEndApprox)
            && abs((todayEpoch - oldest.timeIntervalSince1970) - Double(count - 1) * 86_400) < 1.0

        var bins: [HorizonDayBin] = []
        bins.reserveCapacity(count)
        if useFastStep {
            let oldestEpoch = oldest.timeIntervalSince1970
            let c = calendar.dateComponents([.year, .month, .day], from: oldest)
            var y = c.year ?? 2000
            var m = c.month ?? 1
            var d = c.day ?? 1
            for i in 0..<count {
                let day = Date(timeIntervalSince1970: oldestEpoch + Double(i) * 86_400)
                let total = counts[day] ?? 0
                let matchCount = matches.map { $0[day] ?? 0 }
                bins.append(HorizonDayBin(day: day, id: DayKeyPolicy.formatCanonicalDayKey(year: y, month: m, day: d),
                                          count: total, matches: matchCount, busyMinutes: nil,
                                          heightRatio: log1p(Double(total)) / scale))
                DayKeyPolicy.advanceCivilDate(year: &y, month: &m, day: &d)
            }
        } else {
            for i in 0..<count {
                let day = calendar.date(byAdding: .day, value: i + 1 - count, to: today) ?? today
                let total = counts[day] ?? 0
                bins.append(HorizonDayBin(day: day, id: DayKeyPolicy.canonicalDayKey(day, calendar: calendar),
                                          count: total, matches: matches.map { $0[day] ?? 0 }, busyMinutes: nil,
                                          heightRatio: log1p(Double(total)) / scale))
            }
        }
        return HorizonStripSnapshot(bins: bins, anchors: [])
    }
}
