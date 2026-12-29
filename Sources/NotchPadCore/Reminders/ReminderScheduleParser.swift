import Foundation

public enum ReminderPreset: String, CaseIterable, Sendable {
    case in30m
    case in1h
    case in3h
    case tonight
    case tomorrowMorning
    case tomorrowAfternoon

    public func resolveDate(now: Date = Date(), calendar: Calendar = .current) -> Date {
        switch self {
        case .in30m:
            return Self.roundedToMinute(now.addingTimeInterval(30 * 60), calendar: calendar)
        case .in1h:
            return Self.roundedToMinute(now.addingTimeInterval(60 * 60), calendar: calendar)
        case .in3h:
            return Self.roundedToMinute(now.addingTimeInterval(3 * 60 * 60), calendar: calendar)
        case .tonight:
            let today = calendar.startOfDay(for: now)
            return calendar.date(bySettingHour: 20, minute: 0, second: 0, of: today) ?? now.addingTimeInterval(2 * 3600)
        case .tomorrowMorning:
            let tomorrow = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: now)) ?? now.addingTimeInterval(86_400)
            return calendar.date(bySettingHour: 9, minute: 0, second: 0, of: tomorrow) ?? tomorrow
        case .tomorrowAfternoon:
            let tomorrow = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: now)) ?? now.addingTimeInterval(86_400)
            return calendar.date(bySettingHour: 14, minute: 0, second: 0, of: tomorrow) ?? tomorrow
        }
    }

    public static func availablePresets(now: Date = Date(), calendar: Calendar = .current) -> [ReminderPreset] {
        let tonightDate = ReminderPreset.tonight.resolveDate(now: now, calendar: calendar)
        let includeTonight = tonightDate.timeIntervalSince(now) > 15 * 60
        return allCases.filter { preset in
            if preset == .tonight { return includeTonight }
            return true
        }
    }

    public func label(zh: Bool) -> String {
        switch self {
        case .in30m: return zh ? "30 分钟后" : "In 30m"
        case .in1h: return zh ? "1 小时后" : "In 1h"
        case .in3h: return zh ? "3 小时后" : "In 3h"
        case .tonight: return zh ? "今晚 20:00" : "Tonight 20:00"
        case .tomorrowMorning: return zh ? "明天 09:00" : "Tmr 09:00"
        case .tomorrowAfternoon: return zh ? "明天 14:00" : "Tmr 14:00"
        }
    }

    public func shortLabel(zh: Bool) -> String {
        switch self {
        case .in30m: return "30m"
        case .in1h: return "1h"
        case .in3h: return "3h"
        case .tonight: return zh ? "今晚" : "Tonight"
        case .tomorrowMorning: return zh ? "明早" : "Tmr AM"
        case .tomorrowAfternoon: return zh ? "明午" : "Tmr PM"
        }
    }

    private static func roundedToMinute(_ date: Date, calendar: Calendar) -> Date {
        let comps = calendar.dateComponents([.year, .month, .day, .hour, .minute], from: date)
        return calendar.date(from: comps) ?? date
    }
}

public struct ReminderScheduleDraft: Equatable, Sendable {
    public let title: String
    public let dueDate: Date?
    public let hasExplicitSchedule: Bool

    public init(title: String, dueDate: Date?, hasExplicitSchedule: Bool) {
        self.title = title
        self.dueDate = dueDate
        self.hasExplicitSchedule = hasExplicitSchedule
    }
}

public enum ReminderScheduleParser {
    private static let halfHourPattern = #"(?:^|[\s,，])半\s*(?:个)?\s*小时(?:之?后)?(?=$|[\s,，])"#
    private static let relativeMinutePattern = #"(?:^|[\s,，])(\d{1,3})\s*(?:分钟|分|mins?|m)(?:\s*之?后)?(?=$|[\s,，])"#
    private static let relativeHourPattern = #"(?:^|[\s,，])(\d{1,2}(?:\.\d+)?)\s*(?:个?\s*小时|时|hrs?|h)(?:\s*之?后)?(?=$|[\s,，])"#

    private static let halfHourRegex = try! NSRegularExpression(pattern: halfHourPattern, options: [.caseInsensitive])
    private static let relativeMinuteRegex = try! NSRegularExpression(pattern: relativeMinutePattern, options: [.caseInsensitive])
    private static let relativeHourRegex = try! NSRegularExpression(pattern: relativeHourPattern, options: [.caseInsensitive])

    public static func parseTimeOnly(
        _ input: String,
        now: Date = Date(),
        calendar: Calendar = .current
    ) -> Date? {
        let trimmed = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }

