import Foundation

extension GitHubGraphQL {
    static func decodeResponseFast(_ data: Data, repos: [GitHubRepoRef]) -> Result<GitHubFetchResult, GitHubGraphQLError> {
        guard !data.isEmpty else { return .failure(.emptyResponse) }
        return data.withUnsafeBytes { rawBuf in
            var r = UTF8JSONReader(buf: rawBuf.bindMemory(to: UInt8.self))
            guard let parsed = parseGraphQLRoot(&r, isAccount: false, extraRepos: repos, includeForks: true, excludeRepos: []) else {
                return .failure(.invalidJSON("非 JSON 响应"))
            }
            guard parsed.hasData else {
                return !parsed.warnings.isEmpty ? .failure(.apiErrors(parsed.warnings)) : .failure(.invalidJSON("缺少 data 字段"))
            }
            return .success(GitHubFetchResult(
                items: sortItems(parsed.items),
                viewerLogin: parsed.viewerLogin,
                partialWarnings: parsed.warnings,
                trackedRepoCount: repos.count,
                scope: .repos
            ))
        }
    }

    static func decodeAccountPageFast(
        _ data: Data,
        extraRepos: [GitHubRepoRef],
        includeForks: Bool,
        excludeRepos: Set<String>
    ) -> Result<GitHubAccountPage, GitHubGraphQLError> {
        guard !data.isEmpty else { return .failure(.emptyResponse) }
        return data.withUnsafeBytes { rawBuf in
            var r = UTF8JSONReader(buf: rawBuf.bindMemory(to: UInt8.self))
            guard let parsed = parseGraphQLRoot(&r, isAccount: true, extraRepos: extraRepos, includeForks: includeForks, excludeRepos: excludeRepos) else {
                return .failure(.invalidJSON("非 JSON 响应"))
            }
            guard parsed.hasData else {
                return !parsed.warnings.isEmpty ? .failure(.apiErrors(parsed.warnings)) : .failure(.invalidJSON("缺少 data 字段"))
            }
            return .success(GitHubAccountPage(
                viewerLogin: parsed.viewerLogin,
                items: parsed.items,
                trackedRepoNames: parsed.trackedRepoNames,
                hasNextPage: parsed.hasNextPage,
                endCursor: parsed.endCursor,
                partialWarnings: parsed.warnings
            ))
        }
    }

    private struct ParsedRoot {
        var hasData = false, hasNextPage = false
        var warnings: [String] = [], trackedRepoNames: [String] = [], items: [GitHubItem] = []
        var viewerLogin = "", endCursor: String?
    }

    private typealias RawRepoEntry = (isAccountRepo: Bool, aliasIndex: Int, repoName: String?, isFork: Bool, pendingItems: [ParsedItemDraft])

    @inline(__always)
    private static func forEachField(_ r: inout UTF8JSONReader, _ body: (inout UTF8JSONReader, UTF8JSONReader.JSONStringToken) -> Bool) -> Bool {
        guard r.consumeObjectStart() else { return false }
        if r.consumeObjectEndIfPresent() { return true }
        while true {
            guard let k = r.readStringToken(), r.consumeColon(), body(&r, k) else { return false }
            if r.consumeComma() { continue }
            return r.consumeObjectEnd()
        }
    }

    @inline(__always)
    private static func forEachElement(_ r: inout UTF8JSONReader, _ body: (inout UTF8JSONReader) -> Bool) -> Bool {
        guard r.consumeArrayStart() else { return false }
        if r.consumeArrayEndIfPresent() { return true }
        while true {
            guard body(&r) else { return false }
            if r.consumeComma() { continue }
            return r.consumeArrayEnd()
        }
    }

    @inline(__always)
    private static func forEachConnectionNode(_ r: inout UTF8JSONReader, _ nodeBody: (inout UTF8JSONReader) -> Bool) -> Bool {
        if r.consumeNull() { return true }
        return forEachField(&r) { r, k in
            if r.eq(k, "nodes") {
                return r.consumeNull() || forEachElement(&r, nodeBody)
            }
            return r.skipValue()
        }
    }

