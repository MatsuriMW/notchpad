import Foundation

public struct XTextBoundary: Equatable, Sendable {
    /// UTF-16 offset in `normalizedText` immediately after this indivisible URL or grapheme cluster.
    public let utf16End: Int
    /// Cumulative X-weighted length from the start of `normalizedText`.
    public let weightedLength: Int

    public init(utf16End: Int, weightedLength: Int) {
        self.utf16End = utf16End
        self.weightedLength = weightedLength
    }
}

public struct XTextAnalysis: Equatable, Sendable {
    public let normalizedText: String
    public let weightedLength: Int
    public let valid: Bool
    public let boundaries: [XTextBoundary]

    public init(normalizedText: String, weightedLength: Int, valid: Bool, boundaries: [XTextBoundary]) {
        self.normalizedText = normalizedText
        self.weightedLength = weightedLength
        self.valid = valid
        self.boundaries = boundaries
    }
}

/// Pure-Foundation X/Twitter weighted character counter and thread splitter matching `twitter-text` v3 rules.
public enum XWeightedTextCounter {
    public static let maxStandardLength = 280
    public static let maxPremiumLength = 25_000
    public static let countdownThreshold = 30
    public static let urlWeightedLength = 23
    public static let maxMediaPerPost = 4

    private static let urlRegex: NSRegularExpression? = try? NSRegularExpression(
        pattern: #"https?://[^\s<>"]+"#,
        options: [.caseInsensitive]
    )

    public static func analyze(_ text: String, maxLength: Int = maxStandardLength) -> XTextAnalysis {
        let normalized = text.precomposedStringWithCanonicalMapping
        guard !normalized.isEmpty else {
            return XTextAnalysis(normalizedText: "", weightedLength: 0, valid: false, boundaries: [])
        }

        let urlRanges = detectURLRanges(in: normalized)
        var urlMap: [Int: Int] = [:]
        for r in urlRanges {
            urlMap[r.location] = r.location + r.length
        }

        let utf16 = normalized.utf16
        var boundaries: [XTextBoundary] = []
        boundaries.reserveCapacity(normalized.count)
        var weighted = 0
        var skipUntil = 0

        var idx = normalized.startIndex
        var utf16Offset = 0
        while idx < normalized.endIndex {
            if let urlEnd = urlMap[utf16Offset] {
                weighted += urlWeightedLength
                boundaries.append(XTextBoundary(utf16End: urlEnd, weightedLength: weighted))
                skipUntil = urlEnd
                while idx < normalized.endIndex && utf16Offset < skipUntil {
                    utf16Offset += normalized[idx].utf16.count
                    idx = normalized.index(after: idx)
                }
                continue
            }

            let ch = normalized[idx]
            let chUTF16Count = ch.utf16.count
            weighted += clusterWeight(ch)
            utf16Offset += chUTF16Count
            boundaries.append(XTextBoundary(utf16End: utf16Offset, weightedLength: weighted))
            idx = normalized.index(after: idx)
        }

        let hasContent = !normalized.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        return XTextAnalysis(
            normalizedText: normalized,
            weightedLength: weighted,
            valid: hasContent && weighted > 0 && weighted <= maxLength,
            boundaries: boundaries
        )
    }

