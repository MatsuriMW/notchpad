import Foundation

public enum TodoSortMode: String, Codable, CaseIterable, Sendable {
    case smart
    case latest
    case wikiLinkGroup
}

public struct TodoWikiLinkGroupKey: Equatable, Hashable, Sendable {
    public let id: String
    public let title: String
    public let isUngrouped: Bool

    public init(id: String, title: String, isUngrouped: Bool) {
        self.id = id
        self.title = title
        self.isUngrouped = isUngrouped
    }

    public static let ungroupedID = "__ungrouped__"
}

public enum TodoWikiLinkGrouping {
    /// Extracts the primary WikiLink keyword from a task's raw title.
    /// Uses `link.target` when non-empty (normalizing aliases/headings to the same note), else `link.displayText`.
    public static func primaryGroupKey(from rawText: String) -> TodoWikiLinkGroupKey {
        guard let first = WikiLinkParser.extractLinks(from: rawText).first else {
            return TodoWikiLinkGroupKey(id: TodoWikiLinkGroupKey.ungroupedID, title: "", isUngrouped: true)
        }
        let rawLabel = !first.target.isEmpty ? first.target : first.displayText
        let title = rawLabel.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty else {
            return TodoWikiLinkGroupKey(id: TodoWikiLinkGroupKey.ungroupedID, title: "", isUngrouped: true)
        }
        return TodoWikiLinkGroupKey(id: "link:\(title.lowercased())", title: title, isUngrouped: false)
    }

    /// Groups items by primary WikiLink keyword, sorting items inside each group with `TodoOrdering.isBefore`,
    /// then ordering groups: linked > ungrouped, pinned, highest priority, largest count, newest item, id asc.
    public static func group<Item>(
        _ items: [Item],
        rawTitle: (Item) -> String,
        sortKey: (Item) -> TodoSortKey
    ) -> [(key: TodoWikiLinkGroupKey, items: [Item])] {
        var buckets: [String: (key: TodoWikiLinkGroupKey, entries: [(item: Item, sortKey: TodoSortKey)])] = [:]
        for item in items {
            let key = primaryGroupKey(from: rawTitle(item))
            let sk = sortKey(item)
            if var existing = buckets[key.id] {
                existing.entries.append((item: item, sortKey: sk))
                buckets[key.id] = existing
            } else {
                buckets[key.id] = (key: key, entries: [(item: item, sortKey: sk)])
            }
        }

        let sortedBuckets: [(key: TodoWikiLinkGroupKey, items: [Item], hasPinned: Bool, bestPriority: Int, firstKey: TodoSortKey)] = buckets.values.map { bucket in
            let ordered = bucket.entries.sorted { TodoOrdering.isBefore($0.sortKey, $1.sortKey) }
            let canonicalTitle: String = bucket.key.isUngrouped
                ? ""
                : primaryGroupKey(from: rawTitle(ordered[0].item)).title
            let canonicalKey = TodoWikiLinkGroupKey(
                id: bucket.key.id,
                title: canonicalTitle,
                isUngrouped: bucket.key.isUngrouped
            )
            let hasPinned = ordered.contains { $0.sortKey.isPinned }
            let bestPriority = ordered.compactMap { $0.sortKey.priority?.rawValue }.min() ?? 99
            return (
                key: canonicalKey,
                items: ordered.map(\.item),
                hasPinned: hasPinned,
                bestPriority: bestPriority,
                firstKey: ordered[0].sortKey
            )
        }

        return sortedBuckets.sorted { lhs, rhs in
            if lhs.key.isUngrouped != rhs.key.isUngrouped {
                return !lhs.key.isUngrouped
            }
            if lhs.hasPinned != rhs.hasPinned {
                return lhs.hasPinned
            }
            if lhs.bestPriority != rhs.bestPriority {
                return lhs.bestPriority < rhs.bestPriority
            }
            if lhs.items.count != rhs.items.count {
                return lhs.items.count > rhs.items.count
            }
            if TodoOrdering.isBefore(lhs.firstKey, rhs.firstKey) {
                return true
            }
            if TodoOrdering.isBefore(rhs.firstKey, lhs.firstKey) {
                return false
            }
            return lhs.key.id < rhs.key.id
        }.map { (key: $0.key, items: $0.items) }
    }
}
