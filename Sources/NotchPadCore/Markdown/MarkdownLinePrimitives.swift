import Foundation

public struct MarkdownSplitLines: Equatable, Sendable {
    public var lines: [String]
    public var separator: String
    public var hasTrailingNewline: Bool

    public init(lines: [String], separator: String, hasTrailingNewline: Bool) {
        self.lines = lines
        self.separator = separator
        self.hasTrailingNewline = hasTrailingNewline
    }

    public func joined(fallbackTrailing: String = "") -> String {
        let trailing = hasTrailingNewline ? separator : fallbackTrailing
        return lines.joined(separator: separator) + trailing
    }
}

/// Shared Markdown line-level primitives used by ObsidianTaskParser, MarkdownPipelineParser, and PinnedMarkdownParser.
public enum MarkdownLinePrimitives {
    private static let pureMediaEmbedRegex = try! NSRegularExpression(
        pattern: #"^(?:!\[\[[^\]\r\n]+\]\]|!\[[^\]\r\n]*\]\([^)\r\n]+\))(?:\s+(?:!\[\[[^\]\r\n]+\]\]|!\[[^\]\r\n]*\]\([^)\r\n]+\)))*$"#
    )

    public static func splitLines(_ text: String) -> MarkdownSplitLines {
        guard !text.isEmpty else {
            return MarkdownSplitLines(lines: [], separator: "\n", hasTrailingNewline: false)
        }
        let fast = text.utf8.withContiguousStorageIfAvailable { buf -> MarkdownSplitLines in
            let n = buf.count
            var hasCRLF = false
            var i = 0
            while i + 1 < n {
                if buf[i] == 0x0D && buf[i + 1] == 0x0A { hasCRLF = true; break }
                i += 1
            }
            let sep = hasCRLF ? "\r\n" : "\n"
            let trailing = hasCRLF ? (n >= 2 && buf[n - 2] == 0x0D && buf[n - 1] == 0x0A) : (buf[n - 1] == 0x0A)
            let bodyEnd = trailing ? (n - (hasCRLF ? 2 : 1)) : n
            guard bodyEnd > 0 else {
                return MarkdownSplitLines(lines: [], separator: sep, hasTrailingNewline: trailing)
            }
            var lines: [String] = []
            lines.reserveCapacity(max(8, bodyEnd / 40))
            var start = 0
            i = 0
            while i < bodyEnd {
                if hasCRLF {
                    if buf[i] == 0x0D && i + 1 < bodyEnd && buf[i + 1] == 0x0A {
                        lines.append(String(decoding: buf[start..<i], as: UTF8.self))
                        i += 2; start = i; continue
                    }
                } else if buf[i] == 0x0A {
                    lines.append(String(decoding: buf[start..<i], as: UTF8.self))
                    i += 1; start = i; continue
                }
                i += 1
            }
            lines.append(String(decoding: buf[start..<bodyEnd], as: UTF8.self))
            return MarkdownSplitLines(lines: lines, separator: sep, hasTrailingNewline: trailing)
        }
        if let fast { return fast }
        let sep = (text.utf8.contains(0x0D) && text.contains("\r\n")) ? "\r\n" : "\n"
        var body = text
        let hasTrailing = body.hasSuffix(sep)
        if hasTrailing { body.removeLast(sep.count) }
        return MarkdownSplitLines(lines: body.isEmpty ? [] : body.components(separatedBy: sep), separator: sep, hasTrailingNewline: hasTrailing)
    }

    /// Optimistic line lookup: prefers exact `lineIndex`, else falls back only when `expectedRawLine` is unique.
    public static func locateTargetLine(
        in split: MarkdownSplitLines,
        lineIndex: Int,
        expectedRawLine: String
    ) -> Int? {
        if split.lines.indices.contains(lineIndex), split.lines[lineIndex] == expectedRawLine {
            return lineIndex
        }
        let matches = split.lines.enumerated().compactMap { $0.element == expectedRawLine ? $0.offset : nil }
        return matches.count == 1 ? matches[0] : nil
    }

