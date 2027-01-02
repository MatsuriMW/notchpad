import Foundation

/// Defines when a logical diary day rolls over (e.g. `07:00` means 00:00–06:59 still belong to the previous calendar day).
public struct DayBoundary: Equatable, Hashable, Sendable {
    public let cutoffMinutes: Int

    public static let midnight = DayBoundary(cutoffMinutes: 0)

    public var hour: Int { cutoffMinutes / 60 }
    public var minute: Int { cutoffMinutes % 60 }
    public var isCustom: Bool { cutoffMinutes > 0 }

    public var formatted: String {
        String(format: "%02d:%02d", hour, minute)
    }

    public init(cutoffMinutes: Int) {
        self.cutoffMinutes = min(max(cutoffMinutes, 0), 1439)
    }

    public init(hour: Int, minute: Int = 0) {
        let h = min(max(hour, 0), 23)
        let m = min(max(minute, 0), 59)
        self.cutoffMinutes = h * 60 + m
    }

    /// Parses `"HH:mm"`, `"H:mm"`, or `"H"` (accepts fullwidth colon `：`).
    public init?(timeString: String) {
        let utf8 = timeString.utf8
        var start = utf8.startIndex
        var end = utf8.endIndex
        while start < end && (utf8[start] == 0x20 || utf8[start] == 0x09 || utf8[start] == 0x0A || utf8[start] == 0x0D) {
            start = utf8.index(after: start)
        }
        while end > start {
            let prev = utf8.index(before: end)
            let b = utf8[prev]
            if b == 0x20 || b == 0x09 || b == 0x0A || b == 0x0D {
                end = prev
            } else {
                break
            }
        }
        guard start < end else { return nil }

        // Parse hour digits
        var i = start
        var h = 0
        var hDigits = 0
        while i < end {
            let b = utf8[i]
            if b >= 0x30 && b <= 0x39 {
                h = h * 10 + Int(b - 0x30)
                hDigits += 1
                if hDigits > 2 && h > 23 { return nil }
                i = utf8.index(after: i)
            } else {
                break
            }
        }
        guard hDigits >= 1, (0...23).contains(h) else { return nil }

        if i == end {
            self.cutoffMinutes = h * 60
            return
        }

        // Expect ASCII ':' or fullwidth '：' (EF BC 9A)
        if utf8[i] == 0x3A {
            i = utf8.index(after: i)
        } else if utf8[i] == 0xEF {
            let i1 = utf8.index(after: i)
            guard i1 < end, utf8[i1] == 0xBC else { return nil }
            let i2 = utf8.index(after: i1)
            guard i2 < end, utf8[i2] == 0x9A else { return nil }
            i = utf8.index(after: i2)
        } else {
            return nil
        }

        // Expect 1 or 2 minute digits
        var m = 0
        var mDigits = 0
        while i < end {
            let b = utf8[i]
            if b >= 0x30 && b <= 0x39 {
                m = m * 10 + Int(b - 0x30)
                mDigits += 1
                if mDigits > 2 { return nil }
                i = utf8.index(after: i)
            } else {
                return nil
            }
        }
        guard mDigits >= 1, mDigits <= 2, (0...59).contains(m) else { return nil }
        self.cutoffMinutes = h * 60 + m
    }

    /// Returns the `startOfDay` representing the logical diary day for `date`.
    /// DST-safe: compares wall-clock hour/minute instead of subtracting a fixed second offset.
    public func logicalDay(for date: Date, calendar: Calendar = .current) -> Date {
        if let entry = DayBoundaryWindowCache.lookup(containing: date.timeIntervalSince1970, calendar: calendar),
           entry.isDSTStable {
            let startDate = Date(timeIntervalSince1970: entry.startEpoch)
            guard cutoffMinutes > 0 else { return startDate }
            let minutesOfDay = Int((date.timeIntervalSince1970 - entry.startEpoch) / 60.0)
            if minutesOfDay < cutoffMinutes {
                if let prev = DayBoundaryWindowCache.lookup(containing: entry.startEpoch - 3600.0, calendar: calendar),
                   prev.isDSTStable {
                    return Date(timeIntervalSince1970: prev.startEpoch)
                }
                return calendar.date(byAdding: .day, value: -1, to: startDate) ?? startDate
            }
            return startDate
        }
        let dayStart = calendar.startOfDay(for: date)
        let entry = DayBoundaryWindowCache.resolveAndStore(baseDay: dayStart, calendar: calendar)
        guard cutoffMinutes > 0 else { return dayStart }
        if entry.isDSTStable {
            let minutesOfDay = Int((date.timeIntervalSince1970 - entry.startEpoch) / 60.0)
            if minutesOfDay < cutoffMinutes {
                return calendar.date(byAdding: .day, value: -1, to: dayStart) ?? dayStart
            }
            return dayStart
        }
        let comps = calendar.dateComponents([.hour, .minute], from: date)
        let minutesOfDay = (comps.hour ?? 0) * 60 + (comps.minute ?? 0)
        if minutesOfDay < cutoffMinutes {
            return calendar.date(byAdding: .day, value: -1, to: dayStart) ?? dayStart
        }
        return dayStart
    }

