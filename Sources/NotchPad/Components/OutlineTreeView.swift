import AppKit
import SwiftUI
#if canImport(NotchPadCore)
import NotchPadCore
#endif

/// Recursive collapsible outline view for nested Markdown child blocks.
/// Sub-blocks with children default to collapsed and expand instantaneously on click.
struct OutlineTreeView: View {
    let taskKey: String
    let rawChildLines: [String]
    let fold: FoldState
    let model: AppModel
    var contextFilePath: String? = nil
    var allowWikiLinks: Bool = true
    var leadingPadding: CGFloat = 28
    var newestFirst: Bool = false
    var onOpenWikiLink: ((WikiLink) -> Void)? = nil
    var delegate: OutlineMutationDelegate? = nil

    var body: some View {
        let keywords = delegate?.keywordConfig ?? .default
        let roots = OutlineTreeBuilder.buildTree(from: rawChildLines, keywords: keywords)
        if !roots.isEmpty {
            ItemFoldScope(itemFold: fold.itemFold) { itemFold in
                let showAll = itemFold.isFullOutlineExpanded(taskKey)
                let sliced = OutlineChildWindowPolicy.visibleSlice(
                    from: roots,
                    newestFirst: newestFirst,
                    showAll: showAll
                )
                VStack(alignment: .leading, spacing: 2) {
                    if !newestFirst && sliced.hiddenCount > 0 {
                        OutlineChildWindowToggleButton(
                            hiddenCount: sliced.hiddenCount,
                            showingAll: false
                        ) {
                            itemFold.toggleFullOutline(taskKey)
                        }
                    }
                    ForEach(sliced.nodes) { node in
                        OutlineBlockRow(
                            taskKey: taskKey,
                            node: node,
                            itemFold: itemFold,
                            pins: model.pins,
                            model: model,
                            contextFilePath: contextFilePath,
                            allowWikiLinks: allowWikiLinks,
                            newestFirst: newestFirst,
                            onOpenWikiLink: onOpenWikiLink,
                            delegate: delegate
                        )
                    }
                    if newestFirst && sliced.hiddenCount > 0 {
                        OutlineChildWindowToggleButton(
                            hiddenCount: sliced.hiddenCount,
                            showingAll: false
                        ) {
                            itemFold.toggleFullOutline(taskKey)
                        }
                    } else if showAll && roots.count > OutlineChildWindowPolicy.defaultVisibleLimit {
                        OutlineChildWindowToggleButton(
                            hiddenCount: roots.count - OutlineChildWindowPolicy.defaultVisibleLimit,
                            showingAll: true
                        ) {
                            itemFold.toggleFullOutline(taskKey)
                        }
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
            }
        }
    }
}

struct OutlineChildWindowToggleButton: View {
    let hiddenCount: Int
    let showingAll: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 4) {
                Image(systemName: showingAll ? "chevron.up" : "ellipsis")
                    .font(.system(size: 8.5, weight: .semibold))
                Text(showingAll
                    ? L.s("仅显示最新 \(OutlineChildWindowPolicy.defaultVisibleLimit) 条", "Show latest \(OutlineChildWindowPolicy.defaultVisibleLimit)")
                    : L.s("还有 \(hiddenCount) 条更早子块 · 显示全部", "\(hiddenCount) older sub-block(s) · Show all"))
                    .font(.system(size: 10, weight: .medium))
            }
            .foregroundStyle(Theme.faint)
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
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