        if let relative = extractRelativeInterval(from: trimmed, requireFullMatch: true) {
            return roundedDate(now.addingTimeInterval(relative.seconds), calendar: calendar)
        }

        // Fall back to CalendarQuickParser with a dummy title token.
        guard let parsed = CalendarQuickParser.parse("\(trimmed) __placeholder__", now: now, calendar: calendar),
              parsed.hasExplicitTime || parsed.hasExplicitDate
        else { return nil }

        return rollForwardIfPast(parsed.startDate, hasExplicitDate: parsed.hasExplicitDate, now: now, calendar: calendar)
    }

    public static func extractInlineSchedule(
        from rawText: String,
        now: Date = Date(),
        calendar: Calendar = .current
    ) -> ReminderScheduleDraft {
        let trimmed = rawText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            return ReminderScheduleDraft(title: "", dueDate: nil, hasExplicitSchedule: false)
        }

        if let relative = extractRelativeInterval(from: trimmed, requireFullMatch: false) {
            var working = trimmed
            working.replaceSubrange(relative.range, with: " ")
            let cleaned = cleanTitle(working)
            if !cleaned.isEmpty {
                return ReminderScheduleDraft(
                    title: cleaned,
                    dueDate: roundedDate(now.addingTimeInterval(relative.seconds), calendar: calendar),
                    hasExplicitSchedule: true
                )
            }
        }

        if let parsed = CalendarQuickParser.parse(trimmed, now: now, calendar: calendar),
           parsed.hasExplicitTime || parsed.hasExplicitDate,
           !parsed.title.isEmpty {
            let resolved = rollForwardIfPast(parsed.startDate, hasExplicitDate: parsed.hasExplicitDate, now: now, calendar: calendar)
            return ReminderScheduleDraft(
                title: parsed.title,
                dueDate: resolved,
                hasExplicitSchedule: true
            )
        }

        return ReminderScheduleDraft(title: trimmed, dueDate: nil, hasExplicitSchedule: false)
    }

    private static func extractRelativeInterval(
        from text: String,
        requireFullMatch: Bool
    ) -> (seconds: TimeInterval, range: Range<String.Index>)? {
        let full = NSRange(text.startIndex..<text.endIndex, in: text)

        if let match = halfHourRegex.firstMatch(in: text, options: [], range: full),
           let range = Range(match.range, in: text) {
            if !requireFullMatch || isFullMatch(text, range: range) {
                if requireFullMatch || containsAfterCueOrEdge(text, range: range) {
                    return (30 * 60, range)
                }
            }
        }

        if let match = relativeMinuteRegex.firstMatch(in: text, options: [], range: full),
           let range = Range(match.range, in: text),
           let numRange = Range(match.range(at: 1), in: text),
           let mins = Int(text[numRange]), mins > 0, mins <= 24 * 60 {
            if !requireFullMatch || isFullMatch(text, range: range) {
                if requireFullMatch || containsRelativeCue(String(text[range])) {
                    return (TimeInterval(mins * 60), range)
                }
            }
        }

        if let match = relativeHourRegex.firstMatch(in: text, options: [], range: full),
           let range = Range(match.range, in: text),
           let numRange = Range(match.range(at: 1), in: text),
           let hours = Double(text[numRange]), hours > 0, hours <= 168 {
            if !requireFullMatch || isFullMatch(text, range: range) {
                if requireFullMatch || containsRelativeCue(String(text[range])) {
                    return (hours * 3600, range)
                }
            }
        }

        return nil
    }

    private static func isFullMatch(_ text: String, range: Range<String.Index>) -> Bool {
        var remaining = text
        remaining.replaceSubrange(range, with: "")
        return remaining.trimmingCharacters(in: CharacterSet.whitespacesAndNewlines.union(CharacterSet(charactersIn: ",，"))).isEmpty
    }

    private static func containsRelativeCue(_ token: String) -> Bool {
        let lower = token.lowercased()
        return lower.contains("后") || lower.contains("之后")
    }

    private static func containsAfterCueOrEdge(_ text: String, range: Range<String.Index>) -> Bool {
        containsRelativeCue(String(text[range]))
    }

    private static func rollForwardIfPast(
        _ candidate: Date,
        hasExplicitDate: Bool,
        now: Date,
        calendar: Calendar
    ) -> Date {
        guard !hasExplicitDate, candidate < now.addingTimeInterval(-60) else {
            return roundedDate(candidate, calendar: calendar)
        }
        let nextDay = calendar.date(byAdding: .day, value: 1, to: candidate) ?? candidate.addingTimeInterval(86_400)
        return roundedDate(nextDay, calendar: calendar)
    }

    private static func roundedDate(_ date: Date, calendar: Calendar) -> Date {
        let comps = calendar.dateComponents([.year, .month, .day, .hour, .minute], from: date)
        return calendar.date(from: comps) ?? date
    }

    private static func cleanTitle(_ working: String) -> String {
        working
            .replacingOccurrences(of: #"\s{2,}"#, with: " ", options: .regularExpression)
            .trimmingCharacters(in: CharacterSet.whitespacesAndNewlines.union(CharacterSet(charactersIn: ",，、")))
    }
}

