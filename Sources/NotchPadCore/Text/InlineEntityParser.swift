import Foundation

/// Single-pass inline entity scanner with strict precedence:
/// `[[WikiLink]]` > `` `backtick` `` > `[label](url|path)` > bare URL/URI > bare file path > bare filename.
public enum InlineEntityParser {
    static let fullwidthStopChars: Set<Character> = [
        "，", "。", "！", "？", "；", "：", "、", "（", "）", "【", "】", "「", "」", "『", "』", "《", "》", "“", "”", "‘", "’",
    ]

    static let openingOrSeparatorPunct: Set<Character> = [
        "(", "[", "<", "\"", "'", "「", "『", "（", "【", "：", ":", ",", "，", "、", "；", "—", "-", "《", "“", "‘",
    ]

    private static let urlForbiddenChars: Set<Character> = [
        "<", ">", "\"", "{", "}", "|", "\\", "^",
    ]

    private static let trailingStripChars: Set<Character> = [
        ".", ",", ";", ":", "!", "?", "\"", "'",
    ]

    private static let cache = InlineEntityParseCache()

    public static func parse(_ text: String) -> [InlineRichSegment] {
        guard !text.isEmpty else { return [] }

        let shouldCache = text.utf8.count <= 512
        if shouldCache, let cached = cache.get(text) {
            return cached
        }

        // Single-pass UTF-8 pre-scan: plain prose without any trigger byte skips full scanner.
        var hasBracket = false
        var hasBacktick = false
        var hasSlash = false
        var hasDot = false
        var hasColon = false
        for byte in text.utf8 {
            switch byte {
            case 0x5B: hasBracket = true   // [
            case 0x60: hasBacktick = true  // `
            case 0x2F: hasSlash = true     // /
            case 0x2E: hasDot = true       // .
            case 0x3A: hasColon = true     // :
            default: break
            }
        }
        if !hasBracket && !hasBacktick && !hasSlash && !hasDot && !hasColon {
            let plain: [InlineRichSegment] = [.plain(text)]
            if shouldCache { cache.set(text, value: plain) }
            return plain
        }

        let mayHaveURL = hasColon || hasDot
        var segments: [InlineRichSegment] = []
        var cursor = text.startIndex
        var plainStart = text.startIndex
        var prevChar: Character?

        func flushPlain(upTo end: String.Index) {
            guard plainStart < end else { return }
            let chunk = String(text[plainStart..<end])
            guard !chunk.isEmpty else { return }
            if case .plain(let existing) = segments.last {
                segments[segments.count - 1] = .plain(existing + chunk)
            } else {
                segments.append(.plain(chunk))
            }
        }

        while cursor < text.endIndex {
            let ch = text[cursor]

            // 1. [[WikiLink]]
            if hasBracket, ch == "[", let next = nextIndex(in: text, after: cursor), text[next] == "[" {
                if let match = matchWikiLink(in: text, from: cursor) {
                    flushPlain(upTo: cursor)
                    segments.append(.wikiLink(match.link))
                    cursor = match.end
                    plainStart = cursor
                    prevChar = "]"
                    continue
                }
            }

            // 2. Backtick span `...`
            if hasBacktick, ch == "`" {
                if let match = matchBacktickSpan(in: text, from: cursor) {
                    flushPlain(upTo: cursor)
                    segments.append(match.segment)
                    cursor = match.end
                    plainStart = cursor
                    prevChar = "`"
                    continue
                }
            }

            // 3. Markdown link [label](destination)
            if hasBracket, ch == "[" {
                if let match = matchMarkdownLink(in: text, from: cursor) {
                    flushPlain(upTo: cursor)
                    segments.append(match.segment)
                    cursor = match.end
                    plainStart = cursor
                    prevChar = ")"
                    continue
                }
            }

            // 4. Bare URL / custom URI
            if mayHaveURL, (ch == "h" || ch == "H" || ch == "w" || ch == "W" || ch == "o" || ch == "O" || ch == "f" || ch == "F" || ch == "m" || ch == "M") {
                if isValidURLLeftBoundary(prevChar: prevChar),
                   let match = matchBareURL(in: text, from: cursor) {
                    flushPlain(upTo: cursor)
                    segments.append(.webLink(match.link))
                    cursor = match.end
                    plainStart = cursor
                    prevChar = cursor > text.startIndex ? text[text.index(before: cursor)] : nil
                    continue
                }
            }

            // 5. Bare file path (prefixed ~/ ./ ../ / or unprefixed multi-segment dir/file.ext or dir/)
            if hasSlash, let match = matchBareFilePath(in: text, from: cursor, prevChar: prevChar) {
                flushPlain(upTo: cursor)
                segments.append(.filePath(match.path))
                cursor = match.end
                plainStart = cursor
                prevChar = cursor > text.startIndex ? text[text.index(before: cursor)] : nil
                continue
            }

            // 6. Bare filename (known dotfile or stem.ext with optional :line[:col])
            if hasDot, let match = matchBareFileName(in: text, from: cursor, prevChar: prevChar) {
                flushPlain(upTo: cursor)
                segments.append(.fileName(match.fileName))
                cursor = match.end
                plainStart = cursor
                prevChar = cursor > text.startIndex ? text[text.index(before: cursor)] : nil
                continue
            }

            prevChar = ch
            cursor = text.index(after: cursor)
        }

        flushPlain(upTo: text.endIndex)
        if shouldCache { cache.set(text, value: segments) }
        return segments
    }

