import Foundation

public struct CalendarEventDraft: Equatable, Sendable {
    public let title: String
    public let startDate: Date
    public let endDate: Date
    public let isAllDay: Bool
    public let hasExplicitTime: Bool
    public let hasExplicitDate: Bool
    public let hasExplicitDuration: Bool

    public init(
        title: String,
        startDate: Date,
        endDate: Date,
        isAllDay: Bool,
        hasExplicitTime: Bool,
        hasExplicitDate: Bool,
        hasExplicitDuration: Bool
    ) {
        self.title = title
        self.startDate = startDate
        self.endDate = endDate
        self.isAllDay = isAllDay
        self.hasExplicitTime = hasExplicitTime
        self.hasExplicitDate = hasExplicitDate
        self.hasExplicitDuration = hasExplicitDuration
    }
}

public enum CalendarQuickParser {
    /// Returns the smart default start time for `dayOffset` relative to `now`.
    /// Today rounds up to the next 30-minute boundary; future days default to 09:00.
    public static func defaultStartDate(
        dayOffset: Int,
        now: Date = Date(),
        calendar: Calendar = .current
    ) -> Date {
        let today = calendar.startOfDay(for: now)
        let targetDay = calendar.date(byAdding: .day, value: max(0, dayOffset), to: today) ?? today
        if dayOffset <= 0 {
            let comps = calendar.dateComponents([.hour, .minute], from: now)
            let totalMins = (comps.hour ?? 0) * 60 + (comps.minute ?? 0)
            let rounded = ((totalMins / 30) + 1) * 30
            if rounded >= 24 * 60 {
                return calendar.date(byAdding: .day, value: 1, to: today) ?? today.addingTimeInterval(86_400)
            }
            return calendar.date(bySettingHour: rounded / 60, minute: rounded % 60, second: 0, of: today) ?? now
        }
        return calendar.date(bySettingHour: 9, minute: 0, second: 0, of: targetDay) ?? targetDay
    }