    private static func parseGraphQLRoot(
        _ r: inout UTF8JSONReader,
        isAccount: Bool,
        extraRepos: [GitHubRepoRef],
        includeForks: Bool,
        excludeRepos: Set<String>
    ) -> ParsedRoot? {
        var out = ParsedRoot()
        var viewerLower = ""
        var rawRepos: [RawRepoEntry] = []

        let ok = forEachField(&r) { r, key in
            if r.eq(key, "errors") {
                return r.consumeNull() || forEachElement(&r) { r in
                    if r.consumeNull() { return true }
                    return forEachField(&r) { r, ek in
                        if r.eq(ek, "message") {
                            if let msg = r.readNullableString() { out.warnings.append(msg) }
                            return true
                        }
                        return r.skipValue()
                    }
                }
            }
            if r.eq(key, "data") {
                if r.consumeNull() { out.hasData = false; return true }
                out.hasData = true
                return forEachField(&r) { r, dk in
                    if r.eq(dk, "viewer") {
                        return r.consumeNull() || forEachField(&r) { r, vk in
                            if r.eq(vk, "login") {
                                if let login = r.readNullableString() {
                                    out.viewerLogin = login
                                    viewerLower = lowercaseASCII(login)
                                }
                                return true
                            }
                            if isAccount && r.eq(vk, "repositories") {
                                return r.consumeNull() || parseRepositories(&r, out: &out, rawRepos: &rawRepos)
                            }
                            return r.skipValue()
                        }
                    }
                    if let aliasIdx = r.parseRepoAliasIndex(dk) {
                        return r.consumeNull() || parseRepo(&r, isAccountRepo: false, aliasIndex: aliasIdx, out: &rawRepos)
                    }
                    return r.skipValue()
                }
            }
            return r.skipValue()
        }
        guard ok else { return nil }
        r.skipWS()
        guard r.pos == r.buf.count else { return nil }

        var aliasMap: [Int: (name: String?, items: [ParsedItemDraft])] = [:]
        out.items.reserveCapacity(rawRepos.count * 12)
        for repo in rawRepos {
            if repo.isAccountRepo {
                guard let fullName = repo.repoName else { continue }
                if !includeForks && repo.isFork { continue }
                if !excludeRepos.isEmpty && excludeRepos.contains(fullName.lowercased()) { continue }
                out.trackedRepoNames.append(fullName)
                for draft in repo.pendingItems {
                    out.items.append(draft.materialize(repo: fullName, viewerLower: viewerLower))
                }
            } else {
                aliasMap[repo.aliasIndex] = (repo.repoName, repo.pendingItems)
            }
        }
        for (i, ref) in extraRepos.enumerated() {
            guard let entry = aliasMap[i] else { continue }
            let fullName = entry.name ?? ref.fullName
            if isAccount && !excludeRepos.isEmpty && excludeRepos.contains(fullName.lowercased()) { continue }
            if isAccount { out.trackedRepoNames.append(fullName) }
            for draft in entry.items {
                out.items.append(draft.materialize(repo: fullName, viewerLower: viewerLower))
            }
        }
        return out
    }

    private static func parseRepositories(_ r: inout UTF8JSONReader, out: inout ParsedRoot, rawRepos: inout [RawRepoEntry]) -> Bool {
        forEachField(&r) { r, k in
            if r.eq(k, "pageInfo") {
                return r.consumeNull() || forEachField(&r) { r, pk in
                    if r.eq(pk, "hasNextPage") { out.hasNextPage = r.readNullableBool() ?? false; return true }
                    if r.eq(pk, "endCursor") {
                        let c = r.readNullableString()
                        out.endCursor = (c?.isEmpty == false) ? c : nil
                        return true
                    }
                    return r.skipValue()
                }
            }
            if r.eq(k, "nodes") {
                return r.consumeNull() || forEachElement(&r) { r in
                    r.consumeNull() || parseRepo(&r, isAccountRepo: true, aliasIndex: -1, out: &rawRepos)
                }
            }
            return r.skipValue()
        }
    }

