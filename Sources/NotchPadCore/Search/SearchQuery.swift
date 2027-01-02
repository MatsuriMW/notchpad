import Foundation

public enum SearchScope: String, Codable, Equatable, CaseIterable, Sendable {
    case currentTab
    case allTabs
}

public struct SearchQuery: Equatable, Hashable, Sendable {
    public let raw: String
    public let foldedQuery: String
    public let tokens: [String]
    private let foldedQueryBytes: [UInt8]
    private let tokenBytes: [[UInt8]]
    private let isASCIICJKQuery: Bool

    public var isEmpty: Bool { tokens.isEmpty }

    public init(_ raw: String) {
        self.raw = raw
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        let folded = Self.fold(trimmed)
        self.foldedQuery = folded
        let parts = trimmed.split(whereSeparator: { $0.isWhitespace || $0.isNewline })
        let toks = parts
            .map { Self.fold(String($0)) }
            .filter { !$0.isEmpty }
        self.tokens = toks
        let qBytes = Array(folded.utf8)
        self.foldedQueryBytes = qBytes
        self.tokenBytes = toks.map { Array($0.utf8) }
        self.isASCIICJKQuery = qBytes.withUnsafeBufferPointer { Self.canFastScanRawUTF8($0) }
            && self.tokenBytes.allSatisfy { $0.withUnsafeBufferPointer { Self.canFastScanRawUTF8($0) } }
    }

    public func matches(_ field: String?) -> Bool {
        matches(fields: [field])
    }

