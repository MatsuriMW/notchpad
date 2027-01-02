import Foundation

public struct ObsidianKeywordConfig: Equatable, Sendable {
    public static let defaultActiveKeywords = ["DOING", "NOW", "IN-PROGRESS"]

    public var openKeywords: [String] {
        didSet { openSet = Set(openKeywords) }
    }
    public var doneKeywords: [String] {
        didSet { doneSet = Set(doneKeywords) }
    }
    public var activeKeywords: [String] {
        didSet { activeSet = Set(activeKeywords) }
    }

    public private(set) var openSet: Set<String>
    public private(set) var doneSet: Set<String>
    public private(set) var activeSet: Set<String>

    public init(
        openKeywords: [String],
        doneKeywords: [String],
        activeKeywords: [String] = ObsidianKeywordConfig.defaultActiveKeywords
    ) {
        let open = Self.normalize(openKeywords)
        let done = Self.normalize(doneKeywords)
        let active = Self.normalize(activeKeywords)
        self.openKeywords = open
        self.doneKeywords = done
        self.activeKeywords = active
        self.openSet = Set(open)
        self.doneSet = Set(done)
        self.activeSet = Set(active)
    }

    public static func == (lhs: ObsidianKeywordConfig, rhs: ObsidianKeywordConfig) -> Bool {
        lhs.openKeywords == rhs.openKeywords
            && lhs.doneKeywords == rhs.doneKeywords
            && lhs.activeKeywords == rhs.activeKeywords
    }

    public static let `default` = ObsidianKeywordConfig(
        openKeywords: [
            "TODO", "DOING", "NOW", "IN-PROGRESS", "LATER", "WAITING",
            "PAUSE", "PAUSED", "TOREVIEW", "NEEDOK", "HITLIMIT",
            "ERRORED", "QUEUED", "DELEGATED", "SUSPENDED", "MAYBE",
            "TODOFORAI", "TODO4AI", "TODO2AI", "TODOTOAI",
        ],
        doneKeywords: [
            "DONE", "CANCELED", "CANCELLED", "FAILED",
        ],
        activeKeywords: defaultActiveKeywords
    )

    /// Merge custom keywords from `.obsidian/plugins/logseq-style-tasks/data.json`.
    /// Generic YES/NO completed keywords are excluded to avoid false positives in notes.
    public static func mergingLogseqData(_ data: Data, base: ObsidianKeywordConfig = .default) -> ObsidianKeywordConfig {
        struct LogseqData: Decodable {
            var additionalInactiveKeywords: [String]?
            var additionalActiveKeywords: [String]?
            var additionalWaitingKeywords: [String]?
            var additionalCompletedKeywords: [String]?
        }
        guard let parsed = try? JSONDecoder().decode(LogseqData.self, from: data) else {
            return base
        }
        let excludedDone: Set<String> = ["YES", "NO"]
        let extraActive = parsed.additionalActiveKeywords ?? []
        var open = base.openKeywords
        open.append(contentsOf: parsed.additionalInactiveKeywords ?? [])
        open.append(contentsOf: extraActive)
        open.append(contentsOf: parsed.additionalWaitingKeywords ?? [])

        var active = base.activeKeywords
        active.append(contentsOf: extraActive)

        var done = base.doneKeywords
        for kw in parsed.additionalCompletedKeywords ?? [] {
            let up = kw.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
            if !up.isEmpty && !excludedDone.contains(up) {
                done.append(up)
            }
        }
        return ObsidianKeywordConfig(openKeywords: open, doneKeywords: done, activeKeywords: active)
    }

    private static func normalize(_ list: [String]) -> [String] {
        var seen = Set<String>()
        var out: [String] = []
        for raw in list {
            let up = raw.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
            guard !up.isEmpty, seen.insert(up).inserted else { continue }
            out.append(up)
        }
        return out
    }
}

public enum DiaryTaskOrigin: String, Equatable, Sendable {
    case obsidian
    case appleNotes
}

public struct ObsidianTask: Identifiable, Equatable, Sendable {
    public let id: String
    public let filePath: String
    public let fileName: String
    public let day: Date
    public let dayKey: String
    public let lineIndex: Int
    public var keyword: String
    public let isCheckbox: Bool
    public var isDone: Bool
    public var priority: TaskPriority?
    public var title: String
    public var rawTitle: String
    public let childLineCount: Int
    public let childLines: [String]
    public let timePrefix: String?
    public let effectiveTimePrefix: String?
    public let isAgentRecord: Bool
    public let timeRangeText: String?
    public let origin: DiaryTaskOrigin
    public var rawLine: String