    private static func parseRepo(_ r: inout UTF8JSONReader, isAccountRepo: Bool, aliasIndex: Int, out: inout [RawRepoEntry]) -> Bool {
        var nameWithOwner: String?
        var isFork = false
        var drafts: [ParsedItemDraft] = []
        let ok = forEachField(&r) { r, k in
            if r.eq(k, "nameWithOwner") { nameWithOwner = r.readNullableString(); return true }
            if r.eq(k, "isFork") { isFork = r.readNullableBool() ?? false; return true }
            if r.eq(k, "pullRequests") {
                return forEachConnectionNode(&r) { r in r.consumeNull() || parseItemNode(&r, kind: .pr, isClosedPR: false, into: &drafts) }
            }
            if r.eq(k, "closedPullRequests") {
                return forEachConnectionNode(&r) { r in r.consumeNull() || parseItemNode(&r, kind: .pr, isClosedPR: true, into: &drafts) }
            }
            if r.eq(k, "issues") {
                return forEachConnectionNode(&r) { r in r.consumeNull() || parseItemNode(&r, kind: .issue, isClosedPR: false, into: &drafts) }
            }
            return r.skipValue()
        }
        guard ok else { return false }
        out.append((isAccountRepo, aliasIndex, nameWithOwner, isFork, drafts))
        return true
    }

    private static func parseItemNode(_ r: inout UTF8JSONReader, kind: GitHubItemKind, isClosedPR: Bool, into drafts: inout [ParsedItemDraft]) -> Bool {
        var d = ParsedItemDraft(kind: kind, isClosedPR: isClosedPR)
        let ok = forEachField(&r) { r, k in
            if r.eq(k, "number") { d.number = r.readNullableInt(); return true }
            if r.eq(k, "title") { d.title = r.readNullableString(); return true }
            if r.eq(k, "url") { d.url = r.readNullableString(); return true }
            if r.eq(k, "isDraft") { d.isDraft = r.readNullableBool() ?? false; return true }
            if r.eq(k, "createdAt") { d.createdAt = r.readNullableDate(); return true }
            if r.eq(k, "updatedAt") { d.updatedAt = r.readNullableDate(); return true }
            if r.eq(k, "mergedAt") { d.mergedAt = r.readNullableDate(); return true }
            if r.eq(k, "closedAt") { d.closedAt = r.readNullableDate(); return true }
            if r.eq(k, "state") {
                if let s = r.readNullableStringToken() { d.isMergedState = r.eqIgnoreCase(s, "MERGED") }
                return true
            }
            if r.eq(k, "reviewDecision") {
                if let s = r.readNullableStringToken() {
                    if r.eqIgnoreCase(s, "APPROVED") { d.reviewDecision = .approved }
                    else if r.eqIgnoreCase(s, "CHANGES_REQUESTED") { d.reviewDecision = .changesRequested }
                    else if r.eqIgnoreCase(s, "REVIEW_REQUIRED") { d.reviewDecision = .reviewRequired }
                }
                return true
            }
            if r.eq(k, "mergeable") {
                if let s = r.readNullableStringToken() {
                    if r.eqIgnoreCase(s, "MERGEABLE") { d.mergeable = .mergeable }
                    else if r.eqIgnoreCase(s, "CONFLICTING") { d.mergeable = .conflicting }
                }
                return true
            }
            if r.eq(k, "author") {
                return r.consumeNull() || forEachField(&r) { r, ak in
                    if r.eq(ak, "login") { d.author = r.readNullableString() ?? "ghost"; return true }
                    if r.eq(ak, "__typename") { if let t = r.readNullableStringToken() { d.authorIsBotType = r.eq(t, "Bot") }; return true }
                    return r.skipValue()
                }
            }
            if r.eq(k, "mergedBy") {
                return r.consumeNull() || forEachField(&r) { r, mk in
                    if r.eq(mk, "login") { d.mergedBy = r.readNullableString(); return true }; return r.skipValue()
                }
            }
            if r.eq(k, "comments") {
                return r.consumeNull() || forEachField(&r) { r, ck in
                    if r.eq(ck, "totalCount") { d.commentCount = r.readNullableInt() ?? 0; return true }; return r.skipValue()
                }
            }
            if r.eq(k, "labels") {
                return forEachConnectionNode(&r) { r in
                    r.consumeNull() || forEachField(&r) { r, lk in
                        if r.eq(lk, "name") {
                            if let n = r.readNullableString() { d.labels.append(n) }
                            return true
                        }
                        return r.skipValue()
                    }
                }
            }
            if r.eq(k, "reviewRequests") {
                return forEachConnectionNode(&r) { r in
                    r.consumeNull() || forEachField(&r) { r, rk in
                        if r.eq(rk, "requestedReviewer") {
                            return r.consumeNull() || forEachField(&r) { r, uk in
                                if r.eq(uk, "login") {
                                    if let login = r.readNullableString() { d.requestedLogins.append(login) }
                                    return true
                                }
                                return r.skipValue()
                            }
                        }
                        return r.skipValue()
                    }
                }
            }
            if r.eq(k, "commits") {
                return forEachConnectionNode(&r) { r in
                    var commitState: GitHubCIState = .neutral
                    let nodeOK = r.consumeNull() || forEachField(&r) { r, ck in
                        if r.eq(ck, "commit") {
                            return r.consumeNull() || forEachField(&r) { r, sk in
                                if r.eq(sk, "statusCheckRollup") {
                                    return r.consumeNull() || forEachField(&r) { r, rsk in
                                        if r.eq(rsk, "state") {
                                            if let raw = r.readNullableStringToken() {
                                                if r.eqIgnoreCase(raw, "SUCCESS") { commitState = .success }
                                                else if r.eqIgnoreCase(raw, "FAILURE") || r.eqIgnoreCase(raw, "ERROR") { commitState = .failure }
                                                else if r.eqIgnoreCase(raw, "PENDING") || r.eqIgnoreCase(raw, "EXPECTED") { commitState = .pending }
                                            }
                                            return true
                                        }
                                        return r.skipValue()
                                    }
                                }
                                return r.skipValue()
                            }
                        }
                        return r.skipValue()
                    }
                    d.ciState = commitState
                    return nodeOK
                }
            }
            return r.skipValue()
        }
        guard ok else { return false }
        if d.number != nil && d.title != nil && d.url != nil {
            drafts.append(d)
        }
        return true
    }