    public static func frontmatterEndIndex(in lines: [String]) -> Int {
        guard let first = lines.first, isTrimmedEqual(first, "---") else {
            return -1
        }
        for idx in 1..<lines.count {
            let line = lines[idx]
            if isTrimmedEqual(line, "---") || isTrimmedEqual(line, "...") {
                return idx
            }
        }
        return -1
    }

    public static func fencedCodeLineMask(in lines: [String]) -> [Bool] {
        var mask = Array(repeating: false, count: lines.count)
        var inFence = false
        for (idx, line) in lines.enumerated() {
            if isCodeFenceLine(line) {
                mask[idx] = true
                inFence.toggle()
                continue
            }
            if inFence { mask[idx] = true }
        }
        return mask
    }

    public static func visualIndent(of line: String) -> Int {
        var count = 0
        for b in line.utf8 {
            if b == 0x20 { count += 1 }
            else if b == 0x09 { count += 4 }
            else { break }
        }
        return count
    }

    public static func isBlankLine(_ line: String) -> Bool {
        for b in line.utf8 {
            if b == 0x20 || b == 0x09 { continue }
            if b >= 0x80 {
                return line.trimmingCharacters(in: .whitespaces).isEmpty
            }
            return false
        }
        return true
    }

    public static func isTrimmedEqual(_ line: String, _ asciiLiteral: StaticString) -> Bool {
        let utf8 = line.utf8
        var start = utf8.startIndex, end = utf8.endIndex
        while start < end && (utf8[start] == 0x20 || utf8[start] == 0x09) { start = utf8.index(after: start) }
        while end > start && (utf8[utf8.index(before: end)] == 0x20 || utf8[utf8.index(before: end)] == 0x09) {
            end = utf8.index(before: end)
        }
        let litCount = asciiLiteral.utf8CodeUnitCount
        guard utf8.distance(from: start, to: end) == litCount else { return false }
        return asciiLiteral.withUTF8Buffer { lit in
            var idx = start
            for k in 0..<litCount {
                if utf8[idx] != lit[k] { return false }
                idx = utf8.index(after: idx)
            }
            return true
        }
    }

    public static func isCodeFenceLine(_ line: String) -> Bool {
        let utf8 = line.utf8
        var i = utf8.startIndex
        while i < utf8.endIndex && (utf8[i] == 0x20 || utf8[i] == 0x09) { i = utf8.index(after: i) }
        guard i < utf8.endIndex, utf8[i] == 0x60 || utf8[i] == 0x7E else { return false }
        let ch = utf8[i], i1 = utf8.index(after: i)
        guard i1 < utf8.endIndex, utf8[i1] == ch else { return false }
        let i2 = utf8.index(after: i1)
        return i2 < utf8.endIndex && utf8[i2] == ch
    }

    public static func trimHorizontalWhitespace(_ s: String) -> String {
        guard !s.isEmpty else { return s }
        let utf8 = s.utf8
        var start = utf8.startIndex, end = utf8.endIndex
        while start < end && (utf8[start] == 0x20 || utf8[start] == 0x09) { start = utf8.index(after: start) }
        if start == end { return "" }
        while end > start && (utf8[utf8.index(before: end)] == 0x20 || utf8[utf8.index(before: end)] == 0x09) {
            end = utf8.index(before: end)
        }
        if utf8[start] >= 0x80 || utf8[utf8.index(before: end)] >= 0x80 { return s.trimmingCharacters(in: .whitespaces) }
        return (start == utf8.startIndex && end == utf8.endIndex) ? s : String(decoding: utf8[start..<end], as: UTF8.self)
    }

