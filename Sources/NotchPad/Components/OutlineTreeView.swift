import AppKit
import SwiftUI
#if canImport(NotchPadCore)
import NotchPadCore
#endif

/// Recursive collapsible outline view for nested Markdown child blocks.
/// Sub-blocks with children default to collapsed and expand directly beneath when clicked.
struct OutlineTreeView: View {
    let taskKey: String
    let rawChildLines: [String]
    @ObservedObject var fold: FoldState
    let model: AppModel
    var contextFilePath: String? = nil
    var allowWikiLinks: Bool = true
    var leadingPadding: CGFloat = 28
    var onOpenWikiLink: ((WikiLink) -> Void)? = nil
    var delegate: OutlineMutationDelegate? = nil

    var body: some View {
        let keywords = delegate?.keywordConfig ?? .default
        let roots = OutlineTreeBuilder.buildTree(from: rawChildLines, keywords: keywords)
        if !roots.isEmpty {
            VStack(alignment: .leading, spacing: 2) {
                ForEach(roots) { node in
                    OutlineBlockRow(
                        taskKey: taskKey,
                        node: node,
                        fold: fold,
                        pins: model.pins,
                        model: model,
                        contextFilePath: contextFilePath,
                        allowWikiLinks: allowWikiLinks,
                        onOpenWikiLink: onOpenWikiLink,
                        delegate: delegate
                    )
                }
            }
            .padding(.leading, 8)
            .padding(.vertical, 2)
            .overlay(alignment: .leading) {
                Rectangle()
                    .fill(Theme.hairline)
                    .frame(width: 1)
                    .padding(.vertical, 2)
            }
            .padding(.leading, leadingPadding)
            .padding(.top, 1)
            .padding(.bottom, 2)
            .transition(.opacity.combined(with: .move(edge: .top)))
        }
    }
}

extension OutlineBlockNode {
    /// Builds a transient `ObsidianTask` representing this nested line inside `parent` so diary stores can mutate it safely.
    func asChildObsidianTask(parent: ObsidianTask) -> ObsidianTask {
        let childLineIndex = parent.lineIndex + 1 + lineOffset
        return ObsidianTask(
            id: "\(parent.filePath):\(childLineIndex)",
            filePath: parent.filePath,
            fileName: parent.fileName,
            day: parent.day,
            dayKey: parent.dayKey,
            lineIndex: childLineIndex,
            keyword: keyword ?? (isCheckbox ? (isDone ? "DONE" : "TODO") : ""),
            isCheckbox: isCheckbox,
            isDone: isDone,
            priority: priority,
            title: cleanTitle,
            rawTitle: text,
            childLineCount: childLines.count,
            childLines: childLines,
            timePrefix: nil,
            effectiveTimePrefix: parent.effectiveTimePrefix,
            isAgentRecord: false,
            timeRangeText: nil,
            origin: parent.origin,
            rawLine: rawLine
        )
    }
}