    private static func lowercaseASCII(_ s: String) -> String {
        for b in s.utf8 where (b >= 0x41 && b <= 0x5A) || b >= 0x80 { return s.lowercased() }
        return s
    }

    private struct ParsedItemDraft {
        let kind: GitHubItemKind, isClosedPR: Bool
        var number: Int?, title: String?, url: String?, author = "ghost", authorIsBotType = false
        var isDraft = false, commentCount = 0, isMergedState = false, mergedBy: String?
        var createdAt: Date?, updatedAt: Date?, mergedAt: Date?, closedAt: Date?
        var labels: [String] = [], requestedLogins: [String] = []
        var ciState: GitHubCIState = .neutral, reviewDecision: GitHubReviewDecision = .none, mergeable: GitHubMergeableState = .unknown

        func materialize(repo: String, viewerLower: String) -> GitHubItem {
            let authorLower = lowercaseASCII(author)
            let isBot = authorIsBotType || authorLower == "dependabot" || authorLower == "renovate" || authorLower.hasSuffix("[bot]")
            let isExternal = !viewerLower.isEmpty && authorLower != viewerLower
            let created = createdAt ?? .distantPast
            let updated = updatedAt ?? created
            let itemState: GitHubItemState = (kind == .pr && isClosedPR) ? (isMergedState ? .merged : .closed) : .open
            let handledAt: Date? = (kind == .pr && isClosedPR) ? ((itemState == .merged ? mergedAt : nil) ?? closedAt ?? updated) : nil
            let requested = (kind == .pr && !isClosedPR && !viewerLower.isEmpty) && requestedLogins.contains { lowercaseASCII($0) == viewerLower }
            return GitHubItem(
                id: "\(repo)#\(kind.rawValue)-\(number!)",
                repo: repo, kind: kind, number: number!, title: title!, url: url!,
                author: author, isExternal: isExternal, isBot: isBot, isDraft: isDraft,
                ciState: (kind == .pr && !isClosedPR) ? ciState : .neutral,
                commentCount: commentCount, createdAt: created, updatedAt: updated, labels: labels,
                reviewDecision: (kind == .pr && !isClosedPR) ? reviewDecision : .none,
                mergeable: (kind == .pr && !isClosedPR) ? mergeable : .unknown,
                reviewRequestedForViewer: requested,
                state: itemState, handledAt: handledAt,
                mergedBy: (kind == .pr && isClosedPR) ? mergedBy : nil
            )
        }
    }
}

