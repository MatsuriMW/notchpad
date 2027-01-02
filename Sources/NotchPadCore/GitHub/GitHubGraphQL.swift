import Foundation

public enum GitHubGraphQLError: Error, Equatable, Sendable {
    case emptyResponse
    case invalidJSON(String)
    case apiErrors([String])
}

public enum GitHubGraphQL {
    private static let repoSelectionBody = """
                pullRequests(states: [OPEN], first: 15, orderBy: {field: UPDATED_AT, direction: DESC}) {
                  nodes {
                    number
                    title
                    url
                    isDraft
                    reviewDecision
                    mergeable
                    createdAt
                    updatedAt
                    author { login __typename }
                    comments { totalCount }
                    labels(first: 5) { nodes { name } }
                    reviewRequests(first: 5) {
                      nodes {
                        requestedReviewer {
                          ... on User { login }
                        }
                      }
                    }
                    commits(last: 1) {
                      nodes {
                        commit {
                          statusCheckRollup { state }
                        }
                      }
                    }
                  }
                }
                issues(states: [OPEN], first: 15, orderBy: {field: UPDATED_AT, direction: DESC}) {
                  nodes {
                    number
                    title
                    url
                    createdAt
                    updatedAt
                    author { login __typename }
                    comments { totalCount }
                    labels(first: 5) { nodes { name } }
                  }
                }
                closedPullRequests: pullRequests(states: [MERGED, CLOSED], first: 15, orderBy: {field: UPDATED_AT, direction: DESC}) {
                  nodes {
                    number
                    title
                    url
                    state
                    isDraft
                    createdAt
                    updatedAt
                    mergedAt
                    closedAt
                    author { login __typename }
                    mergedBy { login }
                    comments { totalCount }
                    labels(first: 5) { nodes { name } }
                  }
                }
    """

    public static func buildQuery(repos: [GitHubRepoRef]) -> String {
        var fields: [String] = ["viewer { login }"]
        for (i, repo) in repos.enumerated() {
            let owner = escapeGQL(repo.owner)
            let name = escapeGQL(repo.name)
            fields.append("""
              r\(i): repository(owner: "\(owner)", name: "\(name)") {
                nameWithOwner
            \(repoSelectionBody)
              }
            """)
        }
        return "query {\n" + fields.joined(separator: "\n") + "\n}"
    }

    public static func buildAccountPageQuery(
        extraRepos: [GitHubRepoRef] = [],
        includeForks: Bool = true,
        after cursor: String? = nil,
        pageSize: Int = 50
    ) -> String {
        let clampedSize = min(max(pageSize, 1), 100)
        var repoArgs: [String] = ["first: \(clampedSize)"]
        if let cursor, !cursor.isEmpty {
            repoArgs.append("after: \"\(escapeGQL(cursor))\"")
        }
        repoArgs.append("affiliations: [OWNER]")
        repoArgs.append("isArchived: false")
        if !includeForks {
            repoArgs.append("isFork: false")
        }
        repoArgs.append("orderBy: {field: UPDATED_AT, direction: DESC}")

        var fields: [String] = ["""
          viewer {
            login
            repositories(\(repoArgs.joined(separator: ", "))) {
              totalCount
              pageInfo { hasNextPage endCursor }
              nodes {
                nameWithOwner
                isFork
        \(repoSelectionBody)
              }
            }
          }
        """]
        for (i, repo) in extraRepos.enumerated() {
            let owner = escapeGQL(repo.owner)
            let name = escapeGQL(repo.name)
            fields.append("""
              r\(i): repository(owner: "\(owner)", name: "\(name)") {
                nameWithOwner
            \(repoSelectionBody)
              }
            """)
        }
        return "query {\n" + fields.joined(separator: "\n") + "\n}"
    }

    /// Filter cached or fetched items against the currently configured `owner/repo` list (case-insensitive).
    public static func filterByRepos(_ items: [GitHubItem], repos: [String]) -> [GitHubItem] {
        let allowed = Set(repos.compactMap(GitHubRepoRef.init(fullName:)).map { $0.fullName.lowercased() })
        guard !allowed.isEmpty else { return [] }
        return items.filter { allowed.contains($0.repo.lowercased()) }
    }

    /// Filter cached or fetched items against the active tracking configuration.
    public static func filterItems(_ items: [GitHubItem], config: GitHubTrackConfig) -> [GitHubItem] {
        switch config.scope {
        case .repos:
            let allowed = Set(config.activeExtraRepoRefs.map { $0.fullName.lowercased() })
            guard !allowed.isEmpty else { return [] }
            return items.filter { allowed.contains($0.repo.lowercased()) }
        case .account:
            let excluded = config.excludedRepoKeys
            guard !excluded.isEmpty else { return items }
            return items.filter { !excluded.contains($0.repo.lowercased()) }
        }
    }

    public static func openItems(_ items: [GitHubItem]) -> [GitHubItem] {
        items.filter(\.isOpen)
    }

