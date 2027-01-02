import Foundation

/// Parser and in-place mutator for Markdown pipelines grouped by `##` sections with inline `#prefix/stage` tags.
public enum TagPipelineParser {
    private struct HeadingSection {
        let title: String?
        let bodyStart: Int
        let bodyEnd: Int
    }

    public static func parseDocument(
        text: String,
        filePath: String,
        config: MarkdownPipelineConfig
    ) -> MarkdownPipelineDocument {
        switch config.mode {
        case .headings:
            let items = MarkdownPipelineParser.parse(
                text: text,
                filePath: filePath,
                stages: config.stages,
                doneTitle: config.doneTitle
            )
            return MarkdownPipelineDocument(items: items, sectionHeadings: [])
        case .tags:
            return parseWithHeadings(
                text: text,
                filePath: filePath,
                stages: config.stages,
                doneTitle: config.doneTitle,
                options: config.tagOptions
            )
        case .checklist:
            let items = ChecklistPipelineParser.parse(text: text, filePath: filePath)
            return MarkdownPipelineDocument(items: items, sectionHeadings: [])
        }
    }

    public static func sectionHeadings(in text: String) -> [String] {
        let split = MarkdownLinePrimitives.splitLines(text)
        guard !split.lines.isEmpty else { return [] }
        let fmEnd = MarkdownLinePrimitives.frontmatterEndIndex(in: split.lines)
        let codeLines = MarkdownLinePrimitives.fencedCodeLineMask(in: split.lines)
        var seen = Set<String>()
        var result: [String] = []
        for idx in (fmEnd + 1)..<split.lines.count where !codeLines[idx] {
            guard let heading = MarkdownLinePrimitives.matchHeading(split.lines[idx]), heading.level == 2 else { continue }
            let trimmed = MarkdownLinePrimitives.trimWhitespaceAndNewlines(heading.text)
            let key = trimmed.lowercased()
            if !trimmed.isEmpty, seen.insert(key).inserted {
                result.append(trimmed)
            }
        }
        return result
    }

    public static func parse(
        text: String,
        filePath: String,
        stages: [MarkdownPipelineStage],
        doneTitle: String,
        options: TagPipelineOptions
    ) -> [MarkdownPipelineItem] {
        parseWithHeadings(text: text, filePath: filePath, stages: stages, doneTitle: doneTitle, options: options).items
    }