private struct UTF8JSONReader {
    let buf: UnsafeBufferPointer<UInt8>
    var pos: Int = 0

    @inline(__always) mutating func skipWS() {
        let n = buf.count
        while pos < n {
            let b = buf[pos]
            if b == 0x20 || b == 0x09 || b == 0x0A || b == 0x0D { pos += 1 } else { break }
        }
    }

    @inline(__always) mutating func consumeObjectStart() -> Bool { skipWS(); guard pos < buf.count, buf[pos] == 0x7B else { return false }; pos += 1; return true }
    @inline(__always) mutating func consumeObjectEnd() -> Bool { skipWS(); guard pos < buf.count, buf[pos] == 0x7D else { return false }; pos += 1; return true }
    @inline(__always) mutating func consumeObjectEndIfPresent() -> Bool { skipWS(); if pos < buf.count, buf[pos] == 0x7D { pos += 1; return true }; return false }
    @inline(__always) mutating func consumeArrayStart() -> Bool { skipWS(); guard pos < buf.count, buf[pos] == 0x5B else { return false }; pos += 1; return true }
    @inline(__always) mutating func consumeArrayEnd() -> Bool { skipWS(); guard pos < buf.count, buf[pos] == 0x5D else { return false }; pos += 1; return true }
    @inline(__always) mutating func consumeArrayEndIfPresent() -> Bool { skipWS(); if pos < buf.count, buf[pos] == 0x5D { pos += 1; return true }; return false }
    @inline(__always) mutating func consumeColon() -> Bool { skipWS(); guard pos < buf.count, buf[pos] == 0x3A else { return false }; pos += 1; return true }
    @inline(__always) mutating func consumeComma() -> Bool { skipWS(); if pos < buf.count, buf[pos] == 0x2C { pos += 1; return true }; return false }

    @inline(__always) mutating func consumeNull() -> Bool {
        skipWS()
        guard pos + 4 <= buf.count, buf[pos] == 0x6E, buf[pos + 1] == 0x75, buf[pos + 2] == 0x6C, buf[pos + 3] == 0x6C else { return false }
        pos += 4; return true
    }

    enum JSONStringToken { case slice(Range<Int>), decoded(String) }

    @inline(__always) func eq(_ tok: JSONStringToken, _ lit: StaticString) -> Bool {
        lit.withUTF8Buffer { l in
            switch tok {
            case .slice(let s):
                guard s.count == l.count else { return false }
                for i in 0..<s.count where buf[s.lowerBound + i] != l[i] { return false }
                return true
            case .decoded(let s): return s.utf8.elementsEqual(l)
            }
        }
    }

