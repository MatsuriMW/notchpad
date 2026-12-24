import Foundation

public struct MarkdownPipelineStage: Equatable, Sendable {
    public let title: String
    public let aliases: [String]

    public init(title: String, aliases: [String] = []) {
        self.title = title
        self.aliases = aliases
    }

    public func matches(heading: String) -> Bool {
        let key = heading.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !key.isEmpty else { return false }
        if title.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() == key {
            return true
        }
        return aliases.contains { $0.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() == key }
    }
}

public struct MarkdownPipelineItem: Identifiable, Equatable, Sendable {
    public let id: String
    public let filePath: String
    public let lineIndex: Int
    public var stageIndex: Int?
    public var isDone: Bool
    public var title: String
    public var rawTitle: String
    public let childLineCount: Int
    public var rawLine: String

    public init(
        id: String,
        filePath: String,
        lineIndex: Int,
        stageIndex: Int?,
        isDone: Bool,
        title: String,
        rawTitle: String,
        childLineCount: Int = 0,
        rawLine: String
    ) {
        self.id = id
        self.filePath = filePath
        self.lineIndex = lineIndex
        self.stageIndex = stageIndex
        self.isDone = isDone
        self.title = title
        self.rawTitle = rawTitle
        self.childLineCount = childLineCount
        self.rawLine = rawLine
    }
}

public enum MarkdownPipelineError: Error, Equatable, Sendable {
    case lineChanged
    case emptyTitle
    case fileUnreadable(String)
    case writeFailed(String)

    public var localizedMessage: String {
        switch self {
        case .lineChanged: return "原文已变更，未写入"
        case .emptyTitle: return "内容不能为空"
        case .fileUnreadable(let m): return "读不到文件：\(m)"
        case .writeFailed(let m): return "写入失败：\(m)"
        }
    }
}

public enum MarkdownPipelineParser {
    private enum SectionKind: Equatable {
        case preamble
        case stage(Int)
        case done
        case ignored
    }

    private struct SectionRange {
        var kind: SectionKind
        var headingLineIndex: Int?
        var bodyStart: Int
        var bodyEnd: Int // exclusive
    }

    private struct SplitResult {
        var lines: [String]
        var separator: String
        var hasTrailingNewline: Bool
    }

    public static func parse(
        text: String,
        filePath: String,
        stages: [MarkdownPipelineStage],
        doneTitle: String
    ) -> [MarkdownPipelineItem] {
        let split = splitLines(text)
        let sections = analyzeSections(lines: split.lines, stages: stages, doneTitle: doneTitle)
        let hasMatchedHeading = sections.contains {
            switch $0.kind {
            case .stage, .done: return true
            default: return false
            }
        }
        let codeLines = fencedCodeLineMask(in: split.lines)
        let fmEnd = frontmatterEndIndex(in: split.lines)

        var items: [MarkdownPipelineItem] = []
        for section in sections {
            let resolvedStage: Int?
            let forceDone: Bool
            switch section.kind {
            case .stage(let idx):
                resolvedStage = idx
                forceDone = false
            case .done:
                resolvedStage = nil
                forceDone = true
            case .preamble:
                resolvedStage = stages.isEmpty ? nil : 0
                forceDone = false
            case .ignored:
                if hasMatchedHeading {
                    continue
                }
                resolvedStage = stages.isEmpty ? nil : 0
                forceDone = false
            }

            var idx = max(section.bodyStart, fmEnd + 1)
            while idx < section.bodyEnd {
                if codeLines[idx] {
                    idx += 1
                    continue
                }
                let rawLine = split.lines[idx]
                guard visualIndent(of: rawLine) == 0,
                      let bullet = matchBullet(rawLine)
                else {
                    idx += 1
                    continue
                }

                var body = bullet.body
                var checked = false
                if let box = matchCheckbox(body) {
                    checked = box.done
                    body = box.remainder
                }

                let editable = ObsidianTaskParser.cleanEditableTitle(body)
                let clean = ObsidianTaskParser.cleanDisplayTitle(body)
                let childCount = countChildLines(in: split.lines, parentIndex: idx, limit: section.bodyEnd)
                if !clean.isEmpty {
                    let isDone = forceDone || checked
                    items.append(MarkdownPipelineItem(
                        id: "\(filePath):\(idx)",
                        filePath: filePath,
                        lineIndex: idx,
                        stageIndex: isDone ? nil : resolvedStage,
                        isDone: isDone,
                        title: clean,
                        rawTitle: editable,
                        childLineCount: childCount,
                        rawLine: rawLine
                    ))
                }
                idx += 1 + childCount
            }
        }
        return items
    }

