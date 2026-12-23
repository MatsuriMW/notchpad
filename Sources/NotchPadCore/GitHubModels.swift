import Foundation

public struct GitHubRepoRef: Equatable, Hashable, Sendable {
    public let owner: String
    public let name: String

    public var fullName: String { "\(owner)/\(name)" }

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

public enum GitHubCIState: String, Codable, Sendable {
    case success
    case failure
    case pending
    case neutral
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
        labels: [String] = []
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
    }

    public var shortRepo: String {
        repo.split(separator: "/").last.map(String.init) ?? repo
    }
}

public struct GitHubFetchResult: Equatable, Codable, Sendable {
    public let items: [GitHubItem]
    public let viewerLogin: String
    public let partialWarnings: [String]

    public init(items: [GitHubItem], viewerLogin: String, partialWarnings: [String]) {
        self.items = items
        self.viewerLogin = viewerLogin
        self.partialWarnings = partialWarnings
    }
}

public enum GitHubGraphQLError: Error, Equatable, Sendable {
    case emptyResponse
    case invalidJSON(String)
    case apiErrors([String])
}

public enum GitHubGraphQL {
    public static func buildQuery(repos: [GitHubRepoRef]) -> String {
        var fields: [String] = ["viewer { login }"]
        for (i, repo) in repos.enumerated() {
            let owner = escapeGQL(repo.owner)
            let name = escapeGQL(repo.name)
            fields.append("""
              r\(i): repository(owner: "\(owner)", name: "\(name)") {
                nameWithOwner
                pullRequests(states: [OPEN], first: 15, orderBy: {field: UPDATED_AT, direction: DESC}) {
                  nodes {
                    number
                    title
                    url
                    isDraft
                    createdAt
                    updatedAt
                    author { login __typename }
                    comments { totalCount }
                    labels(first: 5) { nodes { name } }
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

            if let prs = (repoObj["pullRequests"] as? [String: Any])?["nodes"] as? [[String: Any]] {
                for node in prs {
                    guard let item = parseNode(node, repo: fullName, kind: .pr, viewerLower: viewerLower) else { continue }
                    items.append(item)
                }
            }
            if let issues = (repoObj["issues"] as? [String: Any])?["nodes"] as? [[String: Any]] {
                for node in issues {
                    guard let item = parseNode(node, repo: fullName, kind: .issue, viewerLower: viewerLower) else { continue }
                    items.append(item)
                }
            }
        }

        // External human PRs pinned first, then everything else by updatedAt descending
        items.sort { lhs, rhs in
            let lPri = lhs.kind == .pr && lhs.isExternal && !lhs.isBot
            let rPri = rhs.kind == .pr && rhs.isExternal && !rhs.isBot
            if lPri != rPri { return lPri }
            return lhs.updatedAt > rhs.updatedAt
        }

        return .success(GitHubFetchResult(items: items, viewerLogin: viewerLogin, partialWarnings: warnings))
    }

    private static func parseNode(
        _ node: [String: Any],
        repo: String,
        kind: GitHubItemKind,
        viewerLower: String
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
        if kind == .pr,
           let commits = (node["commits"] as? [String: Any])?["nodes"] as? [[String: Any]],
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
            labels: labels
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