    public static func trimWhitespaceAndNewlines(_ s: String) -> String {
        guard !s.isEmpty else { return s }
        let utf8 = s.utf8
        var start = utf8.startIndex, end = utf8.endIndex
        while start < end && isASCIIWhitespaceOrNewline(utf8[start]) { start = utf8.index(after: start) }
        if start == end { return "" }
        while end > start && isASCIIWhitespaceOrNewline(utf8[utf8.index(before: end)]) { end = utf8.index(before: end) }
        if utf8[start] >= 0x80 || utf8[utf8.index(before: end)] >= 0x80 { return s.trimmingCharacters(in: .whitespacesAndNewlines) }
        return (start == utf8.startIndex && end == utf8.endIndex) ? s : String(decoding: utf8[start..<end], as: UTF8.self)
    }

    @inline(__always) private static func isASCIIWhitespaceOrNewline(_ b: UInt8) -> Bool {
        b == 0x20 || b == 0x09 || b == 0x0A || b == 0x0D || b == 0x0B || b == 0x0C
    }

    public static func stripVisualIndent(_ line: String, columns: Int) -> String {
        var remaining = columns
        var idx = line.startIndex
        while idx < line.endIndex && remaining > 0 {
            let ch = line[idx]
            if ch == "\t" {
                remaining -= 4
                idx = line.index(after: idx)
            } else if ch == " " {
                remaining -= 1
                idx = line.index(after: idx)
            } else {
                break
            }
        }
        return String(line[idx...])
    }

    public static func extractChildLines(in lines: [String], parentIndex: Int, limit: Int? = nil) -> [String] {
        guard lines.indices.contains(parentIndex) else { return [] }
        let parentIndent = visualIndent(of: lines[parentIndex])
        let upperBound = min(limit ?? lines.count, lines.count)
        var children: [String] = []
        var idx = parentIndex + 1
        while idx < upperBound {
            let line = lines[idx]
            if isBlankLine(line) {
                break
            }
            if visualIndent(of: line) > parentIndent {
                children.append(line)
                idx += 1
            } else {
                break
            }
        }
        return children
    }

    public static func countChildLines(in lines: [String], parentIndex: Int, limit: Int? = nil) -> Int {
        guard lines.indices.contains(parentIndex) else { return 0 }
        let parentIndent = visualIndent(of: lines[parentIndex])
        let upperBound = min(limit ?? lines.count, lines.count)
        var count = 0
        var idx = parentIndex + 1
        while idx < upperBound {
            let line = lines[idx]
            if isBlankLine(line) { break }
            if visualIndent(of: line) > parentIndent {
                count += 1
                idx += 1
            } else {
                break
            }
        }
        return count
    }

    public static func matchHeading(_ line: String) -> (level: Int, text: String)? {
        let utf8 = line.utf8
        guard let first = utf8.first, first == 0x23 /* # */ else { return nil }
        var i = utf8.startIndex
        var level = 0
        while i < utf8.endIndex && utf8[i] == 0x23 {
            level += 1
            if level > 6 { return nil }
            i = utf8.index(after: i)
        }
        guard i < utf8.endIndex, utf8[i] == 0x20 || utf8[i] == 0x09 else { return nil }
        while i < utf8.endIndex && (utf8[i] == 0x20 || utf8[i] == 0x09) {
            i = utf8.index(after: i)
        }
        var end = utf8.endIndex
        while end > i {
            let prev = utf8.index(before: end)
            if utf8[prev] == 0x20 || utf8[prev] == 0x09 {
                end = prev
            } else {
                break
            }
        }
        guard i < end else { return nil }
        // Strip optional ATX closing hashes preceded by space/tab: `[ \t]+#+$`
        var trimEnd = end
        while trimEnd > i && utf8[utf8.index(before: trimEnd)] == 0x23 {
            trimEnd = utf8.index(before: trimEnd)
        }
        if trimEnd < end && trimEnd > i {
            var beforeHashes = trimEnd
            while beforeHashes > i && (utf8[utf8.index(before: beforeHashes)] == 0x20 || utf8[utf8.index(before: beforeHashes)] == 0x09) {
                beforeHashes = utf8.index(before: beforeHashes)
            }
            if beforeHashes < trimEnd {
                end = beforeHashes
            }
        }
        guard i < end else { return nil }
        return (level, String(decoding: utf8[i..<end], as: UTF8.self))
    }