    @inline(__always) func eqIgnoreCase(_ tok: JSONStringToken, _ upperLit: StaticString) -> Bool {
        upperLit.withUTF8Buffer { l in
            let match: (UInt8, UInt8) -> Bool = { b, t in ((b >= 0x61 && b <= 0x7A) ? (b &- 32) : b) == t }
            switch tok {
            case .slice(let s):
                guard s.count == l.count else { return false }
                for i in 0..<s.count where !match(buf[s.lowerBound + i], l[i]) { return false }
                return true
            case .decoded(let s):
                var i = 0
                for b in s.utf8 { guard i < l.count, match(b, l[i]) else { return false }; i += 1 }
                return i == l.count
            }
        }
    }

    func parseRepoAliasIndex(_ tok: JSONStringToken) -> Int? {
        switch tok {
        case .slice(let s): return parseAliasDigits(buf[s])
        case .decoded(let s): return parseAliasDigits(s.utf8)
        }
    }

    private func parseAliasDigits<C: Collection>(_ bytes: C) -> Int? where C.Element == UInt8 {
        guard bytes.count >= 2, bytes.first == 0x72 else { return nil }
        let digits = bytes.dropFirst()
        if digits.count > 1, digits.first == 0x30 { return nil }
        var val = 0
        for b in digits {
            guard b >= 0x30 && b <= 0x39 else { return nil }
            let (m, ov1) = val.multipliedReportingOverflow(by: 10)
            let (next, ov2) = m.addingReportingOverflow(Int(b - 0x30))
            if ov1 || ov2 { return nil }
            val = next
        }
        return val
    }

    @inline(__always) mutating func readStringToken() -> JSONStringToken? {
        skipWS()
        guard pos < buf.count, buf[pos] == 0x22 else { return nil }
        pos += 1
        let start = pos, n = buf.count
        while pos < n {
            let b = buf[pos]
            if b == 0x22 { let r = start..<pos; pos += 1; return .slice(r) }
            if b == 0x5C { return readEscapedString(prefix: buf[start..<pos]).map(JSONStringToken.decoded) }
            pos += 1
        }
        return nil
    }

    @inline(__always) mutating func readNullableStringToken() -> JSONStringToken? { consumeNull() ? nil : readStringToken() }

    mutating func readNullableDate() -> Date? {
        guard !consumeNull(), let tok = readStringToken() else { return nil }
        if case .slice(let s) = tok { return GitHubDateParser.parseUTF8(UnsafeBufferPointer(rebasing: buf[s])) }
        if case .decoded(let s) = tok { return GitHubDateParser.parse(s) }
        return nil
    }

    @inline(__always) mutating func readNullableString() -> String? { consumeNull() ? nil : readString() }

    @inline(__always) mutating func readString() -> String? {
        guard let tok = readStringToken() else { return nil }
        switch tok {
        case .slice(let s): return String(decoding: buf[s], as: UTF8.self)
        case .decoded(let s): return s
        }
    }

    private mutating func readEscapedString(prefix: UnsafeBufferPointer<UInt8>.SubSequence) -> String? {
        var out = [UInt8]()
        out.reserveCapacity(prefix.count + 32)
        out.append(contentsOf: prefix)
        let n = buf.count
        while pos < n {
            let b = buf[pos]
            if b == 0x22 { pos += 1; return String(decoding: out, as: UTF8.self) }
            if b != 0x5C { out.append(b); pos += 1; continue }
            pos += 1
            guard pos < n else { return nil }
            switch buf[pos] {
            case 0x22: out.append(0x22); pos += 1
            case 0x5C: out.append(0x5C); pos += 1
            case 0x2F: out.append(0x2F); pos += 1
            case 0x62: out.append(0x08); pos += 1
            case 0x66: out.append(0x0C); pos += 1
            case 0x6E: out.append(0x0A); pos += 1
            case 0x72: out.append(0x0D); pos += 1
            case 0x74: out.append(0x09); pos += 1
            case 0x75:
                pos += 1
                guard let u1 = readHex4() else { return nil }
                var scalar: UInt32 = u1
                if (0xD800...0xDBFF).contains(u1), pos + 6 <= n, buf[pos] == 0x5C, buf[pos + 1] == 0x75 {
                    pos += 2
                    guard let u2 = readHex4(), (0xDC00...0xDFFF).contains(u2) else { return nil }
                    scalar = 0x10000 + ((u1 - 0xD800) << 10) + (u2 - 0xDC00)
                }
                guard let us = UnicodeScalar(scalar) else { return nil }
                out.append(contentsOf: String(us).utf8)
            default: return nil
            }
        }
        return nil
    }

