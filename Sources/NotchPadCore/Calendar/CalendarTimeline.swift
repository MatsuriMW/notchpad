import Foundation

public struct CalendarSourceInfo: Identifiable, Codable, Equatable, Hashable, Sendable {
    public let id: String
    public let title: String
    public let accountTitle: String
    public let colorHex: String
    public let isSubscribed: Bool
    public let isWritable: Bool

    public init(
        id: String,
        title: String,
        accountTitle: String,
        colorHex: String,
        isSubscribed: Bool = false,
        isWritable: Bool = true
    ) {
        self.id = id
        self.title = title
        self.accountTitle = accountTitle
        self.colorHex = colorHex
        self.isSubscribed = isSubscribed
        self.isWritable = isWritable
    }
}

public struct CalendarEvent: Identifiable, Codable, Equatable, Sendable {
    public let id: String
    public let eventIdentifier: String
    public let title: String
    public let startDate: Date
    public let endDate: Date
    public let isAllDay: Bool
    public let calendarID: String
    public let calendarTitle: String
    public let calendarColorHex: String
    public let location: String?
    public let urlString: String?
    public let notesPreview: String?

    public init(
        id: String,
        eventIdentifier: String,
        title: String,
        startDate: Date,
        endDate: Date,
        isAllDay: Bool,
        calendarID: String,
        calendarTitle: String,
        calendarColorHex: String,
        location: String? = nil,
        urlString: String? = nil,
        notesPreview: String? = nil
    ) {
        self.id = id
        self.eventIdentifier = eventIdentifier
        self.title = title
        self.startDate = startDate
        self.endDate = endDate
        self.isAllDay = isAllDay
        self.calendarID = calendarID
        self.calendarTitle = calendarTitle
        self.calendarColorHex = calendarColorHex
        self.location = location
        self.urlString = urlString
        self.notesPreview = notesPreview
    }

    public var durationMinutes: Int {
        max(0, Int(endDate.timeIntervalSince(startDate) / 60))
    }
}

public enum CalendarEventStatus: Equatable, Sendable {
    case past
    case ongoing(progress: Double, remainingMinutes: Int)
    case upcoming(startsInMinutes: Int)
}

public enum CalendarTimelineEntry: Identifiable, Equatable, Sendable {
    case event(event: CalendarEvent, status: CalendarEventStatus, isOverlappingPrevious: Bool)
    case nowMarker(now: Date, nextEventInMinutes: Int?)
    case dayCutoff(Date)
    case gap(start: Date, end: Date, minutes: Int)

    public var id: String {
        switch self {
        case .event(let event, _, _):
            return "ev:\(event.id)"
        case .nowMarker:
            return "now"
        case .dayCutoff:
            return "day-cutoff"
        case .gap(let start, let end, _):
            return "gap:\(Int(start.timeIntervalSince1970))-\(Int(end.timeIntervalSince1970))"
        }
    }
}

public struct CalendarDayTimeline: Identifiable, Equatable, Sendable {
    public let day: Date
    public let dayKey: String
    public let isToday: Bool
    public let allDayEvents: [CalendarEvent]
    public let entries: [CalendarTimelineEntry]
    public let timedEventCount: Int
    public let totalEventCount: Int

    public var id: String { dayKey }

    public init(
        day: Date,
        dayKey: String,
        isToday: Bool,
        allDayEvents: [CalendarEvent],
        entries: [CalendarTimelineEntry],
        timedEventCount: Int,
        totalEventCount: Int
    ) {
        self.day = day
        self.dayKey = dayKey
        self.isToday = isToday
        self.allDayEvents = allDayEvents
        self.entries = entries
        self.timedEventCount = timedEventCount
        self.totalEventCount = totalEventCount
    }
}

public struct CalendarDaySummary: Equatable, Sendable {
    public let ongoing: CalendarEvent?
    public let nextUpcoming: CalendarEvent?
    public let remainingCount: Int
    public let needsAttentionDot: Bool

    public init(
        ongoing: CalendarEvent?,
        nextUpcoming: CalendarEvent?,
        remainingCount: Int,
        needsAttentionDot: Bool
    ) {
        self.ongoing = ongoing
        self.nextUpcoming = nextUpcoming
        self.remainingCount = remainingCount
        self.needsAttentionDot = needsAttentionDot
    }
}

public enum CalendarTimelineBuilder {
    public static let maxDays = DayRangePolicy.calendar.maxDays

