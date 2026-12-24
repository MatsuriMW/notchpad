import Foundation

public enum GitHubTrackScope: String, Codable, Equatable, Sendable {
    case repos
    case account
}

public struct GitHubTrackConfig: Equatable, Codable, Sendable {
    public let scope: GitHubTrackScope
    public let repos: [String]
    public let excludeRepos: [String]
    public let includeForks: Bool

    public init(
        scope: GitHubTrackScope = .repos,
        repos: [String] = [],
        excludeRepos: [String] = [],
        includeForks: Bool = true
    ) {
        self.scope = scope
        self.repos = repos
        self.excludeRepos = excludeRepos
        self.includeForks = includeForks
    }

    public var validRepoRefs: [GitHubRepoRef] {
        var seen = Set<String>()
        var out: [GitHubRepoRef] = []
        for raw in repos {
            guard let ref = GitHubRepoRef(fullName: raw) else { continue }
            if seen.insert(ref.fullName.lowercased()).inserted {
                out.append(ref)
            }
        }
        return out
    }

    public var excludedRepoKeys: Set<String> {
        Set(excludeRepos.compactMap(GitHubRepoRef.init(fullName:)).map { $0.fullName.lowercased() })
    }

    public var activeExtraRepoRefs: [GitHubRepoRef] {
        let excluded = excludedRepoKeys
        return validRepoRefs.filter { !excluded.contains($0.fullName.lowercased()) }
    }

    public var isEmpty: Bool {
        scope == .repos && activeExtraRepoRefs.isEmpty
    }
}

public struct GitHubAccountPage: Equatable, Sendable {
    public let viewerLogin: String
    public let items: [GitHubItem]
    public let trackedRepoNames: [String]
    public let hasNextPage: Bool
    public let endCursor: String?
    public let partialWarnings: [String]

    public init(
        viewerLogin: String,
        items: [GitHubItem],
        trackedRepoNames: [String],
        hasNextPage: Bool,
        endCursor: String?,
        partialWarnings: [String]
    ) {
        self.viewerLogin = viewerLogin
        self.items = items
        self.trackedRepoNames = trackedRepoNames
        self.hasNextPage = hasNextPage
        self.endCursor = endCursor
        self.partialWarnings = partialWarnings
    }
}

public struct GitHubRepoRef: Equatable, Hashable, Sendable {
    public let owner: String
    public let name: String

    public var fullName: String { "\(owner)/\(name)" }
    public var htmlURL: String { "https://github.com/\(fullName)" }

    public init?(fullName: String) {
        let trimmed = fullName.trimmingCharacters(in: .whitespacesAndNewlines)
        let parts = trimmed.split(separator: "/", omittingEmptySubsequences: false)
        guard parts.count == 2 else { return nil }
        let owner = String(parts[0]).trimmingCharacters(in: .whitespaces)
        let name = String(parts[1]).trimmingCharacters(in: .whitespaces)
        guard !owner.isEmpty, !name.isEmpty,
              owner.allSatisfy(Self.isValidSlugChar),
              name.allSatisfy(Self.isValidSlugChar)
        else { return nil }
        self.owner = owner
        self.name = name
    }

    private static func isValidSlugChar(_ c: Character) -> Bool {
        c.isLetter || c.isNumber || c == "-" || c == "_" || c == "."
    }
}

public enum GitHubItemKind: String, Codable, Sendable {
    case pr
    case issue
}

public enum GitHubItemState: String, Codable, Equatable, Sendable {
    case open
    case merged
    case closed
}

public enum GitHubCIState: String, Codable, Sendable {
    case success
    case failure
    case pending
    case neutral
}

public enum GitHubReviewDecision: String, Codable, Sendable {
    case approved
    case changesRequested
    case reviewRequired
    case none
}

public enum GitHubMergeableState: String, Codable, Sendable {
    case mergeable
    case conflicting
    case unknown
}

public enum GitHubAttentionReason: String, Equatable, Sendable {
    case externalPR
    case ciFailed
    case conflict
    case changesRequested
    case reviewRequired
}

