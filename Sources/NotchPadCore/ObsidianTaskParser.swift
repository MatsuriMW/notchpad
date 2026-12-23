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
    public let title: String
    public let timePrefix: String?
    public var rawLine: String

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
        title: String,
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
        self.title = title
        self.timePrefix = timePrefix
        self.rawLine = rawLine
    }
}

public enum ObsidianWriteError: Error, Equatable, Sendable {
    case lineChanged
    case fileUnreadable(String)
    case writeFailed(String)

    public var localizedMessage: String {
        switch self {
        case .lineChanged: return "原文已变更，未写入"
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
        df.dateFormat = swiftFmt

        let keyFmt = DateFormatter()
        keyFmt.locale = Locale(identifier: "en_US_POSIX")
        keyFmt.calendar = calendar
        keyFmt.dateFormat = "yyyy-MM-dd"

        let start = calendar.startOfDay(for: referenceDate)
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
                let afterBox = box.remainder.trimmingCharacters(in: .whitespaces)
                if afterBox.hasPrefix("🤖") {
                    aiParentIndent = indent
                    continue
                }
                let cleanTitle = cleanDisplayTitle(afterBox)
                guard !cleanTitle.isEmpty else { continue }
                let id = "\(filePath):\(index)"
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
                    title: cleanTitle,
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

            let afterKw = kwMatch.remainder.trimmingCharacters(in: .whitespaces)
            if afterKw.hasPrefix("🤖") {
                aiParentIndent = indent
                continue
            }

            let cleanTitle = cleanDisplayTitle(afterKw)
            guard !cleanTitle.isEmpty else { continue }
            let id = "\(filePath):\(index)"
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
                title: cleanTitle,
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
        let targetIndex: Int
        if split.lines.indices.contains(lineIndex), split.lines[lineIndex] == expectedRawLine {
            targetIndex = lineIndex
        } else {
            let matches = split.lines.enumerated().compactMap { $0.element == expectedRawLine ? $0.offset : nil }
            guard matches.count == 1 else {
                return .failure(.lineChanged)
            }
            targetIndex = matches[0]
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

    // MARK: - Helpers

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

    public static func cleanDisplayTitle(_ raw: String) -> String {
        var s = raw
        // Strip HTML comments (e.g. <!-- ... -->)
        s = s.replacingOccurrences(of: #"<!--.*?-->"#, with: "", options: .regularExpression)
        // Strip trailing Obsidian block ID (e.g. ^agy-host-chat-2b67y4008u)
        s = s.replacingOccurrences(of: #"\s+\^[A-Za-z0-9_-]+\s*$"#, with: "", options: .regularExpression)
        // Convert [[target|alias]] -> alias
        s = s.replacingOccurrences(of: #"\[\[[^\]|]+\|([^\]]+)\]\]"#, with: "$1", options: .regularExpression)
        // Convert [[target]] -> target
        s = s.replacingOccurrences(of: #"\[\[([^\]]+)\]\]"#, with: "$1", options: .regularExpression)
        return s.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