    /// Returns unique actionable entities in appearance order (skips plain text and inline code).
    public static func extractActions(from text: String) -> [InlineActionEntity] {
        var seen = Set<String>()
        var result: [InlineActionEntity] = []
        for segment in parse(text) {
            let entity: InlineActionEntity
            let key: String
            switch segment {
            case .plain, .inlineCode:
                continue
            case .wikiLink(let link):
                entity = .wikiLink(link)
                key = "wiki:\(link.target)\0\(link.heading ?? "")\0\(link.alias ?? "")"
            case .webLink(let link):
                entity = .webLink(link)
                key = "web:\(link.urlString)"
            case .filePath(let path):
                entity = .filePath(path)
                key = "path:\(path.path)\0\(path.lineSuffix ?? "")"
            case .fileName(let file):
                entity = .fileName(file)
                key = "file:\(file.name)\0\(file.lineSuffix ?? "")"
            }
            if seen.insert(key).inserted {
                result.append(entity)
            }
        }
        return result
    }

    /// Returns unique actionable entities filtered for context menus and capped to `limit`.
    public static func filterActionEntities(
        from text: String,
        allowWikiLinks: Bool,
        excludedURLStrings: Set<String> = [],
        limit: Int = 6
    ) -> [InlineActionEntity] {
        guard limit > 0 else { return [] }
        var out: [InlineActionEntity] = []
        for entity in extractActions(from: text) {
            switch entity {
            case .wikiLink:
                guard allowWikiLinks else { continue }
            case .webLink(let web):
                guard !excludedURLStrings.contains(web.urlString) else { continue }
            case .filePath, .fileName:
                break
            }
            out.append(entity)
            if out.count >= limit { break }
        }
        return out
    }

    // MARK: - 1. WikiLink

    private static func matchWikiLink(in text: String, from start: String.Index) -> (link: WikiLink, end: String.Index)? {
        let afterOpen = text.index(start, offsetBy: 2)
        guard afterOpen < text.endIndex,
              let closeRange = text[afterOpen...].range(of: "]]")
        else { return nil }

        // Reject if another "[[" occurs before "]]" so the inner link wins when the cursor reaches it.
        if text[afterOpen..<closeRange.lowerBound].contains("[[") {
            return nil
        }

        let inner = String(text[afterOpen..<closeRange.lowerBound])
        if inner.unicodeScalars.contains(where: { $0 == "\n" || $0 == "\r" }) {
            return nil
        }
        let trimmed = inner.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty else { return nil }
        let raw = String(text[start..<closeRange.upperBound])
        guard let link = WikiLinkParser.parseLink(inner: inner, raw: raw) else { return nil }
        return (link, closeRange.upperBound)
    }

    // MARK: - 2. Backtick Span

    private static func matchBacktickSpan(in text: String, from start: String.Index) -> (segment: InlineRichSegment, end: String.Index)? {
        let afterOpen = text.index(after: start)
        guard afterOpen < text.endIndex else { return nil }

        var idx = afterOpen
        while idx < text.endIndex {
            let ch = text[idx]
            if ch == "\n" || ch == "\r" { return nil }
            if ch == "`" {
                let rawContent = String(text[afterOpen..<idx])
                let trimmed = rawContent.trimmingCharacters(in: .whitespaces)
                guard !trimmed.isEmpty else { return nil }
                let end = text.index(after: idx)
                let rawToken = String(text[start..<end])

                if let fp = classifyExplicitPath(trimmed, raw: rawToken, alias: nil, fromBackticks: true) {
                    return (.filePath(fp), end)
                }
                if let fn = classifyExplicitFileName(trimmed, raw: rawToken, fromBackticks: true) {
                    return (.fileName(fn), end)
                }
                return (.inlineCode(trimmed), end)
            }
            idx = text.index(after: idx)
        }
        return nil
    }

