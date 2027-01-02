import Foundation

/// One matched existing diary file or note inside a resolved lookback window.
public struct DiaryWindowTarget: Equatable, Sendable {
    public let date: Date
    public let dayKey: String
    public let formattedName: String

    public init(date: Date, dayKey: String, formattedName: String) {
        self.date = date
        self.dayKey = dayKey
        self.formattedName = formattedName
    }
}

/// Resolved diary lookback span anchored at `logicalToday` and extended backward when recent days are missing.
public struct DiaryLookbackWindow: Equatable, Sendable {
    public let requestedDays: Int
    public let logicalToday: Date
    public let oldestLogicalDay: Date
    public let matchedDays: [Date]
    public let effectiveSpanDays: Int
    public let isBackfilled: Bool

    public init(
        requestedDays: Int,
        logicalToday: Date,
        oldestLogicalDay: Date,
        matchedDays: [Date],
        effectiveSpanDays: Int,
        isBackfilled: Bool
    ) {
        self.requestedDays = requestedDays
        self.logicalToday = logicalToday
        self.oldestLogicalDay = oldestLogicalDay
        self.matchedDays = matchedDays
        self.effectiveSpanDays = max(1, effectiveSpanDays)
        self.isBackfilled = isBackfilled
    }

    public static func nominal(
        days: Int,
        boundary: DayBoundary,
        referenceDate: Date = Date(),
        calendar: Calendar = .current
    ) -> DiaryLookbackWindow {
        let count = max(1, days)
        let today = boundary.logicalDay(for: referenceDate, calendar: calendar)
        let oldest = calendar.date(byAdding: .day, value: -(count - 1), to: today) ?? today
        return DiaryLookbackWindow(
            requestedDays: count,
            logicalToday: today,
            oldestLogicalDay: oldest,
            matchedDays: [],
            effectiveSpanDays: count,
            isBackfilled: false
        )
    }
}

/// Single source of truth for resolving the last `requestedDays` existing diary entries (`<= logicalToday`).
public enum DiaryWindowResolver {
    public static func maxProbeDays(for requestedDays: Int) -> Int {
        min(max(max(1, requestedDays) * 4, 90), 365)
    }

    /// Generates ordered candidate names (newest first, starting at `logicalToday`) for backends like Apple Notes.
    public static func candidateNames(
        requestedDays: Int,
        dateFormat: String,
        referenceDate: Date = Date(),
        dayBoundary: DayBoundary = .midnight,
        calendar: Calendar = .current,
        maxProbeDays: Int? = nil
    ) -> [String] {
        let count = max(1, requestedDays)
        let limit = max(count, maxProbeDays ?? Self.maxProbeDays(for: count))
        let today = dayBoundary.logicalDay(for: referenceDate, calendar: calendar)
        return (0..<limit).compactMap { offset in
            guard let date = calendar.date(byAdding: .day, value: -offset, to: today) else { return nil }
            return ObsidianLineScanner.formatDiaryDate(date, format: dateFormat, calendar: calendar)
        }
    }

