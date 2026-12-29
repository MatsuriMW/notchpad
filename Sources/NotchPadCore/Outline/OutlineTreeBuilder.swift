import Foundation

/// Recursive outline node built from contiguous deeper-indented Markdown child lines.
public struct OutlineBlockNode: Identifiable, Equatable, Sendable {
    public let id: String
    public let lineOffset: Int
    public let depth: Int
    public let text: String
    public let orderedMarker: String?
    public let children: [OutlineBlockNode]
    public let descendantCount: Int

    public var hasChildren: Bool {
        !children.isEmpty
    }

    public init(
        id: String,
        lineOffset: Int,
        depth: Int,
        text: String,
        orderedMarker: String? = nil,
        children: [OutlineBlockNode] = []
    ) {
        self.id = id
        self.lineOffset = lineOffset
        self.depth = depth
        self.text = text
        self.orderedMarker = orderedMarker
        self.children = children
        self.descendantCount = children.reduce(0) { $0 + 1 + $1.descendantCount }
    }
}

/// Converts raw indented Markdown child lines into a true hierarchical tree using visual indentation.
/// Properly handles mixed tabs (4 columns) and spaces (2/4 columns) without skipping depth levels.
public enum OutlineTreeBuilder {
    private static let bulletRegex = try! NSRegularExpression(pattern: #"^([-*+]|\d+[.)])[ \t]+"#)

    public static func buildTree(from rawChildLines: [String]) -> [OutlineBlockNode] {
        struct FlatEntry {
            let lineOffset: Int
            let indent: Int
            let orderedMarker: String?
            let text: String
        }

        var entries: [FlatEntry] = []
        entries.reserveCapacity(rawChildLines.count)

        for (offset, raw) in rawChildLines.enumerated() {
            let trimmed = raw.trimmingCharacters(in: .whitespaces)
            guard !trimmed.isEmpty else { continue }
            let stripped = stripBulletAndMarker(from: trimmed)
            let cleaned = MarkdownLinePrimitives.cleanEditableTitle(stripped.text)
            guard !cleaned.isEmpty else { continue }
            let indent = OutlinePasteNormalizer.visualIndent(of: raw)
            entries.append(FlatEntry(
                lineOffset: offset,
                indent: indent,
                orderedMarker: stripped.orderedMarker,
                text: cleaned
            ))
        }

        guard !entries.isEmpty else { return [] }

        final class MutableNode {
            let lineOffset: Int
            let indent: Int
            let depth: Int
            let orderedMarker: String?
            let text: String
            var children: [MutableNode] = []

            init(lineOffset: Int, indent: Int, depth: Int, orderedMarker: String?, text: String) {
                self.lineOffset = lineOffset
                self.indent = indent
                self.depth = depth
                self.orderedMarker = orderedMarker
                self.text = text
            }
        }

        var roots: [MutableNode] = []
        var stack: [MutableNode] = []

        for entry in entries {
            while let top = stack.last, entry.indent <= top.indent {
                stack.removeLast()
            }
            let depth = stack.count
            let node = MutableNode(
                lineOffset: entry.lineOffset,
                indent: entry.indent,
                depth: depth,
                orderedMarker: entry.orderedMarker,
                text: entry.text
            )
            if let parent = stack.last {
                parent.children.append(node)
            } else {
                roots.append(node)
            }
            stack.append(node)
        }

        func freeze(_ nodes: [MutableNode], prefix: String) -> [OutlineBlockNode] {
            nodes.enumerated().map { idx, item in
                let id = prefix.isEmpty ? "\(idx)" : "\(prefix).\(idx)"
                return OutlineBlockNode(
                    id: id,
                    lineOffset: item.lineOffset,
                    depth: item.depth,
                    text: item.text,
                    orderedMarker: item.orderedMarker,
                    children: freeze(item.children, prefix: id)
                )
            }
        }

        return freeze(roots, prefix: "")
    }

    private static func stripBulletAndMarker(from trimmedLine: String) -> (text: String, orderedMarker: String?) {
        if let m = OutlinePasteNormalizer.matchLeadingMarker(in: trimmedLine) {
            let marker = m.isOrdered ? m.ordinal.map { "\($0)." } : nil
            return (String(trimmedLine.dropFirst(m.consumedLength)), marker)
        }
        let ns = trimmedLine as NSString
        guard let match = bulletRegex.firstMatch(in: trimmedLine, range: NSRange(location: 0, length: ns.length)),
              let range = Range(match.range, in: trimmedLine)
        else {
            return (trimmedLine, nil)
        }
        let raw = String(trimmedLine[range]).trimmingCharacters(in: .whitespaces)
        let ordered: String? = raw.first?.isNumber == true ? raw : nil
        return (String(trimmedLine[range.upperBound...]), ordered)
    }
}
