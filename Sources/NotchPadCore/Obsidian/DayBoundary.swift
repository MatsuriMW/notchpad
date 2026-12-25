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
        let normalized = timeString
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "：", with: ":")
        guard !normalized.isEmpty else { return nil }

        let parts = normalized.split(separator: ":", omittingEmptySubsequences: false)
        guard parts.count == 1 || parts.count == 2 else { return nil }
        guard let h = Int(parts[0]), (0...23).contains(h) else { return nil }

        var m = 0
        if parts.count == 2 {
            guard parts[1].count <= 2, let parsedM = Int(parts[1]), (0...59).contains(parsedM) else {
                return nil
            }
            m = parsedM
        }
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
        calendar: Calendar = .current
    ) -> Date {
        guard let raw = timePrefix, let parsed = DayBoundary(timeString: raw) else {
            return interval(forLogicalDay: day, calendar: calendar).start
        }
        let baseDay = calendar.startOfDay(for: day)
        let targetDay: Date
        if cutoffMinutes > 0 && parsed.cutoffMinutes < cutoffMinutes {
            targetDay = calendar.date(byAdding: .day, value: 1, to: baseDay) ?? baseDay
        } else {
            targetDay = baseDay
        }
        return calendar.date(
            bySettingHour: parsed.hour,
            minute: parsed.minute,
            second: 0,
            of: targetDay,
            matchingPolicy: .nextTime,
            repeatedTimePolicy: .first
        ) ?? interval(forLogicalDay: day, calendar: calendar).start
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