    private mutating func readHex4() -> UInt32? {
        guard pos + 4 <= buf.count else { return nil }
        var val: UInt32 = 0
        for _ in 0..<4 {
            let b = buf[pos]; pos += 1
            let d: UInt32
            if b >= 0x30 && b <= 0x39 { d = UInt32(b - 0x30) }
            else if b >= 0x41 && b <= 0x46 { d = UInt32(b - 0x41 + 10) }
            else if b >= 0x61 && b <= 0x66 { d = UInt32(b - 0x61 + 10) }
            else { return nil }
            val = (val << 4) | d
        }
        return val
    }

    private mutating func skipNumberTail() {
        while pos < buf.count {
            let b = buf[pos]
            if (b >= 0x30 && b <= 0x39) || b == 0x2E || b == 0x65 || b == 0x45 || b == 0x2B || b == 0x2D { pos += 1 } else { break }
        }
    }

    mutating func readNullableInt() -> Int? {
        if consumeNull() { return nil }
        skipWS()
        guard pos < buf.count else { return nil }
        let neg = buf[pos] == 0x2D
        if neg { pos += 1 }
        guard pos < buf.count, buf[pos] >= 0x30, buf[pos] <= 0x39 else { return nil }
        var val = 0, overflow = false
        while pos < buf.count, buf[pos] >= 0x30, buf[pos] <= 0x39 {
            let d = Int(buf[pos] - 0x30)
            if !overflow {
                let (m, ov1) = val.multipliedReportingOverflow(by: 10)
                let (next, ov2) = neg ? m.subtractingReportingOverflow(d) : m.addingReportingOverflow(d)
                if ov1 || ov2 { overflow = true } else { val = next }
            }
            pos += 1
        }
        if pos < buf.count, (buf[pos] == 0x2E || buf[pos] == 0x65 || buf[pos] == 0x45) { skipNumberTail(); return nil }
        return overflow ? nil : val
    }

    mutating func readNullableBool() -> Bool? {
        if consumeNull() { return nil }
        skipWS()
        if pos + 4 <= buf.count, buf[pos] == 0x74, buf[pos + 1] == 0x72, buf[pos + 2] == 0x75, buf[pos + 3] == 0x65 { pos += 4; return true }
        if pos + 5 <= buf.count, buf[pos] == 0x66, buf[pos + 1] == 0x61, buf[pos + 2] == 0x6C, buf[pos + 3] == 0x73, buf[pos + 4] == 0x65 { pos += 5; return false }
        return nil
    }

    mutating func skipValue() -> Bool {
        skipWS()
        guard pos < buf.count else { return false }
        switch buf[pos] {
        case 0x22: return readString() != nil
        case 0x7B:
            pos += 1
            if consumeObjectEndIfPresent() { return true }
            while true {
                guard readString() != nil, consumeColon(), skipValue() else { return false }
                if consumeComma() { continue }
                return consumeObjectEnd()
            }
        case 0x5B:
            pos += 1
            if consumeArrayEndIfPresent() { return true }
            while true {
                guard skipValue() else { return false }
                if consumeComma() { continue }
                return consumeArrayEnd()
            }
        case 0x74: guard pos + 4 <= buf.count, buf[pos + 1] == 0x72, buf[pos + 2] == 0x75, buf[pos + 3] == 0x65 else { return false }; pos += 4; return true
        case 0x66: guard pos + 5 <= buf.count, buf[pos + 1] == 0x61, buf[pos + 2] == 0x6C, buf[pos + 3] == 0x73, buf[pos + 4] == 0x65 else { return false }; pos += 5; return true
        case 0x6E: return consumeNull()
        default:
            let start = pos; skipNumberTail(); return pos > start
        }
    }
}
