import Foundation

public enum ObsidianTaskParser {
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
        let expandedVault = NSString(string: vaultPath).expandingTildeInPath
        let folderURL = URL(fileURLWithPath: expandedVault, isDirectory: true)
            .appendingPathComponent(diaryFolder, isDirectory: true)

        let swiftFmt = convertMomentDateFormat(dateFormat)
        let df = DateFormatter()
        df.locale = Locale(identifier: "en_US_POSIX")
        df.calendar = calendar
        df.timeZone = calendar.timeZone
        df.dateFormat = swiftFmt

        let keyFmt = DateFormatter()
        keyFmt.locale = Locale(identifier: "en_US_POSIX")
        keyFmt.calendar = calendar
        keyFmt.timeZone = calendar.timeZone
        keyFmt.dateFormat = "yyyy-MM-dd"

        let start = dayBoundary.logicalDay(for: referenceDate, calendar: calendar)
        return (0..<count).compactMap { offset in
            guard let date = calendar.date(byAdding: .day, value: -offset, to: start) else { return nil }
            let name = df.string(from: date)
            let path = folderURL.appendingPathComponent("\(name).md").path
            return (date: date, dayKey: keyFmt.string(from: date), path: path)
        }
    }

    public static func parse(
        text: String,
        filePath: String,
        day: Date,
        dayKey: String,
        keywords: ObsidianKeywordConfig = .default
    ) -> [ObsidianTask] {
        let fileName = (filePath as NSString).lastPathComponent
        let openSet = keywords.openSet
        let doneSet = keywords.doneSet
        let lines = MarkdownLinePrimitives.splitLines(text).lines

        var results: [ObsidianTask] = []
        var inFrontmatter = false
        var inCodeFence = false
        var aiParentIndent: Int?
        var lastManualTimePrefix: String?

        for (index, rawLine) in lines.enumerated() {
            let trimmed = rawLine.trimmingCharacters(in: .whitespaces)

            // YAML frontmatter at top of file
            if index == 0 && trimmed == "---" {
                inFrontmatter = true
                continue
            }
            if inFrontmatter {
                if trimmed == "---" || trimmed == "..." { inFrontmatter = false }
                continue
            }

            // Fenced code blocks
            if trimmed.hasPrefix("```") || trimmed.hasPrefix("~~~") {
                inCodeFence.toggle()
                continue
            }
            if inCodeFence { continue }

            // Blank line ends AI child block only if next non-blank isn't indented; ignore here
            if trimmed.isEmpty { continue }

            let indent = MarkdownLinePrimitives.visualIndent(of: rawLine)
            if let aiIndent = aiParentIndent {
                if indent > aiIndent {
                    // Child line underneath a skipped 🤖 AI record
                    continue
                } else {
                    aiParentIndent = nil
                }
            }

            // Always skip agent-deck turn logs
            if rawLine.contains("<!-- ad-turn:") { continue }

            guard let parsedBullet = MarkdownLinePrimitives.matchBullet(rawLine) else { continue }
            var rest = parsedBullet.body

            // Optional leading **HH:MM** prefix
            var timePrefix: String?
            if let tp = matchTimePrefix(rest) {
                timePrefix = tp.label
                rest = tp.remainder
            }
            let validTimePrefix = timePrefix.flatMap { DayBoundary(timeString: $0) != nil ? $0 : nil }

            // 1. Standard Markdown checkbox: - [ ] / - [x]
            if let box = MarkdownLinePrimitives.matchCheckbox(rest) {
                var afterBox = box.remainder.trimmingCharacters(in: .whitespaces)
                var priority: TaskPriority?
                if let pMatch = matchPriority(afterBox) {
                    priority = pMatch.priority
                    afterBox = pMatch.remainder.trimmingCharacters(in: .whitespaces)
                }
                if afterBox.hasPrefix("🤖") {
                    aiParentIndent = indent
                    continue
                }
                if let validTimePrefix {
                    lastManualTimePrefix = validTimePrefix
                }
                let cleanTitle = cleanDisplayTitle(afterBox)
                let editableTitle = cleanEditableTitle(afterBox)
                guard !cleanTitle.isEmpty else { continue }
                let id = "\(filePath):\(index)"
                let childCount = MarkdownLinePrimitives.countChildLines(in: lines, parentIndex: index)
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
                    childLineCount: childCount,
                    timePrefix: timePrefix,
                    effectiveTimePrefix: validTimePrefix ?? lastManualTimePrefix,
                    rawLine: rawLine
                ))
                continue
            }

            // 2. Logseq-style keyword: - TODO ..., - TOREVIEW ..., - DONE ...
            guard let kwMatch = matchKeyword(rest) else {
                if rest.trimmingCharacters(in: .whitespaces).hasPrefix("🤖") {
                    aiParentIndent = indent
                } else if let validTimePrefix {
                    lastManualTimePrefix = validTimePrefix
                }
                continue
            }
            let upper = kwMatch.keyword.uppercased()
            let isOpen = openSet.contains(upper)
            let isDone = doneSet.contains(upper)
            guard isOpen || isDone else {
                if rest.trimmingCharacters(in: .whitespaces).hasPrefix("🤖") {
                    aiParentIndent = indent
                } else if let validTimePrefix {
                    lastManualTimePrefix = validTimePrefix
                }
                continue
            }

            var afterKw = kwMatch.remainder.trimmingCharacters(in: .whitespaces)
            var priority: TaskPriority?
            if let pMatch = matchPriority(afterKw) {
                priority = pMatch.priority
                afterKw = pMatch.remainder.trimmingCharacters(in: .whitespaces)
            }
            if afterKw.hasPrefix("🤖") {
                aiParentIndent = indent
                continue
            }
            if let validTimePrefix {
                lastManualTimePrefix = validTimePrefix
            }

            let cleanTitle = cleanDisplayTitle(afterKw)
            let editableTitle = cleanEditableTitle(afterKw)
            guard !cleanTitle.isEmpty else { continue }
            let id = "\(filePath):\(index)"
            let childCount = MarkdownLinePrimitives.countChildLines(in: lines, parentIndex: index)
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
                childLineCount: childCount,
                timePrefix: timePrefix,
                effectiveTimePrefix: validTimePrefix ?? lastManualTimePrefix,
                rawLine: rawLine
            ))
        }
        return results
    }

    /// Safely toggle one task line between open and DONE, preserving line endings and refusing stale edits.
    public static func toggleLine(
        in text: String,
        lineIndex: Int,
        expectedRawLine: String,
        toDone: Bool,
        restoreKeyword: String = "TODO"
    ) -> Result<(updatedText: String, updatedLine: String), ObsidianWriteError> {
        var split = MarkdownLinePrimitives.splitLines(text)
        guard let targetIndex = MarkdownLinePrimitives.locateTargetLine(in: split, lineIndex: lineIndex, expectedRawLine: expectedRawLine) else {
            return .failure(.lineChanged)
        }

        let original = split.lines[targetIndex]
        guard let updated = replaceTaskMarker(in: original, toDone: toDone, restoreKeyword: restoreKeyword) else {
            return .failure(.lineChanged)
        }
        split.lines[targetIndex] = updated
        return .success((updatedText: split.joined(), updatedLine: updated))
    }

    /// Safely set, update, or clear a Logseq `[#A]` / `[#B]` / `[#C]` priority token right after the task marker.
    public static func setPriority(
        in text: String,
        lineIndex: Int,
        expectedRawLine: String,
        priority: TaskPriority?
    ) -> Result<(updatedText: String, updatedLine: String), ObsidianWriteError> {
        var split = MarkdownLinePrimitives.splitLines(text)
        guard let targetIndex = MarkdownLinePrimitives.locateTargetLine(in: split, lineIndex: lineIndex, expectedRawLine: expectedRawLine) else {
            return .failure(.lineChanged)
        }

        let original = split.lines[targetIndex]
        guard let updated = replaceTaskPriority(in: original, priority: priority) else {
            return .failure(.lineChanged)
        }
        split.lines[targetIndex] = updated
        return .success((updatedText: split.joined(), updatedLine: updated))
    }

    /// Safely replace a task's title text while preserving indent, bullet, time prefix, marker, priority, trailing comments, and block ID.
    public static func updateTitle(
        in text: String,
        lineIndex: Int,
        expectedRawLine: String,
        newTitle: String
    ) -> Result<(updatedText: String, updatedLine: String, cleanTitle: String, rawTitle: String), ObsidianWriteError> {
        let sanitized = MarkdownLinePrimitives.sanitizeSingleLine(newTitle)
        guard !sanitized.isEmpty else {
            return .failure(.writeFailed("标题不能为空"))
        }

        var split = MarkdownLinePrimitives.splitLines(text)
        guard let targetIndex = MarkdownLinePrimitives.locateTargetLine(in: split, lineIndex: lineIndex, expectedRawLine: expectedRawLine) else {
            return .failure(.lineChanged)
        }

        let original = split.lines[targetIndex]
        guard let parts = replaceTaskTitle(in: original, newTitle: sanitized) else {
            return .failure(.lineChanged)
        }

        split.lines[targetIndex] = parts.updatedLine
        return .success((
            updatedText: split.joined(),
            updatedLine: parts.updatedLine,
            cleanTitle: cleanDisplayTitle(parts.bodyWithMeta),
            rawTitle: cleanEditableTitle(parts.bodyWithMeta)
        ))
    }

    /// Safely delete a task line (and optionally its contiguous deeper-indented child lines).
    public static func deleteLine(
        in text: String,
        lineIndex: Int,
        expectedRawLine: String,
        includeChildren: Bool = false
    ) -> Result<(updatedText: String, deletedLineCount: Int), ObsidianWriteError> {
        var split = MarkdownLinePrimitives.splitLines(text)
        guard let targetIndex = MarkdownLinePrimitives.locateTargetLine(in: split, lineIndex: lineIndex, expectedRawLine: expectedRawLine) else {
            return .failure(.lineChanged)
        }

        let childCount = MarkdownLinePrimitives.countChildLines(in: split.lines, parentIndex: targetIndex)
        if childCount > 0 && !includeChildren {
            return .failure(.hasChildren(childCount))
        }

        let removeCount = 1 + childCount
        split.lines.removeSubrange(targetIndex..<(targetIndex + removeCount))

        if split.lines.isEmpty {
            return .success((updatedText: "", deletedLineCount: removeCount))
        }
        return .success((updatedText: split.joined(), deletedLineCount: removeCount))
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

        if text.isEmpty {
            return .success((updatedText: insertedLine + "\n", insertedLine: insertedLine, insertedLineIndex: 0))
        }

        var split = MarkdownLinePrimitives.splitLines(text)

        if let markerIdx = split.lines.firstIndex(where: { $0.trimmingCharacters(in: .whitespaces) == "<!-- agent-deck:layout:start -->" }) {
            let fmEnd = MarkdownLinePrimitives.frontmatterEndIndex(in: split.lines)
            var prevNonEmpty = markerIdx - 1
            while prevNonEmpty >= 0 && split.lines[prevNonEmpty].trimmingCharacters(in: .whitespaces).isEmpty {
                prevNonEmpty -= 1
            }
            let insertIdx = max(fmEnd + 1, prevNonEmpty + 1)
            let clampedIdx = min(insertIdx, markerIdx)
            split.lines.insert(insertedLine, at: clampedIdx)
            if clampedIdx + 1 == markerIdx + 1 {
                split.lines.insert("", at: clampedIdx + 1)
            }
            return .success((updatedText: split.joined(), insertedLine: insertedLine, insertedLineIndex: clampedIdx))
        }

        let insertIdx = split.lines.count
        split.lines.append(insertedLine)
        return .success((updatedText: split.joined(), insertedLine: insertedLine, insertedLineIndex: insertIdx))
    }

    // MARK: - Helpers

    private static func convertMomentDateFormat(_ fmt: String) -> String {
        fmt
            .replacingOccurrences(of: "YYYY", with: "yyyy")
            .replacingOccurrences(of: "DD", with: "dd")
    }

    private static func matchTimePrefix(_ body: String) -> (raw: String, label: String, remainder: String)? {
        guard let range = body.range(of: #"^\*\*(\d{1,2}[:：]\d{2})\*\*[ \t]*"#, options: .regularExpression) else {
            return nil
        }
        let raw = String(body[range])
        let label = raw
            .replacingOccurrences(of: "*", with: "")
            .trimmingCharacters(in: .whitespaces)
        return (raw, label, String(body[range.upperBound...]))
    }

    private static func matchPriority(_ body: String) -> (priority: TaskPriority, remainder: String)? {
        guard let range = body.range(of: #"^\[#([ABCabc])\](?=[ \t]|$)"#, options: .regularExpression),
              let priority = TaskPriority.fromLogseq(String(body[range]))
        else { return nil }
        return (priority, String(body[range.upperBound...]))
    }

    private static func matchKeyword(_ body: String) -> (keyword: String, remainder: String)? {
        guard let range = body.range(of: #"^[A-Za-z][A-Za-z0-9_-]*(?=[ \t]|$)"#, options: .regularExpression) else {
            return nil
        }
        return (String(body[range]), String(body[range.upperBound...]))
    }

    private static func replaceTaskPriority(in line: String, priority: TaskPriority?) -> String? {
        guard let bullet = MarkdownLinePrimitives.matchBullet(line) else { return nil }
        var prefix = bullet.prefix
        var rest = bullet.body

        if let tp = matchTimePrefix(rest) {
            prefix += tp.raw
            rest = tp.remainder
        }

        let markerRange: Range<String.Index>?
        if let boxRange = rest.range(of: #"^\[([ xX])\](?=[ \t]|$)"#, options: .regularExpression) {
            markerRange = boxRange
        } else {
            markerRange = rest.range(of: #"^[A-Za-z][A-Za-z0-9_-]*(?=[ \t]|$)"#, options: .regularExpression)
        }
        guard let markerRange else { return nil }

        prefix += String(rest[markerRange])
        let afterMarker = String(rest[markerRange.upperBound...])
        let contentAfterSpaces = afterMarker.drop(while: { $0 == " " || $0 == "\t" })
        let contentStr = String(contentAfterSpaces)

        if let existing = contentStr.range(of: #"^\[#([ABCabc])\](?=[ \t]|$)"#, options: .regularExpression) {
            let afterToken = String(contentStr[existing.upperBound...])
            let tail = String(afterToken.drop(while: { $0 == " " || $0 == "\t" }))
            if let priority {
                let lead = afterMarker.prefix(while: { $0 == " " || $0 == "\t" })
                let leadingSep = lead.isEmpty ? " " : String(lead)
                return tail.isEmpty
                    ? prefix + leadingSep + priority.logseqToken
                    : prefix + leadingSep + priority.logseqToken + " " + tail
            } else {
                return tail.isEmpty ? prefix : prefix + " " + tail
            }
        } else {
            guard let priority else { return line }
            return contentStr.isEmpty
                ? prefix + " " + priority.logseqToken
                : prefix + " " + priority.logseqToken + " " + contentStr
        }
    }

    private static func replaceTaskMarker(in line: String, toDone: Bool, restoreKeyword: String) -> String? {
        guard let bullet = MarkdownLinePrimitives.matchBullet(line) else { return nil }
        var prefix = bullet.prefix
        var rest = bullet.body

        if let tp = matchTimePrefix(rest) {
            prefix += tp.raw
            rest = tp.remainder
        }

        if let boxRange = rest.range(of: #"^\[([ xX])\](?=[ \t]|$)"#, options: .regularExpression) {
            let newBox = toDone ? "[x]" : "[ ]"
            return prefix + newBox + String(rest[boxRange.upperBound...])
        }

        if let kwRange = rest.range(of: #"^[A-Za-z][A-Za-z0-9_-]*(?=[ \t]|$)"#, options: .regularExpression) {
            let targetKw = toDone ? "DONE" : restoreKeyword.uppercased()
            return prefix + targetKw + String(rest[kwRange.upperBound...])
        }
        return nil
    }

    private static func replaceTaskTitle(in line: String, newTitle: String) -> (updatedLine: String, bodyWithMeta: String)? {
        guard let bullet = MarkdownLinePrimitives.matchBullet(line) else { return nil }
        var prefix = bullet.prefix
        var rest = bullet.body

        if let tp = matchTimePrefix(rest) {
            prefix += tp.raw
            rest = tp.remainder
        }

        let markerRange: Range<String.Index>?
        if let boxRange = rest.range(of: #"^\[([ xX])\](?=[ \t]|$)"#, options: .regularExpression) {
            markerRange = boxRange
        } else {
            markerRange = rest.range(of: #"^[A-Za-z][A-Za-z0-9_-]*(?=[ \t]|$)"#, options: .regularExpression)
        }
        guard let markerRange else { return nil }

        prefix += String(rest[markerRange])
        var afterMarker = String(rest[markerRange.upperBound...])
        let leadingSpaces = String(afterMarker.prefix(while: { $0 == " " || $0 == "\t" }))
        afterMarker = String(afterMarker.dropFirst(leadingSpaces.count))

        if let priorityRange = afterMarker.range(of: #"^\[#([ABCabc])\](?=[ \t]|$)"#, options: .regularExpression) {
            prefix += (leadingSpaces.isEmpty ? " " : leadingSpaces) + String(afterMarker[priorityRange])
            let afterPriority = String(afterMarker[priorityRange.upperBound...])
            let pLead = String(afterPriority.prefix(while: { $0 == " " || $0 == "\t" }))
            afterMarker = String(afterPriority.dropFirst(pLead.count))
            prefix += pLead.isEmpty ? " " : pLead
        } else {
            prefix += leadingSpaces.isEmpty ? " " : leadingSpaces
        }

        let trailingMeta = MarkdownLinePrimitives.extractTrailingMetadata(from: afterMarker)
        let bodyWithMeta = newTitle + trailingMeta
        return (updatedLine: prefix + bodyWithMeta, bodyWithMeta: bodyWithMeta)
    }

    public static func cleanEditableTitle(_ raw: String) -> String {
        MarkdownLinePrimitives.cleanEditableTitle(raw)
    }

    public static func cleanDisplayTitle(_ raw: String) -> String {
        MarkdownLinePrimitives.cleanDisplayTitle(raw)
    }
}
