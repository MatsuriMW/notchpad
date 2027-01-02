import Foundation

/// Recursive outline node built from contiguous deeper-indented Markdown child lines.
public struct OutlineBlockNode: Identifiable, Equatable, Sendable {
    public let id: String
    public let lineOffset: Int
    public let depth: Int
    public let text: String
    public let cleanTitle: String
    public let orderedMarker: String?
    public let rawLine: String
    public let keyword: String?
    public let isCheckbox: Bool
    public let isDone: Bool
    public let priority: TaskPriority?
    public let childLines: [String]
    public let children: [OutlineBlockNode]
    public let descendantCount: Int

    public var hasChildren: Bool {
        !children.isEmpty
    }

    public var isTaskLine: Bool {
        isCheckbox || keyword != nil
    }

    public init(
        id: String,
        lineOffset: Int,
        depth: Int,
        text: String,
        orderedMarker: String? = nil,
        rawLine: String = "",
        keyword: String? = nil,
        isCheckbox: Bool = false,
        isDone: Bool = false,
        priority: TaskPriority? = nil,
        cleanTitle: String? = nil,
        childLines: [String] = [],
        children: [OutlineBlockNode] = []
    ) {
        self.id = id
        self.lineOffset = lineOffset
        self.depth = depth
        self.text = text
        self.cleanTitle = cleanTitle ?? text
        self.orderedMarker = orderedMarker
        self.rawLine = rawLine
        self.keyword = keyword
        self.isCheckbox = isCheckbox
        self.isDone = isDone
        self.priority = priority
        self.childLines = childLines
        self.children = children
        self.descendantCount = children.reduce(0) { $0 + 1 + $1.descendantCount }
    }
}

