import SwiftUI
#if canImport(NotchPadCore)
import NotchPadCore
#endif

/// Reusable context-menu section exposing open/reveal/copy actions for parsed inline entities.
enum EntityActionMenu {
    @MainActor
    @ViewBuilder
    static func items(
        for text: String,
        model: AppModel,
        contextFilePath: String? = nil,
        allowWikiLinks: Bool = true,
        excludedURLStrings: Set<String> = [],
        leadingDivider: Bool = true,
        trailingDivider: Bool = false,
        onOpenWikiLink: ((WikiLink) -> Void)? = nil
    ) -> some View {
        let entities = InlineEntityParser.filterActionEntities(
            from: text,
            allowWikiLinks: allowWikiLinks && onOpenWikiLink != nil,
            excludedURLStrings: excludedURLStrings,
            limit: 6
        )
        if !entities.isEmpty {
            if leadingDivider { Divider() }
            ForEach(entities, id: \.self) { entity in
                switch entity {
                case .wikiLink(let link):
                    if let onOpenWikiLink {
                        Button(L.s("打开双链「\(link.displayText)」", "Open link “\(link.displayText)”")) {
                            onOpenWikiLink(link)
                        }
                    }

                case .webLink(let web):
                    let compact = InlineEntityFormatter.formatWebLink(web, maxLength: 34).displayText
                    Button(L.s("打开链接「\(compact)」", "Open URL “\(compact)”")) {
                        model.openWebLink(web)
                    }

                case .filePath(let fp):
                    let shortName = shortLabel(for: fp)
                    Button(L.s("打开路径「\(shortName)」", "Open path “\(shortName)”")) {
                        model.openOrCopyFilePath(fp, contextFilePath: contextFilePath)
                    }
                    if fp.path.hasPrefix("/") || fp.path.hasPrefix("~") {
                        Button(L.s("在访达中显示「\(shortName)」", "Reveal “\(shortName)” in Finder")) {
                            model.revealFilePathInFinder(fp, contextFilePath: contextFilePath)
                        }
                    }

                case .fileName(let fn):
                    Button(L.s("打开或复制「\(fn.displayText)」", "Open or copy “\(fn.displayText)”")) {
                        model.openOrCopyFileName(fn, contextFilePath: contextFilePath)
                    }
                }
            }
            if trailingDivider { Divider() }
        }
    }

    private static func shortLabel(for fp: ParsedFilePath) -> String {
        let parts = InlineEntityFormatter.formatFilePath(fp, maxDirectoryLength: 16)
        return parts.fileName + (parts.lineSuffix ?? "")
    }
}
