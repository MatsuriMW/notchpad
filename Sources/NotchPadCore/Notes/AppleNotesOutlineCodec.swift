import Foundation

/// Pure-Foundation codec for storing daily Markdown task outlines inside Apple Notes.
/// Preserves multi-level leading indentation via `&nbsp;` on HTML write and restores it from plaintext reads.
public enum AppleNotesOutlineCodec {
    public static let virtualPathPrefix = "notes://"

    public static func noteVirtualPath(folder: String, dayKey: String) -> String {
        let cleanFolder = folder.trimmingCharacters(in: .whitespacesAndNewlines)
        return "\(virtualPathPrefix)\(cleanFolder)/\(dayKey)"
    }

    /// Encodes a daily note title and Markdown body into Apple Notes HTML preserving indentation.
    public static func encodeHTML(title: String, markdownBody: String) -> String {
        let normalizedBody = markdownBody
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")

        var htmlLines: [String] = ["<div><b>\(escapeHTML(title))</b></div>"]
        if normalizedBody.isEmpty {
            return htmlLines[0]
        }

        var bodyLines = normalizedBody.components(separatedBy: "\n")
        if normalizedBody.hasSuffix("\n"), bodyLines.last == "" {
            bodyLines.removeLast()
        }

        for line in bodyLines {
            if line.isEmpty {
                htmlLines.append("<div><br></div>")
                continue
            }
            var idx = line.startIndex
            var indentSpaces = 0
            while idx < line.endIndex {
                let ch = line[idx]
                if ch == "\t" {
                    indentSpaces += 4
                } else if ch == " " {
                    indentSpaces += 1
                } else {
                    break
                }
                idx = line.index(after: idx)
            }
            let content = escapeHTML(String(line[idx...]))
            let indentPrefix = indentSpaces > 0 ? String(repeating: "&nbsp;", count: indentSpaces) : ""
            if indentPrefix.isEmpty && content.isEmpty {
                htmlLines.append("<div><br></div>")
            } else {
                htmlLines.append("<div>\(indentPrefix)\(content)</div>")
            }
        }
        return htmlLines.joined()
    }

    /// Converts Apple Notes `plaintext` back into clean Markdown suitable for `ObsidianTaskParser`.
    /// Strips the leading title line when it matches `expectedTitle` and turns leading NBSP groups back into tabs/spaces.
    public static func decodePlaintextToMarkdown(plaintext: String, expectedTitle: String) -> String {
        let normalized = plaintext
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
        var lines = normalized.components(separatedBy: "\n")

        // Strip leading blank lines, then strip the note title line if Notes prepends it.
        while let first = lines.first, first.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            lines.removeFirst()
        }
        let targetTitle = expectedTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        if !targetTitle.isEmpty,
           let first = lines.first,
           first.replacingOccurrences(of: "\u{00A0}", with: " ").trimmingCharacters(in: .whitespacesAndNewlines) == targetTitle {
            lines.removeFirst()
            // Notes.app may insert blank (or NBSP-only) spacer lines right after the bold title.
            while let next = lines.first,
                  next.replacingOccurrences(of: "\u{00A0}", with: " ").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                lines.removeFirst()
            }
        }

        // Convert leading NBSP runs to standard indentation (4 spaces -> `\t` for canonical outline nesting).
        let decodedLines = lines.map { line -> String in
            var idx = line.startIndex
            var spaces = 0
            while idx < line.endIndex {
                let ch = line[idx]
                if ch == "\t" {
                    spaces += 4
                } else if ch == " " || ch == "\u{00A0}" {
                    spaces += 1
                } else {
                    break
                }
                idx = line.index(after: idx)
            }
            let rest = String(line[idx...]).replacingOccurrences(of: "\u{00A0}", with: " ")
            if rest.trimmingCharacters(in: .whitespaces).isEmpty {
                return ""
            }
            let tabs = spaces / 4
            let remSpaces = spaces % 4
            return String(repeating: "\t", count: tabs) + String(repeating: " ", count: remSpaces) + rest
        }

        var trimmed = decodedLines
        while let last = trimmed.last, last.isEmpty {
            trimmed.removeLast()
        }
        return trimmed.isEmpty ? "" : trimmed.joined(separator: "\n") + "\n"
    }

    /// Formats a day note title using the same moment-style date tokens as Obsidian diaries.
    public static func formatNoteTitle(for date: Date, format: String, calendar: Calendar = .current) -> String {
        ObsidianLineScanner.formatDiaryDate(date, format: format, calendar: calendar)
    }

    private static func escapeHTML(_ raw: String) -> String {
        raw
            .replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
    }
}
