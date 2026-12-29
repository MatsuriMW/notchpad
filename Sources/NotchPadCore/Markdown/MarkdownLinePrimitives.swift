import Foundation

public struct MarkdownSplitLines: Equatable, Sendable {
    public var lines: [String]
    public var separator: String
    public var hasTrailingNewline: Bool

    public init(lines: [String], separator: String, hasTrailingNewline: Bool) {
        self.lines = lines
        self.separator = separator
        self.hasTrailingNewline = hasTrailingNewline
    }

    public func joined(fallbackTrailing: String = "") -> String {
        let trailing = hasTrailingNewline ? separator : fallbackTrailing
        return lines.joined(separator: separator) + trailing
    }
}

/// Shared Markdown line-level primitives used by ObsidianTaskParser, MarkdownPipelineParser, and PinnedMarkdownParser.
public enum MarkdownLinePrimitives {
    private static let trailingMetadataRegex = try! NSRegularExpression(
        pattern: #"(?:[ \t]+(?:<!--(?:[^-]|-(?!->))*-->|\^[A-Za-z0-9_-]+))+[ \t]*$"#
    )
    private static let htmlCommentRegex = try! NSRegularExpression(pattern: #"<!--.*?-->"#)
    private static let wikiAliasRegex = try! NSRegularExpression(pattern: #"\[\[[^\]|]+\|([^\]]+)\]\]"#)
    private static let wikiPlainRegex = try! NSRegularExpression(pattern: #"\[\[([^\]]+)\]\]"#)
    private static let pureMediaEmbedRegex = try! NSRegularExpression(
        pattern: #"^(?:!\[\[[^\]\r\n]+\]\]|!\[[^\]\r\n]*\]\([^)\r\n]+\))(?:\s+(?:!\[\[[^\]\r\n]+\]\]|!\[[^\]\r\n]*\]\([^)\r\n]+\)))*$"#
    )

    public static func splitLines(_ text: String) -> MarkdownSplitLines {
        let sep = (text.utf8.contains(0x0D) && text.contains("\r\n")) ? "\r\n" : "\n"
        var hasTrailing = false
        var body = text
        if body.hasSuffix(sep) {
            hasTrailing = true
            body.removeLast(sep.count)
        }
        let lines = body.isEmpty ? [] : body.components(separatedBy: sep)
        return MarkdownSplitLines(lines: lines, separator: sep, hasTrailingNewline: hasTrailing)
    }

    /// Optimistic line lookup: prefers exact `lineIndex`, else falls back only when `expectedRawLine` is unique.
    public static func locateTargetLine(
        in split: MarkdownSplitLines,
        lineIndex: Int,
        expectedRawLine: String
    ) -> Int? {
        if split.lines.indices.contains(lineIndex), split.lines[lineIndex] == expectedRawLine {
            return lineIndex
        }
        let matches = split.lines.enumerated().compactMap { $0.element == expectedRawLine ? $0.offset : nil }
        return matches.count == 1 ? matches[0] : nil
    }

    public static func frontmatterEndIndex(in lines: [String]) -> Int {
        guard let first = lines.first, first.trimmingCharacters(in: .whitespaces) == "---" else {
            return -1
        }
        for idx in 1..<lines.count {
            let trimmed = lines[idx].trimmingCharacters(in: .whitespaces)
            if trimmed == "---" || trimmed == "..." {
                return idx
            }
        }
        return -1
    }

    public static func fencedCodeLineMask(in lines: [String]) -> [Bool] {
        var mask = Array(repeating: false, count: lines.count)
        var inFence = false
        for (idx, line) in lines.enumerated() {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.hasPrefix("```") || trimmed.hasPrefix("~~~") {
                mask[idx] = true
                inFence.toggle()
                continue
            }
            if inFence { mask[idx] = true }
        }
        return mask
    }

    public static func visualIndent(of line: String) -> Int {
        var count = 0
        for ch in line {
            if ch == " " { count += 1 }
            else if ch == "\t" { count += 4 }
            else { break }
        }
        return count
    }

    public static func stripVisualIndent(_ line: String, columns: Int) -> String {
        var remaining = columns
        var idx = line.startIndex
        while idx < line.endIndex && remaining > 0 {
            let ch = line[idx]
            if ch == "\t" {
                remaining -= 4
                idx = line.index(after: idx)
            } else if ch == " " {
                remaining -= 1
                idx = line.index(after: idx)
            } else {
                break
            }
        }
        return String(line[idx...])
    }

    public static func extractChildLines(in lines: [String], parentIndex: Int, limit: Int? = nil) -> [String] {
        guard lines.indices.contains(parentIndex) else { return [] }
        let parentIndent = visualIndent(of: lines[parentIndex])
        let upperBound = min(limit ?? lines.count, lines.count)
        var children: [String] = []
        var idx = parentIndex + 1
        while idx < upperBound {
            let line = lines[idx]
            if line.trimmingCharacters(in: .whitespaces).isEmpty {
                break
            }
            if visualIndent(of: line) > parentIndent {
                children.append(line)
                idx += 1
            } else {
                break
            }
        }
        return children
    }

    public static func countChildLines(in lines: [String], parentIndex: Int, limit: Int? = nil) -> Int {
        extractChildLines(in: lines, parentIndex: parentIndex, limit: limit).count
    }

    public static func matchHeading(_ line: String) -> (level: Int, text: String)? {
        let utf8 = line.utf8
        guard let first = utf8.first, first == 0x23 /* # */ else { return nil }
        var i = utf8.startIndex
        var level = 0
        while i < utf8.endIndex && utf8[i] == 0x23 {
            level += 1
            if level > 6 { return nil }
            i = utf8.index(after: i)
        }
        guard i < utf8.endIndex, utf8[i] == 0x20 || utf8[i] == 0x09 else { return nil }
        while i < utf8.endIndex && (utf8[i] == 0x20 || utf8[i] == 0x09) {
            i = utf8.index(after: i)
        }
        var end = utf8.endIndex
        while end > i {
            let prev = utf8.index(before: end)
            if utf8[prev] == 0x20 || utf8[prev] == 0x09 {
                end = prev
            } else {
                break
            }
        }
        guard i < end else { return nil }
        // Strip optional ATX closing hashes preceded by space/tab: `[ \t]+#+$`
        var trimEnd = end
        while trimEnd > i && utf8[utf8.index(before: trimEnd)] == 0x23 {
            trimEnd = utf8.index(before: trimEnd)
        }
        if trimEnd < end && trimEnd > i {
            var beforeHashes = trimEnd
            while beforeHashes > i && (utf8[utf8.index(before: beforeHashes)] == 0x20 || utf8[utf8.index(before: beforeHashes)] == 0x09) {
                beforeHashes = utf8.index(before: beforeHashes)
            }
            if beforeHashes < trimEnd {
                end = beforeHashes
            }
        }
        guard i < end else { return nil }
        return (level, String(decoding: utf8[i..<end], as: UTF8.self))
    }

    public static func matchBullet(_ line: String) -> (prefix: String, body: String)? {
        let utf8 = line.utf8
        var i = utf8.startIndex
        while i < utf8.endIndex && (utf8[i] == 0x20 || utf8[i] == 0x09) {
            i = utf8.index(after: i)
        }
        guard i < utf8.endIndex else { return nil }
        let bullet = utf8[i]
        guard bullet == 0x2D /* - */ || bullet == 0x2A /* * */ else { return nil }
        i = utf8.index(after: i)
        guard i < utf8.endIndex, utf8[i] == 0x20 || utf8[i] == 0x09 else { return nil }
        while i < utf8.endIndex && (utf8[i] == 0x20 || utf8[i] == 0x09) {
            i = utf8.index(after: i)
        }
        let prefix = String(decoding: utf8[utf8.startIndex..<i], as: UTF8.self)
        let body = String(decoding: utf8[i..<utf8.endIndex], as: UTF8.self)
        return (prefix, body)
    }

    public static func matchCheckbox(_ body: String) -> (done: Bool, remainder: String)? {
        let utf8 = body.utf8
        guard utf8.count >= 3 else { return nil }
        let i0 = utf8.startIndex
        let i1 = utf8.index(after: i0)
        let i2 = utf8.index(after: i1)
        guard utf8[i0] == 0x5B /* [ */, utf8[i2] == 0x5D /* ] */ else { return nil }
        let done: Bool
        switch utf8[i1] {
        case 0x20: done = false
        case 0x78, 0x58: done = true
        default: return nil
        }
        let after = utf8.index(after: i2)
        if after < utf8.endIndex {
            let next = utf8[after]
            guard next == 0x20 || next == 0x09 else { return nil }
        }
        return (done, String(decoding: utf8[after..<utf8.endIndex], as: UTF8.self))
    }

    /// Preserves contiguous trailing HTML comments (e.g. `<!-- ... -->`) and Obsidian block IDs (`^id`).
    public static func extractTrailingMetadata(from content: String) -> String {
        let utf8 = content.utf8
        guard utf8.contains(0x5E /* ^ */) || content.contains("-->") else {
            return ""
        }
        let ns = content as NSString
        guard let m = trailingMetadataRegex.firstMatch(in: content, range: NSRange(location: 0, length: ns.length)),
              let range = Range(m.range, in: content)
        else { return "" }
        return String(content[range])
    }

    public static func sanitizeSingleLine(_ raw: String) -> String {
        raw.replacingOccurrences(of: "\r\n", with: " ")
            .replacingOccurrences(of: "\n", with: " ")
            .replacingOccurrences(of: "\r", with: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    public static func cleanEditableTitle(_ raw: String) -> String {
        var s = raw
        let trailing = extractTrailingMetadata(from: s)
        if !trailing.isEmpty, s.hasSuffix(trailing) {
            s.removeLast(trailing.count)
        }
        return s.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    public static func cleanDisplayTitle(fromEditable editable: String) -> String {
        let hasComment = editable.contains("<!--")
        let hasWiki = editable.contains("[[")
        if !hasComment && !hasWiki {
            return editable
        }
        var s = editable
        if hasComment {
            let ns = s as NSString
            s = htmlCommentRegex.stringByReplacingMatches(in: s, range: NSRange(location: 0, length: ns.length), withTemplate: "")
        }
        if hasWiki {
            let ns1 = s as NSString
            s = wikiAliasRegex.stringByReplacingMatches(in: s, range: NSRange(location: 0, length: ns1.length), withTemplate: "$1")
            let ns2 = s as NSString
            s = wikiPlainRegex.stringByReplacingMatches(in: s, range: NSRange(location: 0, length: ns2.length), withTemplate: "$1")
        }
        return s.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    public static func cleanDisplayTitle(_ raw: String) -> String {
        cleanDisplayTitle(fromEditable: cleanEditableTitle(raw))
    }

    /// Returns `true` when the line body contains only Obsidian embeds (`![[...]]`) or Markdown images (`![...](...)`).
    public static func isPureMediaEmbed(_ text: String) -> Bool {
        guard text.contains("![") else { return false }
        let candidate = cleanEditableTitle(text)
        guard !candidate.isEmpty else { return false }
        let ns = candidate as NSString
        return pureMediaEmbedRegex.firstMatch(in: candidate, range: NSRange(location: 0, length: ns.length)) != nil
    }
}
