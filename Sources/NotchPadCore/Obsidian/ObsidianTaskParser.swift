import Foundation

public struct ObsidianKeywordConfig: Equatable, Sendable {
    public var openKeywords: [String]
    public var doneKeywords: [String]

    public init(openKeywords: [String], doneKeywords: [String]) {
        self.openKeywords = Self.normalize(openKeywords)
        self.doneKeywords = Self.normalize(doneKeywords)
    }

    public static let `default` = ObsidianKeywordConfig(
        openKeywords: [
            "TODO", "DOING", "NOW", "LATER", "WAITING",
            "PAUSED", "TOREVIEW", "NEEDOK", "HITLIMIT",
            "ERRORED", "QUEUED", "DELEGATED", "SUSPENDED", "MAYBE",
            "TODOFORAI", "TODO4AI", "TODO2AI", "TODOTOAI",
        ],
        doneKeywords: [
            "DONE", "CANCELED", "CANCELLED", "FAILED",
        ]
    )

    public var openSet: Set<String> { Set(openKeywords) }
    public var doneSet: Set<String> { Set(doneKeywords) }

    /// Merge custom keywords from `.obsidian/plugins/logseq-style-tasks/data.json`.
    /// Generic YES/NO completed keywords are excluded to avoid false positives in notes.
    public static func mergingLogseqData(_ data: Data, base: ObsidianKeywordConfig = .default) -> ObsidianKeywordConfig {
        struct LogseqData: Decodable {
            var additionalInactiveKeywords: [String]?
            var additionalActiveKeywords: [String]?
            var additionalWaitingKeywords: [String]?
            var additionalCompletedKeywords: [String]?
        }
        guard let parsed = try? JSONDecoder().decode(LogseqData.self, from: data) else {
            return base
        }
        let excludedDone: Set<String> = ["YES", "NO"]
        var open = base.openKeywords
        open.append(contentsOf: parsed.additionalInactiveKeywords ?? [])
        open.append(contentsOf: parsed.additionalActiveKeywords ?? [])
        open.append(contentsOf: parsed.additionalWaitingKeywords ?? [])

        var done = base.doneKeywords
        for kw in parsed.additionalCompletedKeywords ?? [] {
            let up = kw.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
            if !up.isEmpty && !excludedDone.contains(up) {
                done.append(up)
            }
        }
        return ObsidianKeywordConfig(openKeywords: open, doneKeywords: done)
    }

    private static func normalize(_ list: [String]) -> [String] {
        var seen = Set<String>()
        var out: [String] = []
        for raw in list {
            let up = raw.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
            guard !up.isEmpty, seen.insert(up).inserted else { continue }
            out.append(up)
        }
        return out
    }
}

public struct ObsidianTask: Identifiable, Equatable, Sendable {
    public let id: String
    public let filePath: String
    public let fileName: String
    public let day: Date
    public let dayKey: String
    public let lineIndex: Int
    public var keyword: String
    public let isCheckbox: Bool
    public var isDone: Bool
    public var priority: TaskPriority?
    public var title: String
    public var rawTitle: String
    public let childLineCount: Int
    public let timePrefix: String?
    public var rawLine: String

    /// Stable key for local pinning across line shifts and priority changes.
    public var pinKey: String {
        "obs:\(filePath)|\(title)"
    }

    public init(
        id: String,
        filePath: String,
        fileName: String,
        day: Date,
        dayKey: String,
        lineIndex: Int,
        keyword: String,
        isCheckbox: Bool,
        isDone: Bool,
        priority: TaskPriority? = nil,
        title: String,
        rawTitle: String? = nil,
        childLineCount: Int = 0,
        timePrefix: String?,
        rawLine: String
    ) {
        self.id = id
        self.filePath = filePath
        self.fileName = fileName
        self.day = day
        self.dayKey = dayKey
        self.lineIndex = lineIndex
        self.keyword = keyword
        self.isCheckbox = isCheckbox
        self.isDone = isDone
        self.priority = priority
        self.title = title
        self.rawTitle = rawTitle ?? title
        self.childLineCount = childLineCount
        self.timePrefix = timePrefix
        self.rawLine = rawLine
    }
}