    // MARK: - 3. Markdown Link [label](destination)

    private static func matchMarkdownLink(in text: String, from start: String.Index) -> (segment: InlineRichSegment, end: String.Index)? {
        let labelStart = text.index(after: start)
        guard labelStart < text.endIndex else { return nil }

        var idx = labelStart
        var labelEnd: String.Index?
        while idx < text.endIndex {
            let ch = text[idx]
            if ch == "\n" || ch == "\r" || ch == "[" { return nil }
            if ch == "]" {
                labelEnd = idx
                break
            }
            idx = text.index(after: idx)
        }
        guard let closeBracket = labelEnd else { return nil }
        let label = String(text[labelStart..<closeBracket]).trimmingCharacters(in: .whitespaces)
        guard !label.isEmpty else { return nil }

        let openParen = text.index(after: closeBracket)
        guard openParen < text.endIndex, text[openParen] == "(" else { return nil }

        var pIdx = text.index(after: openParen)
        var parenDepth = 1
        var closeParen: String.Index?
        while pIdx < text.endIndex {
            let ch = text[pIdx]
            if ch == "\n" || ch == "\r" { return nil }
            if ch == "(" {
                parenDepth += 1
            } else if ch == ")" {
                parenDepth -= 1
                if parenDepth == 0 {
                    closeParen = pIdx
                    break
                }
            }
            pIdx = text.index(after: pIdx)
        }
        guard let destClose = closeParen else { return nil }

        var destination = String(text[text.index(after: openParen)..<destClose]).trimmingCharacters(in: .whitespaces)
        if destination.hasPrefix("<"), destination.hasSuffix(">"), destination.count >= 2 {
            destination = String(destination.dropFirst().dropLast()).trimmingCharacters(in: .whitespaces)
        }
        guard !destination.isEmpty else { return nil }

        let end = text.index(after: destClose)
        let raw = String(text[start..<end])

        if let normalizedURL = normalizeAndValidateURL(destination) {
            return (.webLink(ParsedWebLink(
                label: label,
                urlString: normalizedURL.urlString,
                raw: raw,
                isCustomScheme: normalizedURL.isCustomScheme
            )), end)
        }

        if let fp = classifyExplicitPath(destination, raw: raw, alias: label, fromBackticks: false) {
            return (.filePath(fp), end)
        }

        return nil
    }

    // MARK: - 4. Bare URL / Custom URI

    private static let urlPrefixes: [[UInt8]] = [
        Array("https://".utf8),
        Array("http://".utf8),
        Array("obsidian://".utf8),
        Array("file://".utf8),
        Array("mailto:".utf8),
        Array("www.".utf8),
    ]

    private static func matchBareURL(in text: String, from start: String.Index) -> (link: ParsedWebLink, end: String.Index)? {
        guard urlPrefixes.contains(where: { hasPrefixCaseInsensitive(text, at: start, prefixBytes: $0) }) else {
            return nil
        }

        var idx = start
        while idx < text.endIndex {
            let ch = text[idx]
            if ch.isWhitespace || ch.isNewline || isCJKScalar(ch) || urlForbiddenChars.contains(ch) || fullwidthStopChars.contains(ch) {
                break
            }
            if ch.unicodeScalars.contains(where: { CharacterSet.controlCharacters.contains($0) }) {
                break
            }
            idx = text.index(after: idx)
        }

        var token = String(text[start..<idx])
        token = trimTrailingURLPunctuation(token)
        guard !token.isEmpty else { return nil }

        let finalEnd = text.index(start, offsetBy: token.count)
        guard let normalized = normalizeAndValidateURL(token) else { return nil }

        return (
            ParsedWebLink(label: nil, urlString: normalized.urlString, raw: token, isCustomScheme: normalized.isCustomScheme),
            finalEnd
        )
    }

    private static func trimTrailingURLPunctuation(_ raw: String) -> String {
        var s = raw
        while let last = s.last {
            if trailingStripChars.contains(last) {
                s.removeLast()
                continue
            }
            if last == ")" && s.filter({ $0 == ")" }).count > s.filter({ $0 == "(" }).count {
                s.removeLast()
                continue
            }
            if last == "]" && s.filter({ $0 == "]" }).count > s.filter({ $0 == "[" }).count {
                s.removeLast()
                continue
            }
            if last == "}" && s.filter({ $0 == "}" }).count > s.filter({ $0 == "{" }).count {
                s.removeLast()
                continue
            }
            break
        }
        return s
    }

