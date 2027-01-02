import Foundation

/// Parsed structure of any Markdown list/outline line (plain bullet, ordered item, checkbox, or Logseq task).
public struct ParsedOutlineBullet: Equatable, Sendable {
    public let indent: String
    public let bulletToken: String
    public let isOrdered: Bool
    public let orderedMarker: String?
    public let timePrefixRaw: String?
    public let timePrefixLabel: String?
    public let isCheckbox: Bool
    public let isDone: Bool
    public let keyword: String?
    public let markerToken: String?
    public let priority: TaskPriority?
    public let priorityToken: String?
    public let agentMarker: String?
    public let timeRangeRaw: String?
    public let timeRangeText: String?
    public let timeRangeLatest: String?
    public let rawTitle: String
    public let cleanTitle: String
    public let trailingMeta: String
    public let rawLine: String

    public var isTaskLine: Bool {
        isCheckbox || keyword != nil
    }

    public var effectiveKeyword: String? {
        isCheckbox ? (isDone ? "DONE" : "TODO") : keyword
    }

    public init(
        indent: String,
        bulletToken: String,
        isOrdered: Bool,
        orderedMarker: String?,
        timePrefixRaw: String? = nil,
        timePrefixLabel: String? = nil,
        isCheckbox: Bool = false,
        isDone: Bool = false,
        keyword: String? = nil,
        markerToken: String? = nil,
        priority: TaskPriority? = nil,
        priorityToken: String? = nil,
        agentMarker: String? = nil,
        timeRangeRaw: String? = nil,
        timeRangeText: String? = nil,
        timeRangeLatest: String? = nil,
        rawTitle: String,
        cleanTitle: String,
        trailingMeta: String = "",
        rawLine: String
    ) {
        self.indent = indent
        self.bulletToken = bulletToken
        self.isOrdered = isOrdered
        self.orderedMarker = orderedMarker
        self.timePrefixRaw = timePrefixRaw
        self.timePrefixLabel = timePrefixLabel
        self.isCheckbox = isCheckbox
        self.isDone = isDone
        self.keyword = keyword
        self.markerToken = markerToken
        self.priority = priority
        self.priorityToken = priorityToken
        self.agentMarker = agentMarker
        self.timeRangeRaw = timeRangeRaw
        self.timeRangeText = timeRangeText
        self.timeRangeLatest = timeRangeLatest
        self.rawTitle = rawTitle
        self.cleanTitle = cleanTitle
        self.trailingMeta = trailingMeta
        self.rawLine = rawLine
    }
}

/// Safe single-line mutation operations shared across top-level tasks and recursive outline child blocks.
public enum OutlineBulletMutation: Equatable, Sendable {
    case toggleDone(toDone: Bool, restoreKeyword: String = "TODO")
    case setKeyword(String)
    case setPriority(TaskPriority?)
    case updateTitle(String)
    case delete(includeChildren: Bool = false)
}

public struct OutlineBulletMutationResult: Equatable, Sendable {
    public let updatedText: String
    public let updatedLine: String?
    public let cleanTitle: String?
    public let rawTitle: String?
    public let normalizedKeyword: String?
    public let deletedLineCount: Int

    public init(
        updatedText: String,
        updatedLine: String? = nil,
        cleanTitle: String? = nil,
        rawTitle: String? = nil,
        normalizedKeyword: String? = nil,
        deletedLineCount: Int = 0
    ) {
        self.updatedText = updatedText
        self.updatedLine = updatedLine
        self.cleanTitle = cleanTitle
        self.rawTitle = rawTitle
        self.normalizedKeyword = normalizedKeyword
        self.deletedLineCount = deletedLineCount
    }
}

