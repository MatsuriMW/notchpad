import Foundation

public struct DayAmbientSnapshot: Equatable, Sendable {
    public let day: DateInterval
    public let now: Date
    public let cutoff: Date?
    public let busy: [DateInterval]
    public let longestFree: DateInterval?

    public func fraction(_ date: Date) -> Double {
        min(1, max(0, date.timeIntervalSince(day.start) / day.duration))
    }
}

public enum TimelineGutterBand: Equatable, Sendable {
    case elapsed, live, upcoming

    public init(_ status: CalendarEventStatus) {
        switch status {
        case .past: self = .elapsed
        case .ongoing: self = .live
        case .upcoming: self = .upcoming
        }
    }
}