    /// Stable key for local pinning across line shifts and priority changes.
    public static func makePinKey(filePath: String, title: String) -> String {
        "obs:\(filePath)|\(title)"
    }

    public var pinKey: String {
        Self.makePinKey(filePath: filePath, title: title)
    }

    public func isActive(using keywords: ObsidianKeywordConfig = .default) -> Bool {
        !isDone && !isCheckbox && (keywords.activeSet.contains(keyword) || TaskKeywordPalette.category(for: keyword) == .doing)
    }

    public func isPaused() -> Bool {
        !isDone && !isCheckbox && (keyword == "PAUSE" || keyword == "PAUSED" || TaskKeywordPalette.category(for: keyword) == .paused)
    }

    /// True when the task belongs in the Doing tab.
    /// Manual tasks include active/paused states; Agent Deck `🤖` records also include live intermediate states.
    public func isInDoingLane(using keywords: ObsidianKeywordConfig = .default) -> Bool {
        guard !isDone, !isCheckbox else { return false }
        if isAgentRecord {
            if isActive(using: keywords) || isPaused() { return true }
            switch TaskKeywordPalette.category(for: keyword) {
            case .doing, .paused, .toReview, .needOK, .delegated, .hitLimit, .failed:
                return true
            default:
                return false
            }
        }
        return isActive(using: keywords) || isPaused()
    }

    public func isInTodoLane(using keywords: ObsidianKeywordConfig = .default) -> Bool {
        !isDone && !isAgentRecord && !isInDoingLane(using: keywords)
    }

    public func canMoveToTodoLane(using keywords: ObsidianKeywordConfig = .default) -> Bool {
        !isAgentRecord && !isInTodoLane(using: keywords)
    }

    public var isInDoneLane: Bool {
        isDone && !isAgentRecord
    }

    /// Ordering tier inside Doing: `0` running, `1` attention/review, `2` paused.
    public func doingSortRank(using keywords: ObsidianKeywordConfig = .default) -> Int {
        let cat = TaskKeywordPalette.category(for: keyword)
        if isActive(using: keywords) || cat == .delegated { return 0 }
        if isPaused() { return 2 }
        return 1
    }

    public init(
        id: String,
        filePath: String,
        fileName: String,
        day: Date,
        dayKey: String,
        lineIndex: Int,
        keyword: String,
        isCheckbox: Bool,
        isDone: Bool,
        priority: TaskPriority? = nil,
        title: String,
        rawTitle: String? = nil,
        childLineCount: Int = 0,
        childLines: [String] = [],
        timePrefix: String?,
        effectiveTimePrefix: String? = nil,
        isAgentRecord: Bool = false,
        timeRangeText: String? = nil,
        origin: DiaryTaskOrigin = .obsidian,
        rawLine: String
    ) {
        self.id = id
        self.filePath = filePath
        self.fileName = fileName
        self.day = day
        self.dayKey = dayKey
        self.lineIndex = lineIndex
        self.keyword = keyword
        self.isCheckbox = isCheckbox
        self.isDone = isDone
        self.priority = priority
        self.title = title
        self.rawTitle = rawTitle ?? title
        self.childLineCount = childLines.isEmpty ? childLineCount : childLines.count
        self.childLines = childLines
        self.timePrefix = timePrefix
        self.effectiveTimePrefix = effectiveTimePrefix ?? timePrefix
        self.isAgentRecord = isAgentRecord
        self.timeRangeText = timeRangeText
        self.origin = origin
        self.rawLine = rawLine
    }
}

public enum ObsidianWriteError: Error, Equatable, Sendable {
    case lineChanged
    case hasChildren(Int)
    case fileUnreadable(String)
    case writeFailed(String)

    public var localizedMessage: String {
        switch self {
        case .lineChanged: return "原文已变更，未写入"
        case .hasChildren(let count): return "该条目下有 \(count) 行子内容，需确认后删除"
        case .fileUnreadable(let m): return "读不到文件：\(m)"
        case .writeFailed(let m): return "写入失败：\(m)"
        }
    }
}

public struct ObsidianMoveResult: Equatable, Sendable {
    public let movedLineCount: Int
    public let targetFilePath: String

    public init(movedLineCount: Int, targetFilePath: String) {
        self.movedLineCount = movedLineCount
        self.targetFilePath = targetFilePath
    }
}
