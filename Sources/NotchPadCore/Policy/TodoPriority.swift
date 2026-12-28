import Foundation

public enum TaskPriority: Int, Codable, Comparable, CaseIterable, Sendable {
    case a = 1
    case b = 2
    case c = 3

    public static func < (lhs: TaskPriority, rhs: TaskPriority) -> Bool {
        lhs.rawValue < rhs.rawValue
    }

    public var label: String {
        switch self {
        case .a: return "A"
        case .b: return "B"
        case .c: return "C"
        }
    }

    public var logseqToken: String {
        "[#\(label)]"
    }

    public var eventKitPriority: Int {
        switch self {
        case .a: return 1
        case .b: return 5
        case .c: return 9
        }
    }

    public static func fromEventKit(_ value: Int) -> TaskPriority? {
        switch value {
        case 1...4: return .a
        case 5: return .b
        case 6...9: return .c
        default: return nil
        }
    }

    public static func fromLogseq(_ token: String) -> TaskPriority? {
        switch token.uppercased() {
        case "A", "[#A]": return .a
        case "B", "[#B]": return .b
        case "C", "[#C]": return .c
        default: return nil
        }
    }

    public static func next(after current: TaskPriority?) -> TaskPriority? {
        switch current {
        case nil: return .a
        case .a: return .b
        case .b: return .c
        case .c: return nil
        }
    }
}

public struct TodoSortKey: Equatable, Sendable {
    public let isPinned: Bool
    public let pinnedAt: Date?
    public let priority: TaskPriority?
    public let statusRank: Int
    public let day: Date
    public let timestamp: Date
    public let obsidianFilePath: String?
    public let obsidianLineIndex: Int?
    public let stableID: String

    public init(
        isPinned: Bool,
        pinnedAt: Date? = nil,
        priority: TaskPriority? = nil,
        statusRank: Int = 0,
        day: Date,
        timestamp: Date,
        obsidianFilePath: String? = nil,
        obsidianLineIndex: Int? = nil,
        stableID: String
    ) {
        self.isPinned = isPinned
        self.pinnedAt = pinnedAt
        self.priority = priority
        self.statusRank = statusRank
        self.day = day
        self.timestamp = timestamp
        self.obsidianFilePath = obsidianFilePath
        self.obsidianLineIndex = obsidianLineIndex
        self.stableID = stableID
    }
}

public enum TodoOrdering {
    /// Strict weak ordering: pinned > priority (A > B > C > none) > statusRank asc > pinnedAt desc > day desc > timestamp desc > obsidianFilePath asc > same-file Obsidian line desc > stableID asc.
    public static func isBefore(_ lhs: TodoSortKey, _ rhs: TodoSortKey) -> Bool {
        if lhs.isPinned != rhs.isPinned {
            return lhs.isPinned
        }

        let lhsRank = lhs.priority?.rawValue ?? 99
        let rhsRank = rhs.priority?.rawValue ?? 99
        if lhsRank != rhsRank {
            return lhsRank < rhsRank
        }

        if lhs.statusRank != rhs.statusRank {
            return lhs.statusRank < rhs.statusRank
        }

        if lhs.isPinned {
            let lp = lhs.pinnedAt ?? .distantPast
            let rp = rhs.pinnedAt ?? .distantPast
            if lp != rp { return lp > rp }
        }

        if lhs.day != rhs.day {
            return lhs.day > rhs.day
        }

        if lhs.timestamp != rhs.timestamp {
            return lhs.timestamp > rhs.timestamp
        }

        let lPath = lhs.obsidianFilePath ?? ""
        let rPath = rhs.obsidianFilePath ?? ""
        if lPath != rPath {
            return lPath < rPath
        }

        if !lPath.isEmpty {
            let li = lhs.obsidianLineIndex ?? Int.min
            let ri = rhs.obsidianLineIndex ?? Int.min
            if li != ri { return li > ri }
        }

        return lhs.stableID < rhs.stableID
    }

    /// Strict chronological ordering (ignoring pin/priority): day desc > timestamp desc > obsidianFilePath asc > same-file Obsidian line desc > stableID asc.
    public static func isBeforeLatest(_ lhs: TodoSortKey, _ rhs: TodoSortKey) -> Bool {
        if lhs.day != rhs.day {
            return lhs.day > rhs.day
        }

        if lhs.timestamp != rhs.timestamp {
            return lhs.timestamp > rhs.timestamp
        }

        let lPath = lhs.obsidianFilePath ?? ""
        let rPath = rhs.obsidianFilePath ?? ""
        if lPath != rPath {
            return lPath < rPath
        }

        if !lPath.isEmpty {
            let li = lhs.obsidianLineIndex ?? Int.min
            let ri = rhs.obsidianLineIndex ?? Int.min
            if li != ri { return li > ri }
        }

        return lhs.stableID < rhs.stableID
    }
}

public struct DoneSortKey: Equatable, Sendable {
    public let logicalDay: Date
    public let timestamp: Date
    public let obsidianFilePath: String?
    public let obsidianLineIndex: Int?
    public let stableID: String

    public init(
        logicalDay: Date,
        timestamp: Date,
        obsidianFilePath: String? = nil,
        obsidianLineIndex: Int? = nil,
        stableID: String
    ) {
        self.logicalDay = logicalDay
        self.timestamp = timestamp
        self.obsidianFilePath = obsidianFilePath
        self.obsidianLineIndex = obsidianLineIndex
        self.stableID = stableID
    }
}

public enum DoneOrdering {
    /// Strict weak ordering: logicalDay desc > timestamp desc > obsidianFilePath asc > same-file Obsidian line desc > stableID asc.
    public static func isBefore(_ lhs: DoneSortKey, _ rhs: DoneSortKey) -> Bool {
        if lhs.logicalDay != rhs.logicalDay {
            return lhs.logicalDay > rhs.logicalDay
        }

        if lhs.timestamp != rhs.timestamp {
            return lhs.timestamp > rhs.timestamp
        }

        let lPath = lhs.obsidianFilePath ?? ""
        let rPath = rhs.obsidianFilePath ?? ""
        if lPath != rPath {
            return lPath < rPath
        }

        if !lPath.isEmpty {
            let li = lhs.obsidianLineIndex ?? Int.min
            let ri = rhs.obsidianLineIndex ?? Int.min
            if li != ri { return li > ri }
        }

        return lhs.stableID < rhs.stableID
    }
}