    /// Walks backward from `logicalToday` using positive formatting against `existingNames` until `requestedDays`
    /// existing entries are found or `maxProbeDays` is reached. Future dates (`> logicalToday`) are never inspected.
    public static func resolve(
        requestedDays: Int,
        existingNames: Set<String>,
        dateFormat: String,
        fileExtension: String = "",
        referenceDate: Date = Date(),
        dayBoundary: DayBoundary = .midnight,
        calendar: Calendar = .current,
        maxProbeDays: Int? = nil
    ) -> (targets: [DiaryWindowTarget], window: DiaryLookbackWindow) {
        let count = max(1, requestedDays)
        let probeLimit = max(count, maxProbeDays ?? Self.maxProbeDays(for: count))
        let today = dayBoundary.logicalDay(for: referenceDate, calendar: calendar)
        let nominalOldest = calendar.date(byAdding: .day, value: -(count - 1), to: today) ?? today

        var targets: [DiaryWindowTarget] = []
        targets.reserveCapacity(count)

        if !existingNames.isEmpty {
            let standardSeparator: UInt8? = {
                switch dateFormat {
                case "YYYY_MM_DD", "yyyy_MM_dd": return 0x5F /* _ */
                case "YYYY-MM-DD", "yyyy-MM-dd": return 0x2D /* - */
                default: return nil
                }
            }()
            let useFastGregorian = (standardSeparator != nil) && calendar.identifier == .gregorian
            let oldestProbe = calendar.date(byAdding: .day, value: -(probeLimit - 1), to: today) ?? today
            let nextDST = calendar.timeZone.nextDaylightSavingTimeTransition(after: oldestProbe)
            let hasNoDST = useFastGregorian
                && (nextDST == nil || nextDST! > today.addingTimeInterval(86_400))
                && abs((today.timeIntervalSince1970 - oldestProbe.timeIntervalSince1970) - Double(probeLimit - 1) * 86_400) < 1.0

            if let sep = standardSeparator, useFastGregorian, hasNoDST {
                let todayEpoch = today.timeIntervalSince1970
                let c = calendar.dateComponents([.year, .month, .day], from: today)
                var y = c.year ?? 2000
                var m = c.month ?? 1
                var d = c.day ?? 1
                for offset in 0..<probeLimit {
                    let formatted = DayKeyPolicy.formatDateKey(year: y, month: m, day: d, separator: sep)
                    let candidateKey = fileExtension.isEmpty ? formatted : "\(formatted).\(fileExtension)"
                    if existingNames.contains(candidateKey) {
                        let date = Date(timeIntervalSince1970: todayEpoch - Double(offset) * 86_400)
                        let dayKey = (sep == 0x2D) ? formatted : DayKeyPolicy.formatCanonicalDayKey(year: y, month: m, day: d)
                        targets.append(DiaryWindowTarget(date: date, dayKey: dayKey, formattedName: formatted))
                        if targets.count >= count {
                            break
                        }
                    }
                    DayKeyPolicy.retreatCivilDate(year: &y, month: &m, day: &d)
                }
            } else {
                for offset in 0..<probeLimit {
                    guard let date = calendar.date(byAdding: .day, value: -offset, to: today) else { continue }
                    let formatted: String
                    let dayKey: String?
                    if let sep = standardSeparator {
                        let c = calendar.dateComponents([.year, .month, .day], from: date)
                        let y = c.year ?? 0
                        let m = c.month ?? 1
                        let d = c.day ?? 1
                        formatted = DayKeyPolicy.formatDateKey(year: y, month: m, day: d, separator: sep)
                        dayKey = (sep == 0x2D) ? formatted : DayKeyPolicy.formatCanonicalDayKey(year: y, month: m, day: d)
                    } else {
                        formatted = ObsidianLineScanner.formatDiaryDate(date, format: dateFormat, calendar: calendar)
                        dayKey = nil
                    }
                    let candidateKey = fileExtension.isEmpty ? formatted : "\(formatted).\(fileExtension)"
                    if existingNames.contains(candidateKey) {
                        let resolvedKey = dayKey ?? ObsidianLineScanner.formatDayKey(date, calendar: calendar)
                        targets.append(DiaryWindowTarget(date: date, dayKey: resolvedKey, formattedName: formatted))
                        if targets.count >= count {
                            break
                        }
                    }
                }
            }
        }

        let oldest = min(nominalOldest, targets.last?.date ?? nominalOldest)
        let spanDays = max(1, (calendar.dateComponents([.day], from: oldest, to: today).day ?? 0) + 1)
        let window = DiaryLookbackWindow(
            requestedDays: count,
            logicalToday: today,
            oldestLogicalDay: oldest,
            matchedDays: targets.map(\.date),
            effectiveSpanDays: spanDays,
            isBackfilled: oldest < nominalOldest
        )
        return (targets: targets, window: window)
    }
}
