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

private struct RawUTF8PathKey: Hashable {
    let string: String

    init(string: String) {
        var s = string
        s.makeContiguousUTF8()
        self.string = s
    }

    func hash(into hasher: inout Hasher) {
        var s = string
        s.withUTF8 { hasher.combine(bytes: UnsafeRawBufferPointer($0)) }
    }

    static func == (lhs: RawUTF8PathKey, rhs: RawUTF8PathKey) -> Bool {
        var a = lhs.string
        var b = rhs.string
        return a.withUTF8 { bufA in
            b.withUTF8 { bufB in
                guard bufA.count == bufB.count else { return false }
                guard bufA.count > 0, let pA = bufA.baseAddress, let pB = bufB.baseAddress else { return true }
                return pA == pB || memcmp(pA, pB, bufA.count) == 0
            }
        }
    }
}

private final class SortPathInterner: @unchecked Sendable {
    static let shared = SortPathInterner()
    static let nilID: UInt32 = 0
    static let emptyID: UInt32 = 1
    static let overflowID: UInt32 = UInt32.max
    private static let maxEntries = 4096

    private var lock = os_unfair_lock()
    private var idByPath: [RawUTF8PathKey: UInt32] = [:]
    private var paths: [String] = ["", ""]

    private init() {
        idByPath.reserveCapacity(128)
        paths.reserveCapacity(128)
    }

    func intern(_ path: String?) -> UInt32 {
        guard let path else { return Self.nilID }
        if path.isEmpty { return Self.emptyID }
        let key = RawUTF8PathKey(string: path)
        os_unfair_lock_lock(&lock)
        defer { os_unfair_lock_unlock(&lock) }
        if let existing = idByPath[key] { return existing }
        guard paths.count < Self.maxEntries else { return Self.overflowID }
        let id = UInt32(paths.count)
        paths.append(path)
        idByPath[key] = id
        return id
    }

    func resolve(_ id: UInt32) -> String? {
        if id == Self.nilID { return nil }
        if id == Self.emptyID { return "" }
        os_unfair_lock_lock(&lock)
        defer { os_unfair_lock_unlock(&lock) }
        let idx = Int(id)
        return idx < paths.count ? paths[idx] : nil
    }
}

private final class SortKeyOverflowBox: @unchecked Sendable {
    let path: String?
    let lineIndex: Int?
    let statusRank: Int?

    init(path: String?, lineIndex: Int?, statusRank: Int?) {
        self.path = path
        self.lineIndex = lineIndex
        self.statusRank = statusRank
    }
}

public struct TodoSortKey: Equatable, Sendable {
    fileprivate static let flagPinned: UInt8 = 1 << 0
    fileprivate static let flagHasLine: UInt8 = 1 << 1
    fileprivate static let flagHasPinnedAt: UInt8 = 1 << 2
    fileprivate static let flagOverflowStatus: UInt8 = 1 << 3
    fileprivate static let flagOverflowLine: UInt8 = 1 << 4

    public var isPinned: Bool { (flags & Self.flagPinned) != 0 }
    public var pinnedAt: Date? {
        (flags & Self.flagHasPinnedAt) != 0 ? Date(timeIntervalSinceReferenceDate: pinnedAtSec) : nil
    }
    public var priority: TaskPriority? {
        TaskPriority(rawValue: Int(priorityRank))
    }
    public var statusRank: Int {
        (flags & Self.flagOverflowStatus) != 0 ? (overflow?.statusRank ?? Int(statusRankStorage)) : Int(statusRankStorage)
    }
    public var day: Date { Date(timeIntervalSinceReferenceDate: daySec) }
    public var timestamp: Date { Date(timeIntervalSinceReferenceDate: tsSec) }
    public var obsidianFilePath: String? {
        pathID == SortPathInterner.overflowID ? overflow?.path : SortPathInterner.shared.resolve(pathID)
    }
    public var obsidianLineIndex: Int? {
        guard (flags & Self.flagHasLine) != 0 else { return nil }
        return (flags & Self.flagOverflowLine) != 0 ? overflow?.lineIndex : Int(lineIndexStorage)
    }
    public let stableID: String

