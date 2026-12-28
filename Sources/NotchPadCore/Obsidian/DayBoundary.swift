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
        let dayStart = calendar.startOfDay(for: date)
        guard cutoffMinutes > 0 else { return dayStart }
        let comps = calendar.dateComponents([.hour, .minute], from: date)
        let minutesOfDay = (comps.hour ?? 0) * 60 + (comps.minute ?? 0)
        if minutesOfDay < cutoffMinutes {
            return calendar.date(byAdding: .day, value: -1, to: dayStart) ?? dayStart
        }
        return dayStart
    }

    /// Returns the real-world `[start, end)` interval covered by `day`'s logical day.
    public func interval(forLogicalDay day: Date, calendar: Calendar = .current) -> DateInterval {
        let dayStart = calendar.startOfDay(for: day)
        let nextDayStart = calendar.date(byAdding: .day, value: 1, to: dayStart) ?? dayStart.addingTimeInterval(86_400)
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
        let fallback = { intervalStart ?? self.interval(forLogicalDay: day, calendar: calendar).start }
        guard let raw = timePrefix, let parsed = DayBoundary(timeString: raw) else {
            return fallback()
        }
        let baseDay = calendar.startOfDay(for: day)
        let targetDay: Date
        if cutoffMinutes > 0 && parsed.cutoffMinutes < cutoffMinutes {
            let nextCandidate = baseDay.addingTimeInterval(86_400)
            if calendar.timeZone.secondsFromGMT(for: baseDay) == calendar.timeZone.secondsFromGMT(for: nextCandidate) {
                targetDay = nextCandidate
            } else {
                targetDay = calendar.date(byAdding: .day, value: 1, to: baseDay) ?? baseDay
            }
        } else {
            targetDay = baseDay
        }
        let direct = targetDay.addingTimeInterval(Double(parsed.cutoffMinutes * 60))
        if calendar.timeZone.secondsFromGMT(for: targetDay) == calendar.timeZone.secondsFromGMT(for: direct) {
            return direct
        }
        return calendar.date(
            bySettingHour: parsed.hour,
            minute: parsed.minute,
            second: 0,
            of: targetDay,
            matchingPolicy: .nextTime,
            repeatedTimePolicy: .first
        ) ?? fallback()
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
