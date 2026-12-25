import Foundation

public struct TextSelectionEdit: Equatable, Sendable {
    public let replaceRange: NSRange
    public let replacement: String
    public let newSelection: NSRange

    public init(replaceRange: NSRange, replacement: String, newSelection: NSRange) {
        self.replaceRange = replaceRange
        self.replacement = replacement
        self.newSelection = newSelection
    }
}

/// Pure-Foundation editing primitives for multi-line outline capture.
/// Keeps selection math, soft breaks, pair wrapping, and indentation testable without AppKit.
public enum OutlineEditorEngine {
    public static let softBreakToken = "\n\u{200B}  "

    private static let softBreakDeleteCandidates = ["\n\u{200B}  ", "\n\u{200B} ", "\n\u{200B}"]

    private static let pairMap: [String: String] = [
        "(": ")", "[": "]", "{": "}", "<": ">", "\"": "\"", "'": "'", "`": "`",
        "（": "）", "【": "】", "「": "」", "『": "』", "《": "》", "〈": "〉", "“": "”", "‘": "’",
    ]

    private static let closeToOpenMap: [String: String] = {
        var map: [String: String] = [:]
        for (open, close) in pairMap where open != close {
            map[close] = open
        }
        return map
    }()

    /// Joins soft breaks back into the enclosing line, omitting spaces beside CJK/fullwidth scalars.
    public static func collapseSoftBreaks(_ text: String) -> String {
        let normalized = text
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
        guard normalized.contains("\u{200B}") else { return normalized }

        let ns = normalized as NSString
        guard let regex = try? NSRegularExpression(pattern: "[ \t]*\\n\\u200B[ \t]*") else {
            return normalized.replacingOccurrences(of: "\u{200B}", with: "")
        }

        var result = normalized
        let matches = regex.matches(in: normalized, range: NSRange(location: 0, length: ns.length))
        for match in matches.reversed() {
            let nsCurrent = result as NSString
            guard let swiftRange = Range(match.range, in: result) else { continue }
            let beforeIsNewlineOrWide: Bool = {
                guard swiftRange.lowerBound > result.startIndex else { return true }
                let prev = result[result.index(before: swiftRange.lowerBound)]
                return prev == "\n" || isWideScalar(prev.unicodeScalars.last)
            }()
            let afterIsNewlineOrWide: Bool = {
                guard swiftRange.upperBound < result.endIndex else { return true }
                let next = result[swiftRange.upperBound]
                return next == "\n" || isWideScalar(next.unicodeScalars.first)
            }()
            let replacement = (beforeIsNewlineOrWide || afterIsNewlineOrWide) ? "" : " "
            result = nsCurrent.replacingCharacters(in: match.range, with: replacement)
        }
        return result.replacingOccurrences(of: "\u{200B}", with: "")
    }

    /// Wraps selected text with matching delimiter pairs; pressing `[` or `【` twice upgrades to `[[text]]`.
    public static func pairWrapEdit(in text: String, selection: NSRange, insertedChar: String) -> TextSelectionEdit? {
        guard insertedChar.count == 1, selection.length > 0 else { return nil }
        guard let open = pairMap[insertedChar] != nil ? insertedChar : closeToOpenMap[insertedChar],
              let close = pairMap[open]
        else { return nil }

        let ns = text as NSString
        guard selection.location >= 0, selection.location + selection.length <= ns.length else { return nil }
        let selectedText = ns.substring(with: selection)

        let surroundedByBracket: Bool = {
            guard (open == "[" || open == "【"),
                  selection.location >= 1,
                  selection.location + selection.length < ns.length
            else { return false }
            let before = ns.substring(with: NSRange(location: selection.location - 1, length: 1))
            let after = ns.substring(with: NSRange(location: selection.location + selection.length, length: 1))
            return (before == "[" && after == "]") || (before == "【" && after == "】")
        }()

        if surroundedByBracket {
            let replaceRange = NSRange(location: selection.location - 1, length: selection.length + 2)
            let replacement = "[[\(selectedText)]]"
            return TextSelectionEdit(
                replaceRange: replaceRange,
                replacement: replacement,
                newSelection: NSRange(location: selection.location + 1, length: selection.length)
            )
        }

        let openLen = (open as NSString).length
        return TextSelectionEdit(
            replaceRange: selection,
            replacement: "\(open)\(selectedText)\(close)",
            newSelection: NSRange(location: selection.location + openLen, length: selection.length)
        )
    }

