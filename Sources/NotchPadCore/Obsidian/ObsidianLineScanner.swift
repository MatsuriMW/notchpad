import Foundation

/// Zero-regex, allocation-light scanners and fast date formatters for Obsidian diary tasks.
public enum ObsidianLineScanner {
    /// Matches leading `**H:MM**`, `**HH:MM**`, or `**HH：MM**` followed by optional spaces/tabs.
    public static func matchTimePrefix(_ body: String) -> (raw: String, label: String, remainder: String)? {
        let utf8 = body.utf8
        guard utf8.count >= 8 else { return nil }
        var i = utf8.startIndex
        guard utf8[i] == 0x2A /* * */ else { return nil }
        i = utf8.index(after: i)
        guard i < utf8.endIndex, utf8[i] == 0x2A /* * */ else { return nil }
        i = utf8.index(after: i)

        let digitsStart = i
        var hourDigits = 0
        while i < utf8.endIndex, isASCIIDigit(utf8[i]), hourDigits < 2 {
            i = utf8.index(after: i)
            hourDigits += 1
        }
        guard hourDigits >= 1, i < utf8.endIndex else { return nil }

        // ASCII ':' (0x3A) or fullwidth '：' (UTF-8: 0xEF 0xBC 0x9A)
        let colonEnd: String.UTF8View.Index
        if utf8[i] == 0x3A {
            colonEnd = utf8.index(after: i)
        } else if utf8[i] == 0xEF {
            let i1 = utf8.index(after: i)
            guard i1 < utf8.endIndex, utf8[i1] == 0xBC else { return nil }
            let i2 = utf8.index(after: i1)
            guard i2 < utf8.endIndex, utf8[i2] == 0x9A else { return nil }
            colonEnd = utf8.index(after: i2)
        } else {
            return nil
        }

        i = colonEnd
        var minuteDigits = 0
        while i < utf8.endIndex, isASCIIDigit(utf8[i]), minuteDigits < 2 {
            i = utf8.index(after: i)
            minuteDigits += 1
        }
        guard minuteDigits == 2 else { return nil }
        let digitsEnd = i

        guard i < utf8.endIndex, utf8[i] == 0x2A else { return nil }
        i = utf8.index(after: i)
        guard i < utf8.endIndex, utf8[i] == 0x2A else { return nil }
        i = utf8.index(after: i)

        while i < utf8.endIndex, utf8[i] == 0x20 || utf8[i] == 0x09 {
            i = utf8.index(after: i)
        }

        let label = String(decoding: utf8[digitsStart..<digitsEnd], as: UTF8.self)
        let raw = String(decoding: utf8[utf8.startIndex..<i], as: UTF8.self)
        let remainder = String(decoding: utf8[i..<utf8.endIndex], as: UTF8.self)
        return (raw, label, remainder)
    }

    /// Matches leading `[#A]`/`[#B]`/`[#C]` (case-insensitive) followed by space, tab, or end-of-line.
    public static func matchPriority(_ body: String) -> (priority: TaskPriority, token: String, remainder: String)? {
        let utf8 = body.utf8
        guard utf8.count >= 4 else { return nil }
        let i0 = utf8.startIndex
        let i1 = utf8.index(after: i0)
        let i2 = utf8.index(after: i1)
        let i3 = utf8.index(after: i2)
        guard utf8[i0] == 0x5B /* [ */, utf8[i1] == 0x23 /* # */, utf8[i3] == 0x5D /* ] */ else {
            return nil
        }
        let priority: TaskPriority
        switch utf8[i2] {
        case 0x41, 0x61: priority = .a
        case 0x42, 0x62: priority = .b
        case 0x43, 0x63: priority = .c
        default: return nil
        }
        let after = utf8.index(after: i3)
        if after < utf8.endIndex {
            let next = utf8[after]
            guard next == 0x20 || next == 0x09 else { return nil }
        }
        let token = String(decoding: utf8[i0..<after], as: UTF8.self)
        let remainder = String(decoding: utf8[after..<utf8.endIndex], as: UTF8.self)
        return (priority, token, remainder)
    }