    public static func appendItem(
        to text: String,
        title: String,
        stageIndex: Int,
        stages: [MarkdownPipelineStage],
        doneTitle: String
    ) -> Result<String, MarkdownPipelineError> {
        let sanitized = sanitizeSingleLine(title)
        guard !sanitized.isEmpty else { return .failure(.emptyTitle) }

        var split = splitLines(text)
        let trailing = split.hasTrailingNewline ? split.separator : (text.isEmpty ? "\n" : "")
        let sections = analyzeSections(lines: split.lines, stages: stages, doneTitle: doneTitle)
        let hasMatchedHeading = sections.contains {
            switch $0.kind {
            case .stage, .done: return true
            default: return false
            }
        }

        if let targetSection = sections.first(where: { $0.kind == .stage(stageIndex) }) {
            let useCheckbox = sectionUsesCheckboxes(lines: split.lines, section: targetSection)
            let newLine = useCheckbox ? "- [ ] \(sanitized)" : "- \(sanitized)"
            insertBlock([newLine], into: &split.lines, section: targetSection)
            return .success(join(split, fallbackTrailing: trailing))
        }

        if !hasMatchedHeading && stageIndex == 0 && hasFlatBullets(in: split.lines) {
            let useCheckbox = flatBulletsUseCheckboxes(in: split.lines)
            let newLine = useCheckbox ? "- [ ] \(sanitized)" : "- \(sanitized)"
            let insertIdx = lastNonEmptyIndex(in: split.lines, range: 0..<split.lines.count).map { $0 + 1 } ?? split.lines.count
            split.lines.insert(newLine, at: insertIdx)
            return .success(join(split, fallbackTrailing: trailing))
        }

        guard stages.indices.contains(stageIndex) else {
            return .failure(.writeFailed("阶段不存在"))
        }
        let headingTitle = stages[stageIndex].title
        let newLine = "- \(sanitized)"
        let useTrailing = text.isEmpty ? "\n" : (split.hasTrailingNewline ? split.separator : "")
        insertNewSection(
            heading: headingTitle,
            block: [newLine],
            into: &split.lines,
            sections: sections,
            beforePredicate: { kind in
                switch kind {
                case .stage(let i): return i > stageIndex
                case .done: return true
                default: return false
                }
            }
        )
        return .success(join(split, fallbackTrailing: useTrailing))
    }

