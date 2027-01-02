import Foundation

public struct PipelineMonthPeriod: Equatable, Hashable, Comparable, Sendable {
    public let year: Int
    public let month: Int

    public init(year: Int, month: Int) {
        let totalMonths = year * 12 + (month - 1)
        let normalizedYear = Int(floor(Double(totalMonths) / 12.0))
        let normalizedMonth = totalMonths - normalizedYear * 12 + 1
        self.year = normalizedYear
        self.month = normalizedMonth
    }

    public static func current(
        for date: Date = Date(),
        boundary: DayBoundary = .midnight,
        calendar: Calendar = .current
    ) -> PipelineMonthPeriod {
        let logical = boundary.logicalDay(for: date, calendar: calendar)
        let comps = calendar.dateComponents([.year, .month], from: logical)
        return PipelineMonthPeriod(year: comps.year ?? 1970, month: comps.month ?? 1)
    }

    public func addingMonths(_ delta: Int, calendar: Calendar = .current) -> PipelineMonthPeriod {
        var comps = DateComponents()
        comps.year = year
        comps.month = month
        comps.day = 1
        guard let start = calendar.date(from: comps),
              let shifted = calendar.date(byAdding: .month, value: delta, to: start)
        else {
            return PipelineMonthPeriod(year: year, month: month + delta)
        }
        let next = calendar.dateComponents([.year, .month], from: shifted)
        return PipelineMonthPeriod(year: next.year ?? year, month: next.month ?? month)
    }

    public var yyyy: String {
        String(format: "%04d", year)
    }

    public var mm: String {
        String(format: "%02d", month)
    }

    public var displayLabel: String {
        "\(yyyy)-\(mm)"
    }

    public static func < (lhs: PipelineMonthPeriod, rhs: PipelineMonthPeriod) -> Bool {
        if lhs.year != rhs.year { return lhs.year < rhs.year }
        return lhs.month < rhs.month
    }
}

public enum PipelineFilePathTemplate {
    public static func hasDateTokens(_ raw: String) -> Bool {
        raw.contains("{{YYYY}}") || raw.contains("{{MM}}") || raw.contains("{{M}}")
    }

    public static func isMonthlyTemplate(_ raw: String) -> Bool {
        raw.contains("{{MM}}") || raw.contains("{{M}}")
    }

    public static func resolve(_ template: String, month: PipelineMonthPeriod) -> String {
        template
            .replacingOccurrences(of: "{{YYYY}}", with: month.yyyy)
            .replacingOccurrences(of: "{{MM}}", with: month.mm)
            .replacingOccurrences(of: "{{M}}", with: "\(month.month)")
    }
}