    /// Atomically removes a soft break token directly preceding an empty caret.
    public static func softBreakDeleteEdit(in text: String, selection: NSRange) -> TextSelectionEdit? {
        guard selection.length == 0, selection.location >= 2 else { return nil }
        let ns = text as NSString
        guard selection.location <= ns.length else { return nil }
        for suffix in softBreakDeleteCandidates {
            let len = (suffix as NSString).length
            guard selection.location >= len else { continue }
            let range = NSRange(location: selection.location - len, length: len)
            if ns.substring(with: range) == suffix {
                return TextSelectionEdit(
                    replaceRange: range,
                    replacement: "",
                    newSelection: NSRange(location: range.location, length: 0)
                )
            }
        }
        return nil
    }

    /// On indented lines: Return continues the same indentation when non-empty, or outdents one level when blank.
    /// Returns `nil` for top-level lines so standard Return inserts a plain newline.
    public static func outlineReturnEdit(in text: String, selection: NSRange) -> TextSelectionEdit? {
        let ns = text as NSString
        guard selection.location >= 0,
              selection.location + selection.length <= ns.length
        else { return nil }

        let lineRange = ns.lineRange(for: NSRange(location: selection.location, length: 0))
        let lineContent = ns.substring(with: lineRange)
        let withoutNewline = lineContent.trimmingCharacters(in: CharacterSet.newlines)
        let indent = leadingWhitespace(of: withoutNewline)
        guard !indent.isEmpty else { return nil }

        let isBlankLine = withoutNewline.trimmingCharacters(in: .whitespaces).isEmpty
        if isBlankLine && selection.length == 0 {
            let outdented = outdentOnce(withoutNewline)
            let replaceRange = NSRange(location: lineRange.location, length: (withoutNewline as NSString).length)
            return TextSelectionEdit(
                replaceRange: replaceRange,
                replacement: outdented,
                newSelection: NSRange(location: lineRange.location + (outdented as NSString).length, length: 0)
            )
        }

        // Only continue indentation when the caret is at or past the end of leading whitespace.
        let indentEnd = lineRange.location + (indent as NSString).length
        guard selection.location >= indentEnd else { return nil }

        let replacement = "\n" + indent
        let newCaret = selection.location + (replacement as NSString).length
        return TextSelectionEdit(
            replaceRange: selection,
            replacement: replacement,
            newSelection: NSRange(location: newCaret, length: 0)
        )
    }

    /// Indents (`\t`) or outdents (removes one `\t` or up to 4 leading spaces) every line intersecting `selection`.
    public static func indentLinesEdit(in text: String, selection: NSRange, outdent: Bool) -> TextSelectionEdit? {
        let ns = text as NSString
        guard selection.location >= 0, selection.location + selection.length <= ns.length else { return nil }

        // Single empty caret indent simply inserts a tab at the caret (matching original nautilus-capture).
        if !outdent && selection.length == 0 {
            return TextSelectionEdit(
                replaceRange: selection,
                replacement: "\t",
                newSelection: NSRange(location: selection.location + 1, length: 0)
            )
        }

        let blockRange = ns.lineRange(for: selection)
        let block = ns.substring(with: blockRange)
        let hasTrailingNewline = block.hasSuffix("\n")
        let body = hasTrailingNewline ? String(block.dropLast()) : block
        let lines = body.components(separatedBy: "\n")

        var transformed: [String] = []
        var firstDelta = 0
        var totalDelta = 0
        for (idx, line) in lines.enumerated() {
            let updated = outdent ? outdentOnce(line) : ("\t" + line)
            let delta = (updated as NSString).length - (line as NSString).length
            if idx == 0 { firstDelta = delta }
            totalDelta += delta
            transformed.append(updated)
        }

        if totalDelta == 0 { return nil }
        let replacement = transformed.joined(separator: "\n") + (hasTrailingNewline ? "\n" : "")

        let newLoc: Int
        let newLen: Int
        if selection.length == 0 {
            newLoc = max(blockRange.location, selection.location + firstDelta)
            newLen = 0
        } else {
            newLoc = max(blockRange.location, selection.location + firstDelta)
            let adjustedEnd = max(newLoc, selection.location + selection.length + totalDelta)
            newLen = adjustedEnd - newLoc
        }
        return TextSelectionEdit(
            replaceRange: blockRange,
            replacement: replacement,
            newSelection: NSRange(location: newLoc, length: newLen)
        )
    }

    private static func isWideScalar(_ scalar: Unicode.Scalar?) -> Bool {
        guard let scalar else { return false }
        return scalar.value > 0x2E7F
    }

    private static func leadingWhitespace(of line: String) -> String {
        String(line.prefix(while: { $0 == " " || $0 == "\t" }))
    }

    private static func outdentOnce(_ line: String) -> String {
        if line.hasPrefix("\t") {
            return String(line.dropFirst())
        }
        var spaces = 0
        var idx = line.startIndex
        while idx < line.endIndex && spaces < 4 && line[idx] == " " {
            spaces += 1
            idx = line.index(after: idx)
        }
        return spaces > 0 ? String(line[idx...]) : line
    }
}
