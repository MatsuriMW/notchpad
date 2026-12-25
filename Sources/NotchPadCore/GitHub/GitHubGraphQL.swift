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
        guard !data.isEmpty else { return .failure(.emptyResponse) }
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return .failure(.invalidJSON("非 JSON 响应"))
        }

        let warnings: [String] = (root["errors"] as? [[String: Any]] ?? []).compactMap { err in
            err["message"] as? String
        }

        guard let payload = root["data"] as? [String: Any] else {
            if !warnings.isEmpty { return .failure(.apiErrors(warnings)) }
            return .failure(.invalidJSON("缺少 data 字段"))
        }

        let viewerLogin = (payload["viewer"] as? [String: Any])?["login"] as? String ?? ""
        let viewerLower = viewerLogin.lowercased()

        var items: [GitHubItem] = []
        for (i, repo) in repos.enumerated() {
            guard let repoObj = payload["r\(i)"] as? [String: Any] else { continue }
            let fullName = repoObj["nameWithOwner"] as? String ?? repo.fullName
            items.append(contentsOf: parseRepoItems(repoObj, repo: fullName, viewerLower: viewerLower))
        }

        return .success(GitHubFetchResult(
            items: sortItems(items),
            viewerLogin: viewerLogin,
            partialWarnings: warnings,
            trackedRepoCount: repos.count,
            scope: .repos
        ))
    }

    public static func decodeAccountPage(
        _ data: Data,
        extraRepos: [GitHubRepoRef] = [],
        includeForks: Bool = true,
        excludeRepos: Set<String> = []
    ) -> Result<GitHubAccountPage, GitHubGraphQLError> {
        guard !data.isEmpty else { return .failure(.emptyResponse) }
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return .failure(.invalidJSON("非 JSON 响应"))
        }

        let warnings: [String] = (root["errors"] as? [[String: Any]] ?? []).compactMap { err in
            err["message"] as? String
        }

        guard let payload = root["data"] as? [String: Any] else {
            if !warnings.isEmpty { return .failure(.apiErrors(warnings)) }
            return .failure(.invalidJSON("缺少 data 字段"))
        }

        let viewerObj = payload["viewer"] as? [String: Any]
        let viewerLogin = viewerObj?["login"] as? String ?? ""
        let viewerLower = viewerLogin.lowercased()
        let reposObj = viewerObj?["repositories"] as? [String: Any]
        let pageInfo = reposObj?["pageInfo"] as? [String: Any]
        let hasNextPage = pageInfo?["hasNextPage"] as? Bool ?? false
        let rawCursor = pageInfo?["endCursor"] as? String
        let endCursor = (rawCursor?.isEmpty == false) ? rawCursor : nil

        var trackedRepoNames: [String] = []
        var items: [GitHubItem] = []

        if let repoNodes = reposObj?["nodes"] as? [[String: Any]] {
            for repoObj in repoNodes {
                guard let fullName = repoObj["nameWithOwner"] as? String else { continue }
                let isFork = repoObj["isFork"] as? Bool ?? false
                if !includeForks && isFork { continue }
                if excludeRepos.contains(fullName.lowercased()) { continue }
                trackedRepoNames.append(fullName)
                items.append(contentsOf: parseRepoItems(repoObj, repo: fullName, viewerLower: viewerLower))
            }
        }

        for (i, repo) in extraRepos.enumerated() {
            guard let repoObj = payload["r\(i)"] as? [String: Any] else { continue }
            let fullName = repoObj["nameWithOwner"] as? String ?? repo.fullName
            if excludeRepos.contains(fullName.lowercased()) { continue }
            trackedRepoNames.append(fullName)
            items.append(contentsOf: parseRepoItems(repoObj, repo: fullName, viewerLower: viewerLower))
        }

        return .success(GitHubAccountPage(
            viewerLogin: viewerLogin,
            items: items,
            trackedRepoNames: trackedRepoNames,
            hasNextPage: hasNextPage,
            endCursor: endCursor,
            partialWarnings: warnings
        ))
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

    private static func parseRepoItems(_ repoObj: [String: Any], repo fullName: String, viewerLower: String) -> [GitHubItem] {
        var items: [GitHubItem] = []
        if let prs = (repoObj["pullRequests"] as? [String: Any])?["nodes"] as? [[String: Any]] {
            for node in prs {
                guard let item = parseNode(node, repo: fullName, kind: .pr, viewerLower: viewerLower, isClosedPRQuery: false) else { continue }
                items.append(item)
            }
        }
        if let closedPRs = (repoObj["closedPullRequests"] as? [String: Any])?["nodes"] as? [[String: Any]] {
            for node in closedPRs {
                guard let item = parseNode(node, repo: fullName, kind: .pr, viewerLower: viewerLower, isClosedPRQuery: true) else { continue }
                items.append(item)
            }
        }
        if let issues = (repoObj["issues"] as? [String: Any])?["nodes"] as? [[String: Any]] {
            for node in issues {
                guard let item = parseNode(node, repo: fullName, kind: .issue, viewerLower: viewerLower, isClosedPRQuery: false) else { continue }
                items.append(item)
            }
        }
        return items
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

    private static func parseNode(
        _ node: [String: Any],
        repo: String,
        kind: GitHubItemKind,
        viewerLower: String,
        isClosedPRQuery: Bool
    ) -> GitHubItem? {
        guard let number = node["number"] as? Int,
              let title = node["title"] as? String,
              let url = node["url"] as? String
        else { return nil }

        let authorObj = node["author"] as? [String: Any]
        let author = authorObj?["login"] as? String ?? "ghost"
        let typename = authorObj?["__typename"] as? String ?? ""
        let authorLower = author.lowercased()
        let isBot = typename == "Bot" || authorLower == "dependabot" || authorLower == "renovate" || authorLower.hasSuffix("[bot]")
        let isExternal = !viewerLower.isEmpty && authorLower != viewerLower

        let isDraft = node["isDraft"] as? Bool ?? false
        let commentCount = (node["comments"] as? [String: Any])?["totalCount"] as? Int ?? 0
        let createdAt = parseDate(node["createdAt"] as? String) ?? .distantPast
        let updatedAt = parseDate(node["updatedAt"] as? String) ?? createdAt
        let labels = ((node["labels"] as? [String: Any])?["nodes"] as? [[String: Any]] ?? [])
            .compactMap { $0["name"] as? String }

        var ciState: GitHubCIState = .neutral
        var reviewDecision: GitHubReviewDecision = .none
        var mergeable: GitHubMergeableState = .unknown
        var reviewRequestedForViewer = false
        var itemState: GitHubItemState = .open
        var handledAt: Date?
        var mergedBy: String?

        if kind == .pr {
            if isClosedPRQuery {
                let stateStr = (node["state"] as? String)?.uppercased() ?? "CLOSED"
                itemState = (stateStr == "MERGED") ? .merged : .closed
                let mergedDate = parseDate(node["mergedAt"] as? String)
                let closedDate = parseDate(node["closedAt"] as? String)
                handledAt = (itemState == .merged ? mergedDate : nil) ?? closedDate ?? updatedAt
                mergedBy = (node["mergedBy"] as? [String: Any])?["login"] as? String
            } else {
                if let commits = (node["commits"] as? [String: Any])?["nodes"] as? [[String: Any]],
                   let commitObj = commits.last?["commit"] as? [String: Any],
                   let rollup = commitObj["statusCheckRollup"] as? [String: Any],
                   let stateStr = (rollup["state"] as? String)?.uppercased() {
                    switch stateStr {
                    case "SUCCESS": ciState = .success
                    case "FAILURE", "ERROR": ciState = .failure
                    case "PENDING", "EXPECTED": ciState = .pending
                    default: ciState = .neutral
                    }
                }

                if let decisionStr = (node["reviewDecision"] as? String)?.uppercased() {
                    switch decisionStr {
                    case "APPROVED": reviewDecision = .approved
                    case "CHANGES_REQUESTED": reviewDecision = .changesRequested
                    case "REVIEW_REQUIRED": reviewDecision = .reviewRequired
                    default: reviewDecision = .none
                    }
                }

                if let mergeStr = (node["mergeable"] as? String)?.uppercased() {
                    switch mergeStr {
                    case "MERGEABLE": mergeable = .mergeable
                    case "CONFLICTING": mergeable = .conflicting
                    default: mergeable = .unknown
                    }
                }

                if !viewerLower.isEmpty,
                   let reqNodes = (node["reviewRequests"] as? [String: Any])?["nodes"] as? [[String: Any]] {
                    reviewRequestedForViewer = reqNodes.contains { req in
                        guard let reviewer = req["requestedReviewer"] as? [String: Any],
                              let login = reviewer["login"] as? String
                        else { return false }
                        return login.lowercased() == viewerLower
                    }
                }
            }
        }

        return GitHubItem(
            id: "\(repo)#\(kind.rawValue)-\(number)",
            repo: repo,
            kind: kind,
            number: number,
            title: title,
            url: url,
            author: author,
            isExternal: isExternal,
            isBot: isBot,
            isDraft: isDraft,
            ciState: ciState,
            commentCount: commentCount,
            createdAt: createdAt,
            updatedAt: updatedAt,
            labels: labels,
            reviewDecision: reviewDecision,
            mergeable: mergeable,
            reviewRequestedForViewer: reviewRequestedForViewer,
            state: itemState,
            handledAt: handledAt,
            mergedBy: mergedBy
        )
    }

    private static func escapeGQL(_ s: String) -> String {
        s.replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
    }

    private static func parseDate(_ string: String?) -> Date? {
        guard let string else { return nil }
        let withFrac = ISO8601DateFormatter()
        withFrac.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let d = withFrac.date(from: string) { return d }
        let plain = ISO8601DateFormatter()
        plain.formatOptions = [.withInternetDateTime]
        return plain.date(from: string)
    }
}
