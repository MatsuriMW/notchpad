import Foundation

/// Canonical semantic task states matching the user's `logseq-style-tasks` plugin palette.
public enum TaskKeywordCategory: String, CaseIterable, Equatable, Sendable {
    case todo
    case todoForAI
    case doing
    case done
    case paused
    case waiting
    case suspended
    case canceled
    case failed
    case toReview
    case needOK
    case hitLimit
    case queued
    case delegated
}

/// Pure-Foundation source of truth for `logseq-style-tasks` keyword color tokens.
public enum TaskKeywordPalette {
    public static let todoHex = "#5C86B4"
    public static let todoForAIHex = "#6B7EC4"
    public static let doingHex = "#C8635F"
    public static let doneHex = "#629C7F"
    public static let pausedHex = "#B39A3E"
    public static let waitingHex = "#8F7FB6"
    public static let suspendedHex = "#A17F66"
    public static let canceledHex = "#A4A8AC"
    public static let failedHex = "#93606B"
    public static let toReviewHex = "#6FA9B8"
    public static let needOKHex = "#BF7A45"
    public static let hitLimitHex = "#8A5A8C"
    public static let queuedHex = "#6F86A8"
    public static let delegatedHex = "#5B9690"

    private static let categoryByKeyword: [String: TaskKeywordCategory] = [
        "TODO": .todo,
        "LATER": .todo,
        "TODO4AI": .todoForAI,
        "TODOFORAI": .todoForAI,
        "TODO2AI": .todoForAI,
        "TODOTOAI": .todoForAI,
        "DOING": .doing,
        "NOW": .doing,
        "IN-PROGRESS": .doing,
        "DONE": .done,
        "YES": .done,
        "PAUSE": .paused,
        "PAUSED": .paused,
        "WAITING": .waiting,
        "WAIT": .waiting,
        "MAYBE": .waiting,
        "SUSPENDED": .suspended,
        "CANCELLED": .canceled,
        "CANCELED": .canceled,
        "NO": .canceled,
        "FAILED": .failed,
        "ERRORED": .failed,
        "TOREVIEW": .toReview,
        "NEEDOK": .needOK,
        "HITLIMIT": .hitLimit,
        "QUEUED": .queued,
        "DELEGATED": .delegated,
    ]

    public static func category(for rawKeyword: String) -> TaskKeywordCategory? {
        let normalized = rawKeyword.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        guard !normalized.isEmpty else { return nil }
        return categoryByKeyword[normalized]
    }

    public static func hex(for category: TaskKeywordCategory) -> String {
        switch category {
        case .todo: return todoHex
        case .todoForAI: return todoForAIHex
        case .doing: return doingHex
        case .done: return doneHex
        case .paused: return pausedHex
        case .waiting: return waitingHex
        case .suspended: return suspendedHex
        case .canceled: return canceledHex
        case .failed: return failedHex
        case .toReview: return toReviewHex
        case .needOK: return needOKHex
        case .hitLimit: return hitLimitHex
        case .queued: return queuedHex
        case .delegated: return delegatedHex
        }
    }

    public static func hex(forKeyword keyword: String) -> String? {
        category(for: keyword).map(hex(for:))
    }

    public static func rgb(for category: TaskKeywordCategory) -> RGBColor {
        ThemeColorTone.parseHex(hex(for: category)) ?? RGBColor(r: 0.56, g: 0.57, b: 0.60)
    }

    public static func rgb(forKeyword keyword: String) -> RGBColor? {
        category(for: keyword).map(rgb(for:))
    }
}