/// Pure-Foundation codec for parsing and mutating both task lines and plain Markdown list items
/// while preserving indentation, bullet style, timestamps, priority tokens, agent prefixes, trailing metadata, and line endings.
public enum OutlineBulletCodec {
    /// Matches `- `, `* `, `+ `, or `1. ` / `2) ` with leading indentation preserved verbatim.
    public static func matchAnyBullet(_ line: String) -> (indent: String, bulletToken: String, isOrdered: Bool, orderedMarker: String?, body: String)? {
        let utf8 = line.utf8
        var i = utf8.startIndex
        while i < utf8.endIndex && (utf8[i] == 0x20 || utf8[i] == 0x09) {
            i = utf8.index(after: i)
        }
        guard i < utf8.endIndex else { return nil }
        let first = utf8[i]

        if first == 0x2D /* - */ || first == 0x2A /* * */ || first == 0x2B /* + */ {
            var j = utf8.index(after: i)
            guard j < utf8.endIndex, utf8[j] == 0x20 || utf8[j] == 0x09 else { return nil }
            while j < utf8.endIndex && (utf8[j] == 0x20 || utf8[j] == 0x09) {
                j = utf8.index(after: j)
            }
            let indent = String(decoding: utf8[utf8.startIndex..<i], as: UTF8.self)
            let token = String(decoding: utf8[i..<j], as: UTF8.self)
            let body = String(decoding: utf8[j..<utf8.endIndex], as: UTF8.self)
            return (indent, token, false, nil, body)
        }

        if first >= 0x30 && first <= 0x39 {
            var d = utf8.index(after: i)
            while d < utf8.endIndex && utf8[d] >= 0x30 && utf8[d] <= 0x39 {
                d = utf8.index(after: d)
            }
            guard d < utf8.endIndex, utf8[d] == 0x2E /* . */ || utf8[d] == 0x29 /* ) */ else { return nil }
            let markerEnd = utf8.index(after: d)
            guard markerEnd < utf8.endIndex, utf8[markerEnd] == 0x20 || utf8[markerEnd] == 0x09 else { return nil }
            var j = utf8.index(after: markerEnd)
            while j < utf8.endIndex && (utf8[j] == 0x20 || utf8[j] == 0x09) {
                j = utf8.index(after: j)
            }
            let indent = String(decoding: utf8[utf8.startIndex..<i], as: UTF8.self)
            let token = String(decoding: utf8[i..<j], as: UTF8.self)
            let marker = String(decoding: utf8[i..<markerEnd], as: UTF8.self)
            let body = String(decoding: utf8[j..<utf8.endIndex], as: UTF8.self)
            return (indent, token, true, marker, body)
        }

        return nil
    }

    /// Parses any bullet or ordered list line into its semantic components.
    /// Leading words are recognized as task keywords only when contained in `keywords.openSet ∪ keywords.doneSet`.
    public static func parseBulletLine(_ rawLine: String, keywords: ObsidianKeywordConfig = .default) -> ParsedOutlineBullet? {
        guard let bullet = matchAnyBullet(rawLine) else { return nil }
        return parseComponents(bullet: bullet, rawLine: rawLine, keywords: keywords, allowUnknownKeyword: false)
    }