/// Converts raw indented Markdown child lines into a true hierarchical tree using visual indentation.
/// Properly handles mixed tabs (4 columns) and spaces (2/4 columns) without skipping depth levels.
public enum OutlineTreeBuilder {
    public static func buildTree(
        from rawChildLines: [String],
        keywords: ObsidianKeywordConfig = .default
    ) -> [OutlineBlockNode] {
        struct FlatEntry {
            let lineOffset: Int
            let indent: Int
            let rawLine: String
            let orderedMarker: String?
            let rawTitle: String
            let cleanTitle: String
            let keyword: String?
            let isCheckbox: Bool
            let isDone: Bool
            let priority: TaskPriority?
        }

        var entries: [FlatEntry] = []
        entries.reserveCapacity(rawChildLines.count)

        for (offset, raw) in rawChildLines.enumerated() {
            let trimmed = raw.trimmingCharacters(in: .whitespaces)
            guard !trimmed.isEmpty else { continue }
            let indent = OutlinePasteNormalizer.visualIndent(of: raw)

            if let parsed = OutlineBulletCodec.parseBulletLine(raw, keywords: keywords) {
                guard !parsed.cleanTitle.isEmpty || !parsed.rawTitle.isEmpty else { continue }
                entries.append(FlatEntry(
                    lineOffset: offset,
                    indent: indent,
                    rawLine: raw,
                    orderedMarker: parsed.orderedMarker,
                    rawTitle: parsed.rawTitle,
                    cleanTitle: parsed.cleanTitle.isEmpty ? parsed.rawTitle : parsed.cleanTitle,
                    keyword: parsed.keyword,
                    isCheckbox: parsed.isCheckbox,
                    isDone: parsed.isDone,
                    priority: parsed.priority
                ))
                continue
            }

            let stripped = stripFallbackMarker(from: trimmed)
            let cleanedEditable = MarkdownLinePrimitives.cleanEditableTitle(stripped.text)
            guard !cleanedEditable.isEmpty else { continue }
            let cleanedDisplay = MarkdownLinePrimitives.cleanDisplayTitle(fromEditable: cleanedEditable)
            entries.append(FlatEntry(
                lineOffset: offset,
                indent: indent,
                rawLine: raw,
                orderedMarker: stripped.orderedMarker,
                rawTitle: cleanedEditable,
                cleanTitle: cleanedDisplay.isEmpty ? cleanedEditable : cleanedDisplay,
                keyword: nil,
                isCheckbox: false,
                isDone: false,
                priority: nil
            ))
        }

        guard !entries.isEmpty else { return [] }

        final class MutableNode {
            let entry: FlatEntry
            let depth: Int
            var children: [MutableNode] = []

            init(entry: FlatEntry, depth: Int) {
                self.entry = entry
                self.depth = depth
            }
        }

        var roots: [MutableNode] = []
        var stack: [MutableNode] = []

        for entry in entries {
            while let top = stack.last, entry.indent <= top.entry.indent {
                stack.removeLast()
            }
            let depth = stack.count
            let node = MutableNode(entry: entry, depth: depth)
            if let parent = stack.last {
                parent.children.append(node)
            } else {
                roots.append(node)
            }
            stack.append(node)
        }

        let lineCount = rawChildLines.count
        var lineIndents = [Int](repeating: -1, count: lineCount)
        for i in 0..<lineCount {
            if !MarkdownLinePrimitives.isBlankLine(rawChildLines[i]) {
                lineIndents[i] = MarkdownLinePrimitives.visualIndent(of: rawChildLines[i])
            }
        }
        // Single O(N) backward monotonic-stack pass: subtreeEnd[i] is exclusive end of contiguous deeper lines after i.
        var subtreeEnd = [Int](repeating: lineCount, count: lineCount)
        var blockEnd = lineCount
        var indentStack: [(idx: Int, indent: Int)] = []
        var pos = lineCount - 1
        while pos >= 0 {
            let ind = lineIndents[pos]
            if ind < 0 {
                blockEnd = pos
                indentStack.removeAll(keepingCapacity: true)
                subtreeEnd[pos] = pos
            } else {
                while let top = indentStack.last, top.indent > ind {
                    indentStack.removeLast()
                }
                subtreeEnd[pos] = indentStack.last?.idx ?? blockEnd
                indentStack.append((pos, ind))
            }
            pos -= 1
        }

        func freeze(_ nodes: [MutableNode], prefix: String) -> [OutlineBlockNode] {
            nodes.enumerated().map { idx, item in
                let id = prefix.isEmpty ? "\(idx)" : "\(prefix).\(idx)"
                let start = item.entry.lineOffset + 1
                let end = subtreeEnd[item.entry.lineOffset]
                let childSlice: [String] = start < end ? Array(rawChildLines[start..<end]) : []
                return OutlineBlockNode(
                    id: id,
                    lineOffset: item.entry.lineOffset,
                    depth: item.depth,
                    text: item.entry.rawTitle,
                    orderedMarker: item.entry.orderedMarker,
                    rawLine: item.entry.rawLine,
                    keyword: item.entry.keyword,
                    isCheckbox: item.entry.isCheckbox,
                    isDone: item.entry.isDone,
                    priority: item.entry.priority,
                    cleanTitle: item.entry.cleanTitle,
                    childLines: childSlice,
                    children: freeze(item.children, prefix: id)
                )
            }
        }

        return freeze(roots, prefix: "")
    }

    private static func stripFallbackMarker(from trimmedLine: String) -> (text: String, orderedMarker: String?) {
        if let m = OutlinePasteNormalizer.matchLeadingMarker(in: trimmedLine) {
            let marker = m.isOrdered ? m.ordinal.map { "\($0)." } : nil
            return (String(trimmedLine.dropFirst(m.consumedLength)), marker)
        }
        return (trimmedLine, nil)
    }
}

/// Caps expanded direct child blocks to the latest `defaultVisibleLimit` entries by default so long outlines stay crisp.
public enum OutlineChildWindowPolicy {
    public static let defaultVisibleLimit = 5

    public static func visibleSlice(
        from nodes: [OutlineBlockNode],
        limit: Int = defaultVisibleLimit,
        newestFirst: Bool = false,
        showAll: Bool = false
    ) -> (nodes: [OutlineBlockNode], hiddenCount: Int) {
        let clampedLimit = max(1, limit)
        guard nodes.count > clampedLimit, !showAll else {
            return (nodes, 0)
        }
        let hidden = nodes.count - clampedLimit
        let slice = newestFirst
            ? Array(nodes.prefix(clampedLimit))
            : Array(nodes.suffix(clampedLimit))
        return (slice, hidden)
    }
}