    public static func matchBullet(_ line: String) -> (prefix: String, body: String)? {
        guard let (prefix, body) = scanBulletParts(line, includePrefix: true) else { return nil }
        return (prefix!, body)
    }

    public static func matchBulletBody(_ line: String) -> String? {
        scanBulletParts(line, includePrefix: false)?.body
    }

    private static func scanBulletParts(_ line: String, includePrefix: Bool) -> (prefix: String?, body: String)? {
        let utf8 = line.utf8
        var i = utf8.startIndex
        while i < utf8.endIndex && (utf8[i] == 0x20 || utf8[i] == 0x09) { i = utf8.index(after: i) }
        guard i < utf8.endIndex, utf8[i] == 0x2D || utf8[i] == 0x2A else { return nil }
        i = utf8.index(after: i)
        guard i < utf8.endIndex, utf8[i] == 0x20 || utf8[i] == 0x09 else { return nil }
        while i < utf8.endIndex && (utf8[i] == 0x20 || utf8[i] == 0x09) { i = utf8.index(after: i) }
        let prefix = includePrefix ? String(decoding: utf8[utf8.startIndex..<i], as: UTF8.self) : nil
        return (prefix, String(decoding: utf8[i..<utf8.endIndex], as: UTF8.self))
    }

    public static func matchCheckbox(_ body: String) -> (done: Bool, remainder: String)? {
        let utf8 = body.utf8
        guard utf8.count >= 3 else { return nil }
        let i0 = utf8.startIndex
        let i1 = utf8.index(after: i0)
        let i2 = utf8.index(after: i1)
        guard utf8[i0] == 0x5B /* [ */, utf8[i2] == 0x5D /* ] */ else { return nil }
        let done: Bool
        switch utf8[i1] {
        case 0x20: done = false
        case 0x78, 0x58: done = true
        default: return nil
        }
        let after = utf8.index(after: i2)
        if after < utf8.endIndex {
            let next = utf8[after]
            guard next == 0x20 || next == 0x09 else { return nil }
        }
        return (done, String(decoding: utf8[after..<utf8.endIndex], as: UTF8.self))
    }

    /// Preserves contiguous trailing HTML comments (e.g. `<!-- ... -->`) and Obsidian block IDs (`^id`).
    /// Exact UTF-8 equivalent of `(?:[ \t]+(?:<!--(?:[^-]|-(?!->))*-->|\^[A-Za-z0-9_-]+))+[ \t]*$`.
    public static func extractTrailingMetadata(from content: String) -> String {
        guard let metaOffset = trailingMetadataStartOffset(in: content) else { return "" }
        let utf8 = content.utf8
        let startIdx = utf8.index(utf8.startIndex, offsetBy: metaOffset)
        return String(decoding: utf8[startIdx..<utf8.endIndex], as: UTF8.self)
    }

    private static func trailingMetadataStartOffset(in content: String) -> Int? {
        let fast = content.utf8.withContiguousStorageIfAvailable { buf -> Int? in
            trailingMetadataStartOffsetBytes(buf)
        }
        if let fast { return fast }
        let bytes = Array(content.utf8)
        return bytes.withUnsafeBufferPointer { trailingMetadataStartOffsetBytes($0) }
    }