public struct ReminderDueDisplay: Equatable, Sendable {
    public let text: String
    public let isOverdue: Bool
    public let isSoon: Bool

    public init(text: String, isOverdue: Bool, isSoon: Bool) {
        self.text = text
        self.isOverdue = isOverdue
        self.isSoon = isSoon
    }
}

public enum ReminderScheduleFormatter {
    public static func display(
        for dueDate: Date,
        now: Date = Date(),
        zh: Bool,
        calendar: Calendar = .current,
        dateOnly: Bool = false
    ) -> ReminderDueDisplay {
        if dateOnly {
            let today = calendar.startOfDay(for: now)
            let dueDay = calendar.startOfDay(for: dueDate)
            let overdue = dueDay < today
            let dayText: String
            if calendar.isDate(dueDay, inSameDayAs: today) {
                dayText = zh ? "今天" : "Today"
            } else if let yesterday = calendar.date(byAdding: .day, value: -1, to: today),
                      calendar.isDate(dueDay, inSameDayAs: yesterday) {
                dayText = zh ? "昨天" : "Yest"
            } else if let tomorrow = calendar.date(byAdding: .day, value: 1, to: today),
                      calendar.isDate(dueDay, inSameDayAs: tomorrow) {
                dayText = zh ? "明天" : "Tmr"
            } else {
                dayText = formatMD(dueDay, calendar: calendar)
            }
            let prefix = overdue ? (zh ? "逾期 " : "Overdue ") : ""
            return ReminderDueDisplay(text: prefix + dayText, isOverdue: overdue, isSoon: false)
        }
        let timeStr = formatHM(dueDate, calendar: calendar)
        let delta = dueDate.timeIntervalSince(now)

        if delta < 0 {
            if calendar.isDate(dueDate, inSameDayAs: now) {
                return ReminderDueDisplay(
                    text: zh ? "逾期 \(timeStr)" : "Overdue \(timeStr)",
                    isOverdue: true,
                    isSoon: false
                )
            }
            if let yesterday = calendar.date(byAdding: .day, value: -1, to: now),
               calendar.isDate(dueDate, inSameDayAs: yesterday) {
                return ReminderDueDisplay(
                    text: zh ? "逾期 昨天 \(timeStr)" : "Overdue Yest \(timeStr)",
                    isOverdue: true,
                    isSoon: false
                )
            }
            let md = formatMD(dueDate, calendar: calendar)
            return ReminderDueDisplay(
                text: zh ? "逾期 \(md) \(timeStr)" : "Overdue \(md) \(timeStr)",
                isOverdue: true,
                isSoon: false
            )
        }

        if delta <= 3600 {
            let mins = max(1, Int(ceil(delta / 60)))
            return ReminderDueDisplay(
                text: zh ? "\(mins)m 后" : "in \(mins)m",
                isOverdue: false,
                isSoon: true
            )
        }

        if calendar.isDate(dueDate, inSameDayAs: now) {
            return ReminderDueDisplay(
                text: zh ? "今天 \(timeStr)" : "Today \(timeStr)",
                isOverdue: false,
                isSoon: false
            )
        }

        if let tomorrow = calendar.date(byAdding: .day, value: 1, to: now),
           calendar.isDate(dueDate, inSameDayAs: tomorrow) {
            return ReminderDueDisplay(
                text: zh ? "明天 \(timeStr)" : "Tmr \(timeStr)",
                isOverdue: false,
                isSoon: false
            )
        }

        let md = formatMD(dueDate, calendar: calendar)
        return ReminderDueDisplay(
            text: "\(md) \(timeStr)",
            isOverdue: false,
            isSoon: false
        )
    }

    private static func formatHM(_ date: Date, calendar: Calendar) -> String {
        let h = calendar.component(.hour, from: date)
        let m = calendar.component(.minute, from: date)
        return String(format: "%02d:%02d", h, m)
    }

    private static func formatMD(_ date: Date, calendar: Calendar) -> String {
        let month = calendar.component(.month, from: date)
        let day = calendar.component(.day, from: date)
        return "\(month)/\(day)"
    }
}
