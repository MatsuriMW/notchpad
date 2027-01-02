import Foundation

public enum PipelineMode: String, Codable, Equatable, Sendable {
    case headings
    case tags
    case checklist
}

public struct TagPipelineOptions: Equatable, Sendable {
    public let stageTagPrefix: String
    public let omitFirstStageTag: Bool
    public let excludedStageTags: [String]
    public let doneTag: String?

    public init(
        stageTagPrefix: String = "status",
        omitFirstStageTag: Bool = true,
        excludedStageTags: [String] = [],
        doneTag: String? = nil
    ) {
        self.stageTagPrefix = stageTagPrefix
        self.omitFirstStageTag = omitFirstStageTag
        self.excludedStageTags = excludedStageTags
        self.doneTag = doneTag
    }

    public var normalizedPrefix: String {
        var value = stageTagPrefix.trimmingCharacters(in: .whitespacesAndNewlines)
        while value.hasPrefix("#") { value.removeFirst() }
        while value.hasSuffix("/") { value.removeLast() }
        return value.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    public var cacheKeyFragment: String {
        [
            normalizedPrefix,
            omitFirstStageTag ? "1" : "0",
            excludedStageTags.joined(separator: ","),
            doneTag ?? "",
        ].joined(separator: "|")
    }
}

public struct MarkdownPipelineConfig: Equatable, Sendable {
    public let mode: PipelineMode
    public let stages: [MarkdownPipelineStage]
    public let doneTitle: String
    public let tagOptions: TagPipelineOptions
    public let defaultCaptureTags: [String]
    public let initialFileContent: String?

    public init(
        mode: PipelineMode = .headings,
        stages: [MarkdownPipelineStage],
        doneTitle: String,
        tagOptions: TagPipelineOptions = TagPipelineOptions(),
        defaultCaptureTags: [String] = [],
        initialFileContent: String? = nil
    ) {
        self.mode = mode
        self.stages = stages
        self.doneTitle = doneTitle
        self.tagOptions = tagOptions
        self.defaultCaptureTags = defaultCaptureTags
        self.initialFileContent = initialFileContent
    }

    public var cacheKey: String {
        let stagePart = stages.map {
            "\($0.title)|\($0.aliases.joined(separator: ","))|\($0.tag ?? "")"
        }.joined(separator: ";")
        let capturePart = defaultCaptureTags.joined(separator: ",")
        return "\(mode.rawValue)||\(stagePart)||\(doneTitle)||\(tagOptions.cacheKeyFragment)||\(capturePart)"
    }

    public static func initialMarkdownTemplate(
        mode: PipelineMode,
        stages: [String],
        doneTitle: String,
        showDone: Bool,
        defaultSectionTitle: String
    ) -> String {
        switch mode {
        case .headings:
            var headings = stages.map { "## \($0)\n" }
            if showDone {
                headings.append("## \(doneTitle)\n")
            }
            return headings.joined(separator: "\n")
        case .tags:
            let section = defaultSectionTitle.trimmingCharacters(in: .whitespacesAndNewlines)
            return "## \(section.isEmpty ? "General" : section)\n"
        case .checklist:
            return ""
        }
    }
}

public struct MarkdownPipelineDocument: Equatable, Sendable {
    public let items: [MarkdownPipelineItem]
    public let sectionHeadings: [String]

    public init(items: [MarkdownPipelineItem], sectionHeadings: [String] = []) {
        self.items = items
        self.sectionHeadings = sectionHeadings
    }
}

/// Shared inline tag scanner that ignores code spans, wikilinks, HTML comments, and URLs.
public enum InlineTagScanner {
    public struct Match: Equatable, Sendable {
        public let range: Range<String.Index>
        public let raw: String

        public init(range: Range<String.Index>, raw: String) {
            self.range = range
            self.raw = raw
        }
    }