    /// Applies a single-line or subtree mutation safely using `locateTargetLine` optimistic concurrency checks.
    public static func apply(
        _ mutation: OutlineBulletMutation,
        in text: String,
        lineIndex: Int,
        expectedRawLine: String,
        keywords: ObsidianKeywordConfig = .default
    ) -> Result<OutlineBulletMutationResult, ObsidianWriteError> {
        var split = MarkdownLinePrimitives.splitLines(text)
        guard let targetIndex = MarkdownLinePrimitives.locateTargetLine(in: split, lineIndex: lineIndex, expectedRawLine: expectedRawLine) else {
            return .failure(.lineChanged)
        }
        let original = split.lines[targetIndex]

        switch mutation {
        case .delete(let includeChildren):
            let childCount = MarkdownLinePrimitives.countChildLines(in: split.lines, parentIndex: targetIndex)
            if childCount > 0 && !includeChildren {
                return .failure(.hasChildren(childCount))
            }
            let removeCount = 1 + childCount
            split.lines.removeSubrange(targetIndex..<(targetIndex + removeCount))
            let updatedText = split.lines.isEmpty ? "" : split.joined()
            return .success(OutlineBulletMutationResult(updatedText: updatedText, deletedLineCount: removeCount))

        case .toggleDone(let toDone, let restoreKeyword):
            guard let updated = replaceDoneState(in: original, toDone: toDone, restoreKeyword: restoreKeyword, keywords: keywords) else {
                return .failure(.lineChanged)
            }
            split.lines[targetIndex] = updated
            return .success(OutlineBulletMutationResult(updatedText: split.joined(), updatedLine: updated))

        case .setKeyword(let rawKeyword):
            let normalized = rawKeyword.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
            guard ObsidianLineScanner.isValidKeyword(normalized) else {
                return .failure(.writeFailed("无效的任务关键词"))
            }
            guard let updated = replaceKeyword(in: original, to: normalized, keywords: keywords) else {
                return .failure(.lineChanged)
            }
            split.lines[targetIndex] = updated
            return .success(OutlineBulletMutationResult(
                updatedText: split.joined(),
                updatedLine: updated,
                normalizedKeyword: normalized
            ))

        case .setPriority(let priority):
            guard let updated = replacePriority(in: original, to: priority, keywords: keywords) else {
                return .failure(.lineChanged)
            }
            split.lines[targetIndex] = updated
            return .success(OutlineBulletMutationResult(updatedText: split.joined(), updatedLine: updated))

        case .updateTitle(let newTitle):
            let sanitized = MarkdownLinePrimitives.sanitizeSingleLine(newTitle)
            guard !sanitized.isEmpty else {
                return .failure(.writeFailed("标题不能为空"))
            }
            guard let parts = replaceTitle(in: original, newTitle: sanitized, keywords: keywords) else {
                return .failure(.lineChanged)
            }
            split.lines[targetIndex] = parts.updatedLine
            return .success(OutlineBulletMutationResult(
                updatedText: split.joined(),
                updatedLine: parts.updatedLine,
                cleanTitle: MarkdownLinePrimitives.cleanDisplayTitle(parts.bodyWithMeta),
                rawTitle: MarkdownLinePrimitives.cleanEditableTitle(parts.bodyWithMeta)
            ))
        }
    }

    // MARK: - Internal helpers

    private struct LineParts {
        var indentAndBullet: String
        var timePrefixRaw: String
        var markerToken: String?
        var isCheckbox: Bool
        var markerSpaces: String
        var priorityToken: String?
        var prioritySpaces: String
        var agentAndRange: String
        var content: String
    }

    private static func splitLineParts(
        _ line: String,
        keywords: ObsidianKeywordConfig,
        allowUnknownKeyword: Bool
    ) -> LineParts? {
        guard let bullet = matchAnyBullet(line) else { return nil }
        var rest = bullet.body

        var timePrefixRaw = ""
        if let tp = ObsidianLineScanner.matchTimePrefix(rest) {
            timePrefixRaw = tp.raw
            rest = tp.remainder
        }

        var markerToken: String?
        var isCheckbox = false
        var markerSpaces = ""
        if let box = MarkdownLinePrimitives.matchCheckbox(rest) {
            markerToken = String(rest.prefix(3))
            isCheckbox = true
            let lead = box.remainder.prefix(while: { $0 == " " || $0 == "\t" })
            markerSpaces = String(lead)
            rest = String(box.remainder.dropFirst(lead.count))
        } else if let kw = ObsidianLineScanner.matchKeyword(rest) {
            let upper = kw.keyword.uppercased()
            let recognized = keywords.openSet.contains(upper) || keywords.doneSet.contains(upper)
            if recognized || allowUnknownKeyword {
                markerToken = kw.keyword
                let lead = kw.remainder.prefix(while: { $0 == " " || $0 == "\t" })
                markerSpaces = String(lead)
                rest = String(kw.remainder.dropFirst(lead.count))
            }
        }

        var priorityToken: String?
        var prioritySpaces = ""
        if let pMatch = ObsidianLineScanner.matchPriority(rest) {
            priorityToken = pMatch.token
            let lead = pMatch.remainder.prefix(while: { $0 == " " || $0 == "\t" })
            prioritySpaces = String(lead)
            rest = String(pMatch.remainder.dropFirst(lead.count))
        }

        var agentAndRange = ""
        if let agent = ObsidianLineScanner.stripLeadingAgentMarker(rest) {
            agentAndRange += agent.marker
            rest = agent.remainder
        }
        if let range = ObsidianLineScanner.matchInlineTimeRange(rest) {
            agentAndRange += range.raw
            rest = range.remainder
        }

        return LineParts(
            indentAndBullet: bullet.indent + bullet.bulletToken,
            timePrefixRaw: timePrefixRaw,
            markerToken: markerToken,
            isCheckbox: isCheckbox,
            markerSpaces: markerSpaces,
            priorityToken: priorityToken,
            prioritySpaces: prioritySpaces,
            agentAndRange: agentAndRange,
            content: rest
        )
    }