    public static func moveItem(
        in text: String,
        lineIndex: Int,
        expectedRawLine: String,
        toStageIndex: Int?,
        toDone: Bool,
        stages: [MarkdownPipelineStage],
        doneTitle: String
    ) -> Result<String, MarkdownPipelineError> {
        var split = splitLines(text)
        guard let targetIndex = locateTargetLine(in: split, lineIndex: lineIndex, expectedRawLine: expectedRawLine) else {
            return .failure(.lineChanged)
        }

        let sections = analyzeSections(lines: split.lines, stages: stages, doneTitle: doneTitle)
        let hasMatchedHeading = sections.contains {
            switch $0.kind {
            case .stage, .done: return true
            default: return false
            }
        }
        let hasDoneHeading = sections.contains { $0.kind == .done }
        let currentSection = sections.first { targetIndex >= $0.bodyStart && targetIndex < $0.bodyEnd }
        let limit = currentSection?.bodyEnd ?? split.lines.count
        let childCount = countChildLines(in: split.lines, parentIndex: targetIndex, limit: limit)

        var block = Array(split.lines[targetIndex..<(targetIndex + 1 + childCount)])

        if toDone {
            if !hasMatchedHeading && !hasDoneHeading {
                block[0] = rewriteCheckbox(in: block[0], done: true, forceCheckbox: true)
                split.lines[targetIndex] = block[0]
                return .success(join(split, fallbackTrailing: ""))
            }
            block[0] = rewriteCheckbox(in: block[0], done: true, forceCheckbox: false)
            split.lines.removeSubrange(targetIndex..<(targetIndex + 1 + childCount))
            let updatedSections = analyzeSections(lines: split.lines, stages: stages, doneTitle: doneTitle)
            if let doneSection = updatedSections.first(where: { $0.kind == .done }) {
                if sectionUsesCheckboxes(lines: split.lines, section: doneSection) {
                    block[0] = rewriteCheckbox(in: block[0], done: true, forceCheckbox: true)
                }
                insertBlock(block, into: &split.lines, section: doneSection)
            } else {
                insertNewSection(
                    heading: doneTitle,
                    block: block,
                    into: &split.lines,
                    sections: updatedSections,
                    beforePredicate: { _ in false }
                )
            }
            return .success(join(split, fallbackTrailing: ""))
        }

        let destStage = toStageIndex ?? 0
        guard stages.indices.contains(destStage) else {
            return .failure(.writeFailed("目标阶段不存在"))
        }
        block[0] = rewriteCheckbox(in: block[0], done: false, forceCheckbox: false)

        let alreadyInDest: Bool
        switch currentSection?.kind {
        case .stage(let currentStage):
            alreadyInDest = (currentStage == destStage)
        case .preamble:
            alreadyInDest = !hasMatchedHeading && destStage == 0
        default:
            alreadyInDest = false
        }

        if alreadyInDest {
            split.lines[targetIndex] = block[0]
            return .success(join(split, fallbackTrailing: ""))
        }

        split.lines.removeSubrange(targetIndex..<(targetIndex + 1 + childCount))
        let updatedSections = analyzeSections(lines: split.lines, stages: stages, doneTitle: doneTitle)
        if let destSection = updatedSections.first(where: { $0.kind == .stage(destStage) }) {
            if sectionUsesCheckboxes(lines: split.lines, section: destSection) {
                block[0] = rewriteCheckbox(in: block[0], done: false, forceCheckbox: true)
            }
            insertBlock(block, into: &split.lines, section: destSection)
        } else if !hasMatchedHeading && destStage == 0 {
            let insertIdx = lastNonEmptyIndex(in: split.lines, range: 0..<split.lines.count).map { $0 + 1 } ?? split.lines.count
            split.lines.insert(contentsOf: block, at: insertIdx)
        } else {
            insertNewSection(
                heading: stages[destStage].title,
                block: block,
                into: &split.lines,
                sections: updatedSections,
                beforePredicate: { kind in
                    switch kind {
                    case .stage(let i): return i > destStage
                    case .done: return true
                    default: return false
                    }
                }
            )
        }
        return .success(join(split, fallbackTrailing: ""))
    }

    public static func updateTitle(
        in text: String,
        lineIndex: Int,
        expectedRawLine: String,
        newTitle: String
    ) -> Result<String, MarkdownPipelineError> {
        let sanitized = sanitizeSingleLine(newTitle)
        guard !sanitized.isEmpty else { return .failure(.emptyTitle) }

        var split = splitLines(text)
        guard let targetIndex = locateTargetLine(in: split, lineIndex: lineIndex, expectedRawLine: expectedRawLine) else {
            return .failure(.lineChanged)
        }

        let original = split.lines[targetIndex]
        guard let bullet = matchBullet(original) else { return .failure(.lineChanged) }
        var prefix = bullet.prefix
        var rest = bullet.body

        if let boxRange = rest.range(of: #"^\[([ xX])\](?=[ \t]|$)"#, options: .regularExpression) {
            prefix += String(rest[boxRange])
            let afterBox = String(rest[boxRange.upperBound...])
            let lead = String(afterBox.prefix(while: { $0 == " " || $0 == "\t" }))
            prefix += lead.isEmpty ? " " : lead
            rest = String(afterBox.dropFirst(lead.count))
        }

        let trailingMeta = extractTrailingMetadata(from: rest)
        split.lines[targetIndex] = prefix + sanitized + trailingMeta
        return .success(join(split, fallbackTrailing: ""))
    }

    public static func deleteItem(
        in text: String,
        lineIndex: Int,
        expectedRawLine: String
    ) -> Result<String, MarkdownPipelineError> {
        var split = splitLines(text)
        guard let targetIndex = locateTargetLine(in: split, lineIndex: lineIndex, expectedRawLine: expectedRawLine) else {
            return .failure(.lineChanged)
        }
        let childCount = countChildLines(in: split.lines, parentIndex: targetIndex, limit: split.lines.count)
        split.lines.removeSubrange(targetIndex..<(targetIndex + 1 + childCount))
        if split.lines.isEmpty {
            return .success("")
        }
        return .success(join(split, fallbackTrailing: ""))
    }