    private static func trailingMetadataStartOffsetBytes(_ buf: UnsafeBufferPointer<UInt8>) -> Int? {
        let count = buf.count
        guard count >= 3 else { return nil }

        // Fast reject if neither '^' nor '>' appears anywhere.
        var hasCaret = false
        var hasCloseAngle = false
        for i in 0..<count {
            let b = buf[i]
            if b == 0x5E { hasCaret = true }
            else if b == 0x3E { hasCloseAngle = true }
        }
        guard hasCaret || hasCloseAngle else { return nil }

        var pos = count
        while pos > 0 && (buf[pos - 1] == 0x20 || buf[pos - 1] == 0x09) {
            pos -= 1
        }
        var bestStart: Int?

        while pos > 0 {
            var tokenStart: Int?

            // Option A: `^[A-Za-z0-9_-]+`
            if isBlockIDChar(buf[pos - 1]) {
                var j = pos
                while j > 0 && isBlockIDChar(buf[j - 1]) {
                    j -= 1
                }
                if j < pos && j > 0 && buf[j - 1] == 0x5E /* ^ */ {
                    tokenStart = j - 1
                }
            }

            // Option B: `<!--(?:[^-]|-(?!->))*-->`
            if tokenStart == nil,
               pos >= 7,
               buf[pos - 3] == 0x2D, buf[pos - 2] == 0x2D, buf[pos - 1] == 0x3E {
                let bodyEnd = pos - 3
                var k = bodyEnd
                var candidateOpen: Int?
                while k >= 4 {
                    // Stop if we encounter an earlier `-->` inside the scan.
                    if k + 3 <= bodyEnd,
                       buf[k] == 0x2D, buf[k + 1] == 0x2D, buf[k + 2] == 0x3E {
                        break
                    }
                    if buf[k - 4] == 0x3C, buf[k - 3] == 0x21, buf[k - 2] == 0x2D, buf[k - 1] == 0x2D {
                        // Prefer leftmost `<!--` that is preceded by horizontal whitespace.
                        if k - 4 > 0 && (buf[k - 5] == 0x20 || buf[k - 5] == 0x09) {
                            candidateOpen = k - 4
                        }
                    }
                    k -= 1
                }
                // Check k == 4 explicitly only if needed; loop already covers k >= 4.
                if let openIdx = candidateOpen {
                    tokenStart = openIdx
                }
            }

            guard let tStart = tokenStart else { break }

            // Require at least one leading space or tab before the token.
            var wsStart = tStart
            while wsStart > 0 && (buf[wsStart - 1] == 0x20 || buf[wsStart - 1] == 0x09) {
                wsStart -= 1
            }
            guard wsStart < tStart else { break }

            bestStart = wsStart
            pos = wsStart
        }

        return bestStart
    }

    @inline(__always) private static func isBlockIDChar(_ b: UInt8) -> Bool {
        (b >= 0x41 && b <= 0x5A)
            || (b >= 0x61 && b <= 0x7A)
            || (b >= 0x30 && b <= 0x39)
            || b == 0x5F
            || b == 0x2D
    }

    public static func sanitizeSingleLine(_ raw: String) -> String {
        let utf8 = raw.utf8
        guard utf8.contains(0x0A) || utf8.contains(0x0D) else {
            return trimWhitespaceAndNewlines(raw)
        }
        let cleaned = raw.replacingOccurrences(of: "\r\n", with: " ")
            .replacingOccurrences(of: "\n", with: " ")
            .replacingOccurrences(of: "\r", with: " ")
        return trimWhitespaceAndNewlines(cleaned)
    }

    public static func cleanEditableTitle(_ raw: String) -> String {
        guard let metaOffset = trailingMetadataStartOffset(in: raw) else {
            return trimWhitespaceAndNewlines(raw)
        }
        let utf8 = raw.utf8
        let endIdx = utf8.index(utf8.startIndex, offsetBy: metaOffset)
        return trimWhitespaceAndNewlines(String(decoding: utf8[utf8.startIndex..<endIdx], as: UTF8.self))
    }

    public static func cleanDisplayTitle(fromEditable editable: String) -> String {
        var hasLT = false
        var hasBracket = false
        for b in editable.utf8 {
            if b == 0x3C { hasLT = true }
            else if b == 0x5B { hasBracket = true }
        }
        if !hasLT && !hasBracket {
            return editable
        }
        let fast = editable.utf8.withContiguousStorageIfAvailable { buf -> String in
            cleanDisplayTitleBytes(buf, hasLT: hasLT, hasBracket: hasBracket)
        }
        if let fast {
            return trimWhitespaceAndNewlines(fast)
        }
        let bytes = Array(editable.utf8)
        let result = bytes.withUnsafeBufferPointer { cleanDisplayTitleBytes($0, hasLT: hasLT, hasBracket: hasBracket) }
        return trimWhitespaceAndNewlines(result)
    }

