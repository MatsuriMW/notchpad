import Foundation

public enum ObsidianTaskParser {
    /// Returns the diary path for `dayOffset` relative to the logical today (`0` = today, `1` = tomorrow, `-1` = yesterday).
    public static func diaryPath(
        vaultPath: String,
        diaryFolder: String,
        dateFormat: String,
        dayOffset: Int,
        referenceDate: Date = Date(),
        dayBoundary: DayBoundary = .midnight,
        calendar: Calendar = .current
    ) -> (date: Date, dayKey: String, path: String)? {
        let folderURL = diaryFolderURL(vaultPath: vaultPath, diaryFolder: diaryFolder)
        let logicalToday = dayBoundary.logicalDay(for: referenceDate, calendar: calendar)
        guard let date = calendar.date(byAdding: .day, value: dayOffset, to: logicalToday) else { return nil }
        let name = ObsidianLineScanner.formatDiaryDate(date, format: dateFormat, calendar: calendar)
        let dayKey = ObsidianLineScanner.formatDayKey(date, calendar: calendar)
        return (date: date, dayKey: dayKey, path: folderURL.appendingPathComponent("\(name).md").path)
    }

    /// Returns the last `days` diary paths (newest first), supporting moment-style YYYY/MM/DD tokens.
    public static func diaryPaths(
        vaultPath: String,
        diaryFolder: String,
        dateFormat: String,
        days: Int,
        referenceDate: Date = Date(),
        dayBoundary: DayBoundary = .midnight,
        calendar: Calendar = .current
    ) -> [(date: Date, dayKey: String, path: String)] {
        let count = max(1, days)
        let folderURL = diaryFolderURL(vaultPath: vaultPath, diaryFolder: diaryFolder)
        let start = dayBoundary.logicalDay(for: referenceDate, calendar: calendar)
        return (0..<count).compactMap { offset in
            guard let date = calendar.date(byAdding: .day, value: -offset, to: start) else { return nil }
            let name = ObsidianLineScanner.formatDiaryDate(date, format: dateFormat, calendar: calendar)
            let dayKey = ObsidianLineScanner.formatDayKey(date, calendar: calendar)
            return (date: date, dayKey: dayKey, path: folderURL.appendingPathComponent("\(name).md").path)
        }
    }

    /// Copies a sibling diary's leading YAML frontmatter when creating a new day file, updating `journal-date:`.
    public static func scaffoldNewDiaryContent(fromSibling siblingText: String?, targetDayKey: String) -> String {
        guard let siblingText, !siblingText.isEmpty else { return "" }
        let split = MarkdownLinePrimitives.splitLines(siblingText)
        let fmEnd = MarkdownLinePrimitives.frontmatterEndIndex(in: split.lines)
        guard fmEnd > 0 else { return "" }
        var fmLines = Array(split.lines[0...fmEnd])
        guard let dateIdx = fmLines.firstIndex(where: { $0.hasPrefix("journal-date:") }) else {
            return ""
        }
        fmLines[dateIdx] = "journal-date: \(targetDayKey)"
        return fmLines.joined(separator: split.separator) + split.separator
    }

