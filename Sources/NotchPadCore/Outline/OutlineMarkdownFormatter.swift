import Foundation

public enum CaptureTargetDay: Int, Codable, CaseIterable, Sendable {
    case today = 0
    case tomorrow = 1
}

public struct OutlineChildDisplayLine: Identifiable, Equatable, Sendable {
    public let id: Int
    public let depth: Int
    public let text: String

    public init(id: Int, depth: Int, text: String) {
        self.id = id
        self.depth = depth
        self.text = text
    }
}

/// Converts multi-line outline capture text into clean Markdown task blocks,
/// single-line Reminders titles, and indented preview rows for inline disclosure.
public enum OutlineMarkdownFormatter {
    private static let bulletRegex = try! NSRegularExpression(pattern: #"^([-*+]|\d+[.)])[ \t]+"#)
    private static let unorderedBulletRegex = try! NSRegularExpression(pattern: #"^[-*+][ \t]+"#)
    private static let bareUnorderedBulletRegex = try! NSRegularExpression(pattern: #"^[-*+][ \t]*$"#)
    private static let checkboxRegex = try! NSRegularExpression(pattern: #"^\[([ xX])\](?=[ \t]|$)"#)
    private static let priorityRegex = try! NSRegularExpression(pattern: #"^\[#([ABCabc])\](?=[ \t]|$)"#)
    private static let keywordRegex = try! NSRegularExpression(pattern: #"^([A-Za-z][A-Za-z0-9_-]*)(?=[ \t]|$)"#)

    /// Formats captured outline text into Markdown lines ready to append to an Obsidian diary.
    public static func formatOutlineLines(
        _ rawText: String,
        defaultKeyword: String = "TODO",
        priority: TaskPriority? = nil,
        keywords: ObsidianKeywordConfig = .default
    ) -> [String] {
        let collapsed = OutlineEditorEngine.collapseSoftBreaks(rawText)
        let nonEmpty = collapsed
            .components(separatedBy: "\n")
            .map { trimTrailingWhitespace($0) }
            .filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }

        guard !nonEmpty.isEmpty else { return [] }

        let knownKeywords = keywords.openSet.union(keywords.doneSet)
        let normalizedDefault = defaultKeyword.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()

        let baseIndent = nonEmpty.map { OutlinePasteNormalizer.visualIndent(of: $0) }.min() ?? 0
        let normalizedLines = baseIndent > 0
            ? nonEmpty.map { OutlinePasteNormalizer.stripVisualIndent($0, columns: baseIndent) }
            : nonEmpty
        let depths = OutlinePasteNormalizer.computeDepths(indents: normalizedLines.map { OutlinePasteNormalizer.visualIndent(of: $0) })

        var out: [String] = []
        for (idx, line) in normalizedLines.enumerated() {
            let leadingCount = line.prefix(while: { $0 == " " || $0 == "\t" || $0 == "\u{00A0}" || $0 == "\u{3000}" }).count
            let trimmed = String(line.dropFirst(leadingCount))
            if matches(bareUnorderedBulletRegex, in: trimmed) || OutlinePasteNormalizer.isBareListPlaceholder(trimmed) { continue }
            let depth = depths[idx]
            let isChild = idx > 0 && depth > 0

            if isChild {
                let indent = String(repeating: "\t", count: depth)
                if let m = OutlinePasteNormalizer.matchLeadingMarker(in: trimmed) {
                    let rest = String(trimmed.dropFirst(m.consumedLength))
                    let canonical = m.isOrdered ? "\(m.ordinal ?? 1). " : "- "
                    out.append(indent + canonical + rest)
                } else if matches(bulletRegex, in: trimmed) {
                    out.append(indent + trimmed)
                } else {
                    out.append(indent + "- " + trimmed)
                }
                continue
            }

            let body: String = {
                if let m = OutlinePasteNormalizer.matchLeadingMarker(in: trimmed) {
                    return String(trimmed.dropFirst(m.consumedLength))
                }
                return stripFirstMatch(unorderedBulletRegex, in: trimmed) ?? trimmed
            }()
            if body.isEmpty { continue }

            // Preserve explicit checkbox marker; skip bare markers with no displayable title.
            if let boxRange = firstMatchRange(checkboxRegex, in: body) {
                let marker = String(body[boxRange])
                let after = body[boxRange.upperBound...].trimmingCharacters(in: .whitespaces)
                let withoutPriority = stripFirstMatch(priorityRegex, in: after)?.trimmingCharacters(in: .whitespaces) ?? after
                guard !MarkdownLinePrimitives.cleanDisplayTitle(withoutPriority).isEmpty else { continue }
                if let priority, !matches(priorityRegex, in: after) {
                    out.append("- \(marker) \(priority.logseqToken) \(after)")
                } else {
                    out.append("- \(marker) \(after)")
                }
                continue
            }

            // Preserve explicit recognized task keyword; skip bare keywords with no displayable title.
            if let kwRange = firstMatchRange(keywordRegex, in: body) {
                let kw = String(body[kwRange]).uppercased()
                if knownKeywords.contains(kw) {
                    let after = body[kwRange.upperBound...].trimmingCharacters(in: .whitespaces)
                    let withoutPriority = stripFirstMatch(priorityRegex, in: after)?.trimmingCharacters(in: .whitespaces) ?? after
                    guard !MarkdownLinePrimitives.cleanDisplayTitle(withoutPriority).isEmpty else { continue }
                    if let priority, !matches(priorityRegex, in: after) {
                        out.append("- \(kw) \(priority.logseqToken) \(after)")
                    } else {
                        out.append("- \(kw) \(after)")
                    }
                    continue
                }
            }

            let hasExplicitPriority = matches(priorityRegex, in: body)
            let priorityPart = (!hasExplicitPriority ? priority.map { " \($0.logseqToken)" } : nil) ?? ""
            if normalizedDefault.isEmpty {
                out.append("- \(body)")
            } else {
                out.append("- \(normalizedDefault)\(priorityPart) \(body)")
            }
        }
        return out
    }

    /// Returns `true` when editor text has at least one non-empty line beyond bare unordered bullet placeholders.
    public static func hasMeaningfulContent(_ rawText: String) -> Bool {
        let collapsed = OutlineEditorEngine.collapseSoftBreaks(rawText)
        return collapsed.components(separatedBy: "\n").contains { line in
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            return !trimmed.isEmpty
                && !matches(bareUnorderedBulletRegex, in: trimmed)
                && !OutlinePasteNormalizer.isBareListPlaceholder(trimmed)
        }
    }

    /// Collapses soft breaks and joins multiple non-empty lines with ` / ` for Apple Reminders.
    public static func normalizeSingleLineSubmission(_ rawText: String) -> String {
        let collapsed = OutlineEditorEngine.collapseSoftBreaks(rawText)
        let lines = collapsed
            .components(separatedBy: "\n")
            .map { line -> String in
                let trimmed = line.trimmingCharacters(in: .whitespaces)
                if matches(bareUnorderedBulletRegex, in: trimmed) || OutlinePasteNormalizer.isBareListPlaceholder(trimmed) { return "" }
                if let m = OutlinePasteNormalizer.matchLeadingMarker(in: trimmed) {
                    return String(trimmed.dropFirst(m.consumedLength))
                }
                return stripFirstMatch(unorderedBulletRegex, in: trimmed) ?? trimmed
            }
            .filter { !$0.isEmpty }
        return lines.joined(separator: " / ")
    }

    /// Converts raw indented Markdown child lines into clean depth-annotated display rows.
    public static func displayChildLines(_ rawChildLines: [String]) -> [OutlineChildDisplayLine] {
        guard !rawChildLines.isEmpty else { return [] }
        let nonBlank = rawChildLines.filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
        guard !nonBlank.isEmpty else { return [] }

        let minIndent = nonBlank.map { MarkdownLinePrimitives.visualIndent(of: $0) }.min() ?? 0
        var out: [OutlineChildDisplayLine] = []
        for (idx, line) in nonBlank.enumerated() {
            let indent = MarkdownLinePrimitives.visualIndent(of: line)
            let relative = max(0, indent - minIndent)
            let depth = min(4, relative / 2)
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            let withoutBullet = stripFirstMatch(bulletRegex, in: trimmed) ?? trimmed
            let cleaned = MarkdownLinePrimitives.cleanEditableTitle(withoutBullet)
            guard !cleaned.isEmpty else { continue }
            out.append(OutlineChildDisplayLine(id: idx, depth: depth, text: cleaned))
        }
        return out
    }

    private static let markdownLinkRegex = try! NSRegularExpression(pattern: #"\[([^\]]+)\]\(([^)]+)\)"#)
    private static let wikiLinkAliasRegex = try! NSRegularExpression(pattern: #"\[\[([^|\]]+)\|([^\]]+)\]\]"#)
    private static let wikiLinkSimpleRegex = try! NSRegularExpression(pattern: #"\[\[([^\]]+)\]\]"#)

    /// Returns `true` when a single block's rendered text is long enough to warrant inline expand/collapse.
    /// Counts newlines directly, collapses Markdown/WikiLinks to visible label text, and weights CJK/fullwidth scalars as 2.
    public static func isLongSingleBlock(_ text: String, weightedThreshold: Int = 86) -> Bool {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return false }
        if trimmed.contains("\n") { return true }
        var visible = MarkdownLinePrimitives.cleanDisplayTitle(trimmed)
        let ns1 = visible as NSString
        visible = markdownLinkRegex.stringByReplacingMatches(in: visible, range: NSRange(location: 0, length: ns1.length), withTemplate: "$1")
        let ns2 = visible as NSString
        visible = wikiLinkAliasRegex.stringByReplacingMatches(in: visible, range: NSRange(location: 0, length: ns2.length), withTemplate: "$2")
        let ns3 = visible as NSString
        visible = wikiLinkSimpleRegex.stringByReplacingMatches(in: visible, range: NSRange(location: 0, length: ns3.length), withTemplate: "$1")

        var weight = 0
        for scalar in visible.unicodeScalars {
            weight += scalar.value > 0x2E7F ? 2 : 1
            if weight >= weightedThreshold {
                return true
            }
        }
        return false
    }

    private static func trimTrailingWhitespace(_ line: String) -> String {
        var s = line
        while let last = s.last, last == " " || last == "\t" {
            s.removeLast()
        }
        return s
    }

    private static func matches(_ regex: NSRegularExpression, in text: String) -> Bool {
        let ns = text as NSString
        return regex.firstMatch(in: text, range: NSRange(location: 0, length: ns.length)) != nil
    }

    private static func firstMatchRange(_ regex: NSRegularExpression, in text: String) -> Range<String.Index>? {
        let ns = text as NSString
        guard let m = regex.firstMatch(in: text, range: NSRange(location: 0, length: ns.length)) else { return nil }
        return Range(m.range, in: text)
    }

    private static func stripFirstMatch(_ regex: NSRegularExpression, in text: String) -> String? {
        guard let range = firstMatchRange(regex, in: text) else { return nil }
        return String(text[range.upperBound...])
    }
}