    private static func parseComponents(
        bullet: (indent: String, bulletToken: String, isOrdered: Bool, orderedMarker: String?, body: String),
        rawLine: String,
        keywords: ObsidianKeywordConfig,
        allowUnknownKeyword: Bool
    ) -> ParsedOutlineBullet {
        var rest = bullet.body
        var timePrefixRaw: String?
        var timePrefixLabel: String?
        if let tp = ObsidianLineScanner.matchTimePrefix(rest) {
            timePrefixRaw = tp.raw
            timePrefixLabel = tp.label
            rest = tp.remainder
        }

        var isCheckbox = false
        var isDone = false
        var keyword: String?
        var markerToken: String?
        if let box = MarkdownLinePrimitives.matchCheckbox(rest) {
            isCheckbox = true
            isDone = box.done
            markerToken = String(rest.prefix(3))
            rest = box.remainder.trimmingCharacters(in: .whitespaces)
        } else if let kw = ObsidianLineScanner.matchKeyword(rest) {
            let upper = kw.keyword.uppercased()
            let isOpen = keywords.openSet.contains(upper)
            let isKwDone = keywords.doneSet.contains(upper)
            if isOpen || isKwDone || allowUnknownKeyword {
                keyword = upper
                isDone = isKwDone
                markerToken = kw.keyword
                rest = kw.remainder.trimmingCharacters(in: .whitespaces)
            }
        }

        var priority: TaskPriority?
        var priorityToken: String?
        if let pMatch = ObsidianLineScanner.matchPriority(rest) {
            priority = pMatch.priority
            priorityToken = pMatch.token
            rest = pMatch.remainder.trimmingCharacters(in: .whitespaces)
        }

        var agentMarker: String?
        if let agent = ObsidianLineScanner.stripLeadingAgentMarker(rest) {
            agentMarker = agent.marker
            rest = agent.remainder
        }

        var timeRangeRaw: String?
        var timeRangeText: String?
        var timeRangeLatest: String?
        if let range = ObsidianLineScanner.matchInlineTimeRange(rest) {
            timeRangeRaw = range.raw
            timeRangeText = range.rangeText
            timeRangeLatest = range.latestTime
            rest = range.remainder.trimmingCharacters(in: .whitespaces)
        }

        let trailingMeta = MarkdownLinePrimitives.extractTrailingMetadata(from: rest)
        var rawTitle = MarkdownLinePrimitives.cleanEditableTitle(rest)
        if agentMarker != nil && keyword != nil {
            rawTitle = ObsidianLineScanner.stripOuterBold(rawTitle)
        }
        let cleanTitle = MarkdownLinePrimitives.cleanDisplayTitle(fromEditable: rawTitle)

        return ParsedOutlineBullet(
            indent: bullet.indent,
            bulletToken: bullet.bulletToken,
            isOrdered: bullet.isOrdered,
            orderedMarker: bullet.orderedMarker,
            timePrefixRaw: timePrefixRaw,
            timePrefixLabel: timePrefixLabel,
            isCheckbox: isCheckbox,
            isDone: isDone,
            keyword: keyword,
            markerToken: markerToken,
            priority: priority,
            priorityToken: priorityToken,
            agentMarker: agentMarker,
            timeRangeRaw: timeRangeRaw,
            timeRangeText: timeRangeText,
            timeRangeLatest: timeRangeLatest,
            rawTitle: rawTitle,
            cleanTitle: cleanTitle,
            trailingMeta: trailingMeta,
            rawLine: rawLine
        )
    }

