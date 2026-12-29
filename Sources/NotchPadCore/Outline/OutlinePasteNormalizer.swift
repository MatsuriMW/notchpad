import Foundation

public struct PasteRichParagraph: Equatable, Sendable {
    public let depth: Int
    public let ordered: Bool
    public let ordinal: Int?
    public let text: String

    public init(depth: Int, ordered: Bool, ordinal: Int? = nil, text: String) {
        self.depth = depth
        self.ordered = ordered
        self.ordinal = ordinal
        self.text = text
    }
}

public struct CaretPasteContext: Equatable, Sendable {
    public let baseIndent: String
    public let stripFirstLinePrefix: Bool
    public let replaceRange: NSRange

    public init(baseIndent: String, stripFirstLinePrefix: Bool, replaceRange: NSRange) {
        self.baseIndent = baseIndent
        self.stripFirstLinePrefix = stripFirstLinePrefix
        self.replaceRange = replaceRange
    }
}

/// Pure-Foundation normalizer for pasting hierarchical unordered and ordered lists from plain text, HTML, or RTF.
public enum OutlinePasteNormalizer {
    private enum ListMarkerKind: Equatable {
        case unordered
        case ordered(Int)
        case lettered(String)
    }

    private struct ParsedLine {
        let indent: Int
        let marker: ListMarkerKind?
        let checkbox: String?
        let text: String
    }