public struct GitHubRepoGroup: Identifiable, Equatable, Sendable {
    public let repo: String
    public let items: [GitHubItem]

    public var id: String { repo.lowercased() }
    public var repoURL: String { GitHubRepoRef(fullName: repo)?.htmlURL ?? "https://github.com/\(repo)" }
    public var prCount: Int { items.filter { $0.kind == .pr }.count }
    public var issueCount: Int { items.filter { $0.kind == .issue }.count }
    public var attentionCount: Int { items.filter(\.needsAttention).count }
    public var latestUpdate: Date { items.map(\.activityDate).max() ?? .distantPast }

    public init(repo: String, items: [GitHubItem]) {
        self.repo = repo
        self.items = items
    }

    public func displayName(viewerLogin: String) -> String {
        let parts = repo.split(separator: "/", maxSplits: 1)
        guard parts.count == 2 else { return repo }
        if !viewerLogin.isEmpty && parts[0].lowercased() == viewerLogin.lowercased() {
            return String(parts[1])
        }
        return repo
    }
}

public struct GitHubItem: Identifiable, Equatable, Codable, Sendable {
    public let id: String
    public let repo: String
    public let kind: GitHubItemKind
    public let number: Int
    public let title: String
    public let url: String
    public let author: String
    public let isExternal: Bool
    public let isBot: Bool
    public let isDraft: Bool
    public let ciState: GitHubCIState
    public let commentCount: Int
    public let createdAt: Date
    public let updatedAt: Date
    public let labels: [String]
    public let reviewDecision: GitHubReviewDecision
    public let mergeable: GitHubMergeableState
    public let reviewRequestedForViewer: Bool
    public let state: GitHubItemState
    public let handledAt: Date?
    public let mergedBy: String?

    public init(
        id: String,
        repo: String,
        kind: GitHubItemKind,
        number: Int,
        title: String,
        url: String,
        author: String,
        isExternal: Bool,
        isBot: Bool,
        isDraft: Bool,
        ciState: GitHubCIState,
        commentCount: Int,
        createdAt: Date,
        updatedAt: Date,
        labels: [String] = [],
        reviewDecision: GitHubReviewDecision = .none,
        mergeable: GitHubMergeableState = .unknown,
        reviewRequestedForViewer: Bool = false,
        state: GitHubItemState = .open,
        handledAt: Date? = nil,
        mergedBy: String? = nil
    ) {
        self.id = id
        self.repo = repo
        self.kind = kind
        self.number = number
        self.title = title
        self.url = url
        self.author = author
        self.isExternal = isExternal
        self.isBot = isBot
        self.isDraft = isDraft
        self.ciState = ciState
        self.commentCount = commentCount
        self.createdAt = createdAt
        self.updatedAt = updatedAt
        self.labels = labels
        self.reviewDecision = reviewDecision
        self.mergeable = mergeable
        self.reviewRequestedForViewer = reviewRequestedForViewer
        self.state = state
        self.handledAt = handledAt
        self.mergedBy = mergedBy
    }

    private enum CodingKeys: String, CodingKey {
        case id, repo, kind, number, title, url, author
        case isExternal, isBot, isDraft, ciState, commentCount
        case createdAt, updatedAt, labels
        case reviewDecision, mergeable, reviewRequestedForViewer
        case state, handledAt, mergedBy
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        repo = try c.decode(String.self, forKey: .repo)
        kind = try c.decode(GitHubItemKind.self, forKey: .kind)
        number = try c.decode(Int.self, forKey: .number)
        title = try c.decode(String.self, forKey: .title)
        url = try c.decode(String.self, forKey: .url)
        author = try c.decode(String.self, forKey: .author)
        isExternal = try c.decode(Bool.self, forKey: .isExternal)
        isBot = try c.decode(Bool.self, forKey: .isBot)
        isDraft = try c.decode(Bool.self, forKey: .isDraft)
        ciState = try c.decode(GitHubCIState.self, forKey: .ciState)
        commentCount = try c.decode(Int.self, forKey: .commentCount)
        createdAt = try c.decode(Date.self, forKey: .createdAt)
        updatedAt = try c.decode(Date.self, forKey: .updatedAt)
        labels = try c.decodeIfPresent([String].self, forKey: .labels) ?? []
        reviewDecision = try c.decodeIfPresent(GitHubReviewDecision.self, forKey: .reviewDecision) ?? .none
        mergeable = try c.decodeIfPresent(GitHubMergeableState.self, forKey: .mergeable) ?? .unknown
        reviewRequestedForViewer = try c.decodeIfPresent(Bool.self, forKey: .reviewRequestedForViewer) ?? false
        state = try c.decodeIfPresent(GitHubItemState.self, forKey: .state) ?? .open
        handledAt = try c.decodeIfPresent(Date.self, forKey: .handledAt)
        mergedBy = try c.decodeIfPresent(String.self, forKey: .mergedBy)
    }

