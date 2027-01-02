import Foundation

public struct WikiLink: Equatable, Hashable, Sendable {
    public let target: String
    public let heading: String?
    public let alias: String?
    public let raw: String

    public init(target: String, heading: String? = nil, alias: String? = nil, raw: String) {
        self.target = target
        self.heading = heading
        self.alias = alias
        self.raw = raw
    }

    public var displayText: String {
        if let alias, !alias.isEmpty {
            return alias
        }
        if !target.isEmpty, let heading, !heading.isEmpty, !heading.hasPrefix("^") {
            return "\(target) › \(heading)"
        }
        if !target.isEmpty {
            return target
        }
        if let heading, !heading.isEmpty {
            return heading
        }
        return raw
    }

    public var obsidianTarget: String {
        if !target.isEmpty {
            return target
        }
        return heading ?? ""
    }
}

public enum InlineSegment: Equatable, Sendable {
    case plain(String)
    case wikiLink(WikiLink)
}

public enum WikiLinkParser {
    public static func parse(_ text: String) -> [InlineSegment] {
        guard text.contains("[[") else {
            return text.isEmpty ? [] : [.plain(text)]
        }

        var segments: [InlineSegment] = []
        var cursor = text.startIndex
        var plainStart = text.startIndex

        func flushPlain(upTo end: String.Index) {
            guard plainStart < end else { return }
            let chunk = String(text[plainStart..<end])
            guard !chunk.isEmpty else { return }
            if case .plain(let existing) = segments.last {
                segments[segments.count - 1] = .plain(existing + chunk)
            } else {
                segments.append(.plain(chunk))
            }
        }

        while cursor < text.endIndex {
            guard let openRange = text[cursor...].range(of: "[[") else {
                break
            }
            let afterOpen = openRange.upperBound
            guard let closeRange = text[afterOpen...].range(of: "]]") else {
                break
            }

            // If another "[[" appears before "]]", treat the earlier "[[" as plain text.
            if let nestedOpen = text[afterOpen..<closeRange.lowerBound].range(of: "[[") {
                cursor = nestedOpen.lowerBound
                continue
            }

            let inner = String(text[afterOpen..<closeRange.lowerBound])
            let containsNewline = inner.unicodeScalars.contains(where: { $0 == "\n" || $0 == "\r" })
            let trimmedInner = inner.trimmingCharacters(in: .whitespaces)

            guard !containsNewline, !trimmedInner.isEmpty, let link = parseLink(inner: inner, raw: String(text[openRange.lowerBound..<closeRange.upperBound])) else {
                cursor = closeRange.upperBound
                continue
            }

            flushPlain(upTo: openRange.lowerBound)
            segments.append(.wikiLink(link))
            cursor = closeRange.upperBound
            plainStart = closeRange.upperBound
        }

        flushPlain(upTo: text.endIndex)
        return segments
    }

    public static func firstLink(in text: String) -> WikiLink? {
        guard !text.isEmpty else { return nil }
        var handled = false
        var found: WikiLink?
        text.utf8.withContiguousStorageIfAvailable { buf in
            handled = true
            let n = buf.count
            var i = 0
            while i + 3 < n {
                if buf[i] == 0x5B && buf[i + 1] == 0x5B {
                    let innerStart = i + 2
                    var j = innerStart
                    var foundClose = false
                    var hitNested = false
                    var hasNewline = false
                    var hasNonSpace = false
                    while j + 1 < n {
                        let b = buf[j]
                        if b == 0x5B && buf[j + 1] == 0x5B {
                            i = j
                            hitNested = true
                            break
                        }
                        if b == 0x5D && buf[j + 1] == 0x5D {
                            foundClose = true
                            break
                        }
                        if b == 0x0A || b == 0x0D { hasNewline = true }
                        else if b != 0x20 && b != 0x09 { hasNonSpace = true }
                        j += 1
                    }
                    if hitNested { continue }
                    guard foundClose else { return }
                    if !hasNewline && hasNonSpace {
                        let inner = String(decoding: buf[innerStart..<j], as: UTF8.self)
                        let raw = String(decoding: buf[i..<(j + 2)], as: UTF8.self)
                        if let link = parseLink(inner: inner, raw: raw) {
                            found = link
                            return
                        }
                    }
                    i = j + 2
                    continue
                }
                i += 1
            }
        }
        if handled { return found }
        guard text.utf8.contains(0x5B /* [ */) else { return nil }
        var cursor = text.startIndex
        while cursor < text.endIndex {
            guard let openRange = text[cursor...].range(of: "[[") else { return nil }
            let afterOpen = openRange.upperBound
            guard let closeRange = text[afterOpen...].range(of: "]]") else { return nil }
            if let nestedOpen = text[afterOpen..<closeRange.lowerBound].range(of: "[[") {
                cursor = nestedOpen.lowerBound
                continue
            }
            let inner = String(text[afterOpen..<closeRange.lowerBound])
            let containsNewline = inner.unicodeScalars.contains(where: { $0 == "\n" || $0 == "\r" })
            let trimmedInner = inner.trimmingCharacters(in: .whitespaces)
            guard !containsNewline, !trimmedInner.isEmpty,
                  let link = parseLink(inner: inner, raw: String(text[openRange.lowerBound..<closeRange.upperBound]))
            else {
                cursor = closeRange.upperBound
                continue
            }
            return link
        }
        return nil
    }

    public static func extractLinks(from text: String) -> [WikiLink] {
        var seen = Set<String>()
        var result: [WikiLink] = []
        for segment in parse(text) {
            guard case .wikiLink(let link) = segment else { continue }
            let key = "\(link.target)\0\(link.heading ?? "")\0\(link.alias ?? "")"
            if seen.insert(key).inserted {
                result.append(link)
            }
        }
        return result
    }

    internal static func parseLink(inner: String, raw: String) -> WikiLink? {
        let pipeParts = inner.split(separator: "|", maxSplits: 1, omittingEmptySubsequences: false)
        let targetPart = String(pipeParts[0]).trimmingCharacters(in: .whitespaces)
        let aliasPart: String? = pipeParts.count > 1
            ? String(pipeParts[1]).trimmingCharacters(in: .whitespaces)
            : nil
        let alias = (aliasPart?.isEmpty == false) ? aliasPart : nil

        let hashParts = targetPart.split(separator: "#", maxSplits: 1, omittingEmptySubsequences: false)
        let target = String(hashParts[0]).trimmingCharacters(in: .whitespaces)
        let headingPart: String? = hashParts.count > 1
            ? String(hashParts[1]).trimmingCharacters(in: .whitespaces)
            : nil
        let heading = (headingPart?.isEmpty == false) ? headingPart : nil

        guard !target.isEmpty || heading != nil else { return nil }
        return WikiLink(target: target, heading: heading, alias: alias, raw: raw)
    }
}