    /// Parses natural inline calendar input into a `CalendarEventDraft`.
    /// Requires explicit `:`, `：`, `点`, or AM/PM/period marker for times so standalone numbers in titles are preserved.
    public static func parse(
        _ input: String,
        defaultDayOffset: Int = 0,
        defaultDurationMinutes: Int = 60,
        forceAllDay: Bool = false,
        now: Date = Date(),
        calendar: Calendar = .current
    ) -> CalendarEventDraft? {
        var working = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !working.isEmpty else { return nil }

        // 1. All-day marker
        var isAllDay = forceAllDay
        if let r = firstMatch(in: working, pattern: #"(?:^|[\s,，])(全天|all[- ]?day)(?=$|[\s,，])"#, options: [.caseInsensitive]) {
            isAllDay = true
            removeRange(r, in: &working)
        }

        // 2. Date marker (today / tomorrow / day after / M月D日 / M/D)
        let today = calendar.startOfDay(for: now)
        var baseDay = calendar.date(byAdding: .day, value: max(0, defaultDayOffset), to: today) ?? today
        var hasExplicitDate = false

        if let dateMatch = extractDate(from: working, today: today, calendar: calendar) {
            baseDay = dateMatch.day
            hasExplicitDate = true
            removeRange(dateMatch.range, in: &working)
        }

        // 3. Time range or single start time
        var hasExplicitTime = false
        var hasExplicitDuration = false
        var startDate: Date
        var endDate: Date

        if let rangeMatch = extractTimeRange(from: working, baseDay: baseDay, calendar: calendar) {
            if !forceAllDay {
                isAllDay = false
                hasExplicitTime = true
                hasExplicitDuration = true
            }
            startDate = rangeMatch.start
            endDate = rangeMatch.end
            removeRange(rangeMatch.range, in: &working)
        } else if let singleMatch = extractSingleTime(from: working, baseDay: baseDay, calendar: calendar) {
            if !forceAllDay {
                isAllDay = false
                hasExplicitTime = true
            }
            startDate = singleMatch.start
            endDate = startDate.addingTimeInterval(Double(max(15, defaultDurationMinutes)) * 60)
            removeRange(singleMatch.range, in: &working)
        } else {
            let effectiveOffset: Int
            if hasExplicitDate {
                effectiveOffset = calendar.dateComponents([.day], from: today, to: baseDay).day ?? 0
            } else {
                effectiveOffset = defaultDayOffset
            }
            if effectiveOffset <= 0 && !hasExplicitDate {
                startDate = defaultStartDate(dayOffset: 0, now: now, calendar: calendar)
            } else if calendar.isDate(baseDay, inSameDayAs: today) {
                startDate = defaultStartDate(dayOffset: 0, now: now, calendar: calendar)
            } else {
                startDate = calendar.date(bySettingHour: 9, minute: 0, second: 0, of: baseDay) ?? baseDay
            }
            endDate = startDate.addingTimeInterval(Double(max(15, defaultDurationMinutes)) * 60)
        }

        if isAllDay {
            let allDayStart = calendar.startOfDay(for: hasExplicitDate ? baseDay : (calendar.date(byAdding: .day, value: max(0, defaultDayOffset), to: today) ?? today))
            let nextDay = calendar.date(byAdding: .day, value: 1, to: allDayStart) ?? allDayStart.addingTimeInterval(86_400)
            startDate = allDayStart
            // EventKit single-day all-day events end at 23:59:59 of the same day (not next day 00:00).
            endDate = nextDay.addingTimeInterval(-1)
            hasExplicitTime = false
            hasExplicitDuration = false
        }

        let cleanedTitle = working
            .replacingOccurrences(of: #"\s{2,}"#, with: " ", options: .regularExpression)
            .trimmingCharacters(in: CharacterSet.whitespacesAndNewlines.union(CharacterSet(charactersIn: ",，、")))
        guard !cleanedTitle.isEmpty else { return nil }

        return CalendarEventDraft(
            title: cleanedTitle,
            startDate: startDate,
            endDate: endDate,
            isAllDay: isAllDay,
            hasExplicitTime: hasExplicitTime,
            hasExplicitDate: hasExplicitDate,
            hasExplicitDuration: hasExplicitDuration
        )
    }

    // MARK: - Date Parsing

    private static func extractDate(
        from text: String,
        today: Date,
        calendar: Calendar
    ) -> (day: Date, range: Range<String.Index>)? {
        if let r = firstMatch(in: text, pattern: #"(?:^|[\s,，])(后天)(?=$|[\s,，]|[\d上下午晚凌早]|all)"#) {
            let d = calendar.date(byAdding: .day, value: 2, to: today) ?? today
            return (d, r)
        }
        if let r = firstMatch(in: text, pattern: #"(?:^|[\s,，])(明天|明日|tomorrow|tmr)(?=$|[\s,，]|[\d上下午晚凌早]|all)"#, options: [.caseInsensitive]) {
            let d = calendar.date(byAdding: .day, value: 1, to: today) ?? today
            return (d, r)
        }
        if let r = firstMatch(in: text, pattern: #"(?:^|[\s,，])(今天|今日|today)(?=$|[\s,，]|[\d上下午晚凌早]|all)"#, options: [.caseInsensitive]) {
            return (today, r)
        }

        if let match = firstRegexMatch(in: text, pattern: #"(?:^|[\s,，])(\d{1,2})月(\d{1,2})[日号]?(?=$|[\s,，]|[\d上下午晚凌早])"#) {
            if let month = Int(match.groups[0]), let day = Int(match.groups[1]),
               let resolved = resolveMonthDay(month: month, day: day, today: today, calendar: calendar) {
                return (resolved, match.range)
            }
        }

        if let match = firstRegexMatch(in: text, pattern: #"(?:^|[\s,，])(?<![A-Za-z0-9:/])(\d{1,2})/(\d{1,2})(?![/\d:])(?=$|[\s,，])"#) {
            if let month = Int(match.groups[0]), let day = Int(match.groups[1]),
               let resolved = resolveMonthDay(month: month, day: day, today: today, calendar: calendar) {
                return (resolved, match.range)
            }
        }

        return nil
    }

    private static func resolveMonthDay(month: Int, day: Int, today: Date, calendar: Calendar) -> Date? {
        guard (1...12).contains(month), (1...31).contains(day) else { return nil }
        let year = calendar.component(.year, from: today)
        var comps = DateComponents(year: year, month: month, day: day)
        guard let candidate = calendar.date(from: comps),
              calendar.component(.month, from: candidate) == month,
              calendar.component(.day, from: candidate) == day
        else { return nil }

        // If candidate is already past by more than 1 day, roll over to next year (e.g. typing "1/2" in late December).
        if let cutoff = calendar.date(byAdding: .day, value: -1, to: today), candidate < cutoff {
            comps.year = year + 1
            return calendar.date(from: comps)
        }
        return candidate
    }

    // MARK: - Time Parsing

    private static func extractTimeRange(
        from text: String,
        baseDay: Date,
        calendar: Calendar
    ) -> (start: Date, end: Date, range: Range<String.Index>)? {
        let token = #"(?:(凌晨|早上|上午|中午|下午|傍晚|晚上)\s*)?(\d{1,2})(?:(?:[:：](\d{2}))|点(?:(半)|(\d{1,2})分?)?)(?:\s*(am|pm))?"#
        let pattern = #"(?:^|[\s,，])"# + token + #"\s*[-~～到至—–]\s*"# + token + #"(?=$|[\s,，])"#
        guard let match = firstRegexMatch(in: text, pattern: pattern, options: [.caseInsensitive]),
              match.groups.count >= 12
        else { return nil }

        let fullStr = String(text[match.range])
        guard containsTimeIndicator(fullStr) else { return nil }

        let sPeriod = match.groups[0]
        guard let sHourRaw = Int(match.groups[1]) else { return nil }
        let sMinRaw = parseMinutes(colonMin: match.groups[2], half: match.groups[3], dianMin: match.groups[4])
        let sAmPm = match.groups[5]

        let ePeriod = match.groups[6]
        guard let eHourRaw = Int(match.groups[7]) else { return nil }
        let eMinRaw = parseMinutes(colonMin: match.groups[8], half: match.groups[9], dianMin: match.groups[10])
        let eAmPm = match.groups[11]

        guard (0...23).contains(sHourRaw), (0...59).contains(sMinRaw),
              (0...23).contains(eHourRaw), (0...59).contains(eMinRaw)
        else { return nil }

        let sHour = applyPeriod(hour: sHourRaw, period: sPeriod, ampm: sAmPm)
        let effectiveEndPeriod = ePeriod.isEmpty ? sPeriod : ePeriod
        let effectiveEndAmPm = eAmPm.isEmpty ? sAmPm : eAmPm
        var eHour = applyPeriod(hour: eHourRaw, period: effectiveEndPeriod, ampm: effectiveEndAmPm)

        guard (0...23).contains(sHour), (0...23).contains(eHour) else { return nil }

        guard let start = calendar.date(bySettingHour: sHour, minute: sMinRaw, second: 0, of: baseDay) else {
            return nil
        }

        var end = calendar.date(bySettingHour: eHour, minute: eMinRaw, second: 0, of: baseDay) ?? start
        if end <= start {
            if ePeriod.isEmpty && eAmPm.isEmpty && eHourRaw < 12 && (eHour + 12) < 24 && (eHour + 12) > sHour {
                eHour += 12
                end = calendar.date(bySettingHour: eHour, minute: eMinRaw, second: 0, of: baseDay) ?? end
            } else {
                end = calendar.date(byAdding: .day, value: 1, to: end) ?? end
            }
        }
        return (start, end, match.range)
    }

    private static func extractSingleTime(
        from text: String,
        baseDay: Date,
        calendar: Calendar
    ) -> (start: Date, range: Range<String.Index>)? {
        let colonPattern = #"(?:^|[\s,，])(?:(凌晨|早上|上午|中午|下午|傍晚|晚上)\s*)?(\d{1,2})[:：](\d{2})(?:\s*(am|pm))?(?=$|[\s,，])"#
        if let m = firstRegexMatch(in: text, pattern: colonPattern, options: [.caseInsensitive]) {
            if let hRaw = Int(m.groups[1]), let min = Int(m.groups[2]),
               (0...23).contains(hRaw), (0...59).contains(min) {
                let h = applyPeriod(hour: hRaw, period: m.groups[0], ampm: m.groups[3])
                if (0...23).contains(h),
                   let start = calendar.date(bySettingHour: h, minute: min, second: 0, of: baseDay) {
                    return (start, m.range)
                }
            }
        }

        let dianPattern = #"(?:^|[\s,，])(?:(凌晨|早上|上午|中午|下午|傍晚|晚上)\s*)?(\d{1,2})点(?:(半)|(\d{1,2})分?)?(?=$|[\s,，]|[^\d])"#
        if let m = firstRegexMatch(in: text, pattern: dianPattern) {
            if let hRaw = Int(m.groups[1]), (0...23).contains(hRaw) {
                let min = parseMinutes(colonMin: "", half: m.groups[2], dianMin: m.groups[3])
                if (0...59).contains(min) {
                    let h = applyPeriod(hour: hRaw, period: m.groups[0], ampm: "")
                    if (0...23).contains(h),
                       let start = calendar.date(bySettingHour: h, minute: min, second: 0, of: baseDay) {
                        return (start, m.range)
                    }
                }
            }
        }

        let ampmPattern = #"(?:^|[\s,，])(\d{1,2})\s*(am|pm)(?=$|[\s,，])"#
        if let m = firstRegexMatch(in: text, pattern: ampmPattern, options: [.caseInsensitive]) {
            if let hRaw = Int(m.groups[0]), (1...12).contains(hRaw) {
                let h = applyPeriod(hour: hRaw, period: "", ampm: m.groups[1])
                if let start = calendar.date(bySettingHour: h, minute: 0, second: 0, of: baseDay) {
                    return (start, m.range)
                }
            }
        }

        return nil
    }

    private static func parseMinutes(colonMin: String, half: String, dianMin: String) -> Int {
        if !colonMin.isEmpty, let m = Int(colonMin) { return m }
        if !half.isEmpty { return 30 }
        if !dianMin.isEmpty, let m = Int(dianMin) { return m }
        return 0
    }

    private static func applyPeriod(hour: Int, period: String, ampm: String) -> Int {
        let lowerAmPm = ampm.lowercased()
        if lowerAmPm == "pm" {
            return hour < 12 ? hour + 12 : hour
        }
        if lowerAmPm == "am" {
            return hour == 12 ? 0 : hour
        }
        switch period {
        case "下午", "傍晚", "晚上":
            return (hour >= 1 && hour <= 11) ? hour + 12 : hour
        case "中午":
            return (hour >= 1 && hour <= 5) ? hour + 12 : hour
        case "凌晨":
            return hour == 12 ? 0 : hour
        default:
            return hour
        }
    }

    private static func containsTimeIndicator(_ s: String) -> Bool {
        let lower = s.lowercased()
        return lower.contains(":") || lower.contains("：") || lower.contains("点")
            || lower.contains("am") || lower.contains("pm")
            || lower.contains("早上") || lower.contains("上午") || lower.contains("中午")
            || lower.contains("下午") || lower.contains("傍晚") || lower.contains("晚上") || lower.contains("凌晨")
    }

    private static func firstMatch(
        in text: String,
        pattern: String,
        options: NSRegularExpression.Options = []
    ) -> Range<String.Index>? {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: options) else { return nil }
        let full = NSRange(text.startIndex..<text.endIndex, in: text)
        guard let match = regex.firstMatch(in: text, options: [], range: full) else { return nil }
        return Range(match.range, in: text)
    }

    private static func firstRegexMatch(
        in text: String,
        pattern: String,
        options: NSRegularExpression.Options = []
    ) -> (range: Range<String.Index>, groups: [String])? {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: options) else { return nil }
        let full = NSRange(text.startIndex..<text.endIndex, in: text)
        guard let match = regex.firstMatch(in: text, options: [], range: full),
              let overall = Range(match.range, in: text)
        else { return nil }
        var groups: [String] = []
        for idx in 1..<match.numberOfRanges {
            let r = match.range(at: idx)
            if r.location != NSNotFound, let sr = Range(r, in: text) {
                groups.append(String(text[sr]))
            } else {
                groups.append("")
            }
        }
        return (overall, groups)
    }

    private static func removeRange(_ range: Range<String.Index>, in text: inout String) {
        text.replaceSubrange(range, with: " ")
    }
}