    private static func parseWithHeadings(
        text: String,
        filePath: String,
        stages: [MarkdownPipelineStage],
        doneTitle: String,
        options: TagPipelineOptions
    ) -> MarkdownPipelineDocument {
        let split = MarkdownLinePrimitives.splitLines(text)
        guard !split.lines.isEmpty else { return MarkdownPipelineDocument(items: [], sectionHeadings: []) }
        let fmEnd = MarkdownLinePrimitives.frontmatterEndIndex(in: split.lines)
        let codeLines = MarkdownLinePrimitives.fencedCodeLineMask(in: split.lines)
        let sections = analyzeSections(lines: split.lines, fmEnd: fmEnd, codeLines: codeLines)

        var seenHeadings = Set<String>()
        var headings: [String] = []
        for section in sections {
            guard let title = section.title, !title.isEmpty else { continue }
            if seenHeadings.insert(title.lowercased()).inserted {
                headings.append(title)
            }
        }

        let prefixLower = options.normalizedPrefix.lowercased()
        let doneKey = resolvedDoneTag(doneTitle: doneTitle, options: options).lowercased()
        let excludedKeys = Set(options.excludedStageTags.map {
            normalizeStageValue($0, prefixLower: prefixLower)
        }.filter { !$0.isEmpty })

        var stageIndexByKey: [String: Int] = [:]
        stageIndexByKey.reserveCapacity(stages.count * 3)
        for (idx, stage) in stages.enumerated() {
            let tagKey = MarkdownLinePrimitives.trimWhitespaceAndNewlines(stage.stageTagName).lowercased()
            if !tagKey.isEmpty && stageIndexByKey[tagKey] == nil {
                stageIndexByKey[tagKey] = idx
            }
            let titleKey = MarkdownLinePrimitives.trimWhitespaceAndNewlines(stage.title).lowercased()
            if !titleKey.isEmpty && stageIndexByKey[titleKey] == nil {
                stageIndexByKey[titleKey] = idx
            }
            for alias in stage.aliases {
                let aliasKey = MarkdownLinePrimitives.trimWhitespaceAndNewlines(alias).lowercased()
                if !aliasKey.isEmpty && stageIndexByKey[aliasKey] == nil {
                    stageIndexByKey[aliasKey] = idx
                }
            }
        }

        var items: [MarkdownPipelineItem] = []
        items.reserveCapacity(max(8, split.lines.count / 4))
        for section in sections {
            var idx = max(section.bodyStart, fmEnd + 1)
            while idx < section.bodyEnd {
                if codeLines[idx] { idx += 1; continue }
                let rawLine = split.lines[idx]
                guard MarkdownLinePrimitives.visualIndent(of: rawLine) == 0,
                      let bullet = MarkdownLinePrimitives.matchBulletBody(rawLine)
                else { idx += 1; continue }

                var body = bullet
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
                guard !clean.isEmpty else {
                    idx += 1 + childCount
                    continue
                }

                let tagMatches = InlineTagScanner.scan(in: editable)
                let classification = classifyTags(
                    tagMatches,
                    prefixLower: prefixLower,
                    stageIndexByKey: stageIndexByKey,
                    hasStages: !stages.isEmpty,
                    doneKey: doneKey,
                    excludedKeys: excludedKeys,
                    omitFirstStageTag: options.omitFirstStageTag,
                    checkboxDone: checked
                )

                let stableKey = computeStableKey(
                    editable: editable,
                    stageMatches: tagMatches,
                    prefixLower: prefixLower,
                    sectionTitle: section.title
                )

                items.append(MarkdownPipelineItem(
                    id: "\(filePath):\(idx)",
                    filePath: filePath,
                    lineIndex: idx,
                    stageIndex: classification.stageIndex,
                    isDone: classification.isDone,
                    title: clean,
                    rawTitle: editable,
                    childLineCount: childCount,
                    childLines: childLines,
                    rawLine: rawLine,
                    sectionTitle: section.title,
                    tags: tagMatches.map(\.raw),
                    isExcluded: classification.isExcluded,
                    stableKey: stableKey
                ))
                idx += 1 + childCount
            }
        }
        return MarkdownPipelineDocument(items: items, sectionHeadings: headings)
    }

    public static func moveItem(
        in text: String,
        lineIndex: Int,
        expectedRawLine: String,
        toStageIndex: Int?,
        toDone: Bool,
        stages: [MarkdownPipelineStage],
        doneTitle: String,
        options: TagPipelineOptions
    ) -> Result<String, MarkdownPipelineError> {
        var split = MarkdownLinePrimitives.splitLines(text)
        guard let targetIndex = MarkdownLinePrimitives.locateTargetLine(in: split, lineIndex: lineIndex, expectedRawLine: expectedRawLine) else {
            return .failure(.lineChanged)
        }
        let original = split.lines[targetIndex]
        guard let bullet = MarkdownLinePrimitives.matchBullet(original) else {
            return .failure(.lineChanged)
        }

        let targetTag: String?
        if toDone {
            let doneName = resolvedDoneTag(doneTitle: doneTitle, options: options)
            guard !doneName.isEmpty else {
                return .failure(.writeFailed("完成阶段标签不能为空"))
            }
            targetTag = formatStageTag(prefix: options.normalizedPrefix, value: doneName)
        } else {
            let destStage = toStageIndex ?? 0
            guard stages.indices.contains(destStage) else {
                return .failure(.writeFailed("目标阶段不存在"))
            }
            targetTag = (destStage == 0 && options.omitFirstStageTag)
                ? nil
                : formatStageTag(prefix: options.normalizedPrefix, value: stages[destStage].stageTagName)
        }

        var prefixPart = bullet.prefix
        var rest = bullet.body
        if let boxRange = rest.range(of: #"^\[([ xX])\](?=[ \t]|$)"#, options: .regularExpression) {
            prefixPart += toDone ? "[x]" : "[ ]"
            let afterBox = String(rest[boxRange.upperBound...])
            let lead = String(afterBox.prefix(while: { $0 == " " || $0 == "\t" }))
            prefixPart += lead
            rest = String(afterBox.dropFirst(lead.count))
        }

        let trailingMeta = MarkdownLinePrimitives.extractTrailingMetadata(from: rest)
        let content = trailingMeta.isEmpty ? rest : String(rest.dropLast(trailingMeta.count))
        let updatedContent = rewriteStageTag(
            in: content,
            prefixLower: options.normalizedPrefix.lowercased(),
            replacement: targetTag
        )
        split.lines[targetIndex] = prefixPart + updatedContent + trailingMeta
        return .success(split.joined())
    }