    public static func parse(
        text: String,
        filePath: String,
        day: Date,
        dayKey: String,
        keywords: ObsidianKeywordConfig = .default,
        origin: DiaryTaskOrigin = .obsidian
    ) -> [ObsidianTask] {
        let fileName = (filePath as NSString).lastPathComponent
        let openSet = keywords.openSet
        let doneSet = keywords.doneSet
        let lines = MarkdownLinePrimitives.splitLines(text).lines

        var results: [ObsidianTask] = []
        results.reserveCapacity(max(8, lines.count / 6))
        var inFrontmatter = false
        var inCodeFence = false
        var aiParentIndent: Int?
        var taskParentIndent: Int?
        var lastManualTimePrefix: String?

        for (index, rawLine) in lines.enumerated() {
            // YAML frontmatter at top of file
            if index == 0 && MarkdownLinePrimitives.isTrimmedEqual(rawLine, "---") {
                inFrontmatter = true
                continue
            }
            if inFrontmatter {
                if MarkdownLinePrimitives.isTrimmedEqual(rawLine, "---") || MarkdownLinePrimitives.isTrimmedEqual(rawLine, "...") {
                    inFrontmatter = false
                }
                continue
            }

            // Fenced code blocks
            if MarkdownLinePrimitives.isCodeFenceLine(rawLine) {
                inCodeFence.toggle()
                continue
            }
            if inCodeFence { continue }

            // Blank line ends contiguous task child block; AI child block keeps existing behavior.
            if MarkdownLinePrimitives.isBlankLine(rawLine) {
                taskParentIndent = nil
                continue
            }

            let indent = MarkdownLinePrimitives.visualIndent(of: rawLine)
            if let aiIndent = aiParentIndent {
                if indent > aiIndent {
                    // Child line underneath a skipped 🤖 AI record
                    continue
                } else {
                    aiParentIndent = nil
                }
            }
            if let tpIndent = taskParentIndent {
                if indent > tpIndent {
                    // Child task/sub-bullet stays nested strictly inside its parent task's `childLines`.
                    continue
                } else {
                    taskParentIndent = nil
                }
            }

            // Always skip agent-deck turn logs
            if containsAgentDeckTurnMarker(rawLine) { continue }

            guard var rest = MarkdownLinePrimitives.matchBulletBody(rawLine) else { continue }

            // Optional leading **HH:MM** prefix
            var timePrefix: String?
            if let tp = matchTimePrefix(rest) {
                timePrefix = tp.label
                rest = tp.remainder
            }
            let validTimePrefix = timePrefix.flatMap { DayBoundary(timeString: $0) != nil ? $0 : nil }

            // 1. Standard Markdown checkbox: - [ ] / - [x]
            if let box = MarkdownLinePrimitives.matchCheckbox(rest) {
                var afterBox = MarkdownLinePrimitives.trimHorizontalWhitespace(box.remainder)
                var priority: TaskPriority?
                if let pMatch = matchPriority(afterBox) {
                    priority = pMatch.priority
                    afterBox = MarkdownLinePrimitives.trimHorizontalWhitespace(pMatch.remainder)
                }
                if afterBox.hasPrefix("🤖") {
                    aiParentIndent = indent
                    continue
                }
                if let validTimePrefix {
                    lastManualTimePrefix = validTimePrefix
                }
                let editableTitle = cleanEditableTitle(afterBox)
                let cleanTitle = MarkdownLinePrimitives.cleanDisplayTitle(fromEditable: editableTitle)
                guard !cleanTitle.isEmpty else { continue }
                let id = "\(filePath):\(index)"
                let childLines = MarkdownLinePrimitives.extractChildLines(in: lines, parentIndex: index)
                taskParentIndent = indent
                results.append(ObsidianTask(
                    id: id,
                    filePath: filePath,
                    fileName: fileName,
                    day: day,
                    dayKey: dayKey,
                    lineIndex: index,
                    keyword: box.done ? "DONE" : "TODO",
                    isCheckbox: true,
                    isDone: box.done,
                    priority: priority,
                    title: cleanTitle,
                    rawTitle: editableTitle,
                    childLineCount: childLines.count,
                    childLines: childLines,
                    timePrefix: timePrefix,
                    effectiveTimePrefix: validTimePrefix ?? lastManualTimePrefix,
                    origin: origin,
                    rawLine: rawLine
                ))
                continue
            }

            // 2. Logseq-style keyword: - TODO ..., - DOING 🤖 ..., - PAUSED 02:49-04:09 ...
            guard let kwMatch = matchKeyword(rest) else {
                if MarkdownLinePrimitives.trimHorizontalWhitespace(rest).hasPrefix("🤖") {
                    aiParentIndent = indent
                } else if let validTimePrefix {
                    lastManualTimePrefix = validTimePrefix
                }
                continue
            }
            let upper = uppercaseASCIIIfNeeded(kwMatch.keyword)
            let isOpen = openSet.contains(upper)
            let isDone = doneSet.contains(upper)
            guard isOpen || isDone else {
                if MarkdownLinePrimitives.trimHorizontalWhitespace(rest).hasPrefix("🤖") {
                    aiParentIndent = indent
                } else if let validTimePrefix {
                    lastManualTimePrefix = validTimePrefix
                }
                continue
            }

            var afterKw = MarkdownLinePrimitives.trimHorizontalWhitespace(kwMatch.remainder)
            var priority: TaskPriority?
            if let pMatch = matchPriority(afterKw) {
                priority = pMatch.priority
                afterKw = MarkdownLinePrimitives.trimHorizontalWhitespace(pMatch.remainder)
            }
            var isAgentRecord = false
            if let agentPrefix = ObsidianLineScanner.stripLeadingAgentMarker(afterKw) {
                isAgentRecord = true
                afterKw = agentPrefix.remainder
                aiParentIndent = indent
            }
            var timeRangeText: String?
            var rangeLatestTime: String?
            if let rangeMatch = ObsidianLineScanner.matchInlineTimeRange(afterKw) {
                timeRangeText = rangeMatch.rangeText
                rangeLatestTime = rangeMatch.latestTime
                afterKw = MarkdownLinePrimitives.trimHorizontalWhitespace(rangeMatch.remainder)
            }
            if !isAgentRecord, let validTimePrefix {
                lastManualTimePrefix = validTimePrefix
            }

            var editableTitle = cleanEditableTitle(afterKw)
            if isAgentRecord {
                editableTitle = ObsidianLineScanner.stripOuterBold(editableTitle)
            }
            let cleanTitle = MarkdownLinePrimitives.cleanDisplayTitle(fromEditable: editableTitle)
            guard !cleanTitle.isEmpty else { continue }
            let id = "\(filePath):\(index)"
            let childLines = MarkdownLinePrimitives.extractChildLines(in: lines, parentIndex: index)
            if !isAgentRecord {
                taskParentIndent = indent
            }
            let effectiveTime = rangeLatestTime ?? validTimePrefix ?? (isAgentRecord ? nil : lastManualTimePrefix)
            results.append(ObsidianTask(
                id: id,
                filePath: filePath,
                fileName: fileName,
                day: day,
                dayKey: dayKey,
                lineIndex: index,
                keyword: upper,
                isCheckbox: false,
                isDone: isDone,
                priority: priority,
                title: cleanTitle,
                rawTitle: editableTitle,
                childLineCount: childLines.count,
                childLines: childLines,
                timePrefix: timePrefix,
                effectiveTimePrefix: effectiveTime,
                isAgentRecord: isAgentRecord,
                timeRangeText: timeRangeText,
                origin: origin,
                rawLine: rawLine
            ))
        }
        return results
    }