    private static let codeSpanRegex = try! NSRegularExpression(pattern: #"`[^`]*`"#)
    private static let wikiLinkRegex = try! NSRegularExpression(pattern: #"\[\[[^\]]+\]\]"#)
    private static let htmlCommentRegex = try! NSRegularExpression(pattern: #"<!--(?:[^-]|-(?!->))*-->"#)
    private static let urlRegex = try! NSRegularExpression(pattern: #"https?://[^\s<>()]+"#)

    private static let forbiddenBodyChars: Set<Character> = [
        "#", ",", ";", ")", "]", "}", ">", "\"", "'", "`",
        "，", "。", "；", "：", "、", "）", "】", "」", "』",
    ]

    public static func scan(in text: String) -> [Match] {
        guard text.utf8.contains(0x23 /* # */) else { return [] }
        let ignored = ignoredSpans(in: text)
        var matches: [Match] = []
        var idx = text.startIndex
        while idx < text.endIndex {
            if let skipEnd = ignored.first(where: { $0.contains(idx) })?.upperBound {
                idx = skipEnd
                continue
            }
            if text[idx] == "#" {
                let validStart = (idx == text.startIndex) || isHorizontalSpace(text[text.index(before: idx)])
                if validStart {
                    let bodyStart = text.index(after: idx)
                    if bodyStart < text.endIndex, isTagHeadChar(text[bodyStart]) {
                        var end = text.index(after: bodyStart)
                        while end < text.endIndex, isTagBodyChar(text[end]) {
                            end = text.index(after: end)
                        }
                        while end > bodyStart && text[text.index(before: end)] == "/" {
                            end = text.index(before: end)
                        }
                        if end > bodyStart {
                            let raw = String(text[idx..<end])
                            if raw.dropFirst().contains(where: { $0.isLetter || $0.isNumber }) {
                                matches.append(Match(range: idx..<end, raw: raw))
                                idx = end
                                continue
                            }
                        }
                    }
                }
            }
            idx = text.index(after: idx)
        }
        return matches
    }

    /// Removes inline `#tag` tokens (preserving code spans, wikilinks, comments, and URLs)
    /// for clean display; falls back to the original trimmed text if stripping leaves it empty.
    public static func stripInlineTags(from text: String) -> String {
        let matches = scan(in: text)
        guard !matches.isEmpty else {
            return text.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        var cleaned = text
        for match in matches.reversed() {
            removeRange(match.range, from: &cleaned)
        }
        let trimmed = cleaned.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? text.trimmingCharacters(in: .whitespacesAndNewlines) : trimmed
    }

    public static func removeRange(_ range: Range<String.Index>, from text: inout String) {
        var lower = range.lowerBound
        var upper = range.upperBound
        let hasSpaceBefore = lower > text.startIndex && isHorizontalSpace(text[text.index(before: lower)])
        let hasSpaceAfter = upper < text.endIndex && isHorizontalSpace(text[upper])

        if hasSpaceBefore && hasSpaceAfter {
            while lower > text.startIndex && isHorizontalSpace(text[text.index(before: lower)]) {
                lower = text.index(before: lower)
            }
            var collapsedEnd = upper
            while collapsedEnd < text.endIndex && isHorizontalSpace(text[collapsedEnd]) {
                collapsedEnd = text.index(after: collapsedEnd)
            }
            text.replaceSubrange(lower..<collapsedEnd, with: " ")
        } else if hasSpaceBefore {
            while lower > text.startIndex && isHorizontalSpace(text[text.index(before: lower)]) {
                lower = text.index(before: lower)
            }
            text.removeSubrange(lower..<upper)
        } else if hasSpaceAfter {
            while upper < text.endIndex && isHorizontalSpace(text[upper]) {
                upper = text.index(after: upper)
            }
            text.removeSubrange(lower..<upper)
        } else {
            text.removeSubrange(lower..<upper)
        }
    }

    private static func ignoredSpans(in text: String) -> [Range<String.Index>] {
        var hasBacktick = false
        var hasBracket = false
        var hasLT = false
        var hasColon = false
        for b in text.utf8 {
            switch b {
            case 0x60: hasBacktick = true
            case 0x5B: hasBracket = true
            case 0x3C: hasLT = true
            case 0x3A: hasColon = true
            default: break
            }
        }
        guard hasBacktick || hasBracket || hasLT || hasColon else { return [] }
        var spans: [Range<String.Index>] = []
        let ns = text as NSString
        let full = NSRange(location: 0, length: ns.length)
        if hasBacktick {
            for m in codeSpanRegex.matches(in: text, range: full) {
                if let range = Range(m.range, in: text) { spans.append(range) }
            }
        }
        if hasBracket {
            for m in wikiLinkRegex.matches(in: text, range: full) {
                if let range = Range(m.range, in: text) { spans.append(range) }
            }
        }
        if hasLT {
            for m in htmlCommentRegex.matches(in: text, range: full) {
                if let range = Range(m.range, in: text) { spans.append(range) }
            }
        }
        if hasColon {
            for m in urlRegex.matches(in: text, range: full) {
                if let range = Range(m.range, in: text) { spans.append(range) }
            }
        }
        return spans
    }

    private static func isHorizontalSpace(_ ch: Character) -> Bool {
        ch == " " || ch == "\t"
    }

    private static func isTagHeadChar(_ ch: Character) -> Bool {
        ch.isLetter || ch.isNumber || ch == "_"
    }

    private static func isTagBodyChar(_ ch: Character) -> Bool {
        !ch.isWhitespace && !forbiddenBodyChars.contains(ch)
    }
}