    /// Matches leading Logseq keyword `[A-Za-z][A-Za-z0-9_-]*` followed by space, tab, or end-of-line.
    public static func matchKeyword(_ body: String) -> (keyword: String, remainder: String)? {
        let utf8 = body.utf8
        guard let first = utf8.first, isASCIIAlpha(first) else { return nil }
        var i = utf8.index(after: utf8.startIndex)
        while i < utf8.endIndex, isASCIIKeywordChar(utf8[i]) {
            i = utf8.index(after: i)
        }
        if i < utf8.endIndex {
            let next = utf8[i]
            guard next == 0x20 || next == 0x09 else { return nil }
        }
        let keyword = String(decoding: utf8[utf8.startIndex..<i], as: UTF8.self)
        let remainder = String(decoding: utf8[i..<utf8.endIndex], as: UTF8.self)
        return (keyword, remainder)
    }

    /// Matches leading markdown checkbox `[ ]` / `[x]` / `[X]` or Logseq keyword token.
    public static func matchMarker(_ body: String) -> (token: String, isCheckbox: Bool, remainder: String)? {
        if let box = MarkdownLinePrimitives.matchCheckbox(body) {
            let token = String(body.prefix(3))
            return (token, true, box.remainder)
        }
        if let kw = matchKeyword(body) {
            return (kw.keyword, false, kw.remainder)
        }
        return nil
    }

    /// Matches leading `H:MM-H:MM` / `HH:MM–HH:MM` (ASCII or fullwidth colon) followed by optional spaces/tabs.
    public static func matchInlineTimeRange(_ body: String) -> (raw: String, rangeText: String, latestTime: String, remainder: String)? {
        let utf8 = body.utf8
        guard utf8.count >= 9 else { return nil }
        var i = utf8.startIndex
        guard let startTime = parseClockToken(in: utf8, from: &i),
              i < utf8.endIndex
        else { return nil }

        // ASCII '-' (0x2D) or en-dash '–' (0xE2 0x80 0x93)
        if utf8[i] == 0x2D {
            i = utf8.index(after: i)
        } else if utf8[i] == 0xE2 {
            let i1 = utf8.index(after: i)
            guard i1 < utf8.endIndex, utf8[i1] == 0x80 else { return nil }
            let i2 = utf8.index(after: i1)
            guard i2 < utf8.endIndex, utf8[i2] == 0x93 else { return nil }
            i = utf8.index(after: i2)
        } else {
            return nil
        }

        guard let endTime = parseClockToken(in: utf8, from: &i) else { return nil }
        guard DayBoundary(timeString: startTime) != nil, DayBoundary(timeString: endTime) != nil else { return nil }

        if i < utf8.endIndex {
            let next = utf8[i]
            guard next == 0x20 || next == 0x09 else { return nil }
        }
        let rangeText = String(decoding: utf8[utf8.startIndex..<i], as: UTF8.self)
        while i < utf8.endIndex, utf8[i] == 0x20 || utf8[i] == 0x09 {
            i = utf8.index(after: i)
        }
        let raw = String(decoding: utf8[utf8.startIndex..<i], as: UTF8.self)
        let remainder = String(decoding: utf8[i..<utf8.endIndex], as: UTF8.self)
        return (raw, rangeText, endTime, remainder)
    }

    /// Strips a single outermost `**...**` wrapper when no inner `**` breaks the outer pair.
    public static func stripOuterBold(_ text: String) -> String {
        guard text.count > 4, text.hasPrefix("**"), text.hasSuffix("**") else {
            return text
        }
        let inner = text.dropFirst(2).dropLast(2)
        guard !inner.isEmpty, !inner.contains("**") else {
            return text
        }
        return String(inner).trimmingCharacters(in: .whitespaces)
    }

    /// Strips optional leading `🤖` marker plus following spaces/tabs.
    public static func stripLeadingAgentMarker(_ body: String) -> (marker: String, remainder: String)? {
        guard body.hasPrefix("🤖") else { return nil }
        var idx = body.index(after: body.startIndex)
        while idx < body.endIndex, body[idx] == " " || body[idx] == "\t" {
            idx = body.index(after: idx)
        }
        return (String(body[..<idx]), String(body[idx...]))
    }