    private static let agentDeckTurnMarker: [UInt8] = Array("<!-- ad-turn:".utf8)

    private static func containsAgentDeckTurnMarker(_ line: String) -> Bool {
        guard line.utf8.contains(0x3C /* < */) else { return false }
        let m = agentDeckTurnMarker
        let mCount = m.count
        let fast = line.utf8.withContiguousStorageIfAvailable { buf -> Bool in
            let n = buf.count
            guard n >= mCount else { return false }
            let limit = n - mCount
            var i = 0
            while i <= limit {
                if buf[i] == 0x3C {
                    var matched = true
                    var j = 1
                    while j < mCount {
                        if buf[i + j] != m[j] { matched = false; break }
                        j += 1
                    }
                    if matched { return true }
                }
                i += 1
            }
            return false
        }
        return fast ?? line.contains("<!-- ad-turn:")
    }

    private static func uppercaseASCIIIfNeeded(_ s: String) -> String {
        for b in s.utf8 {
            if b >= 0x61 && b <= 0x7A { return s.uppercased() }
            if b >= 0x80 { return s.uppercased() }
        }
        return s
    }

    /// Safely toggle one task or bullet line between open and DONE, preserving line endings and refusing stale edits.
    public static func toggleLine(
        in text: String,
        lineIndex: Int,
        expectedRawLine: String,
        toDone: Bool,
        restoreKeyword: String = "TODO",
        keywords: ObsidianKeywordConfig = .default
    ) -> Result<(updatedText: String, updatedLine: String), ObsidianWriteError> {
        OutlineBulletCodec.apply(
            .toggleDone(toDone: toDone, restoreKeyword: restoreKeyword),
            in: text,
            lineIndex: lineIndex,
            expectedRawLine: expectedRawLine,
            keywords: keywords
        ).flatMap { res in
            guard let updatedLine = res.updatedLine else { return .failure(.lineChanged) }
            return .success((updatedText: res.updatedText, updatedLine: updatedLine))
        }
    }