    public static func appendItem(
        to text: String,
        title: String,
        targetSection: String?,
        defaultCaptureTags: [String],
        stages: [MarkdownPipelineStage],
        doneTitle: String,
        options: TagPipelineOptions
    ) -> Result<String, MarkdownPipelineError> {
        let sanitized = MarkdownLinePrimitives.sanitizeSingleLine(title)
        guard !sanitized.isEmpty else { return .failure(.emptyTitle) }
        return appendOutline(
            to: text,
            rawText: "- \(sanitized)",
            targetSection: targetSection,
            defaultCaptureTags: defaultCaptureTags,
            stages: stages,
            doneTitle: doneTitle,
            options: options
        ).map(\.updated)
    }

    public static func appendOutline(
        to text: String,
        rawText: String,
        targetSection: String?,
        defaultCaptureTags: [String],
        stages: [MarkdownPipelineStage],
        doneTitle: String,
        options: TagPipelineOptions
    ) -> Result<(updated: String, addedCount: Int), MarkdownPipelineError> {
        var block = OutlineMarkdownFormatter.formatOutlineLines(rawText, defaultKeyword: "")
        guard !block.isEmpty else { return .failure(.emptyTitle) }

        let normalizedDefaults = normalizeCaptureTags(defaultCaptureTags)
        if !normalizedDefaults.isEmpty {
            block = block.map { line in
                guard MarkdownLinePrimitives.visualIndent(of: line) == 0,
                      let bullet = MarkdownLinePrimitives.matchBullet(line)
                else { return line }
                return appendMissingTags(to: bullet.prefix, body: bullet.body, tags: normalizedDefaults)
            }
        }

        let addedCount = max(1, block.filter { MarkdownLinePrimitives.visualIndent(of: $0) == 0 }.count)
        var split = MarkdownLinePrimitives.splitLines(text)
        let trailing = text.isEmpty ? "\n" : ""
        let fmEnd = MarkdownLinePrimitives.frontmatterEndIndex(in: split.lines)
        let codeLines = MarkdownLinePrimitives.fencedCodeLineMask(in: split.lines)
        let sections = analyzeSections(lines: split.lines, fmEnd: fmEnd, codeLines: codeLines)

        let desired = targetSection?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let chosen: HeadingSection? = {
            if let desired, !desired.isEmpty,
               let exact = sections.first(where: { $0.title?.lowercased() == desired }) {
                return exact
            }
            return sections.first(where: { $0.title != nil })
        }()

        if let chosen {
            let insertIdx = lastNonEmptyIndex(in: split.lines, range: chosen.bodyStart..<chosen.bodyEnd)
                .map { $0 + 1 } ?? chosen.bodyStart
            split.lines.insert(contentsOf: block, at: insertIdx)
            return .success((split.joined(fallbackTrailing: trailing), addedCount))
        }

        let insertIdx = lastNonEmptyIndex(in: split.lines, range: 0..<split.lines.count)
            .map { $0 + 1 } ?? split.lines.count
        split.lines.insert(contentsOf: block, at: insertIdx)
        return .success((split.joined(fallbackTrailing: trailing), addedCount))
    }