    public var isOpen: Bool { state == .open }

    public var isHandledPR: Bool {
        kind == .pr && (state == .merged || state == .closed)
    }

    public var activityDate: Date {
        handledAt ?? updatedAt
    }

    public func isHandledToday(
        referenceDate: Date = Date(),
        dayBoundary: DayBoundary = .midnight,
        calendar: Calendar = .current
    ) -> Bool {
        guard isHandledPR, let handledAt else { return false }
        let today = dayBoundary.logicalDay(for: referenceDate, calendar: calendar)
        let window = dayBoundary.interval(forLogicalDay: today, calendar: calendar)
        return handledAt >= window.start && handledAt < window.end
    }

    public var shortRepo: String {
        repo.split(separator: "/").last.map(String.init) ?? repo
    }

    public func displayRepo(viewerLogin: String) -> String {
        let parts = repo.split(separator: "/", maxSplits: 1)
        guard parts.count == 2 else { return repo }
        if !viewerLogin.isEmpty && parts[0].lowercased() == viewerLogin.lowercased() {
            return String(parts[1])
        }
        return repo
    }

    public var isExternalHumanPR: Bool {
        isOpen && kind == .pr && isExternal && !isBot
    }

    public var hasFailingCI: Bool {
        isOpen && kind == .pr && ciState == .failure
    }

    public var hasMergeConflict: Bool {
        isOpen && kind == .pr && mergeable == .conflicting
    }

    public var isNeedsReview: Bool {
        isOpen && kind == .pr && !isDraft && !isBot && (
            reviewRequestedForViewer
            || reviewDecision == .reviewRequired
            || reviewDecision == .changesRequested
        )
    }

    public var needsAttention: Bool {
        isOpen && !isBot && (isExternalHumanPR || hasFailingCI || hasMergeConflict || isNeedsReview)
    }

    public var attentionReasons: [GitHubAttentionReason] {
        guard isOpen, !isBot else { return [] }
        var reasons: [GitHubAttentionReason] = []
        if isExternalHumanPR { reasons.append(.externalPR) }
        if hasFailingCI { reasons.append(.ciFailed) }
        if hasMergeConflict { reasons.append(.conflict) }
        if kind == .pr && !isDraft && reviewDecision == .changesRequested {
            reasons.append(.changesRequested)
        }
        if kind == .pr && !isDraft && (reviewRequestedForViewer || reviewDecision == .reviewRequired) {
            reasons.append(.reviewRequired)
        }
        return reasons
    }
}

public struct GitHubFetchResult: Equatable, Codable, Sendable {
    public let items: [GitHubItem]
    public let viewerLogin: String
    public let partialWarnings: [String]
    public let trackedRepoCount: Int?
    public let scope: GitHubTrackScope?

    public init(
        items: [GitHubItem],
        viewerLogin: String,
        partialWarnings: [String],
        trackedRepoCount: Int? = nil,
        scope: GitHubTrackScope? = nil
    ) {
        self.items = items
        self.viewerLogin = viewerLogin
        self.partialWarnings = partialWarnings
        self.trackedRepoCount = trackedRepoCount
        self.scope = scope
    }
}
