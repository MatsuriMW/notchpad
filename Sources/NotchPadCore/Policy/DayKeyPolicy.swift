import Foundation

public enum DayKeyPolicy {
    public static func canonicalDayKey(_ date: Date, calendar: Calendar = .current) -> String {
        let c = calendar.dateComponents([.year, .month, .day], from: date)
        return formatCanonicalDayKey(year: c.year ?? 0, month: c.month ?? 1, day: c.day ?? 1)
    }

    public static func formatCanonicalDayKey(year: Int, month: Int, day: Int) -> String {
        formatDateKey(year: year, month: month, day: day, separator: 0x2D /* - */)
    }

    public static func formatDateKey(year: Int, month: Int, day: Int, separator: UInt8) -> String {
        if year >= 0 && year <= 9999 && month >= 0 && month <= 99 && day >= 0 && day <= 99 {
            var bytes = (
                UInt8(0x30 + (year / 1000) % 10),
                UInt8(0x30 + (year / 100) % 10),
                UInt8(0x30 + (year / 10) % 10),
                UInt8(0x30 + year % 10),
                separator,
                UInt8(0x30 + (month / 10) % 10),
                UInt8(0x30 + month % 10),
                separator,
                UInt8(0x30 + (day / 10) % 10),
                UInt8(0x30 + day % 10)
            )
            return withUnsafeBytes(of: &bytes) { raw in
                String(decoding: raw, as: UTF8.self)
            }
        }
        let sep = String(UnicodeScalar(separator))
        let y = String(year)
        let paddedY = String(repeating: "0", count: max(0, 4 - y.count)) + y
        let m = month < 10 ? "0\(month)" : "\(month)"
        let d = day < 10 ? "0\(day)" : "\(day)"
        return "\(paddedY)\(sep)\(m)\(sep)\(d)"
    }

    public static func daysInGregorianMonth(year: Int, month: Int) -> Int {
        switch month {
        case 1, 3, 5, 7, 8, 10, 12: return 31
        case 4, 6, 9, 11: return 30
        case 2:
            let leap = (year % 4 == 0 && year % 100 != 0) || (year % 400 == 0)
            return leap ? 29 : 28
        default: return 30
        }
    }

    public static func advanceCivilDate(year: inout Int, month: inout Int, day: inout Int) {
        day += 1
        if day > daysInGregorianMonth(year: year, month: month) {
            day = 1
            month += 1
            if month > 12 {
                month = 1
                year += 1
            }
        }
    }

    public static func retreatCivilDate(year: inout Int, month: inout Int, day: inout Int) {
        day -= 1
        if day < 1 {
            month -= 1
            if month < 1 {
                month = 12
                year -= 1
            }
            day = daysInGregorianMonth(year: year, month: month)
        }
    }

    // FoldState historically combined a POSIX year-month with the local day number.
    public static func legacyFoldDayKey(_ date: Date, calendar: Calendar = .current) -> String {
        if calendar.identifier == .gregorian {
            let c = calendar.dateComponents([.year, .month, .day], from: date)
            let year = c.year ?? 0
            let month = c.month ?? 1
            let day = c.day ?? 1
            if year >= 0 && year <= 9999 && month >= 0 && month <= 99 && day >= 0 && day <= 99 {
                let dPrefix = day >= 10
                if dPrefix {
                    var bytes = (
                        UInt8(0x30 + (year / 1000) % 10),
                        UInt8(0x30 + (year / 100) % 10),
                        UInt8(0x30 + (year / 10) % 10),
                        UInt8(0x30 + year % 10),
                        UInt8(0x2D),
                        UInt8(0x30 + (month / 10) % 10),
                        UInt8(0x30 + month % 10),
                        UInt8(0x2D),
                        UInt8(0x30 + day / 10),
                        UInt8(0x30 + day % 10)
                    )
                    return withUnsafeBytes(of: &bytes) { String(decoding: $0, as: UTF8.self) }
                } else {
                    var bytes = (
                        UInt8(0x30 + (year / 1000) % 10),
                        UInt8(0x30 + (year / 100) % 10),
                        UInt8(0x30 + (year / 10) % 10),
                        UInt8(0x30 + year % 10),
                        UInt8(0x2D),
                        UInt8(0x30 + (month / 10) % 10),
                        UInt8(0x30 + month % 10),
                        UInt8(0x2D),
                        UInt8(0x30 + day)
                    )
                    return withUnsafeBytes(of: &bytes) { String(decoding: $0, as: UTF8.self) }
                }
            }
            let prefix = formatCanonicalDayKey(year: year, month: month, day: day).dropLast(2)
            return prefix + String(day)
        }
        var gregorian = Calendar(identifier: .gregorian)
        gregorian.timeZone = calendar.timeZone
        let prefix = canonicalDayKey(date, calendar: gregorian).dropLast(2)
        return prefix + String(calendar.component(.day, from: date))
    }
}