    // Compact 64-byte layout avoids Swift Array.sorted spilling over a single cache line.
    fileprivate let flags: UInt8
    fileprivate let priorityRank: UInt8
    fileprivate let statusRankStorage: Int16
    fileprivate let pathID: UInt32
    fileprivate let lineIndexStorage: Int32
    fileprivate let pinnedAtSec: Double
    fileprivate let daySec: Double
    fileprivate let tsSec: Double
    fileprivate let overflow: SortKeyOverflowBox?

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
        var f: UInt8 = isPinned ? Self.flagPinned : 0
        if pinnedAt != nil { f |= Self.flagHasPinnedAt }
        let clampedStatus: Int16
        let overflowStatus: Int?
        if let s = Int16(exactly: statusRank) {
            clampedStatus = s
            overflowStatus = nil
        } else {
            f |= Self.flagOverflowStatus
            clampedStatus = 0
            overflowStatus = statusRank
        }
        let clampedLine: Int32
        let overflowLine: Int?
        if let line = obsidianLineIndex {
            f |= Self.flagHasLine
            if let l = Int32(exactly: line) {
                clampedLine = l
                overflowLine = nil
            } else {
                f |= Self.flagOverflowLine
                clampedLine = 0
                overflowLine = line
            }
        } else {
            clampedLine = 0
            overflowLine = nil
        }
        let id = SortPathInterner.shared.intern(obsidianFilePath)
        let overflowPath = (id == SortPathInterner.overflowID) ? obsidianFilePath : nil

        self.flags = f
        self.priorityRank = UInt8(priority?.rawValue ?? 99)
        self.statusRankStorage = clampedStatus
        self.pathID = id
        self.lineIndexStorage = clampedLine
        self.pinnedAtSec = pinnedAt?.timeIntervalSinceReferenceDate ?? Date.distantPast.timeIntervalSinceReferenceDate
        self.daySec = day.timeIntervalSinceReferenceDate
        self.tsSec = timestamp.timeIntervalSinceReferenceDate
        self.stableID = stableID
        if overflowPath != nil || overflowLine != nil || overflowStatus != nil {
            self.overflow = SortKeyOverflowBox(path: overflowPath, lineIndex: overflowLine, statusRank: overflowStatus)
        } else {
            self.overflow = nil
        }
    }

    public static func == (lhs: TodoSortKey, rhs: TodoSortKey) -> Bool {
        let samePath = (lhs.pathID == rhs.pathID && lhs.pathID != SortPathInterner.overflowID)
            ? true
            : (lhs.obsidianFilePath == rhs.obsidianFilePath)
        return lhs.isPinned == rhs.isPinned
            && lhs.pinnedAt == rhs.pinnedAt
            && lhs.priorityRank == rhs.priorityRank
            && lhs.statusRank == rhs.statusRank
            && lhs.daySec == rhs.daySec
            && lhs.tsSec == rhs.tsSec
            && samePath
            && lhs.obsidianLineIndex == rhs.obsidianLineIndex
            && lhs.stableID == rhs.stableID
    }
}