    /// Returns the real-world `[start, end)` interval covered by `day`'s logical day.
    public func interval(forLogicalDay day: Date, calendar: Calendar = .current) -> DateInterval {
        let dayEpoch = day.timeIntervalSince1970
        let entry: DayBoundaryWindowCache.Entry
        if let cached = DayBoundaryWindowCache.lookup(containing: dayEpoch, calendar: calendar) {
            entry = cached
        } else {
            let dayStart = calendar.startOfDay(for: day)
            entry = DayBoundaryWindowCache.resolveAndStore(baseDay: dayStart, calendar: calendar)
        }
        if entry.isDSTStable {
            let offset = Double(cutoffMinutes * 60)
            return DateInterval(
                start: Date(timeIntervalSince1970: entry.startEpoch + offset),
                end: Date(timeIntervalSince1970: entry.nextDayEpoch + offset)
            )
        }
        let dayStart = Date(timeIntervalSince1970: entry.startEpoch)
        let nextDayStart = Date(timeIntervalSince1970: entry.nextDayEpoch)
        guard cutoffMinutes > 0 else {
            return DateInterval(start: dayStart, end: nextDayStart)
        }
        let start = cutoffDate(on: dayStart, calendar: calendar)
        let end = cutoffDate(on: nextDayStart, calendar: calendar)
        return DateInterval(start: start, end: max(start, end))
    }

    /// Computes lookback bounds covering the last `days` logical days ending at `referenceDate`'s logical today.
    public func lookbackInterval(
        days: Int,
        referenceDate: Date = Date(),
        calendar: Calendar = .current
    ) -> (oldestLogicalDay: Date, realStart: Date, logicalToday: Date) {
        let count = max(1, days)
        let today = logicalDay(for: referenceDate, calendar: calendar)
        let oldest = calendar.date(byAdding: .day, value: -(count - 1), to: today) ?? today
        let realStart = interval(forLogicalDay: oldest, calendar: calendar).start
        return (oldestLogicalDay: oldest, realStart: realStart, logicalToday: today)
    }

    public func isLogicalToday(_ day: Date, relativeTo now: Date = Date(), calendar: Calendar = .current) -> Bool {
        calendar.isDate(calendar.startOfDay(for: day), inSameDayAs: logicalDay(for: now, calendar: calendar))
    }

    public func isLogicalYesterday(_ day: Date, relativeTo now: Date = Date(), calendar: Calendar = .current) -> Bool {
        let today = logicalDay(for: now, calendar: calendar)
        guard let yesterday = calendar.date(byAdding: .day, value: -1, to: today) else { return false }
        return calendar.isDate(calendar.startOfDay(for: day), inSameDayAs: yesterday)
    }

    public func nextRolloverDate(after now: Date = Date(), calendar: Calendar = .current) -> Date {
        let logical = logicalDay(for: now, calendar: calendar)
        return interval(forLogicalDay: logical, calendar: calendar).end
    }

    /// Resolves a wall-clock `HH:mm` prefix inside a logical diary day into a real timestamp.
    /// Times strictly earlier than a custom `cutoffMinutes` belong to the post-midnight morning of the next calendar day.
    public func timestamp(
        forLogicalDay day: Date,
        timePrefix: String?,
        intervalStart: Date? = nil,
        calendar: Calendar = .current
    ) -> Date {
        guard let raw = timePrefix else {
            return intervalStart ?? self.interval(forLogicalDay: day, calendar: calendar).start
        }
        guard let parsedMinutes = Self.parseMinutesFast(raw) else {
            return intervalStart ?? self.interval(forLogicalDay: day, calendar: calendar).start
        }

        let dayEpoch = day.timeIntervalSince1970
        let entry: DayBoundaryWindowCache.Entry
        if let cached = DayBoundaryWindowCache.lookup(containing: dayEpoch, calendar: calendar) {
            entry = cached
        } else {
            let baseDay = calendar.startOfDay(for: day)
            entry = DayBoundaryWindowCache.resolveAndStore(baseDay: baseDay, calendar: calendar)
        }

        if entry.isDSTStable {
            let targetEpoch = (cutoffMinutes > 0 && parsedMinutes < cutoffMinutes) ? entry.nextDayEpoch : entry.startEpoch
            return Date(timeIntervalSince1970: targetEpoch + Double(parsedMinutes * 60))
        }

        let fallback = { intervalStart ?? self.interval(forLogicalDay: day, calendar: calendar).start }
        let baseDay = Date(timeIntervalSince1970: entry.startEpoch)
        let targetDay: Date
        if cutoffMinutes > 0 && parsedMinutes < cutoffMinutes {
            targetDay = calendar.date(byAdding: .day, value: 1, to: baseDay) ?? baseDay
        } else {
            targetDay = baseDay
        }
        let hour = parsedMinutes / 60
        let minute = parsedMinutes % 60
        return calendar.date(
            bySettingHour: hour,
            minute: minute,
            second: 0,
            of: targetDay,
            matchingPolicy: .nextTime,
            repeatedTimePolicy: .first
        ) ?? fallback()
    }

