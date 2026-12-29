import Foundation

/// Pure-Foundation HTML nested list (`<ul>`/`<ol>`/`<li>`) extractor with single-pass entity decoding.
public enum OutlineHTMLListParser {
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
    private static let htmlAnyEntityRegex = try! NSRegularExpression(
        pattern: #"&#(x?[0-9A-Fa-f]+);|&(nbsp|amp|lt|gt|quot|apos);"#
    )

    public static func extractListParagraphs(from html: String) -> [PasteRichParagraph]? {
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
            let text = cleanFragmentText(currentBuffer)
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
            if insideLink {
                pendingLinkText += slice
            } else {
                currentBuffer += slice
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
                    if listStack.isEmpty {
                        listStack.append((ordered: false, nextOrdinal: 1))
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
                        let label = cleanFragmentText(pendingLinkText)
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
                if insideLI { currentBuffer += "`" }

            default:
                break
            }
        }
        flushCurrentItem()
        return items.isEmpty ? nil : items
    }

    private static func extractHref(from attrs: String) -> String? {
        let ns = attrs as NSString
        guard let m = htmlHrefRegex.firstMatch(in: attrs, range: NSRange(location: 0, length: ns.length)) else { return nil }
        for group in 1...3 {
            let r = m.range(at: group)
            if r.location != NSNotFound {
                return decodeEntities(ns.substring(with: r))
            }
        }
        return nil
    }

    private static func cleanFragmentText(_ raw: String) -> String {
        let ns = raw as NSString
        let noTags = htmlGenericTagRegex.stringByReplacingMatches(in: raw, range: NSRange(location: 0, length: ns.length), withTemplate: "")
        return decodeEntities(noTags)
            .replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func decodeEntities(_ text: String) -> String {
        guard text.contains("&") else { return text }
        var out = text
        let ns = out as NSString
        let matches = htmlAnyEntityRegex.matches(in: out, range: NSRange(location: 0, length: ns.length))
        for m in matches.reversed() {
            guard let r = Range(m.range, in: out) else { continue }
            if m.range(at: 1).location != NSNotFound {
                let token = ns.substring(with: m.range(at: 1))
                let scalarVal: UInt32? = token.hasPrefix("x") || token.hasPrefix("X")
                    ? UInt32(token.dropFirst(), radix: 16)
                    : UInt32(token, radix: 10)
                if let scalarVal, let scalar = Unicode.Scalar(scalarVal) {
                    out.replaceSubrange(r, with: String(scalar))
                }
            } else if m.range(at: 2).location != NSNotFound {
                switch ns.substring(with: m.range(at: 2)) {
                case "nbsp": out.replaceSubrange(r, with: " ")
                case "amp": out.replaceSubrange(r, with: "&")
                case "lt": out.replaceSubrange(r, with: "<")
                case "gt": out.replaceSubrange(r, with: ">")
                case "quot": out.replaceSubrange(r, with: "\"")
                case "apos": out.replaceSubrange(r, with: "'")
                default: break
                }
            }
        }
        return out
    }
}