    /// Safely replace a task's keyword or checkbox marker (or promote a plain bullet) with `keyword`.
    public static func setKeyword(
        in text: String,
        lineIndex: Int,
        expectedRawLine: String,
        to keyword: String,
        keywords: ObsidianKeywordConfig = .default
    ) -> Result<(updatedText: String, updatedLine: String, normalizedKeyword: String), ObsidianWriteError> {
        OutlineBulletCodec.apply(
            .setKeyword(keyword),
            in: text,
            lineIndex: lineIndex,
            expectedRawLine: expectedRawLine,
            keywords: keywords
        ).flatMap { res in
            guard let updatedLine = res.updatedLine, let normalizedKeyword = res.normalizedKeyword else {
                return .failure(.lineChanged)
            }
            return .success((updatedText: res.updatedText, updatedLine: updatedLine, normalizedKeyword: normalizedKeyword))
        }
    }

    /// Safely set, update, or clear a Logseq `[#A]` / `[#B]` / `[#C]` priority token right after the task marker.
    public static func setPriority(
        in text: String,
        lineIndex: Int,
        expectedRawLine: String,
        priority: TaskPriority?,
        keywords: ObsidianKeywordConfig = .default
    ) -> Result<(updatedText: String, updatedLine: String), ObsidianWriteError> {
        OutlineBulletCodec.apply(
            .setPriority(priority),
            in: text,
            lineIndex: lineIndex,
            expectedRawLine: expectedRawLine,
            keywords: keywords
        ).flatMap { res in
            guard let updatedLine = res.updatedLine else { return .failure(.lineChanged) }
            return .success((updatedText: res.updatedText, updatedLine: updatedLine))
        }
    }

    /// Safely replace a task or bullet's title text while preserving indent, bullet, time prefix, marker, priority, trailing comments, and block ID.
    public static func updateTitle(
        in text: String,
        lineIndex: Int,
        expectedRawLine: String,
        newTitle: String,
        keywords: ObsidianKeywordConfig = .default
    ) -> Result<(updatedText: String, updatedLine: String, cleanTitle: String, rawTitle: String), ObsidianWriteError> {
        OutlineBulletCodec.apply(
            .updateTitle(newTitle),
            in: text,
            lineIndex: lineIndex,
            expectedRawLine: expectedRawLine,
            keywords: keywords
        ).flatMap { res in
            guard let updatedLine = res.updatedLine, let cleanTitle = res.cleanTitle, let rawTitle = res.rawTitle else {
                return .failure(.lineChanged)
            }
            return .success((updatedText: res.updatedText, updatedLine: updatedLine, cleanTitle: cleanTitle, rawTitle: rawTitle))
        }
    }

    /// Safely delete a task line (and optionally its contiguous deeper-indented child lines).
    public static func deleteLine(
        in text: String,
        lineIndex: Int,
        expectedRawLine: String,
        includeChildren: Bool = false
    ) -> Result<(updatedText: String, deletedLineCount: Int), ObsidianWriteError> {
        OutlineBulletCodec.apply(
            .delete(includeChildren: includeChildren),
            in: text,
            lineIndex: lineIndex,
            expectedRawLine: expectedRawLine
        ).map { (updatedText: $0.updatedText, deletedLineCount: $0.deletedLineCount) }
    }

    /// Safely append one or more raw lines to a diary document, inserting above Agent Deck's managed section when present.
    public static func appendLines(
        to text: String,
        lines newLines: [String]
    ) -> Result<(updatedText: String, insertedLines: [String], insertedLineIndex: Int), ObsidianWriteError> {
        guard !newLines.isEmpty else {
            return .failure(.writeFailed("待办内容不能为空"))
        }
        if text.isEmpty {
            return .success((updatedText: newLines.joined(separator: "\n") + "\n", insertedLines: newLines, insertedLineIndex: 0))
        }
        var split = MarkdownLinePrimitives.splitLines(text)
        if let markerIdx = split.lines.firstIndex(where: { $0.trimmingCharacters(in: .whitespaces) == "<!-- agent-deck:layout:start -->" }) {
            let fmEnd = MarkdownLinePrimitives.frontmatterEndIndex(in: split.lines)
            var prevNonEmpty = markerIdx - 1
            while prevNonEmpty >= 0 && split.lines[prevNonEmpty].trimmingCharacters(in: .whitespaces).isEmpty {
                prevNonEmpty -= 1
            }
            let clampedIdx = min(max(fmEnd + 1, prevNonEmpty + 1), markerIdx)
            split.lines.insert(contentsOf: newLines, at: clampedIdx)
            if clampedIdx + newLines.count == markerIdx + newLines.count {
                split.lines.insert("", at: clampedIdx + newLines.count)
            }
            return .success((updatedText: split.joined(), insertedLines: newLines, insertedLineIndex: clampedIdx))
        }
        let insertIdx = split.lines.count
        split.lines.append(contentsOf: newLines)
        return .success((updatedText: split.joined(), insertedLines: newLines, insertedLineIndex: insertIdx))
    }