    private static func normalizeAndValidateURL(_ candidate: String) -> (urlString: String, isCustomScheme: Bool)? {
        let lower = candidate.lowercased()
        if lower.hasPrefix("https://") || lower.hasPrefix("http://") || lower.hasPrefix("www.") {
            let normalized = lower.hasPrefix("www.") ? "https://\(candidate)" : candidate
            guard let schemeRange = normalized.range(of: "://") else { return nil }
            let rest = normalized[schemeRange.upperBound...]
            guard !rest.isEmpty else { return nil }
            let authorityEnd = rest.firstIndex(where: { $0 == "/" || $0 == "?" || $0 == "#" }) ?? rest.endIndex
            let authority = String(rest[..<authorityEnd])
            guard !authority.isEmpty else { return nil }
            let hostPort = authority.split(separator: "@").last.map(String.init) ?? authority
            let host: String
            if let colon = hostPort.lastIndex(of: ":"), !hostPort.contains("]") {
                host = String(hostPort[..<colon])
            } else {
                host = hostPort
            }
            guard isValidWebHost(host) else { return nil }
            return (normalized, false)
        }
        if lower.hasPrefix("obsidian://") {
            let body = candidate.dropFirst("obsidian://".count)
            guard !body.isEmpty else { return nil }
            return (candidate, true)
        }
        if lower.hasPrefix("file://") {
            let body = candidate.dropFirst("file://".count)
            guard !body.isEmpty else { return nil }
            return (candidate, true)
        }
        if lower.hasPrefix("mailto:") {
            let body = String(candidate.dropFirst("mailto:".count))
            let parts = body.split(separator: "@", maxSplits: 1, omittingEmptySubsequences: false)
            guard parts.count == 2, !parts[0].isEmpty, parts[1].contains("."),
                  !parts[1].hasPrefix("."), !parts[1].hasSuffix(".")
            else { return nil }
            return (candidate, true)
        }
        return nil
    }

    private static func isValidWebHost(_ host: String) -> Bool {
        let lower = host.lowercased()
        if lower == "localhost" { return true }
        guard lower.contains("."), !lower.hasPrefix("."), !lower.hasSuffix(".") else { return false }
        let labels = lower.split(separator: ".", omittingEmptySubsequences: false)
        guard labels.count >= 2, labels.allSatisfy({ label in
            !label.isEmpty && !label.hasPrefix("-") && !label.hasSuffix("-")
                && label.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "-") }
        }) else { return false }
        if let tld = labels.last, tld.allSatisfy(\.isNumber) {
            return labels.count == 4 && labels.allSatisfy { label in
                guard let value = Int(label), value >= 0, value <= 255 else { return false }
                return true
            }
        }
        return true
    }

    private static func hasPrefixCaseInsensitive(_ text: String, at start: String.Index, prefixBytes: [UInt8]) -> Bool {
        let utf8 = text.utf8
        guard var idx = start.samePosition(in: utf8) else { return false }
        for target in prefixBytes {
            guard idx < utf8.endIndex else { return false }
            let b = utf8[idx]
            let lower = (b >= 0x41 && b <= 0x5A) ? (b &+ 32) : b
            if lower != target { return false }
            idx = utf8.index(after: idx)
        }
        return true
    }
}

private struct RawUTF8StringKey: Hashable {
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

    static func == (lhs: RawUTF8StringKey, rhs: RawUTF8StringKey) -> Bool {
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

private final class InlineEntityParseCache: @unchecked Sendable {
    private var lock = os_unfair_lock()
    private let maxEntries = 1024
    private var storage: [RawUTF8StringKey: [InlineRichSegment]] = [:]

    init() {
        storage.reserveCapacity(maxEntries)
    }

    func get(_ key: String) -> [InlineRichSegment]? {
        let k = RawUTF8StringKey(string: key)
        os_unfair_lock_lock(&lock)
        defer { os_unfair_lock_unlock(&lock) }
        return storage[k]
    }

    func set(_ key: String, value: [InlineRichSegment]) {
        let k = RawUTF8StringKey(string: key)
        os_unfair_lock_lock(&lock)
        defer { os_unfair_lock_unlock(&lock) }
        if storage.count >= maxEntries {
            storage.removeAll(keepingCapacity: true)
        }
        storage[k] = value
    }
}