    public static func handledPRsToday(
        _ items: [GitHubItem],
        referenceDate: Date = Date(),
        dayBoundary: DayBoundary = .midnight,
        calendar: Calendar = .current
    ) -> [GitHubItem] {
        return items
            .filter { $0.isHandledToday(referenceDate: referenceDate, dayBoundary: dayBoundary, calendar: calendar) }
            .sorted { lhs, rhs in
                if lhs.activityDate != rhs.activityDate { return lhs.activityDate > rhs.activityDate }
                let lRepo = lhs.repo.lowercased()
                let rRepo = rhs.repo.lowercased()
                if lRepo != rRepo { return lRepo < rRepo }
                if lhs.number != rhs.number { return lhs.number > rhs.number }
                return lhs.id < rhs.id
            }
    }

    public static func pruneStaleClosedPRs(
        _ items: [GitHubItem],
        referenceDate: Date = Date(),
        maxAge: TimeInterval = 48 * 3600
    ) -> [GitHubItem] {
        let cutoff = referenceDate.addingTimeInterval(-maxAge)
        return items.filter { item in
            item.isOpen || item.activityDate >= cutoff
        }
    }

    /// Group non-empty repositories with attention groups first, then latest update desc, then configured order.
    public static func groupByRepo(_ items: [GitHubItem], configuredRepos: [String]) -> [GitHubRepoGroup] {
        let orderIndex = Dictionary(
            configuredRepos.enumerated().map { ($0.element.lowercased(), $0.offset) },
            uniquingKeysWith: { first, _ in first }
        )
        let buckets = Dictionary(grouping: items, by: { $0.repo.lowercased() })
        let groups = buckets.compactMap { _, bucket -> GitHubRepoGroup? in
            guard let first = bucket.first else { return nil }
            return GitHubRepoGroup(repo: first.repo, items: bucket)
        }
        return groups.sorted { lhs, rhs in
            let lAtt = lhs.attentionCount > 0
            let rAtt = rhs.attentionCount > 0
            if lAtt != rAtt { return lAtt }
            if lhs.latestUpdate != rhs.latestUpdate { return lhs.latestUpdate > rhs.latestUpdate }
            let lIdx = orderIndex[lhs.id] ?? Int.max
            let rIdx = orderIndex[rhs.id] ?? Int.max
            if lIdx != rIdx { return lIdx < rIdx }
            return lhs.id < rhs.id
        }
    }

    public static func decodeResponse(_ data: Data, repos: [GitHubRepoRef]) -> Result<GitHubFetchResult, GitHubGraphQLError> {
        decodeResponseFast(data, repos: repos)
    }

    public static func decodeAccountPage(
        _ data: Data,
        extraRepos: [GitHubRepoRef] = [],
        includeForks: Bool = true,
        excludeRepos: Set<String> = []
    ) -> Result<GitHubAccountPage, GitHubGraphQLError> {
        decodeAccountPageFast(data, extraRepos: extraRepos, includeForks: includeForks, excludeRepos: excludeRepos)
    }

    public static func mergeAccountPages(_ pages: [GitHubAccountPage], truncated: Bool = false) -> GitHubFetchResult {
        var viewerLogin = ""
        var seenItemIDs = Set<String>()
        var items: [GitHubItem] = []
        var seenRepos = Set<String>()
        var uniqueRepos: [String] = []
        var warnings: [String] = []

        for page in pages {
            if viewerLogin.isEmpty && !page.viewerLogin.isEmpty {
                viewerLogin = page.viewerLogin
            }
            for repo in page.trackedRepoNames {
                if seenRepos.insert(repo.lowercased()).inserted {
                    uniqueRepos.append(repo)
                }
            }
            for item in page.items {
                if seenItemIDs.insert(item.id.lowercased()).inserted {
                    items.append(item)
                }
            }
            warnings.append(contentsOf: page.partialWarnings)
        }

        if truncated {
            warnings.append("Truncated at maximum page limit")
        }

        return GitHubFetchResult(
            items: sortItems(items),
            viewerLogin: viewerLogin,
            partialWarnings: warnings,
            trackedRepoCount: uniqueRepos.count,
            scope: .account
        )
    }

    private static func sortItems(_ items: [GitHubItem]) -> [GitHubItem] {
        // Open items first (external human PRs, then attention), then handled PRs by activityDate descending
        items.sorted { lhs, rhs in
            if lhs.isOpen != rhs.isOpen { return lhs.isOpen }
            if lhs.isExternalHumanPR != rhs.isExternalHumanPR { return lhs.isExternalHumanPR }
            if lhs.needsAttention != rhs.needsAttention { return lhs.needsAttention }
            if lhs.activityDate != rhs.activityDate { return lhs.activityDate > rhs.activityDate }
            let lRepo = lhs.repo.lowercased()
            let rRepo = rhs.repo.lowercased()
            if lRepo != rRepo { return lRepo < rRepo }
            if lhs.number != rhs.number { return lhs.number > rhs.number }
            return lhs.id < rhs.id
        }
    }

    private static func escapeGQL(_ s: String) -> String {
        s.replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
    }
}