    /// Natural calendar-day range `[startOfDay(referenceDate), startOfDay(referenceDate) + days)`.
    public static func dateRange(
        days: Int,
        referenceDate: Date = Date(),
        calendar: Calendar = .current
    ) -> (start: Date, end: Date) {
        let count = DayRangePolicy.calendar.clamp(days)
        let start = calendar.startOfDay(for: referenceDate)
        let end = calendar.date(byAdding: .day, value: count, to: start) ?? start.addingTimeInterval(Double(count) * 86_400)
        return (start: start, end: end)
    }

    /// Exact match on calendar `id` or trimmed `title`. Empty selectors yield empty result (never tracks all calendars implicitly).
    public static func filterCalendars(
        _ available: [CalendarSourceInfo],
        selectedSelectors: [String]
    ) -> [CalendarSourceInfo] {
        let normalized = Set(
            selectedSelectors
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                .filter { !$0.isEmpty }
        )
        guard !normalized.isEmpty else { return [] }
        return available.filter { cal in
            normalized.contains(cal.id) || normalized.contains(cal.title.trimmingCharacters(in: .whitespacesAndNewlines))
        }
    }

    /// Builds vertical timeline models for the next `days` natural calendar days (clamped to `1...365`).
    public static func build(
        events: [CalendarEvent],
        days: Int,
        now: Date = Date(),
        gapThresholdMinutes: Int = 45,
        dayCutoff: DayBoundary = .midnight,
        calendar: Calendar = .current
    ) -> [CalendarDayTimeline] {
        let count = DayRangePolicy.calendar.clamp(days)
        let todayStart = calendar.startOfDay(for: now)
        let tz = calendar.timeZone
        let windowEndApprox = todayStart.addingTimeInterval(Double(count + 1) * 86_400)
        let nextDST = tz.nextDaylightSavingTimeTransition(after: todayStart)
        let hasNoDSTInWindow = (nextDST == nil) || (nextDST! > windowEndApprox)

        // Pre-compute day starts & keys without per-day DateFormatter or unnecessary ICU calls.
        let useFastCivilStep = hasNoDSTInWindow && calendar.identifier == .gregorian
        var dayStarts: [Date] = []
        dayStarts.reserveCapacity(count)
        var dayKeys: [String] = []
        dayKeys.reserveCapacity(count)
        let todayEpoch = todayStart.timeIntervalSince1970
        if useFastCivilStep {
            let startComps = calendar.dateComponents([.year, .month, .day], from: todayStart)
            var y = startComps.year ?? 2000
            var m = startComps.month ?? 1
            var d = startComps.day ?? 1
            for offset in 0..<count {
                dayStarts.append(Date(timeIntervalSince1970: todayEpoch + Double(offset) * 86_400))
                dayKeys.append(DayKeyPolicy.formatCanonicalDayKey(year: y, month: m, day: d))
                DayKeyPolicy.advanceCivilDate(year: &y, month: &m, day: &d)
            }
        } else {
            for offset in 0..<count {
                let dayStart: Date
                if hasNoDSTInWindow {
                    dayStart = Date(timeIntervalSince1970: todayEpoch + Double(offset) * 86_400)
                } else {
                    dayStart = calendar.date(byAdding: .day, value: offset, to: todayStart) ?? todayStart.addingTimeInterval(Double(offset) * 86_400)
                }
                dayStarts.append(dayStart)
                dayKeys.append(DayKeyPolicy.canonicalDayKey(dayStart, calendar: calendar))
            }
        }

        // Flat two-pass bucketing: 2 heap allocations instead of `count` per-day arrays.
        var bucketCounts = [Int](repeating: 0, count: count)
        var eventSpans: [(idx: Int, lo: Int, hi: Int)] = []
        eventSpans.reserveCapacity(events.count)
        for evIdx in events.indices {
            let event = events[evIdx]
            let effectiveEnd = event.endDate > event.startDate
                ? event.endDate.addingTimeInterval(-0.001)
                : event.startDate
            let startOffset: Int
            let endOffset: Int
            if hasNoDSTInWindow {
                startOffset = Int(floor((event.startDate.timeIntervalSince1970 - todayEpoch) / 86_400))
                endOffset = Int(floor((effectiveEnd.timeIntervalSince1970 - todayEpoch) / 86_400))
            } else {
                startOffset = calendar.dateComponents([.day], from: todayStart, to: calendar.startOfDay(for: event.startDate)).day ?? 0
                endOffset = calendar.dateComponents([.day], from: todayStart, to: calendar.startOfDay(for: effectiveEnd)).day ?? startOffset
            }
            let lo = max(0, startOffset)
            let hi = min(count - 1, endOffset)
            guard lo <= hi else { continue }
            eventSpans.append((evIdx, lo, hi))
            for offset in lo...hi {
                bucketCounts[offset] += 1
            }
        }

        var bucketOffsets = [Int](repeating: 0, count: count + 1)
        for offset in 0..<count {
            bucketOffsets[offset + 1] = bucketOffsets[offset] + bucketCounts[offset]
        }
        let totalBucketed = bucketOffsets[count]
        var flatEventIndices = [Int](repeating: 0, count: totalBucketed)
        var writeCursor = bucketOffsets
        for span in eventSpans {
            for offset in span.lo...span.hi {
                flatEventIndices[writeCursor[offset]] = span.idx
                writeCursor[offset] += 1
            }
        }

        var timelines: [CalendarDayTimeline] = []
        timelines.reserveCapacity(count)
        for offset in 0..<count {
            let dayStart = dayStarts[offset]
            let dayKey = dayKeys[offset]
            let isToday = offset == 0
            let bStart = bucketOffsets[offset]
            let bEnd = bucketOffsets[offset + 1]
            let bCount = bEnd - bStart

            if bCount == 0 {
                var entries: [CalendarTimelineEntry] = []
                if isToday, dayCutoff.isCustom,
                   let cutoff = DayAmbientTimelineBuilder.cutoff(on: dayStart, boundary: dayCutoff, calendar: calendar) {
                    entries.append(.dayCutoff(cutoff))
                }
                timelines.append(CalendarDayTimeline(
                    day: dayStart,
                    dayKey: dayKey,
                    isToday: isToday,
                    allDayEvents: [],
                    entries: entries,
                    timedEventCount: 0,
                    totalEventCount: 0
                ))
                continue
            }

            if bCount == 1 {
                let single = events[flatEventIndices[bStart]]
                if single.isAllDay {
                    var entries: [CalendarTimelineEntry] = []
                    if isToday, dayCutoff.isCustom,
                       let cutoff = DayAmbientTimelineBuilder.cutoff(on: dayStart, boundary: dayCutoff, calendar: calendar) {
                        entries.append(.dayCutoff(cutoff))
                    }
                    timelines.append(CalendarDayTimeline(
                        day: dayStart,
                        dayKey: dayKey,
                        isToday: isToday,
                        allDayEvents: [single],
                        entries: entries,
                        timedEventCount: 0,
                        totalEventCount: 1
                    ))
                    continue
                }
                let st = status(of: single, now: now)
                let showNow: Bool
                if isToday {
                    if case .ongoing = st { showNow = false } else { showNow = true }
                } else {
                    showNow = false
                }
                var entries: [CalendarTimelineEntry] = []
                entries.reserveCapacity(showNow ? 2 : 1)
                if showNow && single.startDate > now {
                    entries.append(.nowMarker(now: now, nextEventInMinutes: minutesUntil(single.startDate, from: now)))
                }
                entries.append(.event(event: single, status: st, isOverlappingPrevious: false))
                if showNow && single.startDate <= now {
                    entries.append(.nowMarker(now: now, nextEventInMinutes: nil))
                }
                if isToday, dayCutoff.isCustom,
                   let cutoff = DayAmbientTimelineBuilder.cutoff(on: dayStart, boundary: dayCutoff, calendar: calendar) {
                    let index = entries.firstIndex { entry in
                        switch entry {
                        case .event(let event, _, _): return event.startDate >= cutoff
                        case .nowMarker(let time, _): return time >= cutoff
                        case .gap(let start, _, _): return start >= cutoff
                        case .dayCutoff: return false
                        }
                    } ?? entries.endIndex
                    entries.insert(.dayCutoff(cutoff), at: index)
                }
                timelines.append(CalendarDayTimeline(
                    day: dayStart,
                    dayKey: dayKey,
                    isToday: isToday,
                    allDayEvents: [],
                    entries: entries,
                    timedEventCount: 1,
                    totalEventCount: 1
                ))
                continue
            }

            var allDay: [CalendarEvent] = []
            var timed: [CalendarEvent] = []
            timed.reserveCapacity(bCount)
            for p in bStart..<bEnd {
                let ev = events[flatEventIndices[p]]
                if ev.isAllDay {
                    allDay.append(ev)
                } else {
                    timed.append(ev)
                }
            }
            if allDay.count > 1 {
                allDay.sort { lhs, rhs in
                    if lhs.title != rhs.title { return lhs.title < rhs.title }
                    return lhs.id < rhs.id
                }
            }
            if timed.count > 1 {
                timed.sort { lhs, rhs in
                    if lhs.startDate != rhs.startDate { return lhs.startDate < rhs.startDate }
                    if lhs.endDate != rhs.endDate { return lhs.endDate < rhs.endDate }
                    if lhs.title != rhs.title { return lhs.title < rhs.title }
                    return lhs.id < rhs.id
                }
            }

            var entries: [CalendarTimelineEntry] = []
            entries.reserveCapacity(timed.count + 2)
            var runningMaxEnd: Date?

            if isToday {
                var hasOngoing = false
                var statuses: [CalendarEventStatus] = []
                statuses.reserveCapacity(timed.count)
                for event in timed {
                    let s = status(of: event, now: now)
                    if case .ongoing = s { hasOngoing = true }
                    statuses.append(s)
                }
                let showNowMarker = !hasOngoing && !timed.isEmpty
                let nowSlotIndex: Int? = showNowMarker
                    ? (timed.firstIndex(where: { $0.startDate > now }) ?? timed.count)
                    : nil
                let nextEventInMinutes: Int? = showNowMarker
                    ? timed.first(where: { $0.startDate > now }).map { minutesUntil($0.startDate, from: now) }
                    : nil

                for idx in timed.indices {
                    let event = timed[idx]
                    if let nowSlotIndex, idx == nowSlotIndex {
                        entries.append(.nowMarker(now: now, nextEventInMinutes: nextEventInMinutes))
                    } else if idx > 0, let maxEnd = runningMaxEnd, event.startDate >= maxEnd {
                        let gapMinutes = Int(event.startDate.timeIntervalSince(maxEnd) / 60)
                        let nowInsideGap = !hasOngoing && now >= maxEnd && now <= event.startDate
                        if gapMinutes >= gapThresholdMinutes && !nowInsideGap {
                            entries.append(.gap(start: maxEnd, end: event.startDate, minutes: gapMinutes))
                        }
                    }
                    let overlapping = runningMaxEnd.map { event.startDate < $0 } ?? false
                    entries.append(.event(event: event, status: statuses[idx], isOverlappingPrevious: overlapping))
                    if let maxEnd = runningMaxEnd {
                        if event.endDate > maxEnd { runningMaxEnd = event.endDate }
                    } else {
                        runningMaxEnd = event.endDate
                    }
                }
                if let nowSlotIndex, nowSlotIndex == timed.count {
                    entries.append(.nowMarker(now: now, nextEventInMinutes: nil))
                }
                if dayCutoff.isCustom,
                   let cutoff = DayAmbientTimelineBuilder.cutoff(on: dayStart, boundary: dayCutoff, calendar: calendar) {
                    let index = entries.firstIndex { entry in
                        switch entry {
                        case .event(let event, _, _): return event.startDate >= cutoff
                        case .nowMarker(let time, _): return time >= cutoff
                        case .gap(let start, _, _): return start >= cutoff
                        case .dayCutoff: return false
                        }
                    } ?? entries.endIndex
                    entries.insert(.dayCutoff(cutoff), at: index)
                }
            } else {
                for idx in timed.indices {
                    let event = timed[idx]
                    if idx > 0, let maxEnd = runningMaxEnd, event.startDate >= maxEnd {
                        let gapMinutes = Int(event.startDate.timeIntervalSince(maxEnd) / 60)
                        if gapMinutes >= gapThresholdMinutes {
                            entries.append(.gap(start: maxEnd, end: event.startDate, minutes: gapMinutes))
                        }
                    }
                    let overlapping = runningMaxEnd.map { event.startDate < $0 } ?? false
                    entries.append(.event(event: event, status: status(of: event, now: now), isOverlappingPrevious: overlapping))
                    if let maxEnd = runningMaxEnd {
                        if event.endDate > maxEnd { runningMaxEnd = event.endDate }
                    } else {
                        runningMaxEnd = event.endDate
                    }
                }
            }

            timelines.append(CalendarDayTimeline(
                day: dayStart,
                dayKey: dayKey,
                isToday: isToday,
                allDayEvents: allDay,
                entries: entries,
                timedEventCount: timed.count,
                totalEventCount: allDay.count + timed.count
            ))
        }
        return timelines
    }

