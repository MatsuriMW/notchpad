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

    var body: some View {
        let roots = OutlineTreeBuilder.buildTree(from: rawChildLines)
        if !roots.isEmpty {
            VStack(alignment: .leading, spacing: 2) {
                ForEach(roots) { node in
                    OutlineBlockRow(
                        taskKey: taskKey,
                        node: node,
                        fold: fold,
                        model: model,
                        contextFilePath: contextFilePath,
                        allowWikiLinks: allowWikiLinks,
                        onOpenWikiLink: onOpenWikiLink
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

private struct OutlineBlockRow: View {
    let taskKey: String
    let node: OutlineBlockNode
    @ObservedObject var fold: FoldState
    let model: AppModel
    let contextFilePath: String?
    let allowWikiLinks: Bool
    let onOpenWikiLink: ((WikiLink) -> Void)?

    @State private var hover = false

    var body: some View {
        let isExpanded = node.hasChildren && fold.isOutlineNodeExpanded(taskKey: taskKey, nodeID: node.id)

        VStack(alignment: .leading, spacing: 2) {
            rowContent(isExpanded: isExpanded)
                .padding(.vertical, 2)
                .padding(.horizontal, 4)
                .background(
                    RoundedRectangle(cornerRadius: 5, style: .continuous)
                        .fill(hover && node.hasChildren ? Theme.hover : .clear)
                )
                .contentShape(Rectangle())
                .onHover { hover = $0 }
                .contextMenu {
                    Button(L.s("复制此行", "Copy line")) {
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(node.text, forType: .string)
                        CaptureToastHUD.shared.show(L.s("已复制", "Copied"))
                    }
                    EntityActionMenu.items(
                        for: node.text,
                        model: model,
                        contextFilePath: contextFilePath,
                        allowWikiLinks: allowWikiLinks,
                        leadingDivider: true,
                        onOpenWikiLink: onOpenWikiLink
                    )
                }

            if isExpanded {
                VStack(alignment: .leading, spacing: 2) {
                    ForEach(node.children) { child in
                        OutlineBlockRow(
                            taskKey: taskKey,
                            node: child,
                            fold: fold,
                            model: model,
                            contextFilePath: contextFilePath,
                            allowWikiLinks: allowWikiLinks,
                            onOpenWikiLink: onOpenWikiLink
                        )
                    }
                }
                .padding(.leading, 9)
                .overlay(alignment: .leading) {
                    Rectangle()
                        .fill(Theme.hairline.opacity(0.8))
                        .frame(width: 1)
                        .padding(.vertical, 2)
                }
                .padding(.leading, 6)
                .transition(.opacity.combined(with: .move(edge: .top)))
            }
        }
    }

    @ViewBuilder
    private func rowContent(isExpanded: Bool) -> some View {
        if node.hasChildren {
            Button {
                withAnimation(.easeOut(duration: 0.14)) {
                    fold.toggleOutlineNode(taskKey: taskKey, nodeID: node.id)
                }
            } label: {
                HStack(alignment: .top, spacing: 5) {
                    Image(systemName: "chevron.right")
                        .font(.system(size: 7.5, weight: .bold))
                        .foregroundStyle(isExpanded ? Theme.cyan : (hover ? Theme.dim : Theme.faint))
                        .rotationEffect(.degrees(isExpanded ? 90 : 0))
                        .animation(.easeOut(duration: 0.13), value: isExpanded)
                        .frame(width: 10, height: 14)
                        .padding(.top, 1)

                    if let orderedMarker = node.orderedMarker {
                        Text(orderedMarker)
                            .font(.system(size: 10.5, weight: .medium, design: .monospaced))
                            .monospacedDigit()
                            .foregroundStyle(Theme.faint)
                            .padding(.top, 0.5)
                    }

                    RichEntityText(
                        text: node.text,
                        fontSize: 11.5,
                        color: hover ? Theme.text.opacity(0.92) : Theme.dim,
                        lineLimit: 3
                    )
                    .frame(maxWidth: .infinity, alignment: .leading)

                    if !isExpanded {
                        Text("\(node.descendantCount)")
                            .font(.system(size: 9, weight: .semibold))
                            .monospacedDigit()
                            .foregroundStyle(Theme.faint)
                            .padding(.horizontal, 4)
                            .padding(.vertical, 0.5)
                            .background(Capsule().fill(Theme.field))
                            .padding(.top, 1.5)
                    }
                }
            }
            .buttonStyle(.plain)
            .help(isExpanded
                ? L.s("收起 \(node.descendantCount) 行子块", "Collapse \(node.descendantCount) sub-block(s)")
                : L.s("展开 \(node.descendantCount) 行子块", "Expand \(node.descendantCount) sub-block(s)"))
        } else {
            HStack(alignment: .top, spacing: 5) {
                if let orderedMarker = node.orderedMarker {
                    Text(orderedMarker)
                        .font(.system(size: 10.5, weight: .medium, design: .monospaced))
                        .monospacedDigit()
                        .foregroundStyle(Theme.faint)
                        .frame(minWidth: 14, alignment: .trailing)
                        .padding(.top, 0.5)
                } else {
                    Circle()
                        .fill(Theme.faint.opacity(0.65))
                        .frame(width: 3.5, height: 3.5)
                        .frame(width: 10, height: 14)
                        .padding(.top, 1)
                }

                RichEntityText(
                    text: node.text,
                    fontSize: 11.5,
                    color: Theme.dim,
                    lineLimit: 3
                )
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }
}
