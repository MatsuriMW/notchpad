import Foundation

public struct MarkdownPipelineStage: Equatable, Sendable {
    public let title: String
    public let aliases: [String]
    public let tag: String?

    public var stageTagName: String {
        let trimmed = tag?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return trimmed.isEmpty ? title : trimmed
    }

    public init(title: String, aliases: [String] = [], tag: String? = nil) {
        self.title = title
        self.aliases = aliases
        self.tag = tag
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
    public let childLines: [String]
    public var rawLine: String
    public let sectionTitle: String?
    public let tags: [String]
    public let isExcluded: Bool
    public let stableKey: String

    public var fullOutlineText: String {
        guard !childLines.isEmpty else { return rawTitle }
        return ([rawTitle] + childLines).joined(separator: "\n")
    }

    public var displayTitleWithoutTags: String {
        InlineTagScanner.stripInlineTags(from: rawTitle)
    }

    public var plainTitleWithoutTags: String {
        InlineTagScanner.stripInlineTags(from: title)
    }

    public init(
        id: String,
        filePath: String,
        lineIndex: Int,
        stageIndex: Int?,
        isDone: Bool,
        title: String,
        rawTitle: String,
        childLineCount: Int = 0,
        childLines: [String] = [],
        rawLine: String,
        sectionTitle: String? = nil,
        tags: [String] = [],
        isExcluded: Bool = false,
        stableKey: String? = nil
    ) {
        self.id = id
        self.filePath = filePath
        self.lineIndex = lineIndex
        self.stageIndex = stageIndex
        self.isDone = isDone
        self.title = title
        self.rawTitle = rawTitle
        self.childLineCount = childLines.isEmpty ? childLineCount : childLines.count
        self.childLines = childLines
        self.rawLine = rawLine
        self.sectionTitle = sectionTitle
        self.tags = tags
        self.isExcluded = isExcluded
        self.stableKey = stableKey ?? title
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

    public static func parse(
        text: String,
        filePath: String,
        stages: [MarkdownPipelineStage],
        doneTitle: String
    ) -> [MarkdownPipelineItem] {
        let split = MarkdownLinePrimitives.splitLines(text)
        let sections = analyzeSections(lines: split.lines, stages: stages, doneTitle: doneTitle)
        let hasMatchedHeading = sections.contains { isMatched($0.kind) }
        let codeLines = MarkdownLinePrimitives.fencedCodeLineMask(in: split.lines)
        let fmEnd = MarkdownLinePrimitives.frontmatterEndIndex(in: split.lines)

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
                if hasMatchedHeading { continue }
                resolvedStage = stages.isEmpty ? nil : 0
                forceDone = false
            }

            var idx = max(section.bodyStart, fmEnd + 1)
            while idx < section.bodyEnd {
                if codeLines[idx] { idx += 1; continue }
                let rawLine = split.lines[idx]
                guard MarkdownLinePrimitives.visualIndent(of: rawLine) == 0,
                      let bullet = MarkdownLinePrimitives.matchBullet(rawLine)
                else { idx += 1; continue }

                var body = bullet.body
                var checked = false
                if let box = MarkdownLinePrimitives.matchCheckbox(body) {
                    checked = box.done
                    body = box.remainder
                }

                let childLines = MarkdownLinePrimitives.extractChildLines(in: split.lines, parentIndex: idx, limit: section.bodyEnd)
                let childCount = childLines.count
                if MarkdownLinePrimitives.isPureMediaEmbed(body) {
                    idx += 1 + childCount
                    continue
                }
                let editable = MarkdownLinePrimitives.cleanEditableTitle(body)
                let clean = MarkdownLinePrimitives.cleanDisplayTitle(fromEditable: editable)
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
                        childLines: childLines,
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
        let sanitized = MarkdownLinePrimitives.sanitizeSingleLine(title)
        guard !sanitized.isEmpty else { return .failure(.emptyTitle) }

        var split = MarkdownLinePrimitives.splitLines(text)
        let trailing = text.isEmpty ? "\n" : ""
        let sections = analyzeSections(lines: split.lines, stages: stages, doneTitle: doneTitle)
        let hasMatchedHeading = sections.contains { isMatched($0.kind) }

        if let targetSection = sections.first(where: { $0.kind == .stage(stageIndex) }) {
            let useCheckbox = rangeUsesCheckboxes(lines: split.lines, range: targetSection.bodyStart..<targetSection.bodyEnd)
            let newLine = useCheckbox ? "- [ ] \(sanitized)" : "- \(sanitized)"
            insertBlock([newLine], into: &split.lines, section: targetSection)
            return .success(split.joined(fallbackTrailing: trailing))
        }

        if !hasMatchedHeading && stageIndex == 0 && hasFlatBullets(in: split.lines) {
            let fmEnd = MarkdownLinePrimitives.frontmatterEndIndex(in: split.lines)
            let useCheckbox = rangeUsesCheckboxes(lines: split.lines, range: (fmEnd + 1)..<split.lines.count)
            let newLine = useCheckbox ? "- [ ] \(sanitized)" : "- \(sanitized)"
            let insertIdx = lastNonEmptyIndex(in: split.lines, range: 0..<split.lines.count).map { $0 + 1 } ?? split.lines.count
            split.lines.insert(newLine, at: insertIdx)
            return .success(split.joined(fallbackTrailing: trailing))
        }

        guard stages.indices.contains(stageIndex) else {
            return .failure(.writeFailed("阶段不存在"))
        }
        insertNewSection(
            heading: stages[stageIndex].title,
            block: ["- \(sanitized)"],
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
        return .success(split.joined(fallbackTrailing: trailing))
    }

    public static func appendOutline(
        to text: String,
        rawText: String,
        stageIndex: Int,
        stages: [MarkdownPipelineStage],
        doneTitle: String
    ) -> Result<(updated: String, addedCount: Int), MarkdownPipelineError> {
        var block = OutlineMarkdownFormatter.formatOutlineLines(rawText, defaultKeyword: "")
        guard !block.isEmpty else { return .failure(.emptyTitle) }

        let addedCount = max(1, block.filter { MarkdownLinePrimitives.visualIndent(of: $0) == 0 }.count)
        var split = MarkdownLinePrimitives.splitLines(text)
        let trailing = text.isEmpty ? "\n" : ""
        let sections = analyzeSections(lines: split.lines, stages: stages, doneTitle: doneTitle)
        let hasMatchedHeading = sections.contains { isMatched($0.kind) }

        func applyCheckboxIfNeeded(useCheckbox: Bool) {
            guard useCheckbox else { return }
            block = block.map { line in
                guard MarkdownLinePrimitives.visualIndent(of: line) == 0,
                      let bullet = MarkdownLinePrimitives.matchBullet(line),
                      MarkdownLinePrimitives.matchCheckbox(bullet.body) == nil
                else { return line }
                return "\(bullet.prefix)[ ] \(bullet.body)"
            }
        }

        if let targetSection = sections.first(where: { $0.kind == .stage(stageIndex) }) {
            let useCheckbox = rangeUsesCheckboxes(lines: split.lines, range: targetSection.bodyStart..<targetSection.bodyEnd)
            applyCheckboxIfNeeded(useCheckbox: useCheckbox)
            insertBlock(block, into: &split.lines, section: targetSection)
            return .success((split.joined(fallbackTrailing: trailing), addedCount))
        }

        if !hasMatchedHeading && stageIndex == 0 && hasFlatBullets(in: split.lines) {
            let fmEnd = MarkdownLinePrimitives.frontmatterEndIndex(in: split.lines)
            let useCheckbox = rangeUsesCheckboxes(lines: split.lines, range: (fmEnd + 1)..<split.lines.count)
            applyCheckboxIfNeeded(useCheckbox: useCheckbox)
            let insertIdx = lastNonEmptyIndex(in: split.lines, range: 0..<split.lines.count).map { $0 + 1 } ?? split.lines.count
            split.lines.insert(contentsOf: block, at: insertIdx)
            return .success((split.joined(fallbackTrailing: trailing), addedCount))
        }

        guard stages.indices.contains(stageIndex) else {
            return .failure(.writeFailed("阶段不存在"))
        }
        insertNewSection(
            heading: stages[stageIndex].title,
            block: block,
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
        return .success((split.joined(fallbackTrailing: trailing), addedCount))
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
        var split = MarkdownLinePrimitives.splitLines(text)
        guard let targetIndex = MarkdownLinePrimitives.locateTargetLine(in: split, lineIndex: lineIndex, expectedRawLine: expectedRawLine) else {
            return .failure(.lineChanged)
        }

        let sections = analyzeSections(lines: split.lines, stages: stages, doneTitle: doneTitle)
        let hasMatchedHeading = sections.contains { isMatched($0.kind) }
        let hasDoneHeading = sections.contains { $0.kind == .done }
        let currentSection = sections.first { targetIndex >= $0.bodyStart && targetIndex < $0.bodyEnd }
        let childCount = MarkdownLinePrimitives.countChildLines(in: split.lines, parentIndex: targetIndex, limit: currentSection?.bodyEnd)
        var block = Array(split.lines[targetIndex..<(targetIndex + 1 + childCount)])

        if toDone {
            if !hasMatchedHeading && !hasDoneHeading {
                block[0] = rewriteCheckbox(in: block[0], done: true, forceCheckbox: true)
                split.lines[targetIndex] = block[0]
                return .success(split.joined())
            }
            block[0] = rewriteCheckbox(in: block[0], done: true, forceCheckbox: false)
            split.lines.removeSubrange(targetIndex..<(targetIndex + 1 + childCount))
            let updatedSections = analyzeSections(lines: split.lines, stages: stages, doneTitle: doneTitle)
            if let doneSection = updatedSections.first(where: { $0.kind == .done }) {
                if rangeUsesCheckboxes(lines: split.lines, range: doneSection.bodyStart..<doneSection.bodyEnd) {
                    block[0] = rewriteCheckbox(in: block[0], done: true, forceCheckbox: true)
                }
                insertBlock(block, into: &split.lines, section: doneSection)
            } else {
                insertNewSection(heading: doneTitle, block: block, into: &split.lines, sections: updatedSections) { _ in false }
            }
            return .success(split.joined())
        }

        let destStage = toStageIndex ?? 0
        guard stages.indices.contains(destStage) else {
            return .failure(.writeFailed("目标阶段不存在"))
        }
        block[0] = rewriteCheckbox(in: block[0], done: false, forceCheckbox: false)

        let alreadyInDest: Bool
        switch currentSection?.kind {
        case .stage(let currentStage): alreadyInDest = (currentStage == destStage)
        case .preamble: alreadyInDest = !hasMatchedHeading && destStage == 0
        default: alreadyInDest = false
        }

        if alreadyInDest {
            split.lines[targetIndex] = block[0]
            return .success(split.joined())
        }

        split.lines.removeSubrange(targetIndex..<(targetIndex + 1 + childCount))
        let updatedSections = analyzeSections(lines: split.lines, stages: stages, doneTitle: doneTitle)
        if let destSection = updatedSections.first(where: { $0.kind == .stage(destStage) }) {
            if rangeUsesCheckboxes(lines: split.lines, range: destSection.bodyStart..<destSection.bodyEnd) {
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
        return .success(split.joined())
    }

    public static func updateTitle(
        in text: String,
        lineIndex: Int,
        expectedRawLine: String,
        newTitle: String
    ) -> Result<String, MarkdownPipelineError> {
        let sanitized = MarkdownLinePrimitives.sanitizeSingleLine(newTitle)
        guard !sanitized.isEmpty else { return .failure(.emptyTitle) }

        var split = MarkdownLinePrimitives.splitLines(text)
        guard let targetIndex = MarkdownLinePrimitives.locateTargetLine(in: split, lineIndex: lineIndex, expectedRawLine: expectedRawLine) else {
            return .failure(.lineChanged)
        }

        let original = split.lines[targetIndex]
        guard let bullet = MarkdownLinePrimitives.matchBullet(original) else { return .failure(.lineChanged) }
        var prefix = bullet.prefix
        var rest = bullet.body

        if let boxRange = rest.range(of: #"^\[([ xX])\](?=[ \t]|$)"#, options: .regularExpression) {
            prefix += String(rest[boxRange])
            let afterBox = String(rest[boxRange.upperBound...])
            let lead = String(afterBox.prefix(while: { $0 == " " || $0 == "\t" }))
            prefix += lead.isEmpty ? " " : lead
            rest = String(afterBox.dropFirst(lead.count))
        }

        let trailingMeta = MarkdownLinePrimitives.extractTrailingMetadata(from: rest)
        split.lines[targetIndex] = prefix + sanitized + trailingMeta
        return .success(split.joined())
    }

    public static func deleteItem(
        in text: String,
        lineIndex: Int,
        expectedRawLine: String,
        stages: [MarkdownPipelineStage] = [],
        doneTitle: String = ""
    ) -> Result<String, MarkdownPipelineError> {
        var split = MarkdownLinePrimitives.splitLines(text)
        guard let targetIndex = MarkdownLinePrimitives.locateTargetLine(in: split, lineIndex: lineIndex, expectedRawLine: expectedRawLine) else {
            return .failure(.lineChanged)
        }
        let sections = analyzeSections(lines: split.lines, stages: stages, doneTitle: doneTitle)
        let currentSection = sections.first { targetIndex >= $0.bodyStart && targetIndex < $0.bodyEnd }
        let childCount = MarkdownLinePrimitives.countChildLines(in: split.lines, parentIndex: targetIndex, limit: currentSection?.bodyEnd)
        split.lines.removeSubrange(targetIndex..<(targetIndex + 1 + childCount))
        return split.lines.isEmpty ? .success("") : .success(split.joined())
    }

    // MARK: - Helpers

    private static func isMatched(_ kind: SectionKind) -> Bool {
        switch kind {
        case .stage, .done: return true
        default: return false
        }
    }

    private static func analyzeSections(
        lines: [String],
        stages: [MarkdownPipelineStage],
        doneTitle: String
    ) -> [SectionRange] {
        guard !lines.isEmpty else { return [] }
        let fmEnd = MarkdownLinePrimitives.frontmatterEndIndex(in: lines)
        let codeLines = MarkdownLinePrimitives.fencedCodeLineMask(in: lines)
        let doneKey = doneTitle.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()

        var sections: [SectionRange] = []
        var currentKind: SectionKind = .preamble
        var currentHeadingIdx: Int?
        var currentBodyStart = fmEnd + 1

        for idx in (fmEnd + 1)..<lines.count where !codeLines[idx] {
            guard let heading = MarkdownLinePrimitives.matchHeading(lines[idx]) else { continue }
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
                sections.append(SectionRange(kind: currentKind, headingLineIndex: currentHeadingIdx, bodyStart: currentBodyStart, bodyEnd: idx))
            }
            currentKind = nextKind
            currentHeadingIdx = idx
            currentBodyStart = idx + 1
        }

        sections.append(SectionRange(kind: currentKind, headingLineIndex: currentHeadingIdx, bodyStart: currentBodyStart, bodyEnd: lines.count))
        return sections
    }

    private static func insertBlock(_ block: [String], into lines: inout [String], section: SectionRange) {
        let insertIdx = lastNonEmptyIndex(in: lines, range: section.bodyStart..<section.bodyEnd).map { $0 + 1 } ?? section.bodyStart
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

    private static func rangeUsesCheckboxes(lines: [String], range: Range<Int>) -> Bool {
        let codeLines = MarkdownLinePrimitives.fencedCodeLineMask(in: lines)
        for idx in range where idx < lines.count && !codeLines[idx] {
            let line = lines[idx]
            guard MarkdownLinePrimitives.visualIndent(of: line) == 0,
                  let bullet = MarkdownLinePrimitives.matchBullet(line)
            else { continue }
            return MarkdownLinePrimitives.matchCheckbox(bullet.body) != nil
        }
        return false
    }

    private static func hasFlatBullets(in lines: [String]) -> Bool {
        let fmEnd = MarkdownLinePrimitives.frontmatterEndIndex(in: lines)
        let codeLines = MarkdownLinePrimitives.fencedCodeLineMask(in: lines)
        for idx in (fmEnd + 1)..<lines.count where !codeLines[idx] {
            if MarkdownLinePrimitives.visualIndent(of: lines[idx]) == 0,
               MarkdownLinePrimitives.matchBullet(lines[idx]) != nil {
                return true
            }
        }
        return false
    }

    private static func rewriteCheckbox(in line: String, done: Bool, forceCheckbox: Bool) -> String {
        guard let bullet = MarkdownLinePrimitives.matchBullet(line) else { return line }
        if let boxRange = bullet.body.range(of: #"^\[([ xX])\](?=[ \t]|$)"#, options: .regularExpression) {
            return bullet.prefix + (done ? "[x]" : "[ ]") + String(bullet.body[boxRange.upperBound...])
        }
        return forceCheckbox ? bullet.prefix + (done ? "[x] " : "[ ] ") + bullet.body : line
    }

    private static func lastNonEmptyIndex(in lines: [String], range: Range<Int>) -> Int? {
        var idx = range.upperBound - 1
        while idx >= range.lowerBound {
            if !lines[idx].trimmingCharacters(in: .whitespaces).isEmpty { return idx }
            idx -= 1
        }
        return nil
    }
}
