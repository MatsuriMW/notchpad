import Foundation

public enum SearchScope: String, Codable, Equatable, CaseIterable, Sendable {
    case currentTab
    case allTabs
}

public struct SearchQuery: Equatable, Hashable, Sendable {
    public let raw: String
    public let foldedQuery: String
    public let tokens: [String]

    public var isEmpty: Bool { tokens.isEmpty }

    public init(_ raw: String) {
        self.raw = raw
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        self.foldedQuery = Self.fold(trimmed)
        let parts = trimmed.split(whereSeparator: { $0.isWhitespace || $0.isNewline })
        self.tokens = parts
            .map { Self.fold(String($0)) }
            .filter { !$0.isEmpty }
    }

    public func matches(_ field: String?) -> Bool {
        matches(fields: [field])
    }

    public func matches(fields: [String?]) -> Bool {
        guard !isEmpty else { return true }
        let foldedFields = fields.compactMap { raw -> String? in
            guard let raw else { return nil }
            let folded = Self.fold(raw)
            return folded.isEmpty ? nil : folded
        }
        guard !foldedFields.isEmpty else { return false }
        return tokens.allSatisfy { token in
            foldedFields.contains { Self.utf8SubstringRange(of: token, in: $0) != nil }
        }
    }

    /// Returns a deterministic relevance score if every query token matches `primary` or any non-empty field in `secondary`.
    public func score(primary: String, secondary: [String?] = []) -> Int? {
        guard !isEmpty else { return 0 }
        let foldedPrimary = Self.fold(primary)
        var lazyFoldedSecondary: [String]?

        var total = 0
        if foldedPrimary == foldedQuery {
            total += 100
        } else if let first = tokens.first, foldedPrimary.hasPrefix(first) {
            total += 40
        }

        for token in tokens {
            if let range = Self.utf8SubstringRange(of: token, in: foldedPrimary) {
                total += 20
                if range.lowerBound == foldedPrimary.startIndex {
                    total += 10
                } else {
                    let prev = foldedPrimary[foldedPrimary.index(before: range.lowerBound)]
                    if prev.isWhitespace || prev.isPunctuation || prev.isSymbol {
                        total += 10
                    }
                }
            } else {
                let sec: [String]
                if let cached = lazyFoldedSecondary {
                    sec = cached
                } else {
                    let computed = secondary.compactMap { raw -> String? in
                        guard let raw else { return nil }
                        let folded = Self.fold(raw)
                        return folded.isEmpty ? nil : folded
                    }
                    lazyFoldedSecondary = computed
                    sec = computed
                }
                if sec.contains(where: { Self.utf8SubstringRange(of: token, in: $0) != nil }) {
                    total += 8
                } else {
                    return nil
                }
            }
        }
        return total
    }

    private static func utf8SubstringRange(of needle: String, in haystack: String) -> Range<String.Index>? {
        let n = needle.utf8
        let h = haystack.utf8
        guard let firstByte = n.first else { return haystack.startIndex..<haystack.startIndex }
        let nCount = n.count
        let hCount = h.count
        guard nCount <= hCount else { return nil }

        var idx = h.startIndex
        let remainingLimit = hCount - nCount
        var offset = 0
        while offset <= remainingLimit {
            if h[idx] == firstByte {
                var hi = h.index(after: idx)
                var ni = n.index(after: n.startIndex)
                var matched = true
                while ni < n.endIndex {
                    if h[hi] != n[ni] {
                        matched = false
                        break
                    }
                    hi = h.index(after: hi)
                    ni = n.index(after: ni)
                }
                if matched,
                   let loStr = idx.samePosition(in: haystack),
                   let hiStr = hi.samePosition(in: haystack) {
                    return loStr..<hiStr
                }
            }
            idx = h.index(after: idx)
            offset += 1
        }
        return nil
    }

    private static func fold(_ value: String) -> String {
        // Fast path: check raw UTF-8 bytes to avoid UnicodeScalar decoding on common ASCII + CJK text.
        let utf8 = value.utf8
        var i = utf8.startIndex
        var needsRewrite = false
        while i < utf8.endIndex {
            let b = utf8[i]
            if b < 0x80 {
                if b >= 0x41 && b <= 0x5A { needsRewrite = true }
                i = utf8.index(after: i)
            } else if b >= 0xE4 && b <= 0xE9 {
                // CJK Unified Ideographs (U+4E00..U+9FFF) are 3-byte UTF-8 sequences in 0xE4..0xE9.
                let i1 = utf8.index(after: i)
                guard i1 < utf8.endIndex else { return foldNonASCII(value) }
                let i2 = utf8.index(after: i1)
                guard i2 < utf8.endIndex else { return foldNonASCII(value) }
                i = utf8.index(after: i2)
            } else {
                return foldNonASCII(value)
            }
        }
        if !needsRewrite { return value }
        var bytes = Array(utf8)
        for idx in bytes.indices where bytes[idx] >= 0x41 && bytes[idx] <= 0x5A {
            bytes[idx] &+= 32
        }
        return String(decoding: bytes, as: UTF8.self)
    }

    private static func foldNonASCII(_ value: String) -> String {
        var needsICU = false
        var needsRewrite = false
        for scalar in value.unicodeScalars {
            let v = scalar.value
            if v < 0x80 {
                if v >= 0x41 && v <= 0x5A { needsRewrite = true }
            } else if (v >= 0x4E00 && v <= 0x9FFF) || (v >= 0x3000 && v <= 0x303F) {
                continue
            } else if v >= 0xFF01 && v <= 0xFF5E {
                needsRewrite = true
            } else {
                needsICU = true
                break
            }
        }
        if needsICU {
            return value.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: nil)
        }
        if !needsRewrite { return value }
        var out = String.UnicodeScalarView()
        out.reserveCapacity(value.unicodeScalars.count)
        for scalar in value.unicodeScalars {
            let v = scalar.value
            if v >= 0x41 && v <= 0x5A {
                out.append(UnicodeScalar(v + 32)!)
            } else if v >= 0xFF01 && v <= 0xFF5E {
                let mapped = v - 0xFEE0
                out.append(UnicodeScalar((mapped >= 0x41 && mapped <= 0x5A) ? (mapped + 32) : mapped)!)
            } else {
                out.append(scalar)
            }
        }
        return String(out)
    }
}