    /// Safely append a new task line to a diary document, inserting above Agent Deck's managed section when present.
    public static func appendTask(
        to text: String,
        title: String,
        priority: TaskPriority? = nil,
        keyword: String = "TODO"
    ) -> Result<(updatedText: String, insertedLine: String, insertedLineIndex: Int), ObsidianWriteError> {
        let sanitized = MarkdownLinePrimitives.sanitizeSingleLine(title)
        guard !sanitized.isEmpty else {
            return .failure(.writeFailed("待办内容不能为空"))
        }
        let normalizedKeyword = keyword.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        let kw = normalizedKeyword.isEmpty ? "TODO" : normalizedKeyword
        let priorityPart = priority.map { " \($0.logseqToken)" } ?? ""
        let insertedLine = "- \(kw)\(priorityPart) \(sanitized)"
        return appendLines(to: text, lines: [insertedLine]).map {
            (updatedText: $0.updatedText, insertedLine: insertedLine, insertedLineIndex: $0.insertedLineIndex)
        }
    }

    /// Moves a task line and its contiguous deeper-indented child lines from `sourceText` into `targetText`.
    public static func moveTaskBlock(
        from sourceText: String,
        lineIndex: Int,
        expectedRawLine: String,
        into targetText: String
    ) -> Result<(updatedSource: String, updatedTarget: String, movedLineCount: Int), ObsidianWriteError> {
        var sourceSplit = MarkdownLinePrimitives.splitLines(sourceText)
        guard let targetIndex = MarkdownLinePrimitives.locateTargetLine(in: sourceSplit, lineIndex: lineIndex, expectedRawLine: expectedRawLine) else {
            return .failure(.lineChanged)
        }
        let childCount = MarkdownLinePrimitives.countChildLines(in: sourceSplit.lines, parentIndex: targetIndex)
        let rawBlock = Array(sourceSplit.lines[targetIndex..<(targetIndex + 1 + childCount)])
        let rootLeading = String(rawBlock[0].prefix(while: { $0 == " " || $0 == "\t" }))
        let block: [String]
        if rootLeading.isEmpty {
            block = rawBlock
        } else {
            let rootVisual = MarkdownLinePrimitives.visualIndent(of: rawBlock[0])
            block = rawBlock.map { line in
                if line.hasPrefix(rootLeading) {
                    return String(line.dropFirst(rootLeading.count))
                }
                return MarkdownLinePrimitives.stripVisualIndent(line, columns: rootVisual)
            }
        }
        let appended = appendLines(to: targetText, lines: block)
        guard case .success(let targetRes) = appended else {
            if case .failure(let err) = appended { return .failure(err) }
            return .failure(.writeFailed("移动失败"))
        }
        sourceSplit.lines.removeSubrange(targetIndex..<(targetIndex + 1 + childCount))
        let updatedSource = sourceSplit.lines.isEmpty ? "" : sourceSplit.joined()
        return .success((updatedSource: updatedSource, updatedTarget: targetRes.updatedText, movedLineCount: block.count))
    }

    // MARK: - Helpers

    private static func diaryFolderURL(vaultPath: String, diaryFolder: String) -> URL {
        URL(fileURLWithPath: NSString(string: vaultPath).expandingTildeInPath, isDirectory: true)
            .appendingPathComponent(diaryFolder, isDirectory: true)
    }

    private static func matchTimePrefix(_ body: String) -> (raw: String, label: String, remainder: String)? {
        ObsidianLineScanner.matchTimePrefix(body)
    }

    private static func matchPriority(_ body: String) -> (priority: TaskPriority, remainder: String)? {
        guard let match = ObsidianLineScanner.matchPriority(body) else { return nil }
        return (match.priority, match.remainder)
    }

    private static func matchKeyword(_ body: String) -> (keyword: String, remainder: String)? {
        ObsidianLineScanner.matchKeyword(body)
    }

    public static func cleanEditableTitle(_ raw: String) -> String {
        MarkdownLinePrimitives.cleanEditableTitle(raw)
    }

    public static func cleanDisplayTitle(_ raw: String) -> String {
        MarkdownLinePrimitives.cleanDisplayTitle(raw)
    }
}
