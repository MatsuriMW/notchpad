import Foundation

public enum TodoProgressTone: Equatable, Sendable {
    case zero
    case inProgress
    case complete
}

/// Pure-Foundation policy for numeric percentage progress (`0...100`) on Todo entries.
public enum TodoProgress {
    public static let allowedRange: ClosedRange<Int> = 0...100
    public static let presets: [Int] = [0, 25, 50, 75, 100]

    public static func clamp(_ value: Int) -> Int {
        min(max(value, allowedRange.lowerBound), allowedRange.upperBound)
    }

    /// Parses integer percentage inputs (supports full-width digits/percent, optional trailing `%`, and clamps to `0...100`).
    /// Rejects empty strings, decimals, and trailing non-numeric characters.
    public static func parse(_ raw: String) -> Int? {
        var normalized = raw
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .unicodeScalars
            .map { scalar -> Character in
                let v = scalar.value
                if v >= 0xFF10 && v <= 0xFF19 {
                    return Character(UnicodeScalar(v - 0xFEE0)!)
                }
                if v == 0xFF0D || v == 0x2212 {
                    return "-"
                }
                if v == 0xFF05 {
                    return "%"
                }
                if v == 0x3000 {
                    return " "
                }
                return Character(scalar)
            }
            .reduce(into: "") { $0.append($1) }

        guard !normalized.isEmpty else { return nil }
        if normalized.hasSuffix("%") {
            normalized.removeLast()
            normalized = normalized.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        guard !normalized.isEmpty else { return nil }

        let digitsOnly: String
        if normalized.hasPrefix("-") {
            digitsOnly = String(normalized.dropFirst())
        } else if normalized.hasPrefix("+") {
            digitsOnly = String(normalized.dropFirst())
        } else {
            digitsOnly = normalized
        }
        guard !digitsOnly.isEmpty, digitsOnly.allSatisfy(\.isASCII), digitsOnly.allSatisfy(\.isNumber) else {
            return nil
        }
        guard let value = Int(normalized) else { return nil }
        return clamp(value)
    }

    public static func formatted(_ percent: Int) -> String {
        "\(clamp(percent))%"
    }

    public static func fraction(_ percent: Int) -> Double {
        Double(clamp(percent)) / 100.0
    }

    /// Maps a normalized horizontal slider position (`0.0...1.0`) to a clamped integer percentage (`0...100`).
    public static func percent(fromFraction fraction: Double) -> Int {
        guard fraction.isFinite else { return 0 }
        let clamped = min(max(fraction, 0.0), 1.0)
        return clamp(Int((clamped * 100.0).rounded()))
    }

    public static func tone(for percent: Int) -> TodoProgressTone {
        let clamped = clamp(percent)
        if clamped <= 0 { return .zero }
        if clamped >= 100 { return .complete }
        return .inProgress
    }

    /// Filters empty keys and clamps all persisted progress values into `0...100`.
    public static func sanitizedMap(_ raw: [String: Int]) -> [String: Int] {
        var out: [String: Int] = [:]
        out.reserveCapacity(raw.count)
        for (key, value) in raw {
            let trimmed = key.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { continue }
            out[trimmed] = clamp(value)
        }
        return out
    }
}