    private static func rebuildLine(_ parts: LineParts) -> String {
        var out = parts.indentAndBullet + parts.timePrefixRaw
        let tail = parts.agentAndRange + parts.content

        if let marker = parts.markerToken {
            out += marker
            if let priority = parts.priorityToken {
                let lead = parts.markerSpaces.isEmpty ? " " : parts.markerSpaces
                out += lead + priority
                if !tail.isEmpty {
                    out += (parts.prioritySpaces.isEmpty ? " " : parts.prioritySpaces) + tail
                }
            } else if !tail.isEmpty {
                let lead = parts.markerSpaces.isEmpty ? " " : parts.markerSpaces
                out += lead + tail
            }
        } else {
            if let priority = parts.priorityToken {
                out += priority
                if !tail.isEmpty {
                    out += (parts.prioritySpaces.isEmpty ? " " : parts.prioritySpaces) + tail
                }
            } else {
                out += tail
            }
        }
        return out
    }

    private static func replaceDoneState(
        in line: String,
        toDone: Bool,
        restoreKeyword: String,
        keywords: ObsidianKeywordConfig
    ) -> String? {
        guard var parts = splitLineParts(line, keywords: keywords, allowUnknownKeyword: false) else { return nil }
        if parts.markerToken == nil {
            // Promote plain bullet / ordered item into a Markdown checkbox while preserving priority & metadata.
            parts.markerToken = toDone ? "[x]" : "[ ]"
            parts.isCheckbox = true
            parts.markerSpaces = " "
            return rebuildLine(parts)
        }
        if parts.isCheckbox {
            parts.markerToken = toDone ? "[x]" : "[ ]"
            return rebuildLine(parts)
        }
        parts.markerToken = toDone ? "DONE" : restoreKeyword.uppercased()
        return rebuildLine(parts)
    }

    private static func replaceKeyword(
        in line: String,
        to normalizedKeyword: String,
        keywords: ObsidianKeywordConfig
    ) -> String? {
        guard var parts = splitLineParts(line, keywords: keywords, allowUnknownKeyword: false) else { return nil }
        if parts.markerToken == nil {
            parts.markerSpaces = " "
        }
        parts.markerToken = normalizedKeyword
        parts.isCheckbox = false
        return rebuildLine(parts)
    }

    private static func replacePriority(
        in line: String,
        to priority: TaskPriority?,
        keywords: ObsidianKeywordConfig
    ) -> String? {
        guard var parts = splitLineParts(line, keywords: keywords, allowUnknownKeyword: false) else { return nil }
        if let priority {
            if parts.priorityToken == nil {
                parts.prioritySpaces = " "
            }
            parts.priorityToken = priority.logseqToken
            if parts.markerToken != nil && parts.markerSpaces.isEmpty {
                parts.markerSpaces = " "
            }
        } else {
            guard parts.priorityToken != nil else { return line }
            parts.priorityToken = nil
            parts.prioritySpaces = ""
            if parts.markerToken != nil {
                parts.markerSpaces = " "
            }
        }
        return rebuildLine(parts)
    }

    private static func replaceTitle(
        in line: String,
        newTitle: String,
        keywords: ObsidianKeywordConfig
    ) -> (updatedLine: String, bodyWithMeta: String)? {
        guard var parts = splitLineParts(line, keywords: keywords, allowUnknownKeyword: false) else { return nil }
        let trailingMeta = MarkdownLinePrimitives.extractTrailingMetadata(from: parts.content)
        let bodyWithMeta = newTitle + trailingMeta
        parts.content = bodyWithMeta
        return (updatedLine: rebuildLine(parts), bodyWithMeta: bodyWithMeta)
    }
}
