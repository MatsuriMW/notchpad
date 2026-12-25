import SwiftUI
#if canImport(NotchPadCore)
import NotchPadCore
#endif

/// Unified collapsible header for grouped lists (WikiLink groups, GitHub repos, Done days, Calendar days).
struct CollapsibleGroupHeader<Trailing: View>: View {
    let title: String
    var countText: String? = nil
    var titleColor: Color = Theme.text
    var titleFont: Font = .system(size: 11, weight: .semibold)
    let collapsed: Bool
    var topPadding: CGFloat = 7
    var bottomPadding: CGFloat = 3
    var helpText: String? = nil
    var onRightClick: (() -> Void)? = nil
    let onToggle: () -> Void
    @ViewBuilder var trailing: () -> Trailing

    @State private var hover = false

    var body: some View {
        let content = Button(action: {
            withAnimation(.easeOut(duration: 0.16)) {
                onToggle()
            }
        }) {
            HStack(spacing: 6) {
                Image(systemName: "chevron.right")
                    .font(.system(size: 8.5, weight: .bold))
                    .foregroundStyle(hover ? Theme.dim : Theme.faint)
                    .rotationEffect(.degrees(collapsed ? 0 : 90))
                    .animation(.easeOut(duration: 0.15), value: collapsed)
                    .frame(width: 10)

                Text(title)
                    .font(titleFont)
                    .foregroundStyle(titleColor)
                    .lineLimit(1)

                if let countText, !countText.isEmpty {
                    Text(countText)
                        .font(.system(size: 10.5))
                        .foregroundStyle(Theme.faint)
                        .monospacedDigit()
                }

                trailing()
                Spacer(minLength: 4)
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(hover ? Theme.hover : .clear)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hover = $0 }
        .padding(.top, topPadding)
        .padding(.bottom, bottomPadding)

        if let onRightClick {
            content
                .background(RightClickAction(action: onRightClick))
                .help(helpText ?? "")
        } else if let helpText {
            content.help(helpText)
        } else {
            content
        }
    }
}

extension CollapsibleGroupHeader where Trailing == EmptyView {
    init(
        title: String,
        countText: String? = nil,
        titleColor: Color = Theme.text,
        titleFont: Font = .system(size: 11, weight: .semibold),
        collapsed: Bool,
        topPadding: CGFloat = 7,
        bottomPadding: CGFloat = 3,
        helpText: String? = nil,
        onRightClick: (() -> Void)? = nil,
        onToggle: @escaping () -> Void
    ) {
        self.init(
            title: title,
            countText: countText,
            titleColor: titleColor,
            titleFont: titleFont,
            collapsed: collapsed,
            topPadding: topPadding,
            bottomPadding: bottomPadding,
            helpText: helpText,
            onRightClick: onRightClick,
            onToggle: onToggle,
            trailing: { EmptyView() }
        )
    }
}

/// Compact toolbar toggle to collapse or expand all visible groups in one click.
struct FoldAllToggleButton: View {
    let allCollapsed: Bool
    let action: () -> Void

    var body: some View {
        Button {
            withAnimation(.easeOut(duration: 0.16)) {
                action()
            }
        } label: {
            Image(systemName: allCollapsed ? "rectangle.expand.vertical" : "rectangle.compress.vertical")
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(allCollapsed ? Theme.cyan : Theme.dim)
                .frame(width: 18, height: 18)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(allCollapsed ? L.s("全部展开", "Expand all") : L.s("全部折叠", "Collapse all"))
    }
}

/// Clickable inline disclosure pill for tasks/items that carry nested Markdown child lines.
struct ChildLinesDisclosureBadge: View {
    let count: Int
    let expanded: Bool
    let action: () -> Void

    var body: some View {
        Button {
            withAnimation(.easeOut(duration: 0.15)) {
                action()
            }
        } label: {
            HStack(spacing: 2) {
                Image(systemName: "chevron.right")
                    .font(.system(size: 7.5, weight: .bold))
                    .rotationEffect(.degrees(expanded ? 90 : 0))
                    .animation(.easeOut(duration: 0.14), value: expanded)
                Text("\(count)")
                    .monospacedDigit()
            }
            .font(.system(size: 9.5, weight: .semibold))
            .foregroundStyle(expanded ? Theme.cyan : Theme.faint)
            .padding(.horizontal, 4.5)
            .padding(.vertical, 1)
            .background(
                Capsule()
                    .fill(expanded ? Theme.cyan.opacity(0.14) : Theme.field)
            )
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .help(expanded ? L.s("收起 \(count) 行子项", "Collapse \(count) child line(s)") : L.s("展开 \(count) 行子项", "Expand \(count) child line(s)"))
    }
}

/// Renders nested Markdown child lines with subtle guide rail and WikiLink highlighting.
struct OutlineChildrenPreview: View {
    let childLines: [String]
    var leadingPadding: CGFloat = 28

    var body: some View {
        let rows = OutlineMarkdownFormatter.displayChildLines(childLines)
        if !rows.isEmpty {
            VStack(alignment: .leading, spacing: 3) {
                ForEach(rows) { row in
                    HStack(alignment: .top, spacing: 6) {
                        Circle()
                            .fill(Theme.faint.opacity(0.7))
                            .frame(width: 3.5, height: 3.5)
                            .padding(.top, 5.5)
                        WikiLinkText(
                            text: row.text,
                            font: .system(size: 11.5),
                            color: Theme.dim,
                            lineLimit: 3
                        )
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .padding(.leading, CGFloat(row.depth) * 12)
                }
            }
            .padding(.leading, 9)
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

/// Reusable inline confirmation bar before deleting a parent task together with its child lines.
struct ChildDeleteConfirmBar: View {
    let childCount: Int
    let onCancel: () -> Void
    let onConfirm: () -> Void

    var body: some View {
        HStack(spacing: 7) {
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.system(size: 10))
                .foregroundStyle(Theme.amber)
            Text(L.s("含 \(childCount) 行子项，连同删除？", "Delete with \(childCount) child line(s)?"))
                .font(.system(size: 11))
                .foregroundStyle(Theme.text.opacity(0.9))
            Spacer()
            Button(L.s("取消", "Cancel"), action: onCancel)
                .buttonStyle(.plain)
                .font(.system(size: 10.5, weight: .medium))
                .foregroundStyle(Theme.dim)
            Button(L.s("确认", "Confirm"), action: onConfirm)
                .buttonStyle(.plain)
                .font(.system(size: 10.5, weight: .semibold))
                .foregroundStyle(Color.black)
                .padding(.horizontal, 8)
                .padding(.vertical, 2)
                .background(Capsule().fill(Theme.pink))
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(Theme.pink.opacity(0.10)))
    }
}
