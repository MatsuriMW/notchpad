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
    public static func splitLines(_ text: String) -> MarkdownSplitLines {
        let sep = text.contains("\r\n") ? "\r\n" : "\n"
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
        guard let range = line.range(of: #"^(#{1,6})[ \t]+(.+)$"#, options: .regularExpression) else {
            return nil
        }
        let matched = String(line[range])
        let level = matched.prefix(while: { $0 == "#" }).count
        let afterHashes = matched.dropFirst(level).trimmingCharacters(in: .whitespaces)
        let cleaned = afterHashes.replacingOccurrences(of: #"[ \t]+#+$"#, with: "", options: .regularExpression)
        guard !cleaned.isEmpty else { return nil }
        return (level, cleaned)
    }

    public static func matchBullet(_ line: String) -> (prefix: String, body: String)? {
        guard let range = line.range(of: #"^[ \t]*[-*][ \t]+"#, options: .regularExpression) else {
            return nil
        }
        return (String(line[range]), String(line[range.upperBound...]))
    }

    public static func matchCheckbox(_ body: String) -> (done: Bool, remainder: String)? {
        guard let range = body.range(of: #"^\[([ xX])\](?=[ \t]|$)"#, options: .regularExpression) else {
            return nil
        }
        let token = body[range]
        let done = token.contains("x") || token.contains("X")
        return (done, String(body[range.upperBound...]))
    }

    /// Preserves contiguous trailing HTML comments (e.g. `<!-- ... -->`) and Obsidian block IDs (`^id`).
    public static func extractTrailingMetadata(from content: String) -> String {
        guard let range = content.range(
            of: #"(?:[ \t]+(?:<!--(?:[^-]|-(?!->))*-->|\^[A-Za-z0-9_-]+))+[ \t]*$"#,
            options: .regularExpression
        ) else {
            return ""
        }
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

    public static func cleanDisplayTitle(_ raw: String) -> String {
        var s = cleanEditableTitle(raw)
        s = s.replacingOccurrences(of: #"<!--.*?-->"#, with: "", options: .regularExpression)
        s = s.replacingOccurrences(of: #"\[\[[^\]|]+\|([^\]]+)\]\]"#, with: "$1", options: .regularExpression)
        s = s.replacingOccurrences(of: #"\[\[([^\]]+)\]\]"#, with: "$1", options: .regularExpression)
        return s.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