    public static func appendChildLine(
        in text: String,
        lineIndex: Int,
        expectedRawLine: String,
        childText: String
    ) -> Result<String, MarkdownPipelineError> {
        let sanitized = MarkdownLinePrimitives.sanitizeSingleLine(childText)
        guard !sanitized.isEmpty else { return .failure(.emptyTitle) }

        var split = MarkdownLinePrimitives.splitLines(text)
        guard let targetIndex = MarkdownLinePrimitives.locateTargetLine(in: split, lineIndex: lineIndex, expectedRawLine: expectedRawLine) else {
            return .failure(.lineChanged)
        }

        let parentLine = split.lines[targetIndex]
        let parentIndent = leadingWhitespace(of: parentLine)
        let existingChildren = MarkdownLinePrimitives.extractChildLines(in: split.lines, parentIndex: targetIndex)
        let childIndent = existingChildren.last.map(leadingWhitespace(of:)) ?? (parentIndent + "\t")
        let bulleted = MarkdownLinePrimitives.matchBullet(sanitized) != nil ? sanitized : "- \(sanitized)"
        let insertIndex = targetIndex + 1 + existingChildren.count
        split.lines.insert(childIndent + bulleted, at: insertIndex)
        return .success(split.joined())
    }

    public static func extractTagStrings(from text: String) -> [String] {
        InlineTagScanner.scan(in: text).map(\.raw)
    }

    // MARK: - Helpers

    private static func analyzeSections(lines: [String], fmEnd: Int, codeLines: [Bool]) -> [HeadingSection] {
        guard !lines.isEmpty else { return [] }
        var sections: [HeadingSection] = []
        var currentTitle: String?
        var currentStart = fmEnd + 1

        for idx in (fmEnd + 1)..<lines.count where !codeLines[idx] {
            guard let heading = MarkdownLinePrimitives.matchHeading(lines[idx]), heading.level == 2 else { continue }
            if currentStart < idx || currentTitle != nil {
                sections.append(HeadingSection(title: currentTitle, bodyStart: currentStart, bodyEnd: idx))
            }
            currentTitle = heading.text.trimmingCharacters(in: .whitespacesAndNewlines)
            currentStart = idx + 1
        }
        sections.append(HeadingSection(title: currentTitle, bodyStart: currentStart, bodyEnd: lines.count))
        return sections
    }

    private static func resolvedDoneTag(doneTitle: String, options: TagPipelineOptions) -> String {
        let custom = options.doneTag?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return custom.isEmpty ? doneTitle.trimmingCharacters(in: .whitespacesAndNewlines) : custom
    }

    private static func formatStageTag(prefix: String, value: String) -> String {
        let cleanValue = value.trimmingCharacters(in: .whitespacesAndNewlines)
        if prefix.isEmpty {
            return cleanValue.hasPrefix("#") ? cleanValue : "#\(cleanValue)"
        }
        return "#\(prefix)/\(cleanValue)"
    }

    private static func normalizeStageValue(_ raw: String, prefixLower: String) -> String {
        var s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if s.hasPrefix("#") { s.removeFirst() }
        let lower = s.lowercased()
        if !prefixLower.isEmpty, lower.hasPrefix(prefixLower + "/") {
            return String(lower.dropFirst(prefixLower.count + 1))
        }
        return lower
    }

    private static func normalizeCaptureTags(_ tags: [String]) -> [String] {
        var seen = Set<String>()
        var result: [String] = []
        for raw in tags {
            var trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { continue }
            if !trimmed.hasPrefix("#") { trimmed = "#\(trimmed)" }
            if trimmed.count > 1, seen.insert(trimmed.lowercased()).inserted {
                result.append(trimmed)
            }
        }
        return result
    }