    public func matches(fields: [String?]) -> Bool {
        guard !isEmpty else { return true }
        if isASCIICJKQuery {
            var anyNonEmpty = false
            var matchedMask = [Bool](repeating: false, count: tokenBytes.count)
            var remaining = tokenBytes.count
            for rawField in fields {
                guard let rawField, !rawField.isEmpty else { continue }
                anyNonEmpty = true
                let fastHandled: Bool? = rawField.utf8.withContiguousStorageIfAvailable { buf -> Bool in
                    guard Self.canFastScanRawUTF8(buf) else { return false }
                    for i in tokenBytes.indices where !matchedMask[i] {
                        if Self.findByteOffsetCaseInsensitive(needle: tokenBytes[i], in: buf) != nil {
                            matchedMask[i] = true
                            remaining -= 1
                        }
                    }
                    return true
                }
                if fastHandled != true {
                    let folded = Self.fold(rawField)
                    if !folded.isEmpty {
                        for i in tokenBytes.indices where !matchedMask[i] {
                            if Self.utf8SubstringRange(of: tokens[i], in: folded) != nil {
                                matchedMask[i] = true
                                remaining -= 1
                            }
                        }
                    }
                }
                if remaining == 0 { return true }
            }
            return anyNonEmpty && remaining == 0
        }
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

        if isASCIICJKQuery {
            var handled = false
            var fastScore: Int?
            primary.utf8.withContiguousStorageIfAvailable { buf in
                guard Self.canFastScanRawUTF8(buf) else { return }
                handled = true
                var total = 0
                if Self.equalsCaseInsensitive(foldedQueryBytes, buf) {
                    total += 100
                } else if let firstBytes = tokenBytes.first, Self.hasPrefixCaseInsensitive(firstBytes, in: buf) {
                    total += 40
                }

                var lazyFoldedSecondary: [String]?
                for tIdx in tokenBytes.indices {
                    let needle = tokenBytes[tIdx]
                    if let byteOffset = Self.findByteOffsetCaseInsensitive(needle: needle, in: buf) {
                        total += 20
                        if byteOffset == 0 {
                            total += 10
                        } else {
                            let prevByte = buf[byteOffset - 1]
                            if prevByte < 0x80 {
                                if Self.isASCIIWordBoundary(prevByte) { total += 10 }
                            } else {
                                let utf8Idx = primary.utf8.index(primary.utf8.startIndex, offsetBy: byteOffset)
                                if let strIdx = utf8Idx.samePosition(in: primary) {
                                    let prev = primary[primary.index(before: strIdx)]
                                    if prev.isWhitespace || prev.isPunctuation || prev.isSymbol {
                                        total += 10
                                    }
                                }
                            }
                        }
                    } else if Self.secondaryContainsToken(
                        secondary,
                        tokenIndex: tIdx,
                        token: tokens[tIdx],
                        needle: needle,
                        lazyFolded: &lazyFoldedSecondary
                    ) {
                        total += 8
                    } else {
                        fastScore = nil
                        return
                    }
                }
                fastScore = total
            }
            if handled {
                return fastScore
            }
        }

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

    private static func secondaryContainsToken(
        _ secondary: [String?],
        tokenIndex: Int,
        token: String,
        needle: [UInt8],
        lazyFolded: inout [String]?
    ) -> Bool {
        if let cached = lazyFolded {
            return cached.contains(where: { utf8SubstringRange(of: token, in: $0) != nil })
        }
        for raw in secondary {
            guard let raw, !raw.isEmpty else { continue }
            let fastMatch: Bool? = raw.utf8.withContiguousStorageIfAvailable { buf -> Bool? in
                guard canFastScanRawUTF8(buf) else { return nil }
                return findByteOffsetCaseInsensitive(needle: needle, in: buf) != nil
            } ?? nil
            if let matched = fastMatch {
                if matched { return true }
            } else {
                let computed = secondary.compactMap { s -> String? in
                    guard let s else { return nil }
                    let folded = fold(s)
                    return folded.isEmpty ? nil : folded
                }
                lazyFolded = computed
                return computed.contains(where: { utf8SubstringRange(of: token, in: $0) != nil })
            }
        }
        return false
    }

    private static func canFastScanRawUTF8(_ buf: UnsafeBufferPointer<UInt8>) -> Bool {
        let count = buf.count
        var i = 0
        while i < count {
            let b = buf[i]
            if b < 0x80 {
                i += 1
            } else if b >= 0xE4 && b <= 0xE9 {
                guard i + 2 < count else { return false }
                i += 3
            } else {
                return false
            }
        }
        return true
    }

    @inline(__always) private static func asciiLower(_ b: UInt8) -> UInt8 {
        (b >= 0x41 && b <= 0x5A) ? (b &+ 32) : b
    }

    @inline(__always) private static func isASCIIWordBoundary(_ b: UInt8) -> Bool {
        // Space, tab, newline, ASCII punctuation/symbols (ranges matching Character.isWhitespace / isPunctuation / isSymbol).
        if b <= 0x20 { return b == 0x20 || b == 0x09 || b == 0x0A || b == 0x0D || b == 0x0B || b == 0x0C }
        if b >= 0x30 && b <= 0x39 { return false }
        if b >= 0x41 && b <= 0x5A { return false }
        if b >= 0x61 && b <= 0x7A { return false }
        return b < 0x7F
    }

    private static func equalsCaseInsensitive(_ needleLower: [UInt8], _ hay: UnsafeBufferPointer<UInt8>) -> Bool {
        let n = needleLower.count
        guard n == hay.count else { return false }
        var i = 0
        while i < n {
            if asciiLower(hay[i]) != needleLower[i] { return false }
            i += 1
        }
        return true
    }

    private static func hasPrefixCaseInsensitive(_ needleLower: [UInt8], in hay: UnsafeBufferPointer<UInt8>) -> Bool {
        let n = needleLower.count
        guard n <= hay.count else { return false }
        var i = 0
        while i < n {
            if asciiLower(hay[i]) != needleLower[i] { return false }
            i += 1
        }
        return true
    }

    private static func findByteOffsetCaseInsensitive(needle: [UInt8], in hay: UnsafeBufferPointer<UInt8>) -> Int? {
        let nCount = needle.count
        guard nCount > 0 else { return 0 }
        let hCount = hay.count
        guard nCount <= hCount else { return nil }
        let firstLower = needle[0]
        let firstUpper: UInt8 = (firstLower >= 0x61 && firstLower <= 0x7A) ? (firstLower &- 32) : firstLower
        let limit = hCount - nCount
        var i = 0
        while i <= limit {
            let b = hay[i]
            if b == firstLower || b == firstUpper {
                var matched = true
                var j = 1
                while j < nCount {
                    if asciiLower(hay[i + j]) != needle[j] {
                        matched = false
                        break
                    }
                    j += 1
                }
                if matched { return i }
            }
            i += 1
        }
        return nil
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