    /// Fast formatter for common diary date formats; falls back to `DateFormatter` for custom patterns.
    public static func formatDiaryDate(_ date: Date, format: String, calendar: Calendar) -> String {
        switch format {
        case "YYYY_MM_DD", "yyyy_MM_dd":
            let c = calendar.dateComponents([.year, .month, .day], from: date)
            return formatYMD(c.year ?? 0, c.month ?? 1, c.day ?? 1, separator: "_")
        case "YYYY-MM-DD", "yyyy-MM-dd":
            let c = calendar.dateComponents([.year, .month, .day], from: date)
            return formatYMD(c.year ?? 0, c.month ?? 1, c.day ?? 1, separator: "-")
        default:
            let df = DateFormatter()
            df.locale = Locale(identifier: "en_US_POSIX")
            df.calendar = calendar
            df.timeZone = calendar.timeZone
            df.dateFormat = format
                .replacingOccurrences(of: "YYYY", with: "yyyy")
                .replacingOccurrences(of: "DD", with: "dd")
            return df.string(from: date)
        }
    }

    /// Fast `yyyy-MM-dd` day key formatting without allocating a `DateFormatter`.
    public static func formatDayKey(_ date: Date, calendar: Calendar) -> String {
        let c = calendar.dateComponents([.year, .month, .day], from: date)
        return formatYMD(c.year ?? 0, c.month ?? 1, c.day ?? 1, separator: "-")
    }

    public static func isValidKeyword(_ raw: String) -> Bool {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let first = trimmed.utf8.first, isASCIIAlpha(first) else { return false }
        return trimmed.utf8.allSatisfy(isASCIIKeywordChar)
    }

    private static func formatYMD(_ year: Int, _ month: Int, _ day: Int, separator: String) -> String {
        let y = year < 1000 ? String(format: "%04d", year) : String(year)
        let m = month < 10 ? "0\(month)" : "\(month)"
        let d = day < 10 ? "0\(day)" : "\(day)"
        return y + separator + m + separator + d
    }

    @inline(__always) private static func isASCIIDigit(_ b: UInt8) -> Bool {
        b >= 0x30 && b <= 0x39
    }

    @inline(__always) private static func isASCIIAlpha(_ b: UInt8) -> Bool {
        (b >= 0x41 && b <= 0x5A) || (b >= 0x61 && b <= 0x7A)
    }

    @inline(__always) private static func isASCIIKeywordChar(_ b: UInt8) -> Bool {
        isASCIIAlpha(b) || isASCIIDigit(b) || b == 0x5F /* _ */ || b == 0x2D /* - */
    }

    private static func parseClockToken(in utf8: String.UTF8View, from i: inout String.UTF8View.Index) -> String? {
        let start = i
        var h = 0
        while i < utf8.endIndex, isASCIIDigit(utf8[i]), h < 2 {
            i = utf8.index(after: i)
            h += 1
        }
        guard h >= 1, i < utf8.endIndex else { return nil }
        let hourText = String(decoding: utf8[start..<i], as: UTF8.self)
        if utf8[i] == 0x3A {
            i = utf8.index(after: i)
        } else if utf8[i] == 0xEF {
            let i1 = utf8.index(after: i)
            guard i1 < utf8.endIndex, utf8[i1] == 0xBC else { return nil }
            let i2 = utf8.index(after: i1)
            guard i2 < utf8.endIndex, utf8[i2] == 0x9A else { return nil }
            i = utf8.index(after: i2)
        } else {
            return nil
        }
        let minStart = i
        var m = 0
        while i < utf8.endIndex, isASCIIDigit(utf8[i]), m < 2 {
            i = utf8.index(after: i)
            m += 1
        }
        guard m == 2 else { return nil }
        let minText = String(decoding: utf8[minStart..<i], as: UTF8.self)
        return "\(hourText):\(minText)"
    }
}
