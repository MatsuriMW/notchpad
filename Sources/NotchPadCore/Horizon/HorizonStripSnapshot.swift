import Foundation

public struct HorizonDayBin: Identifiable, Equatable, Sendable {
    public let day: Date
    public let id: String
    public let count: Int
    public let matches: Int?
    public let busyMinutes: Int?
    public let heightRatio: Double
    public internal(set) var reminderCount = 0
    public internal(set) var overdue = 0
    public internal(set) var remindersOnly = false
}

public struct HorizonAnchorSpan: Equatable, Sendable {
    public let first: Int
    public let last: Int
}

public struct HorizonStripSnapshot: Equatable, Sendable {
    public let bins: [HorizonDayBin]
    public let anchors: [HorizonAnchorSpan]
}