    private static func parseMinutesFast(_ raw: String) -> Int? {
        let fast = raw.utf8.withContiguousStorageIfAvailable { buf -> Int? in
            var start = 0
            var end = buf.count
            while start < end && (buf[start] == 0x20 || buf[start] == 0x09 || buf[start] == 0x0A || buf[start] == 0x0D) {
                start += 1
            }
            while end > start && (buf[end - 1] == 0x20 || buf[end - 1] == 0x09 || buf[end - 1] == 0x0A || buf[end - 1] == 0x0D) {
                end -= 1
            }
            guard start < end else { return nil }
            var i = start
            var h = 0
            var hDigits = 0
            while i < end {
                let b = buf[i]
                if b >= 0x30 && b <= 0x39 {
                    h = h * 10 + Int(b - 0x30)
                    hDigits += 1
                    if hDigits > 2 && h > 23 { return nil }
                    i += 1
                } else {
                    break
                }
            }
            guard hDigits >= 1, h <= 23 else { return nil }
            if i == end { return h * 60 }
            if buf[i] == 0x3A {
                i += 1
            } else if i + 2 < end, buf[i] == 0xEF, buf[i + 1] == 0xBC, buf[i + 2] == 0x9A {
                i += 3
            } else {
                return nil
            }
            var m = 0
            var mDigits = 0
            while i < end {
                let b = buf[i]
                if b >= 0x30 && b <= 0x39 {
                    m = m * 10 + Int(b - 0x30)
                    mDigits += 1
                    if mDigits > 2 { return nil }
                    i += 1
                } else {
                    return nil
                }
            }
            guard mDigits >= 1, mDigits <= 2, m <= 59 else { return nil }
            return h * 60 + m
        }
        if let fast { return fast }
        return DayBoundary(timeString: raw)?.cutoffMinutes
    }

    private func cutoffDate(on dayStart: Date, calendar: Calendar) -> Date {
        calendar.date(
            bySettingHour: hour,
            minute: minute,
            second: 0,
            of: dayStart,
            matchingPolicy: .nextTime,
            repeatedTimePolicy: .first
        ) ?? dayStart
    }
}

private final class DayBoundaryWindowCache: @unchecked Sendable {
    struct Entry {
        let calID: Calendar.Identifier
        let tzID: String
        let startEpoch: Double
        let nextDayEpoch: Double
        let isDSTStable: Bool
    }

    private static var lock = os_unfair_lock()
    private static let maxEntries = 32
    private static var entries: [Entry] = []

    static func lookup(containing epoch: Double, calendar: Calendar) -> Entry? {
        let calID = calendar.identifier
        let tzID = calendar.timeZone.identifier
        os_unfair_lock_lock(&lock)
        defer { os_unfair_lock_unlock(&lock) }
        for entry in entries where entry.calID == calID && entry.tzID == tzID {
            if epoch >= entry.startEpoch && epoch < entry.nextDayEpoch {
                return entry
            }
        }
        return nil
    }

    static func resolveAndStore(baseDay: Date, calendar: Calendar) -> Entry {
        let startEpoch = baseDay.timeIntervalSince1970
        let nextDay = calendar.date(byAdding: .day, value: 1, to: baseDay) ?? baseDay.addingTimeInterval(86_400)
        let nextDayEpoch = nextDay.timeIntervalSince1970
        let dayAfterNext = calendar.date(byAdding: .day, value: 2, to: baseDay) ?? baseDay.addingTimeInterval(172_800)
        let dayAfterNextEpoch = dayAfterNext.timeIntervalSince1970
        let noDST: Bool
        if nextDayEpoch - startEpoch == 86_400 && dayAfterNextEpoch - nextDayEpoch == 86_400 {
            if let nextTransition = calendar.timeZone.nextDaylightSavingTimeTransition(after: baseDay) {
                noDST = nextTransition >= dayAfterNext
            } else {
                noDST = true
            }
        } else {
            noDST = false
        }
        let entry = Entry(
            calID: calendar.identifier,
            tzID: calendar.timeZone.identifier,
            startEpoch: startEpoch,
            nextDayEpoch: nextDayEpoch,
            isDSTStable: noDST
        )
        os_unfair_lock_lock(&lock)
        if let idx = entries.firstIndex(where: { $0.calID == entry.calID && $0.tzID == entry.tzID && $0.startEpoch == entry.startEpoch }) {
            entries[idx] = entry
        } else {
            if entries.count >= maxEntries {
                entries.removeFirst()
            }
            entries.append(entry)
        }
        os_unfair_lock_unlock(&lock)
        return entry
    }
}