    /// Splits text into posts within `maxLength`, keeping URLs and Unicode graphemes indivisible
    /// while preferring paragraph, sentence, or whitespace boundaries.
    public static func splitIntoPosts(_ text: String, maxLength: Int = maxStandardLength) -> [String] {
        let limit = max(1, maxLength)
        let analysis = analyze(text, maxLength: limit)
        let normalized = analysis.normalizedText
        guard !normalized.isEmpty else { return [""] }
        if analysis.weightedLength <= limit {
            return [normalized]
        }

        let boundaries = analysis.boundaries
        let utf16 = normalized.utf16
        var posts: [String] = []
        var startUTF16 = 0
        var startWeight = 0
        var startBoundIdx = 0

        while startBoundIdx < boundaries.count {
            var lastFittingIdx: Int?
            var lastParagraphBreak: Int?
            var lastSentenceBreak: Int?
            var lastWhitespaceBreak: Int?

            var i = startBoundIdx
            while i < boundaries.count {
                let b = boundaries[i]
                let chunkWeight = b.weightedLength - startWeight
                if chunkWeight > limit {
                    break
                }
                lastFittingIdx = i
                let prevUTF16 = i == startBoundIdx ? startUTF16 : boundaries[i - 1].utf16End
                if let slice = sliceString(normalized, utf16Start: prevUTF16, utf16End: b.utf16End) {
                    if slice.contains("\n") {
                        lastParagraphBreak = i
                    } else if slice == "。" || slice == "！" || slice == "？" || slice == "." || slice == "!" || slice == "?" {
                        lastSentenceBreak = i
                    } else if slice.allSatisfy({ $0.isWhitespace }) {
                        lastWhitespaceBreak = i
                    }
                }
                i += 1
            }

            if i == boundaries.count {
                if let tail = sliceString(normalized, utf16Start: startUTF16, utf16End: utf16.count) {
                    let trimmed = tail.trimmingCharacters(in: .whitespacesAndNewlines)
                    if !trimmed.isEmpty { posts.append(trimmed) }
                }
                break
            }

            let chosenIdx: Int
            if let lastFittingIdx {
                // Only back up to a soft boundary if it keeps at least half the post filled.
                let minUseful = startWeight + (limit / 2)
                if let p = lastParagraphBreak, boundaries[p].weightedLength >= minUseful {
                    chosenIdx = p
                } else if let s = lastSentenceBreak, boundaries[s].weightedLength >= minUseful {
                    chosenIdx = s
                } else if let w = lastWhitespaceBreak, boundaries[w].weightedLength >= minUseful {
                    chosenIdx = w
                } else {
                    chosenIdx = lastFittingIdx
                }
            } else {
                // Single indivisible token (e.g. URL when limit < 23) still advances by one boundary.
                chosenIdx = startBoundIdx
            }

            let endUTF16 = boundaries[chosenIdx].utf16End
            if let chunk = sliceString(normalized, utf16Start: startUTF16, utf16End: endUTF16) {
                let trimmed = chunk.trimmingCharacters(in: .whitespacesAndNewlines)
                if !trimmed.isEmpty { posts.append(trimmed) }
            }

            startBoundIdx = chosenIdx + 1
            startUTF16 = endUTF16
            startWeight = boundaries[chosenIdx].weightedLength

            // Skip leading whitespace at the start of the next post.
            while startBoundIdx < boundaries.count {
                let nextEnd = boundaries[startBoundIdx].utf16End
                guard let ch = sliceString(normalized, utf16Start: startUTF16, utf16End: nextEnd),
                      ch.allSatisfy({ $0.isWhitespace })
                else { break }
                startUTF16 = nextEnd
                startWeight = boundaries[startBoundIdx].weightedLength
                startBoundIdx += 1
            }
        }

        return posts.isEmpty ? [""] : posts
    }

    private static func clusterWeight(_ char: Character) -> Int {
        let scalars = char.unicodeScalars
        // Any multi-scalar emoji/ZWJ/skin-tone/flag sequence or single scalar outside X's weight-1 ranges costs 2.
        if scalars.count == 1, let first = scalars.first, isSingleWeightScalar(first.value) {
            return 1
        }
        return 2
    }

    /// Matches `twitter-text` v3 default weight-1 code point ranges.
    private static func isSingleWeightScalar(_ v: UInt32) -> Bool {
        if v <= 0x10FF { return true }
        if v >= 0x2000 && v <= 0x200D { return true }
        if v >= 0x2010 && v <= 0x201F { return true }
        if v >= 0x2032 && v <= 0x2037 { return true }
        return false
    }

    private static func detectURLRanges(in text: String) -> [NSRange] {
        guard let regex = urlRegex else { return [] }
        let nsRange = NSRange(text.startIndex..<text.endIndex, in: text)
        let matches = regex.matches(in: text, options: [], range: nsRange)
        let trailingPunct: Set<Character> = [".", ",", "!", "?", ";", ":", ")", "]", "。", "，", "！", "？", "；", "："]
        return matches.compactMap { match in
            guard let swiftRange = Range(match.range, in: text) else { return nil }
            var end = swiftRange.upperBound
            while end > swiftRange.lowerBound {
                let prev = text.index(before: end)
                if trailingPunct.contains(text[prev]) {
                    end = prev
                } else {
                    break
                }
            }
            guard end > swiftRange.lowerBound else { return nil }
            return NSRange(swiftRange.lowerBound..<end, in: text)
        }
    }

    private static func sliceString(_ text: String, utf16Start: Int, utf16End: Int) -> String? {
        let utf16 = text.utf16
        guard utf16Start >= 0, utf16End >= utf16Start, utf16End <= utf16.count else { return nil }
        let s = utf16.index(utf16.startIndex, offsetBy: utf16Start)
        let e = utf16.index(utf16.startIndex, offsetBy: utf16End)
        return String(utf16[s..<e])
    }
}