    private static let unicodeBullets: Set<Character> = [
        "-", "*", "+", "•", "◦", "▪", "▫", "‣", "⁃", "·",
        "●", "○", "■", "□", "◆", "◇", "–", "—",
    ]
    private static let orderedDotParenRegex = try! NSRegularExpression(pattern: #"^(\d+)[.)][ \t\u00A0]+"#)
    private static let orderedBareDotParenRegex = try! NSRegularExpression(pattern: #"^(\d+)[.)][ \t\u00A0]*$"#)
    private static let orderedCNRegex = try! NSRegularExpression(pattern: #"^(\d+)、[ \t\u00A0]*"#)
    private static let orderedParenRegex = try! NSRegularExpression(pattern: #"^[(（](\d+)[)）][ \t\u00A0]*"#)
    private static let letteredRegex = try! NSRegularExpression(pattern: #"^([A-Za-z])[.)][ \t\u00A0]+"#)
    private static let checkboxRegex = try! NSRegularExpression(pattern: #"^\[([ xX])\](?=[ \t\u00A0]|$)"#)
    private static let htmlIgnoreBlockRegex = try! NSRegularExpression(
        pattern: #"<(style|script|head)\b[^>]*>[\s\S]*?</\1>"#,
        options: .caseInsensitive
    )
    private static let htmlTokenRegex = try! NSRegularExpression(
        pattern: #"<(/?)(ul|ol|li|br|p|div|a|code)\b([^>]*)>"#,
        options: .caseInsensitive
    )
    private static let htmlGenericTagRegex = try! NSRegularExpression(pattern: #"<[^>]+>"#)
    private static let htmlHrefRegex = try! NSRegularExpression(
        pattern: #"\bhref\s*=\s*(?:"([^"]*)"|'([^']*)'|([^\s>]+))"#,
        options: .caseInsensitive
    )
    private static let htmlNumericEntityRegex = try! NSRegularExpression(pattern: #"&#(x?[0-9A-Fa-f]+);"#)

    public static func visualIndent(of line: String) -> Int {
        var cols = 0
        for ch in line {
            if ch == "\t" { cols += 4 }
            else if ch == " " || ch == "\u{00A0}" { cols += 1 }
            else if ch == "\u{3000}" { cols += 2 }
            else { break }
        }
        return cols
    }

    public static func stripVisualIndent(_ line: String, columns: Int) -> String {
        var remaining = columns
        var idx = line.startIndex
        while idx < line.endIndex && remaining > 0 {
            let ch = line[idx]
            if ch == "\t" {
                remaining -= 4
            } else if ch == " " || ch == "\u{00A0}" {
                remaining -= 1
            } else if ch == "\u{3000}" {
                remaining -= 2
            } else {
                break
            }
            idx = line.index(after: idx)
        }
        return String(line[idx...])
    }

    /// Computes base indentation and replacement range when pasting onto an empty bullet or indented line.
    public static func caretContext(in text: String, selection: NSRange) -> CaretPasteContext {
        let ns = text as NSString
        guard selection.length == 0, selection.location >= 0, selection.location <= ns.length else {
            return CaretPasteContext(baseIndent: "", stripFirstLinePrefix: false, replaceRange: selection)
        }
        let lineRange = ns.lineRange(for: NSRange(location: selection.location, length: 0))
        var lineText = ns.substring(with: lineRange)
        while let last = lineText.last, last == "\n" || last == "\r" {
            lineText.removeLast()
        }
        let leading = String(lineText.prefix(while: { $0 == " " || $0 == "\t" }))
        let afterIndent = String(lineText.dropFirst(leading.count))
        let leadingLen = (leading as NSString).length

        if let markerMatch = matchListMarker(in: afterIndent) {
            let afterMarker = afterIndent.dropFirst(markerMatch.consumed)
            let isBareMarker = afterMarker.trimmingCharacters(in: .whitespaces).isEmpty
            let prefixLen = leadingLen + (String(afterIndent.prefix(markerMatch.consumed)) as NSString).length
            if isBareMarker && selection.location >= lineRange.location + prefixLen {
                return CaretPasteContext(
                    baseIndent: leading,
                    stripFirstLinePrefix: false,
                    replaceRange: NSRange(location: lineRange.location, length: (lineText as NSString).length)
                )
            }
        }

        if !leading.isEmpty && afterIndent.trimmingCharacters(in: .whitespaces).isEmpty && selection.location >= lineRange.location + leadingLen {
            return CaretPasteContext(
                baseIndent: leading,
                stripFirstLinePrefix: false,
                replaceRange: NSRange(location: lineRange.location, length: (lineText as NSString).length)
            )
        }

        return CaretPasteContext(baseIndent: "", stripFirstLinePrefix: false, replaceRange: selection)
    }

    public static func hasExplicitMultiLevelIndent(_ raw: String) -> Bool {
        let normalized = raw
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
        var indents = Set<Int>()
        var markerCount = 0
        for line in normalized.components(separatedBy: "\n") {
            let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { continue }
            let cols = visualIndent(of: line)
            let stripped = stripLeadingHorizontalWhitespace(line)
            if matchListMarker(in: stripped) != nil {
                markerCount += 1
                indents.insert(cols)
            } else if cols > 0 {
                indents.insert(cols)
            }
        }
        return markerCount >= 2 && indents.count >= 2
    }

    public static func normalizePlainTextList(
        _ raw: String,
        baseIndent: String = "",
        stripFirstLinePrefix: Bool = false
    ) -> String? {
        let normalized = raw
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
        let rawLines = normalized.components(separatedBy: "\n")

        var parsed: [ParsedLine] = []
        var markerLineCount = 0
        var hasIndentationDiff = false
        var firstIndent: Int?

        for rawLine in rawLines {
            let trimmedRight = trimTrailingWhitespace(rawLine)
            let content = stripLeadingHorizontalWhitespace(trimmedRight)
            if content.trimmingCharacters(in: .whitespaces).isEmpty { continue }

            let indent = visualIndent(of: trimmedRight)
            if let fi = firstIndent {
                if indent != fi { hasIndentationDiff = true }
            } else {
                firstIndent = indent
            }

            if let m = matchListMarker(in: content) {
                var body = String(content.dropFirst(m.consumed))
                var checkbox: String?
                if let boxRange = firstRange(checkboxRegex, in: body) {
                    let box = String(body[boxRange])
                    checkbox = box.lowercased().contains("x") ? "[x]" : "[ ]"
                    body = String(body[boxRange.upperBound...]).trimmingCharacters(in: .whitespaces)
                } else {
                    body = body.trimmingCharacters(in: .whitespaces)
                }
                if body.isEmpty && checkbox == nil { continue }
                // Avoid misclassifying a lone unindented "A. sentence" as a list item.
                if case .lettered = m.kind, indent == 0 {
                    parsed.append(ParsedLine(indent: indent, marker: .lettered(""), checkbox: checkbox, text: content))
                } else {
                    markerLineCount += 1
                    parsed.append(ParsedLine(indent: indent, marker: m.kind, checkbox: checkbox, text: body))
                }
            } else {
                parsed.append(ParsedLine(indent: indent, marker: nil, checkbox: nil, text: content))
            }
        }

        // Convert provisional lettered items back to plain text unless multiple markers exist.
        if markerLineCount < 2 && !hasIndentationDiff {
            return nil
        }

        // Require either a real list marker or clear hierarchical indentation.
        guard markerLineCount >= 1 || (parsed.count >= 2 && hasIndentationDiff) else {
            return nil
        }

        let depths = computeDepths(indents: parsed.map(\.indent))
        var out: [String] = []
        for (idx, item) in parsed.enumerated() {
            let depth = depths[idx]
            let indentPrefix = baseIndent + String(repeating: "\t", count: depth)
            let markerText: String
            switch item.marker {
            case .unordered:
                markerText = "- "
            case .ordered(let n):
                markerText = "\(n). "
            case .lettered(let ch):
                if ch.isEmpty {
                    markerText = ""
                } else {
                    markerText = "\(ch). "
                }
            case .none:
                markerText = depth > 0 ? "- " : ""
            }
            let boxPart = item.checkbox.map { "\($0) " } ?? ""
            if idx == 0 && stripFirstLinePrefix {
                out.append(indentPrefix + boxPart + item.text)
            } else if markerText.isEmpty && item.checkbox == nil {
                out.append(indentPrefix + item.text)
            } else {
                out.append(indentPrefix + markerText + boxPart + item.text)
            }
        }

        return out.isEmpty ? nil : out.joined(separator: "\n")
    }

    public static func normalizeHTMLList(
        _ html: String,
        baseIndent: String = "",
        stripFirstLinePrefix: Bool = false
    ) -> String? {
        guard html.range(of: "<li", options: .caseInsensitive) != nil else { return nil }
        let nsRaw = html as NSString
        let cleaned = htmlIgnoreBlockRegex.stringByReplacingMatches(
            in: html,
            range: NSRange(location: 0, length: nsRaw.length),
            withTemplate: ""
        )

        var listStack: [(ordered: Bool, nextOrdinal: Int)] = []
        var items: [PasteRichParagraph] = []
        var currentBuffer = ""
        var currentDepth = 0
        var currentOrdered = false
        var currentOrdinal: Int?
        var insideLI = false
        var pendingLinkURL: String?
        var pendingLinkText = ""
        var insideLink = false

        func flushCurrentItem() {
            let text = cleanHTMLFragmentText(currentBuffer)
            currentBuffer = ""
            if insideLI && !text.isEmpty {
                items.append(PasteRichParagraph(
                    depth: currentDepth,
                    ordered: currentOrdered,
                    ordinal: currentOrdinal,
                    text: text
                ))
            }
        }

        func appendPlain(_ slice: String) {
            guard insideLI else { return }
            let decoded = decodeHTMLEntities(slice)
            if insideLink {
                pendingLinkText += decoded
            } else {
                currentBuffer += decoded
            }
        }

        let ns = cleaned as NSString
        let matches = htmlTokenRegex.matches(in: cleaned, range: NSRange(location: 0, length: ns.length))
        var cursor = 0

        for match in matches {
            if match.range.location > cursor {
                appendPlain(ns.substring(with: NSRange(location: cursor, length: match.range.location - cursor)))
            }
            let isClosing = ns.substring(with: match.range(at: 1)) == "/"
            let tag = ns.substring(with: match.range(at: 2)).lowercased()
            let attrs = ns.substring(with: match.range(at: 3))
            cursor = match.range.location + match.range.length

            switch tag {
            case "ul", "ol":
                if isClosing {
                    flushCurrentItem()
                    insideLI = false
                    if !listStack.isEmpty { listStack.removeLast() }
                } else {
                    flushCurrentItem()
                    insideLI = false
                    listStack.append((ordered: tag == "ol", nextOrdinal: 1))
                }

            case "li":
                if isClosing {
                    flushCurrentItem()
                    insideLI = false
                } else {
                    flushCurrentItem()
                    guard !listStack.isEmpty else {
                        listStack.append((ordered: false, nextOrdinal: 1))
                        currentDepth = 0
                        currentOrdered = false
                        currentOrdinal = nil
                        insideLI = true
                        continue
                    }
                    let topIndex = listStack.count - 1
                    currentDepth = topIndex
                    currentOrdered = listStack[topIndex].ordered
                    if currentOrdered {
                        currentOrdinal = listStack[topIndex].nextOrdinal
                        listStack[topIndex].nextOrdinal += 1
                    } else {
                        currentOrdinal = nil
                    }
                    insideLI = true
                }

            case "br":
                if insideLI && !currentBuffer.isEmpty && !currentBuffer.hasSuffix(" ") {
                    currentBuffer += " "
                }

            case "p", "div":
                if isClosing && insideLI && !currentBuffer.isEmpty && !currentBuffer.hasSuffix(" ") {
                    currentBuffer += " "
                }

            case "a":
                if isClosing {
                    if insideLink {
                        let label = cleanHTMLFragmentText(pendingLinkText)
                        if let href = pendingLinkURL,
                           (href.hasPrefix("http://") || href.hasPrefix("https://")),
                           !label.isEmpty,
                           label != href {
                            currentBuffer += "[\(label)](\(href))"
                        } else {
                            currentBuffer += label.isEmpty ? (pendingLinkURL ?? "") : label
                        }
                        pendingLinkURL = nil
                        pendingLinkText = ""
                        insideLink = false
                    }
                } else if insideLI {
                    insideLink = true
                    pendingLinkText = ""
                    pendingLinkURL = extractHref(from: attrs)
                }

            case "code":
                if insideLI {
                    currentBuffer += "`"
                }

            default:
                break
            }
        }
        flushCurrentItem()
        guard !items.isEmpty else { return nil }
        return normalizeRichParagraphs(items, baseIndent: baseIndent, stripFirstLinePrefix: stripFirstLinePrefix)
    }

    public static func normalizeRichParagraphs(
        _ paragraphs: [PasteRichParagraph],
        baseIndent: String = "",
        stripFirstLinePrefix: Bool = false
    ) -> String? {
        let nonEmpty = paragraphs.filter { !$0.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
        guard !nonEmpty.isEmpty else { return nil }
        let minDepth = nonEmpty.map(\.depth).min() ?? 0
        var nextOrdinals: [Int: Int] = [:]
        var out: [String] = []

        for (idx, p) in nonEmpty.enumerated() {
            let depth = max(0, p.depth - minDepth)
            let indent = baseIndent + String(repeating: "\t", count: depth)
            let cleanText = p.text.trimmingCharacters(in: .whitespacesAndNewlines)
            if p.ordered {
                let ord = p.ordinal ?? (nextOrdinals[depth] ?? 1)
                nextOrdinals[depth] = ord + 1
                // Reset deeper ordinals when returning to a shallower level.
                for key in nextOrdinals.keys where key > depth { nextOrdinals.removeValue(forKey: key) }
                if idx == 0 && stripFirstLinePrefix {
                    out.append(indent + cleanText)
                } else {
                    out.append("\(indent)\(ord). \(cleanText)")
                }
            } else {
                nextOrdinals.removeValue(forKey: depth)
                for key in nextOrdinals.keys where key > depth { nextOrdinals.removeValue(forKey: key) }
                if idx == 0 && stripFirstLinePrefix {
                    out.append(indent + cleanText)
                } else {
                    out.append("\(indent)- \(cleanText)")
                }
            }
        }
        return out.isEmpty ? nil : out.joined(separator: "\n")
    }

    /// Computes canonical nesting depths (0, 1, 2, …) from arbitrary visual indent widths using a monotonic stack.
    public static func computeDepths(indents: [Int]) -> [Int] {
        var stack: [Int] = []
        var depths: [Int] = []
        depths.reserveCapacity(indents.count)

        for indent in indents {
            guard let first = stack.first else {
                stack = [indent]
                depths.append(0)
                continue
            }
            if indent <= first {
                stack = [indent]
                depths.append(0)
            } else if indent > stack.last! {
                stack.append(indent)
                depths.append(stack.count - 1)
            } else {
                while stack.count > 1 && indent < stack.last! {
                    stack.removeLast()
                }
                if indent > stack.last! {
                    stack.append(indent)
                }
                depths.append(stack.count - 1)
            }
        }
        return depths
    }

    /// Matches any recognized unordered or ordered list marker prefix (including Unicode bullets and CJK numerals).
    public static func matchLeadingMarker(in trimmedLine: String) -> (isOrdered: Bool, ordinal: Int?, consumedLength: Int)? {
        guard let m = matchListMarker(in: trimmedLine) else { return nil }
        switch m.kind {
        case .unordered:
            return (false, nil, m.consumed)
        case .ordered(let n):
            return (true, n, m.consumed)
        case .lettered:
            return nil
        }
    }

    /// Returns `true` when the trimmed line is an empty list bullet placeholder with no content.
    public static func isBareListPlaceholder(_ trimmedLine: String) -> Bool {
        guard !trimmedLine.isEmpty else { return false }
        if trimmedLine.count == 1, let ch = trimmedLine.first, unicodeBullets.contains(ch) {
            return true
        }
        if let first = trimmedLine.first, unicodeBullets.contains(first) {
            return trimmedLine.dropFirst().trimmingCharacters(in: .whitespaces).isEmpty
        }
        if firstRange(orderedBareDotParenRegex, in: trimmedLine) != nil { return true }
        if let m = matchListMarker(in: trimmedLine) {
            return trimmedLine.dropFirst(m.consumed).trimmingCharacters(in: .whitespaces).isEmpty
        }
        return false
    }

    // MARK: - Helpers

    private static func matchListMarker(in line: String) -> (kind: ListMarkerKind, consumed: Int)? {
        if let first = line.first, unicodeBullets.contains(first) {
            let after = line.dropFirst()
            if let sp = after.first, sp == " " || sp == "\t" || sp == "\u{00A0}" {
                let wsCount = after.prefix(while: { $0 == " " || $0 == "\t" || $0 == "\u{00A0}" }).count
                return (.unordered, 1 + wsCount)
            }
            if after.isEmpty {
                return (.unordered, 1)
            }
        }
        let ns = line as NSString
        let full = NSRange(location: 0, length: ns.length)
        for regex in [orderedDotParenRegex, orderedCNRegex, orderedParenRegex] {
            if let m = regex.firstMatch(in: line, range: full),
               let fullRange = Range(m.range, in: line),
               let numRange = Range(m.range(at: 1), in: line),
               let n = Int(line[numRange]) {
                return (.ordered(n), line.distance(from: line.startIndex, to: fullRange.upperBound))
            }
        }
        if let m = letteredRegex.firstMatch(in: line, range: full),
           let fullRange = Range(m.range, in: line),
           let chRange = Range(m.range(at: 1), in: line) {
            return (.lettered(String(line[chRange])), line.distance(from: line.startIndex, to: fullRange.upperBound))
        }
        return nil
    }

    private static func stripLeadingHorizontalWhitespace(_ line: String) -> String {
        var idx = line.startIndex
        while idx < line.endIndex {
            let ch = line[idx]
            if ch == " " || ch == "\t" || ch == "\u{00A0}" || ch == "\u{3000}" {
                idx = line.index(after: idx)
            } else {
                break
            }
        }
        return String(line[idx...])
    }

    private static func trimTrailingWhitespace(_ line: String) -> String {
        var s = line
        while let last = s.last, last == " " || last == "\t" || last == "\u{00A0}" {
            s.removeLast()
        }
        return s
    }

    private static func firstRange(_ regex: NSRegularExpression, in text: String) -> Range<String.Index>? {
        let ns = text as NSString
        guard let m = regex.firstMatch(in: text, range: NSRange(location: 0, length: ns.length)) else { return nil }
        return Range(m.range, in: text)
    }

    private static func extractHref(from attrs: String) -> String? {
        let ns = attrs as NSString
        guard let m = htmlHrefRegex.firstMatch(in: attrs, range: NSRange(location: 0, length: ns.length)) else { return nil }
        for group in 1...3 {
            let r = m.range(at: group)
            if r.location != NSNotFound {
                return decodeHTMLEntities(ns.substring(with: r))
            }
        }
        return nil
    }

    private static func cleanHTMLFragmentText(_ raw: String) -> String {
        let ns = raw as NSString
        let noTags = htmlGenericTagRegex.stringByReplacingMatches(in: raw, range: NSRange(location: 0, length: ns.length), withTemplate: "")
        return noTags
            .replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func decodeHTMLEntities(_ text: String) -> String {
        guard text.contains("&") else { return text }
        var out = text
            .replacingOccurrences(of: "&nbsp;", with: " ")
            .replacingOccurrences(of: "&amp;", with: "&")
            .replacingOccurrences(of: "&lt;", with: "<")
            .replacingOccurrences(of: "&gt;", with: ">")
            .replacingOccurrences(of: "&quot;", with: "\"")
            .replacingOccurrences(of: "&#39;", with: "'")
            .replacingOccurrences(of: "&apos;", with: "'")
        let ns = out as NSString
        let matches = htmlNumericEntityRegex.matches(in: out, range: NSRange(location: 0, length: ns.length))
        for m in matches.reversed() {
            let token = ns.substring(with: m.range(at: 1))
            let scalarVal: UInt32? = token.hasPrefix("x") || token.hasPrefix("X")
                ? UInt32(token.dropFirst(), radix: 16)
                : UInt32(token, radix: 10)
            if let scalarVal, let scalar = Unicode.Scalar(scalarVal), let r = Range(m.range, in: out) {
                out.replaceSubrange(r, with: String(scalar))
            }
        }
        return out
    }
}