    private static func appendMissingTags(to prefix: String, body: String, tags: [String]) -> String {
        let trailingMeta = MarkdownLinePrimitives.extractTrailingMetadata(from: body)
        let content = trailingMeta.isEmpty ? body : String(body.dropLast(trailingMeta.count))
        let existingLower = Set(InlineTagScanner.scan(in: content).map { $0.raw.lowercased() })
        let missing = tags.filter { !existingLower.contains($0.lowercased()) }
        guard !missing.isEmpty else { return prefix + body }
        let trimmedContent = content.replacingOccurrences(of: #"[ \t]+$"#, with: "", options: .regularExpression)
        let rightSpace = content.count > trimmedContent.count ? String(content.suffix(content.count - trimmedContent.count)) : ""
        let spacer = trimmedContent.isEmpty ? "" : " "
        return prefix + trimmedContent + spacer + missing.joined(separator: " ") + rightSpace + trailingMeta
    }

    private static func classifyTags(
        _ matches: [InlineTagScanner.Match],
        prefixLower: String,
        stageIndexByKey: [String: Int],
        hasStages: Bool,
        doneKey: String,
        excludedKeys: Set<String>,
        omitFirstStageTag: Bool,
        checkboxDone: Bool
    ) -> (stageIndex: Int?, isDone: Bool, isExcluded: Bool) {
        for match in matches {
            guard let value = stageTagValue(from: match.raw, prefixLower: prefixLower) else { continue }
            if excludedKeys.contains(value) { return (nil, false, true) }
            if !doneKey.isEmpty && value == doneKey { return (nil, true, false) }
            if let stageIdx = stageIndexByKey[value] {
                return (stageIdx, false, false)
            }
        }
        if checkboxDone { return (nil, true, false) }
        if omitFirstStageTag && hasStages { return (0, false, false) }
        return (nil, false, false)
    }

    private static func stageTagValue(from rawTag: String, prefixLower: String) -> String? {
        guard rawTag.hasPrefix("#") else { return nil }
        let body = String(rawTag.dropFirst()).lowercased()
        if prefixLower.isEmpty { return body.isEmpty ? nil : body }
        let head = prefixLower + "/"
        guard body.hasPrefix(head) else { return nil }
        let value = String(body.dropFirst(head.count))
        return value.isEmpty ? nil : value
    }

    private static func rewriteStageTag(
        in content: String,
        prefixLower: String,
        replacement: String?
    ) -> String {
        let stageMatches = InlineTagScanner.scan(in: content).filter {
            stageTagValue(from: $0.raw, prefixLower: prefixLower) != nil
        }

        if stageMatches.isEmpty {
            guard let replacement else { return content }
            let trimmedRight = content.replacingOccurrences(of: #"[ \t]+$"#, with: "", options: .regularExpression)
            let rightPad = String(content.dropFirst(trimmedRight.count))
            return trimmedRight.isEmpty ? replacement + rightPad : trimmedRight + " " + replacement + rightPad
        }

        var updated = content
        for (offset, match) in stageMatches.enumerated().reversed() {
            if offset == 0, let replacement {
                updated.replaceSubrange(match.range, with: replacement)
            } else {
                InlineTagScanner.removeRange(match.range, from: &updated)
            }
        }
        return updated
    }

    private static func computeStableKey(
        editable: String,
        stageMatches: [InlineTagScanner.Match],
        prefixLower: String,
        sectionTitle: String?
    ) -> String {
        var stripped = editable
        var removedAny = false
        for match in stageMatches.reversed() where stageTagValue(from: match.raw, prefixLower: prefixLower) != nil {
            InlineTagScanner.removeRange(match.range, from: &stripped)
            removedAny = true
        }
        let base = removedAny ? MarkdownLinePrimitives.cleanDisplayTitle(fromEditable: stripped) : MarkdownLinePrimitives.cleanDisplayTitle(fromEditable: editable)
        let clean = MarkdownLinePrimitives.trimWhitespaceAndNewlines(collapseHorizontalSpaces(base))
        let section = sectionTitle.map { MarkdownLinePrimitives.trimWhitespaceAndNewlines($0) } ?? ""
        return "\(clean)|\(section)"
    }

    private static func collapseHorizontalSpaces(_ s: String) -> String {
        var hasRun = false
        var prevSpace = false
        for b in s.utf8 {
            let isSpace = (b == 0x20 || b == 0x09)
            if isSpace && prevSpace { hasRun = true; break }
            prevSpace = isSpace
        }
        guard hasRun else { return s }
        var out: [UInt8] = []
        out.reserveCapacity(s.utf8.count)
        var inSpace = false
        for b in s.utf8 {
            if b == 0x20 || b == 0x09 {
                if !inSpace {
                    out.append(0x20)
                    inSpace = true
                }
            } else {
                out.append(b)
                inSpace = false
            }
        }
        return String(decoding: out, as: UTF8.self)
    }

    private static func leadingWhitespace(of line: String) -> String {
        String(line.prefix(while: { $0 == " " || $0 == "\t" }))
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