    // MARK: - Helpers

    private static func analyzeSections(
        lines: [String],
        stages: [MarkdownPipelineStage],
        doneTitle: String
    ) -> [SectionRange] {
        guard !lines.isEmpty else { return [] }
        let fmEnd = frontmatterEndIndex(in: lines)
        let codeLines = fencedCodeLineMask(in: lines)
        let doneKey = doneTitle.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()

        var sections: [SectionRange] = []
        var currentKind: SectionKind = .preamble
        var currentHeadingIdx: Int?
        var currentBodyStart = fmEnd + 1

        for idx in (fmEnd + 1)..<lines.count {
            if codeLines[idx] { continue }
            guard let heading = matchHeading(lines[idx]) else { continue }

            let nextKind: SectionKind
            if let stageIdx = stages.firstIndex(where: { $0.matches(heading: heading.text) }) {
                nextKind = .stage(stageIdx)
            } else if !doneKey.isEmpty && heading.text.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() == doneKey {
                nextKind = .done
            } else if heading.level == 1 && currentKind == .preamble && currentHeadingIdx == nil {
                continue
            } else {
                nextKind = .ignored
            }

            if currentBodyStart < idx || currentHeadingIdx != nil {
                sections.append(SectionRange(
                    kind: currentKind,
                    headingLineIndex: currentHeadingIdx,
                    bodyStart: currentBodyStart,
                    bodyEnd: idx
                ))
            }
            currentKind = nextKind
            currentHeadingIdx = idx
            currentBodyStart = idx + 1
        }

        sections.append(SectionRange(
            kind: currentKind,
            headingLineIndex: currentHeadingIdx,
            bodyStart: currentBodyStart,
            bodyEnd: lines.count
        ))
        return sections
    }

    private static func insertBlock(_ block: [String], into lines: inout [String], section: SectionRange) {
        let insertIdx: Int
        if let lastNonEmpty = lastNonEmptyIndex(in: lines, range: section.bodyStart..<section.bodyEnd) {
            insertIdx = lastNonEmpty + 1
        } else {
            insertIdx = section.bodyStart
        }
        lines.insert(contentsOf: block, at: insertIdx)
    }

    private static func insertNewSection(
        heading: String,
        block: [String],
        into lines: inout [String],
        sections: [SectionRange],
        beforePredicate: (SectionKind) -> Bool
    ) {
        var sectionLines = ["## \(heading)"] + block
        if let target = sections.first(where: { $0.headingLineIndex != nil && beforePredicate($0.kind) }),
           let insertAt = target.headingLineIndex {
            if insertAt > 0 && !lines[insertAt - 1].trimmingCharacters(in: .whitespaces).isEmpty {
                sectionLines.insert("", at: 0)
            }
            sectionLines.append("")
            lines.insert(contentsOf: sectionLines, at: insertAt)
        } else {
            if let last = lines.last, !last.trimmingCharacters(in: .whitespaces).isEmpty {
                sectionLines.insert("", at: 0)
            }
            lines.append(contentsOf: sectionLines)
        }
    }

    private static func sectionUsesCheckboxes(lines: [String], section: SectionRange) -> Bool {
        let codeLines = fencedCodeLineMask(in: lines)
        for idx in section.bodyStart..<section.bodyEnd where !codeLines[idx] {
            let line = lines[idx]
            guard visualIndent(of: line) == 0, let bullet = matchBullet(line) else { continue }
            return matchCheckbox(bullet.body) != nil
        }
        return false
    }

    private static func hasFlatBullets(in lines: [String]) -> Bool {
        let fmEnd = frontmatterEndIndex(in: lines)
        let codeLines = fencedCodeLineMask(in: lines)
        for idx in (fmEnd + 1)..<lines.count where !codeLines[idx] {
            let line = lines[idx]
            if visualIndent(of: line) == 0, matchBullet(line) != nil {
                return true
            }
        }
        return false
    }

    private static func flatBulletsUseCheckboxes(in lines: [String]) -> Bool {
        let fmEnd = frontmatterEndIndex(in: lines)
        let codeLines = fencedCodeLineMask(in: lines)
        for idx in (fmEnd + 1)..<lines.count where !codeLines[idx] {
            let line = lines[idx]
            guard visualIndent(of: line) == 0, let bullet = matchBullet(line) else { continue }
            return matchCheckbox(bullet.body) != nil
        }
        return false
    }

