import Foundation

public struct SemanticVersion: Comparable, Equatable, Hashable, Sendable {
    public let major: Int
    public let minor: Int
    public let patch: Int
    public let prerelease: [String]

    public init(major: Int, minor: Int, patch: Int, prerelease: [String] = []) {
        self.major = major
        self.minor = minor
        self.patch = patch
        self.prerelease = prerelease
    }

    public init?(_ raw: String) {
        var s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if s.hasPrefix("v") || s.hasPrefix("V") {
            s.removeFirst()
        }
        guard !s.isEmpty else { return nil }

        // Strip build metadata (+...)
        if let plusIdx = s.firstIndex(of: "+") {
            s = String(s[..<plusIdx])
        }

        let preSplit = s.split(separator: "-", maxSplits: 1, omittingEmptySubsequences: false)
        let corePart = String(preSplit[0])
        let prePart = preSplit.count > 1 ? String(preSplit[1]) : nil

        let nums = corePart.split(separator: ".", omittingEmptySubsequences: false)
        guard nums.count >= 2, nums.count <= 3 else { return nil }
        guard Self.isASCIIDigits(nums[0]), let major = Int(nums[0]),
              Self.isASCIIDigits(nums[1]), let minor = Int(nums[1])
        else { return nil }
        let patch: Int
        if nums.count == 3 {
            guard Self.isASCIIDigits(nums[2]), let p = Int(nums[2]) else { return nil }
            patch = p
        } else {
            patch = 0
        }

        var preTokens: [String] = []
        if let prePart {
            guard !prePart.isEmpty else { return nil }
            let tokens = prePart.split(separator: ".", omittingEmptySubsequences: false).map(String.init)
            guard tokens.allSatisfy({ !$0.isEmpty }) else { return nil }
            preTokens = tokens
        }

        self.major = major
        self.minor = minor
        self.patch = patch
        self.prerelease = preTokens
    }

    public var displayString: String {
        let core = "\(major).\(minor).\(patch)"
        return prerelease.isEmpty ? core : "\(core)-\(prerelease.joined(separator: "."))"
    }

    public static func < (lhs: SemanticVersion, rhs: SemanticVersion) -> Bool {
        if lhs.major != rhs.major { return lhs.major < rhs.major }
        if lhs.minor != rhs.minor { return lhs.minor < rhs.minor }
        if lhs.patch != rhs.patch { return lhs.patch < rhs.patch }

        if lhs.prerelease.isEmpty && rhs.prerelease.isEmpty { return false }
        if lhs.prerelease.isEmpty { return false } // stable > prerelease
        if rhs.prerelease.isEmpty { return true }

        let count = max(lhs.prerelease.count, rhs.prerelease.count)
        for i in 0..<count {
            if i >= lhs.prerelease.count { return true }
            if i >= rhs.prerelease.count { return false }
            let l = lhs.prerelease[i]
            let r = rhs.prerelease[i]
            if l == r { continue }
            let lNum = Self.isASCIIDigits(l) ? Int(l) : nil
            let rNum = Self.isASCIIDigits(r) ? Int(r) : nil
            switch (lNum, rNum) {
            case (let ln?, let rn?):
                if ln != rn { return ln < rn }
                continue
            case (_?, nil): return true
            case (nil, _?): return false
            case (nil, nil): return l < r
            }
        }
        return false
    }

    private static func isASCIIDigits<S: StringProtocol>(_ token: S) -> Bool {
        !token.isEmpty && token.allSatisfy { $0.isASCII && $0.isNumber }
    }
}

public struct ReleaseInfo: Equatable, Sendable {
    public let tagName: String
    public let version: SemanticVersion
    public let title: String
    public let htmlURL: URL
    public let publishedAt: Date?

    public init(tagName: String, version: SemanticVersion, title: String, htmlURL: URL, publishedAt: Date? = nil) {
        self.tagName = tagName
        self.version = version
        self.title = title
        self.htmlURL = htmlURL
        self.publishedAt = publishedAt
    }
}

public enum ReleaseUpdateParser {
    public static let defaultRepo = "MatsuriMW/notchpad"

    public static func latestReleaseAPIURL(repo: String = defaultRepo) -> URL? {
        URL(string: "https://api.github.com/repos/\(repo)/releases/latest")
    }

    public static func releasesPageURL(repo: String = defaultRepo) -> URL {
        if isValidRepoSlug(repo),
           let url = URL(string: "https://github.com/\(repo)/releases") {
            return url
        }
        return URL(string: "https://github.com/\(defaultRepo)/releases")!
    }

    private static func isValidRepoSlug(_ repo: String) -> Bool {
        repo.range(of: #"^[A-Za-z0-9._-]+/[A-Za-z0-9._-]+$"#, options: .regularExpression) != nil
    }

    public static func isNewer(_ remote: SemanticVersion, than current: SemanticVersion) -> Bool {
        remote > current
    }

    /// Parses GitHub `/releases/latest` JSON payload. Ignores drafts and invalid tags/URLs.
    public static func parseLatestRelease(from data: Data) -> ReleaseInfo? {
        struct Payload: Decodable {
            var tag_name: String?
            var name: String?
            var html_url: String?
            var draft: Bool?
            var published_at: String?
        }

        guard let payload = try? JSONDecoder().decode(Payload.self, from: data) else { return nil }
        if payload.draft == true { return nil }
        guard let tag = payload.tag_name?.trimmingCharacters(in: .whitespacesAndNewlines),
              !tag.isEmpty,
              let version = SemanticVersion(tag),
              let urlRaw = payload.html_url?.trimmingCharacters(in: .whitespacesAndNewlines),
              let url = URL(string: urlRaw),
              let scheme = url.scheme?.lowercased(),
              scheme == "https",
              !(url.host?.isEmpty ?? true)
        else { return nil }

        let titleRaw = payload.name?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let title = titleRaw.isEmpty ? tag : titleRaw
        let publishedAt: Date? = payload.published_at.flatMap { raw in
            let isoFrac = ISO8601DateFormatter()
            isoFrac.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
            if let d = isoFrac.date(from: raw) { return d }
            let iso = ISO8601DateFormatter()
            iso.formatOptions = [.withInternetDateTime]
            return iso.date(from: raw)
        }
        return ReleaseInfo(tagName: tag, version: version, title: title, htmlURL: url, publishedAt: publishedAt)
    }
}