    private static func cleanDisplayTitleBytes(_ buf: UnsafeBufferPointer<UInt8>, hasLT: Bool, hasBracket: Bool) -> String {
        let count = buf.count
        var out: [UInt8] = []
        var changed = false

        // Pass 1: strip `<!--.*?-->` (single-line, non-dotall).
        if hasLT {
            var work: [UInt8] = []
            var i = 0
            while i < count {
                if i + 6 < count,
                   buf[i] == 0x3C, buf[i + 1] == 0x21, buf[i + 2] == 0x2D, buf[i + 3] == 0x2D {
                    var j = i + 4
                    var closeIdx: Int?
                    while j + 2 < count {
                        let b = buf[j]
                        if b == 0x0A || b == 0x0D { break }
                        if b == 0x2D, buf[j + 1] == 0x2D, buf[j + 2] == 0x3E {
                            closeIdx = j + 3
                            break
                        }
                        j += 1
                    }
                    if let end = closeIdx {
                        if !changed {
                            work.reserveCapacity(count)
                            work.append(contentsOf: buf[0..<i])
                            changed = true
                        }
                        i = end
                        continue
                    }
                }
                if changed { work.append(buf[i]) }
                i += 1
            }
            if changed { out = work }
        }

        // Pass 2: unwrap `[[target|alias]]` -> `alias` and `[[target]]` -> `target`.
        if hasBracket {
            let src = changed ? out : Array(buf)
            var wikiOut: [UInt8] = []
            var wikiChanged = false
            let n = src.count
            var i = 0
            while i < n {
                if i + 4 < n, src[i] == 0x5B, src[i + 1] == 0x5B {
                    var j = i + 2
                    var pipeIdx: Int?
                    var foundClose = false
                    while j < n {
                        let b = src[j]
                        if b == 0x7C && pipeIdx == nil {
                            pipeIdx = j
                        } else if b == 0x5D {
                            if j + 1 < n && src[j + 1] == 0x5D {
                                foundClose = true
                            }
                            break
                        }
                        j += 1
                    }
                    if foundClose, j > i + 2 {
                        let emitStart: Int
                        if let pipe = pipeIdx, pipe > i + 2, pipe + 1 < j {
                            emitStart = pipe + 1
                        } else {
                            emitStart = i + 2
                        }
                        if !wikiChanged {
                            wikiOut.reserveCapacity(n)
                            wikiOut.append(contentsOf: src[0..<i])
                            wikiChanged = true
                        }
                        wikiOut.append(contentsOf: src[emitStart..<j])
                        i = j + 2
                        continue
                    }
                }
                if wikiChanged { wikiOut.append(src[i]) }
                i += 1
            }
            if wikiChanged {
                out = wikiOut
                changed = true
            }
        }

        if !changed {
            return String(decoding: buf, as: UTF8.self)
        }
        return String(decoding: out, as: UTF8.self)
    }

    public static func cleanDisplayTitle(_ raw: String) -> String {
        cleanDisplayTitle(fromEditable: cleanEditableTitle(raw))
    }

    /// Returns `true` when the line body contains only Obsidian embeds (`![[...]]`) or Markdown images (`![...](...)`).
    public static func isPureMediaEmbed(_ text: String) -> Bool {
        guard text.contains("![") else { return false }
        let candidate = cleanEditableTitle(text)
        guard !candidate.isEmpty else { return false }
        let ns = candidate as NSString
        return pureMediaEmbedRegex.firstMatch(in: candidate, range: NSRange(location: 0, length: ns.length)) != nil
    }
}