    public static func summary(
        events: [CalendarEvent],
        now: Date = Date(),
        calendar: Calendar = .current
    ) -> CalendarDaySummary {
        let range = dateRange(days: 1, referenceDate: now, calendar: calendar)
        let timedToday = events
            .filter { !$0.isAllDay && intersects($0, dayStart: range.start, dayEnd: range.end) }
            .sorted { lhs, rhs in
                if lhs.startDate != rhs.startDate { return lhs.startDate < rhs.startDate }
                if lhs.endDate != rhs.endDate { return lhs.endDate < rhs.endDate }
                return lhs.id < rhs.id
            }

        let ongoing = timedToday.first { $0.startDate <= now && now < $0.endDate }
        let upcoming = timedToday.filter { $0.startDate > now }
        let nextUpcoming = upcoming.first
        let remainingCount = (ongoing != nil ? 1 : 0) + upcoming.count

        let soon: Bool
        if let next = nextUpcoming {
            let secs = next.startDate.timeIntervalSince(now)
            soon = secs >= 0 && secs <= 15 * 60
        } else {
            soon = false
        }

        return CalendarDaySummary(
            ongoing: ongoing,
            nextUpcoming: nextUpcoming,
            remainingCount: remainingCount,
            needsAttentionDot: ongoing != nil || soon
        )
    }