    private static func rewriteCheckbox(in line: String, done: Bool, forceCheckbox: Bool) -> String {
        guard let bullet = matchBullet(line) else { return line }
        if let boxRange = bullet.body.range(of: #"^\[([ xX])\](?=[ \t]|$)"#, options: .regularExpression) {
            let token = done ? "[x]" : "[ ]"
            return bullet.prefix + token + String(bullet.body[boxRange.upperBound...])
        }
        if forceCheckbox {
            let token = done ? "[x] " : "[ ] "
            return bullet.prefix + token + bullet.body
        }
        return line
    }

    private static func locateTargetLine(in split: SplitResult, lineIndex: Int, expectedRawLine: String) -> Int? {
        if split.lines.indices.contains(lineIndex), split.lines[lineIndex] == expectedRawLine {
            return lineIndex
        }
        let matches = split.lines.enumerated().compactMap { $0.element == expectedRawLine ? $0.offset : nil }
        return matches.count == 1 ? matches[0] : nil
    }

    private static func countChildLines(in lines: [String], parentIndex: Int, limit: Int) -> Int {
        guard lines.indices.contains(parentIndex) else { return 0 }
        let parentIndent = visualIndent(of: lines[parentIndex])
        var count = 0
        var idx = parentIndex + 1
        while idx < min(limit, lines.count) {
            let line = lines[idx]
            if line.trimmingCharacters(in: .whitespaces).isEmpty {
                break
            }
            if visualIndent(of: line) > parentIndent {
                count += 1
                idx += 1
            } else {
                break
            }
        }
        return count
    }

    private static func lastNonEmptyIndex(in lines: [String], range: Range<Int>) -> Int? {
        var idx = range.upperBound - 1
        while idx >= range.lowerBound {
            if !lines[idx].trimmingCharacters(in: .whitespaces).isEmpty {
                return idx
            }
            idx -= 1
        }
        return nil
    }

    private static func frontmatterEndIndex(in lines: [String]) -> Int {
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

    private static func fencedCodeLineMask(in lines: [String]) -> [Bool] {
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

    private static func visualIndent(of line: String) -> Int {
        var count = 0
        for ch in line {
            if ch == " " { count += 1 }
            else if ch == "\t" { count += 4 }
            else { break }
        }
        return count
    }

    private static func matchHeading(_ line: String) -> (level: Int, text: String)? {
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

    private static func matchBullet(_ line: String) -> (prefix: String, body: String)? {
        guard let range = line.range(of: #"^[ \t]*[-*][ \t]+"#, options: .regularExpression) else {
            return nil
        }
        return (String(line[range]), String(line[range.upperBound...]))
    }

    private static func matchCheckbox(_ body: String) -> (done: Bool, remainder: String)? {
        guard let range = body.range(of: #"^\[([ xX])\](?=[ \t]|$)"#, options: .regularExpression) else {
            return nil
        }
        let token = body[range]
        let done = token.contains("x") || token.contains("X")
        return (done, String(body[range.upperBound...]))
    }

    private static func extractTrailingMetadata(from content: String) -> String {
        guard let range = content.range(
            of: #"(?:[ \t]+(?:<!--(?:[^-]|-(?!->))*-->|\^[A-Za-z0-9_-]+))+[ \t]*$"#,
            options: .regularExpression
        ) else {
            return ""
        }
        return String(content[range])
    }

    private static func sanitizeSingleLine(_ raw: String) -> String {
        raw.replacingOccurrences(of: "\r\n", with: " ")
            .replacingOccurrences(of: "\n", with: " ")
            .replacingOccurrences(of: "\r", with: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func splitLines(_ text: String) -> SplitResult {
        let sep = text.contains("\r\n") ? "\r\n" : "\n"
        var hasTrailing = false
        var body = text
        if body.hasSuffix(sep) {
            hasTrailing = true
            body.removeLast(sep.count)
        }
        let lines = body.isEmpty ? [] : body.components(separatedBy: sep)
        return SplitResult(lines: lines, separator: sep, hasTrailingNewline: hasTrailing)
    }

    private static func join(_ split: SplitResult, fallbackTrailing: String) -> String {
        let trailing = split.hasTrailingNewline ? split.separator : fallbackTrailing
        return split.lines.joined(separator: split.separator) + trailing
    }
}
