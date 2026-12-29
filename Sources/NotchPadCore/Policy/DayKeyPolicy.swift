import Foundation

public enum DayKeyPolicy {
    public static func canonicalDayKey(_ date: Date, calendar: Calendar = .current) -> String {
        let c = calendar.dateComponents([.year, .month, .day], from: date)
        let year = String(c.year ?? 0)
        let month = c.month ?? 1
        let day = c.day ?? 1
        return String(repeating: "0", count: max(0, 4 - year.count)) + "\(year)-\(month < 10 ? "0" : "")\(month)-\(day < 10 ? "0" : "")\(day)"
    }

    // FoldState historically combined a POSIX year-month with the local day number.
    public static func legacyFoldDayKey(_ date: Date, calendar: Calendar = .current) -> String {
        var gregorian = Calendar(identifier: .gregorian)
        gregorian.timeZone = calendar.timeZone
        let prefix = canonicalDayKey(date, calendar: gregorian).dropLast(2)
        return prefix + String(calendar.component(.day, from: date))
    }
}
