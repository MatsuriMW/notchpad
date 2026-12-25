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
            foldedFields.contains { $0.contains(token) }
        }
    }

    /// Returns a deterministic relevance score if every query token matches `primary` or any non-empty field in `secondary`.
    public func score(primary: String, secondary: [String?] = []) -> Int? {
        guard !isEmpty else { return 0 }
        let foldedPrimary = Self.fold(primary)
        let foldedSecondary = secondary.compactMap { raw -> String? in
            guard let raw else { return nil }
            let folded = Self.fold(raw)
            return folded.isEmpty ? nil : folded
        }

        var total = 0
        if foldedPrimary == foldedQuery {
            total += 100
        } else if let first = tokens.first, foldedPrimary.hasPrefix(first) {
            total += 40
        }

        for token in tokens {
            if let range = foldedPrimary.range(of: token) {
                total += 20
                if range.lowerBound == foldedPrimary.startIndex {
                    total += 10
                } else {
                    let prev = foldedPrimary[foldedPrimary.index(before: range.lowerBound)]
                    if prev.isWhitespace || prev.isPunctuation || prev.isSymbol {
                        total += 10
                    }
                }
            } else if foldedSecondary.contains(where: { $0.contains(token) }) {
                total += 8
            } else {
                return nil
            }
        }
        return total
    }

    private static func fold(_ value: String) -> String {
        value.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: .current)
    }
}