public enum TodoOrdering {
    /// Strict weak ordering: pinned > priority (A > B > C > none) > statusRank asc > pinnedAt desc > day desc > timestamp desc > obsidianFilePath asc > same-file Obsidian line desc > stableID asc.
    public static func isBefore(_ lhs: TodoSortKey, _ rhs: TodoSortKey) -> Bool {
        let lp = (lhs.flags & TodoSortKey.flagPinned) != 0
        let rp = (rhs.flags & TodoSortKey.flagPinned) != 0
        if lp != rp { return lp }
        if lhs.priorityRank != rhs.priorityRank { return lhs.priorityRank < rhs.priorityRank }
        if lhs.statusRankStorage != rhs.statusRankStorage || ((lhs.flags | rhs.flags) & TodoSortKey.flagOverflowStatus) != 0 {
            let ls = lhs.statusRank, rs = rhs.statusRank
            if ls != rs { return ls < rs }
        }
        if lp && lhs.pinnedAtSec != rhs.pinnedAtSec { return lhs.pinnedAtSec > rhs.pinnedAtSec }
        if lhs.daySec != rhs.daySec { return lhs.daySec > rhs.daySec }
        if lhs.tsSec != rhs.tsSec { return lhs.tsSec > rhs.tsSec }
        return comparePathLineAndID(lhs, rhs)
    }

    /// Strict chronological ordering (ignoring pin/priority): day desc > timestamp desc > obsidianFilePath asc > same-file Obsidian line desc > stableID asc.
    public static func isBeforeLatest(_ lhs: TodoSortKey, _ rhs: TodoSortKey) -> Bool {
        if lhs.daySec != rhs.daySec { return lhs.daySec > rhs.daySec }
        if lhs.tsSec != rhs.tsSec { return lhs.tsSec > rhs.tsSec }
        return comparePathLineAndID(lhs, rhs)
    }

    @inline(__always)
    private static func comparePathLineAndID(_ lhs: TodoSortKey, _ rhs: TodoSortKey) -> Bool {
        if lhs.pathID != rhs.pathID || lhs.pathID == SortPathInterner.overflowID {
            let lPath = (lhs.pathID == SortPathInterner.overflowID ? lhs.overflow?.path : SortPathInterner.shared.resolve(lhs.pathID)) ?? ""
            let rPath = (rhs.pathID == SortPathInterner.overflowID ? rhs.overflow?.path : SortPathInterner.shared.resolve(rhs.pathID)) ?? ""
            if lPath != rPath { return lPath < rPath }
            if !lPath.isEmpty {
                let li = lhs.obsidianLineIndex ?? Int.min
                let ri = rhs.obsidianLineIndex ?? Int.min
                if li != ri { return li > ri }
            }
        } else if lhs.pathID > SortPathInterner.emptyID {
            let lFast = (lhs.flags & (TodoSortKey.flagHasLine | TodoSortKey.flagOverflowLine))
            let rFast = (rhs.flags & (TodoSortKey.flagHasLine | TodoSortKey.flagOverflowLine))
            if lFast == TodoSortKey.flagHasLine && rFast == TodoSortKey.flagHasLine {
                if lhs.lineIndexStorage != rhs.lineIndexStorage { return lhs.lineIndexStorage > rhs.lineIndexStorage }
            } else {
                let li = lhs.obsidianLineIndex ?? Int.min
                let ri = rhs.obsidianLineIndex ?? Int.min
                if li != ri { return li > ri }
            }
        }
        return lhs.stableID < rhs.stableID
    }
}

public struct DoneSortKey: Equatable, Sendable {
    fileprivate static let flagHasLine: UInt8 = 1 << 0
    fileprivate static let flagOverflowLine: UInt8 = 1 << 1

    public var logicalDay: Date { Date(timeIntervalSinceReferenceDate: daySec) }
    public var timestamp: Date { Date(timeIntervalSinceReferenceDate: tsSec) }
    public var obsidianFilePath: String? {
        pathID == SortPathInterner.overflowID ? overflow?.path : SortPathInterner.shared.resolve(pathID)
    }
    public var obsidianLineIndex: Int? {
        guard (flags & Self.flagHasLine) != 0 else { return nil }
        return (flags & Self.flagOverflowLine) != 0 ? overflow?.lineIndex : Int(lineIndexStorage)
    }
    public let stableID: String

    fileprivate let flags: UInt8
    fileprivate let pathID: UInt32
    fileprivate let lineIndexStorage: Int32
    fileprivate let daySec: Double
    fileprivate let tsSec: Double
    fileprivate let overflow: SortKeyOverflowBox?