public enum ObsidianWriteError: Error, Equatable, Sendable {
    case lineChanged
    case hasChildren(Int)
    case fileUnreadable(String)
    case writeFailed(String)

    public var localizedMessage: String {
        switch self {
        case .lineChanged: return "原文已变更，未写入"
        case .hasChildren(let count): return "该条目下有 \(count) 行子内容，需确认后删除"
        case .fileUnreadable(let m): return "读不到文件：\(m)"
        case .writeFailed(let m): return "写入失败：\(m)"
        }
    }
}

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
        let lines = splitLines(text).lines

        var results: [ObsidianTask] = []
        var inFrontmatter = false
        var inCodeFence = false
        var aiParentIndent: Int?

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

            let indent = visualIndent(of: rawLine)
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

            guard let parsedBullet = matchBullet(rawLine) else { continue }
            var rest = parsedBullet.body

            // Optional leading **HH:MM** prefix
            var timePrefix: String?
            if let tp = matchTimePrefix(rest) {
                timePrefix = tp.label
                rest = tp.remainder
            }

            // 1. Standard Markdown checkbox: - [ ] / - [x]
            if let box = matchCheckbox(rest) {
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
                let cleanTitle = cleanDisplayTitle(afterBox)
                let editableTitle = cleanEditableTitle(afterBox)
                guard !cleanTitle.isEmpty else { continue }
                let id = "\(filePath):\(index)"
                let childCount = countChildLines(in: lines, parentIndex: index)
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
                    rawLine: rawLine
                ))
                continue
            }

            // 2. Logseq-style keyword: - TODO ..., - TOREVIEW ..., - DONE ...
            guard let kwMatch = matchKeyword(rest) else { continue }
            let upper = kwMatch.keyword.uppercased()
            let isOpen = openSet.contains(upper)
            let isDone = doneSet.contains(upper)
            guard isOpen || isDone else { continue }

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

            let cleanTitle = cleanDisplayTitle(afterKw)
            let editableTitle = cleanEditableTitle(afterKw)
            guard !cleanTitle.isEmpty else { continue }
            let id = "\(filePath):\(index)"
            let childCount = countChildLines(in: lines, parentIndex: index)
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
        var split = splitLines(text)
        guard let targetIndex = locateTargetLine(in: split, lineIndex: lineIndex, expectedRawLine: expectedRawLine) else {
            return .failure(.lineChanged)
        }

        let original = split.lines[targetIndex]
        guard let updated = replaceTaskMarker(in: original, toDone: toDone, restoreKeyword: restoreKeyword) else {
            return .failure(.lineChanged)
        }
        split.lines[targetIndex] = updated
        let trailing = split.hasTrailingNewline ? split.separator : ""
        let joined = split.lines.joined(separator: split.separator) + trailing
        return .success((updatedText: joined, updatedLine: updated))
    }

    /// Safely set, update, or clear a Logseq `[#A]` / `[#B]` / `[#C]` priority token right after the task marker.
    public static func setPriority(
        in text: String,
        lineIndex: Int,
        expectedRawLine: String,
        priority: TaskPriority?
    ) -> Result<(updatedText: String, updatedLine: String), ObsidianWriteError> {
        var split = splitLines(text)
        guard let targetIndex = locateTargetLine(in: split, lineIndex: lineIndex, expectedRawLine: expectedRawLine) else {
            return .failure(.lineChanged)
        }

        let original = split.lines[targetIndex]
        guard let updated = replaceTaskPriority(in: original, priority: priority) else {
            return .failure(.lineChanged)
        }
        split.lines[targetIndex] = updated
        let trailing = split.hasTrailingNewline ? split.separator : ""
        let joined = split.lines.joined(separator: split.separator) + trailing
        return .success((updatedText: joined, updatedLine: updated))
    }

    /// Safely replace a task's title text while preserving indent, bullet, time prefix, marker, priority, trailing comments, and block ID.
    public static func updateTitle(
        in text: String,
        lineIndex: Int,
        expectedRawLine: String,
        newTitle: String
    ) -> Result<(updatedText: String, updatedLine: String, cleanTitle: String, rawTitle: String), ObsidianWriteError> {
        let sanitized = sanitizeSingleLineTitle(newTitle)
        guard !sanitized.isEmpty else {
            return .failure(.writeFailed("标题不能为空"))
        }

        var split = splitLines(text)
        guard let targetIndex = locateTargetLine(in: split, lineIndex: lineIndex, expectedRawLine: expectedRawLine) else {
            return .failure(.lineChanged)
        }

        let original = split.lines[targetIndex]
        guard let parts = replaceTaskTitle(in: original, newTitle: sanitized) else {
            return .failure(.lineChanged)
        }

        split.lines[targetIndex] = parts.updatedLine
        let trailing = split.hasTrailingNewline ? split.separator : ""
        let joined = split.lines.joined(separator: split.separator) + trailing
        return .success((
            updatedText: joined,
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
        var split = splitLines(text)
        guard let targetIndex = locateTargetLine(in: split, lineIndex: lineIndex, expectedRawLine: expectedRawLine) else {
            return .failure(.lineChanged)
        }

        let childCount = countChildLines(in: split.lines, parentIndex: targetIndex)
        if childCount > 0 && !includeChildren {
            return .failure(.hasChildren(childCount))
        }

        let removeCount = 1 + childCount
        split.lines.removeSubrange(targetIndex..<(targetIndex + removeCount))

        if split.lines.isEmpty {
            return .success((updatedText: "", deletedLineCount: removeCount))
        }
        let trailing = split.hasTrailingNewline ? split.separator : ""
        let joined = split.lines.joined(separator: split.separator) + trailing
        return .success((updatedText: joined, deletedLineCount: removeCount))
    }

    /// Safely append a new task line to a diary document, inserting above Agent Deck's managed section when present.
    public static func appendTask(
        to text: String,
        title: String,
        priority: TaskPriority? = nil,
        keyword: String = "TODO"
    ) -> Result<(updatedText: String, insertedLine: String, insertedLineIndex: Int), ObsidianWriteError> {
        let sanitized = sanitizeSingleLineTitle(title)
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

        var split = splitLines(text)
        let trailing = split.hasTrailingNewline ? split.separator : ""

        if let markerIdx = split.lines.firstIndex(where: { $0.trimmingCharacters(in: .whitespaces) == "<!-- agent-deck:layout:start -->" }) {
            let fmEnd = frontmatterEndIndex(in: split.lines)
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
            let joined = split.lines.joined(separator: split.separator) + trailing
            return .success((updatedText: joined, insertedLine: insertedLine, insertedLineIndex: clampedIdx))
        }

        let insertIdx = split.lines.count
        split.lines.append(insertedLine)
        let joined = split.lines.joined(separator: split.separator) + trailing
        return .success((updatedText: joined, insertedLine: insertedLine, insertedLineIndex: insertIdx))
    }

    // MARK: - Helpers

    private static func countChildLines(in lines: [String], parentIndex: Int) -> Int {
        guard lines.indices.contains(parentIndex) else { return 0 }
        let parentIndent = visualIndent(of: lines[parentIndex])
        var count = 0
        var idx = parentIndex + 1
        while idx < lines.count {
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

    private static func sanitizeSingleLineTitle(_ raw: String) -> String {
        raw.replacingOccurrences(of: "\r\n", with: " ")
            .replacingOccurrences(of: "\n", with: " ")
            .replacingOccurrences(of: "\r", with: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func locateTargetLine(in split: SplitResult, lineIndex: Int, expectedRawLine: String) -> Int? {
        if split.lines.indices.contains(lineIndex), split.lines[lineIndex] == expectedRawLine {
            return lineIndex
        }
        let matches = split.lines.enumerated().compactMap { $0.element == expectedRawLine ? $0.offset : nil }
        return matches.count == 1 ? matches[0] : nil
    }

    private static func convertMomentDateFormat(_ fmt: String) -> String {
        fmt
            .replacingOccurrences(of: "YYYY", with: "yyyy")
            .replacingOccurrences(of: "DD", with: "dd")
    }

    private struct SplitResult {
        var lines: [String]
        var separator: String
        var hasTrailingNewline: Bool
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

    private static func visualIndent(of line: String) -> Int {
        var count = 0
        for ch in line {
            if ch == " " { count += 1 }
            else if ch == "\t" { count += 4 }
            else { break }
        }
        return count
    }

    private static func matchBullet(_ line: String) -> (prefix: String, body: String)? {
        guard let range = line.range(of: #"^[ \t]*[-*][ \t]+"#, options: .regularExpression) else {
            return nil
        }
        return (String(line[range]), String(line[range.upperBound...]))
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

    private static func matchCheckbox(_ body: String) -> (done: Bool, remainder: String)? {
        guard let range = body.range(of: #"^\[([ xX])\](?=[ \t]|$)"#, options: .regularExpression) else {
            return nil
        }
        let token = body[range]
        let done = token.contains("x") || token.contains("X")
        return (done, String(body[range.upperBound...]))
    }

    private static func matchKeyword(_ body: String) -> (keyword: String, remainder: String)? {
        guard let range = body.range(of: #"^[A-Za-z][A-Za-z0-9_-]*(?=[ \t]|$)"#, options: .regularExpression) else {
            return nil
        }
        return (String(body[range]), String(body[range.upperBound...]))
    }

    private static func matchPriority(_ body: String) -> (priority: TaskPriority, remainder: String)? {
        guard let range = body.range(of: #"^\[#([ABCabc])\](?=[ \t]|$)"#, options: .regularExpression),
              let priority = TaskPriority.fromLogseq(String(body[range]))
        else { return nil }
        return (priority, String(body[range.upperBound...]))
    }

    private static func replaceTaskPriority(in line: String, priority: TaskPriority?) -> String? {
        guard let bullet = matchBullet(line) else { return nil }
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
        guard let bullet = matchBullet(line) else { return nil }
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
        guard let bullet = matchBullet(line) else { return nil }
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

        let trailingMeta = extractTrailingMetadata(from: afterMarker)
        let bodyWithMeta = newTitle + trailingMeta
        return (updatedLine: prefix + bodyWithMeta, bodyWithMeta: bodyWithMeta)
    }

    /// Preserves contiguous trailing HTML comments (e.g. `<!-- ... -->`) and Obsidian block IDs (`^id`).
    private static func extractTrailingMetadata(from content: String) -> String {
        guard let range = content.range(
            of: #"(?:[ \t]+(?:<!--(?:[^-]|-(?!->))*-->|\^[A-Za-z0-9_-]+))+[ \t]*$"#,
            options: .regularExpression
        ) else {
            return ""
        }
        return String(content[range])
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
        // Strip any remaining inline HTML comments for compact display text
        s = s.replacingOccurrences(of: #"<!--.*?-->"#, with: "", options: .regularExpression)
        // Convert [[target|alias]] -> alias
        s = s.replacingOccurrences(of: #"\[\[[^\]|]+\|([^\]]+)\]\]"#, with: "$1", options: .regularExpression)
        // Convert [[target]] -> target
        s = s.replacingOccurrences(of: #"\[\[([^\]]+)\]\]"#, with: "$1", options: .regularExpression)
        return s.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