    public static func formatDuration(minutes: Int, zh: Bool) -> String {
        let m = max(0, minutes)
        if m < 60 {
            return zh ? "\(m)m" : "\(m)m"
        }
        let h = m / 60
        let rem = m % 60
        if rem == 0 {
            return zh ? "\(h)h" : "\(h)h"
        }
        return zh ? "\(h)h\(rem)m" : "\(h)h \(rem)m"
    }

    public static func extractMeetingURL(urlString: String?, location: String?, notes: String?) -> URL? {
        let meetingHosts = [
            "zoom.us", "meet.google.com", "teams.microsoft.com", "meeting.tencent.com",
            "feishu.cn", "larksuite.com", "dingtalk.com", "webex.com", "voovmeeting.com",
        ]

        func parseValid(_ raw: String?) -> URL? {
            guard let raw = raw?.trimmingCharacters(in: .whitespacesAndNewlines), !raw.isEmpty,
                  let url = URL(string: raw),
                  let scheme = url.scheme?.lowercased(),
                  scheme == "http" || scheme == "https",
                  url.host != nil
            else { return nil }
            return url
        }

        if let direct = parseValid(urlString) {
            return direct
        }

        let candidates = [location, notes].compactMap { $0 }
        for text in candidates {
            guard let range = text.range(of: #"https?://[^\s<>)"']+"#, options: .regularExpression) else {
                continue
            }
            let raw = String(text[range]).trimmingCharacters(in: CharacterSet(charactersIn: ".,;!?"))
            guard let url = parseValid(raw), let host = url.host?.lowercased() else { continue }
            if meetingHosts.contains(where: { host == $0 || host.hasSuffix(".\($0)") }) {
                return url
            }
            if text == location {
                return url
            }
        }
        return nil
    }

    // MARK: - Helpers

    private static func intersects(_ event: CalendarEvent, dayStart: Date, dayEnd: Date) -> Bool {
        if event.endDate <= event.startDate {
            return event.startDate >= dayStart && event.startDate < dayEnd
        }
        return event.startDate < dayEnd && event.endDate > dayStart
    }

    private static func status(of event: CalendarEvent, now: Date) -> CalendarEventStatus {
        if event.endDate <= now {
            return .past
        }
        if event.startDate <= now && now < event.endDate {
            let total = max(1.0, event.endDate.timeIntervalSince(event.startDate))
            let elapsed = max(0.0, now.timeIntervalSince(event.startDate))
            let progress = min(max(elapsed / total, 0.0), 1.0)
            let remaining = max(1, Int(ceil(event.endDate.timeIntervalSince(now) / 60)))
            return .ongoing(progress: progress, remainingMinutes: remaining)
        }
        return .upcoming(startsInMinutes: minutesUntil(event.startDate, from: now))
    }

    private static func minutesUntil(_ date: Date, from now: Date) -> Int {
        max(0, Int(ceil(date.timeIntervalSince(now) / 60)))
    }
}
