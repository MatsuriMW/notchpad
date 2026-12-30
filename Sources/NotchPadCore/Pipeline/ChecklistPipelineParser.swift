import Foundation

/// Flat checklist parser and in-place `- [ ]` / `- [x]` mutator for monthly journals and plain task notes.
public enum ChecklistPipelineParser {
    public static func parse(text: String, filePath: String) -> [MarkdownPipelineItem] {
        let split = MarkdownLinePrimitives.splitLines(text)
        guard !split.lines.isEmpty else { return [] }
        let fmEnd = MarkdownLinePrimitives.frontmatterEndIndex(in: split.lines)
        let codeLines = MarkdownLinePrimitives.fencedCodeLineMask(in: split.lines)

        var items: [MarkdownPipelineItem] = []
        var currentSection: String?
        var idx = fmEnd + 1
        while idx < split.lines.count {
            if codeLines[idx] {
                idx += 1
                continue
            }
            let rawLine = split.lines[idx]
            if let heading = MarkdownLinePrimitives.matchHeading(rawLine), heading.level == 2 {
                let trimmed = heading.text.trimmingCharacters(in: .whitespacesAndNewlines)
                currentSection = trimmed.isEmpty ? nil : trimmed
                idx += 1
                continue
            }
            guard MarkdownLinePrimitives.visualIndent(of: rawLine) == 0,
                  let bullet = MarkdownLinePrimitives.matchBullet(rawLine)
            else {
                idx += 1
                continue
            }

            var body = bullet.body
            var checked = false
            if let box = MarkdownLinePrimitives.matchCheckbox(body) {
                checked = box.done
                body = box.remainder
            }

            let childLines = MarkdownLinePrimitives.extractChildLines(in: split.lines, parentIndex: idx)
            let childCount = childLines.count

            let trimmedBody = body.trimmingCharacters(in: .whitespaces)
            if trimmedBody == "---" || MarkdownLinePrimitives.isPureMediaEmbed(body) {
                idx += 1 + childCount
                continue
            }

            let editable = MarkdownLinePrimitives.cleanEditableTitle(body)
            let clean = MarkdownLinePrimitives.cleanDisplayTitle(body)
            if !clean.isEmpty {
                let tags = InlineTagScanner.scan(in: editable).map(\.raw)
                items.append(MarkdownPipelineItem(
                    id: "\(filePath):\(idx)",
                    filePath: filePath,
                    lineIndex: idx,
                    stageIndex: checked ? nil : 0,
                    isDone: checked,
                    title: clean,
                    rawTitle: editable,
                    childLineCount: childCount,
                    childLines: childLines,
                    rawLine: rawLine,
                    sectionTitle: currentSection,
                    tags: tags
                ))
            }
            idx += 1 + childCount
        }
        return items
    }

    public static func appendItem(
        to text: String,
        title: String
    ) -> Result<String, MarkdownPipelineError> {
        let sanitized = MarkdownLinePrimitives.sanitizeSingleLine(title)
        guard !sanitized.isEmpty else { return .failure(.emptyTitle) }
        return appendOutline(to: text, rawText: "- \(sanitized)").map(\.updated)
    }

    public static func appendOutline(
        to text: String,
        rawText: String
    ) -> Result<(updated: String, addedCount: Int), MarkdownPipelineError> {
        var block = OutlineMarkdownFormatter.formatOutlineLines(rawText, defaultKeyword: "")
        guard !block.isEmpty else { return .failure(.emptyTitle) }

        block = block.map { line in
            guard MarkdownLinePrimitives.visualIndent(of: line) == 0,
                  let bullet = MarkdownLinePrimitives.matchBullet(line),
                  MarkdownLinePrimitives.matchCheckbox(bullet.body) == nil
            else { return line }
            return "\(bullet.prefix)[ ] \(bullet.body)"
        }

        let addedCount = max(1, block.filter { MarkdownLinePrimitives.visualIndent(of: $0) == 0 }.count)
        var split = MarkdownLinePrimitives.splitLines(text)
        let trailing = text.isEmpty ? "\n" : (split.hasTrailingNewline ? "" : "\n")
        let insertIdx = lastNonEmptyIndex(in: split.lines).map { $0 + 1 } ?? split.lines.count
        split.lines.insert(contentsOf: block, at: insertIdx)
        return .success((split.joined(fallbackTrailing: trailing), addedCount))
    }

    public static func toggleDone(
        in text: String,
        lineIndex: Int,
        expectedRawLine: String,
        toDone: Bool
    ) -> Result<String, MarkdownPipelineError> {
        var split = MarkdownLinePrimitives.splitLines(text)
        guard let targetIndex = MarkdownLinePrimitives.locateTargetLine(
            in: split,
            lineIndex: lineIndex,
            expectedRawLine: expectedRawLine
        ) else {
            return .failure(.lineChanged)
        }
        guard let bullet = MarkdownLinePrimitives.matchBullet(split.lines[targetIndex]) else {
            return .failure(.lineChanged)
        }

        if let boxRange = bullet.body.range(of: #"^\[([ xX])\](?=[ \t]|$)"#, options: .regularExpression) {
            split.lines[targetIndex] = bullet.prefix + (toDone ? "[x]" : "[ ]") + String(bullet.body[boxRange.upperBound...])
        } else {
            split.lines[targetIndex] = bullet.prefix + (toDone ? "[x] " : "[ ] ") + bullet.body
        }
        return .success(split.joined())
    }

    private static func lastNonEmptyIndex(in lines: [String]) -> Int? {
        var idx = lines.count - 1
        while idx >= 0 {
            if !lines[idx].trimmingCharacters(in: .whitespaces).isEmpty {
                return idx
            }
            idx -= 1
        }
        return nil
    }
}
