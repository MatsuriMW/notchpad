import Foundation

/// Pure-Swift zero-allocation ISO-8601 UTC/offset parser with formatter fallback for exotic formats.
public enum GitHubDateParser {
    private static let fallbackISOFrac: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f
    }()
    private static let fallbackISOPlain: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime]
        return f
    }()

    public static func parse(_ string: String?) -> Date? {
        guard let string, !string.isEmpty else { return nil }
        switch parseISO8601Fast(string) {
        case .parsed(let date):
            return date
        case .invalidDate:
            // Do not let Foundation's ISO8601DateFormatter roll invalid dates (e.g. 2025-02-29) into March.
            return nil
        case .unrecognized:
            if let d = fallbackISOFrac.date(from: string) { return d }
            return fallbackISOPlain.date(from: string)
        }
    }

    static func parseUTF8(_ bytes: UnsafeBufferPointer<UInt8>) -> Date? {
        guard !bytes.isEmpty else { return nil }
        switch parseISO8601Bytes(bytes) {
        case .parsed(let date):
            return date
        case .invalidDate:
            return nil
        case .unrecognized:
            let s = String(decoding: bytes, as: UTF8.self)
            if let d = fallbackISOFrac.date(from: s) { return d }
            return fallbackISOPlain.date(from: s)
        }
    }

    private enum FastParseResult {
        case parsed(Date)
        case invalidDate
        case unrecognized
    }

    private static func parseISO8601Fast(_ string: String) -> FastParseResult {
        if let fast = string.utf8.withContiguousStorageIfAvailable({ parseISO8601Bytes($0) }) {
            return fast
        }
        let bytes = Array(string.utf8)
        return bytes.withUnsafeBufferPointer { parseISO8601Bytes($0) }
    }

    private static func parseISO8601Bytes(_ bytes: UnsafeBufferPointer<UInt8>) -> FastParseResult {
        guard bytes.count >= 20,
              bytes[4] == 0x2D, bytes[7] == 0x2D,
              (bytes[10] == 0x54 || bytes[10] == 0x74),
              bytes[13] == 0x3A, bytes[16] == 0x3A
        else { return .unrecognized }

        guard let year = parseDigits(bytes, start: 0, count: 4),
              let month = parseDigits(bytes, start: 5, count: 2),
              let day = parseDigits(bytes, start: 8, count: 2),
              let hour = parseDigits(bytes, start: 11, count: 2),
              let minute = parseDigits(bytes, start: 14, count: 2),
              let second = parseDigits(bytes, start: 17, count: 2)
        else { return .unrecognized }

        guard (1...12).contains(month),
              (1...31).contains(day),
              day <= daysInMonth(year: year, month: month),
              (0...23).contains(hour),
              (0...59).contains(minute),
              (0...59).contains(second)
        else { return .invalidDate }

        var idx = 19
        var fractional: Double = 0
        if idx < bytes.count, bytes[idx] == 0x2E {
            idx += 1
            var scale = 0.1
            var sawDigit = false
            while idx < bytes.count {
                let b = bytes[idx]
                if b >= 0x30 && b <= 0x39 {
                    sawDigit = true
                    fractional += Double(b - 0x30) * scale
                    scale *= 0.1
                    idx += 1
                } else {
                    break
                }
            }
            guard sawDigit else { return .unrecognized }
        }

        let offsetSeconds: Int
        guard idx < bytes.count else { return .unrecognized }
        let tz = bytes[idx]
        if tz == 0x5A || tz == 0x7A {
            guard idx + 1 == bytes.count else { return .unrecognized }
            offsetSeconds = 0
        } else if tz == 0x2B || tz == 0x2D {
            let sign = (tz == 0x2B) ? 1 : -1
            let remaining = bytes.count - (idx + 1)
            if remaining == 5, bytes[idx + 3] == 0x3A,
               let tzH = parseDigits(bytes, start: idx + 1, count: 2), tzH <= 23,
               let tzM = parseDigits(bytes, start: idx + 4, count: 2), tzM <= 59 {
                offsetSeconds = sign * (tzH * 3600 + tzM * 60)
            } else if remaining == 4,
                      let tzH = parseDigits(bytes, start: idx + 1, count: 2), tzH <= 23,
                      let tzM = parseDigits(bytes, start: idx + 3, count: 2), tzM <= 59 {
                offsetSeconds = sign * (tzH * 3600 + tzM * 60)
            } else {
                return .unrecognized
            }
        } else {
            return .unrecognized
        }

        let days = daysFromCivil(year: year, month: month, day: day)
        let epochSeconds = Double(days) * 86_400.0
            + Double(hour * 3600 + minute * 60 + second - offsetSeconds)
            + fractional
        return .parsed(Date(timeIntervalSince1970: epochSeconds))
    }

    @inline(__always) private static func parseDigits(_ bytes: UnsafeBufferPointer<UInt8>, start: Int, count: Int) -> Int? {
        var value = 0
        for i in start..<(start + count) {
            let b = bytes[i]
            guard b >= 0x30 && b <= 0x39 else { return nil }
            value = value * 10 + Int(b - 0x30)
        }
        return value
    }

    @inline(__always) private static func daysInMonth(year: Int, month: Int) -> Int {
        switch month {
        case 1, 3, 5, 7, 8, 10, 12: return 31
        case 4, 6, 9, 11: return 30
        case 2:
            let leap = (year % 4 == 0 && year % 100 != 0) || (year % 400 == 0)
            return leap ? 29 : 28
        default: return 0
        }
    }

    private static func daysFromCivil(year yInput: Int, month mInput: Int, day d: Int) -> Int64 {
        let y = Int64(yInput) - (mInput <= 2 ? 1 : 0)
        let era = (y >= 0 ? y : y - 399) / 400
        let yoe = y - era * 400
        let m = Int64(mInput)
        let doy = (153 * (m + (m > 2 ? -3 : 9)) + 2) / 5 + Int64(d) - 1
        let doe = yoe * 365 + yoe / 4 - yoe / 100 + doy
        return era * 146_097 + doe - 719_468
    }
}