    public init(
        logicalDay: Date,
        timestamp: Date,
        obsidianFilePath: String? = nil,
        obsidianLineIndex: Int? = nil,
        stableID: String
    ) {
        var f: UInt8 = 0
        let clampedLine: Int32
        let overflowLine: Int?
        if let line = obsidianLineIndex {
            f |= Self.flagHasLine
            if let l = Int32(exactly: line) {
                clampedLine = l
                overflowLine = nil
            } else {
                f |= Self.flagOverflowLine
                clampedLine = 0
                overflowLine = line
            }
        } else {
            clampedLine = 0
            overflowLine = nil
        }
        let id = SortPathInterner.shared.intern(obsidianFilePath)
        let overflowPath = (id == SortPathInterner.overflowID) ? obsidianFilePath : nil
        self.flags = f
        self.pathID = id
        self.lineIndexStorage = clampedLine
        self.daySec = logicalDay.timeIntervalSinceReferenceDate
        self.tsSec = timestamp.timeIntervalSinceReferenceDate
        self.stableID = stableID
        self.overflow = (overflowPath != nil || overflowLine != nil)
            ? SortKeyOverflowBox(path: overflowPath, lineIndex: overflowLine, statusRank: nil)
            : nil
    }

    public static func == (lhs: DoneSortKey, rhs: DoneSortKey) -> Bool {
        let samePath = (lhs.pathID == rhs.pathID && lhs.pathID != SortPathInterner.overflowID)
            ? true
            : (lhs.obsidianFilePath == rhs.obsidianFilePath)
        return lhs.daySec == rhs.daySec
            && lhs.tsSec == rhs.tsSec
            && samePath
            && lhs.obsidianLineIndex == rhs.obsidianLineIndex
            && lhs.stableID == rhs.stableID
    }
}

public enum DoneOrdering {
    /// Strict weak ordering: logicalDay desc > timestamp desc > obsidianFilePath asc > same-file Obsidian line desc > stableID asc.
    public static func isBefore(_ lhs: DoneSortKey, _ rhs: DoneSortKey) -> Bool {
        if lhs.daySec != rhs.daySec { return lhs.daySec > rhs.daySec }
        if lhs.tsSec != rhs.tsSec { return lhs.tsSec > rhs.tsSec }
        if lhs.pathID != rhs.pathID || lhs.pathID == SortPathInterner.overflowID {
            let lPath = (lhs.pathID == SortPathInterner.overflowID ? lhs.overflow?.path : SortPathInterner.shared.resolve(lhs.pathID)) ?? ""
            let rPath = (rhs.pathID == SortPathInterner.overflowID ? rhs.overflow?.path : SortPathInterner.shared.resolve(rhs.pathID)) ?? ""
            if lPath != rPath { return lPath < rPath }
            if !lPath.isEmpty {
                let li = lhs.obsidianLineIndex ?? Int.min
                let ri = rhs.obsidianLineIndex ?? Int.min
                if li != ri { return li > ri }
            }
        } else if lhs.pathID > SortPathInterner.emptyID {
            let lFast = (lhs.flags & (DoneSortKey.flagHasLine | DoneSortKey.flagOverflowLine))
            let rFast = (rhs.flags & (DoneSortKey.flagHasLine | DoneSortKey.flagOverflowLine))
            if lFast == DoneSortKey.flagHasLine && rFast == DoneSortKey.flagHasLine {
                if lhs.lineIndexStorage != rhs.lineIndexStorage { return lhs.lineIndexStorage > rhs.lineIndexStorage }
            } else {
                let li = lhs.obsidianLineIndex ?? Int.min
                let ri = rhs.obsidianLineIndex ?? Int.min
                if li != ri { return li > ri }
            }
        }
        return lhs.stableID < rhs.stableID
    }
}
