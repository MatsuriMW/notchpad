import SwiftUI
#if canImport(NotchPadCore)
import NotchPadCore
#endif

/// Unified collapsible header for grouped lists across every tab (WikiLink groups, GitHub repos, Done/Jots/Calendar days, Pipeline/Sections).
struct CollapsibleGroupHeader<Trailing: View>: View {
    let title: String
    var countText: String? = nil
    var titleColor: Color = Theme.text
    var titleFont: Font = .system(size: 11, weight: .semibold)
    var canCollapse: Bool = true
    let collapsed: Bool
    var topPadding: CGFloat = 7
    var bottomPadding: CGFloat = 3
    var helpText: String? = nil
    var onTitleAction: (() -> Void)? = nil
    var onRightClick: (() -> Void)? = nil
    let onToggle: () -> Void
    @ViewBuilder var trailing: () -> Trailing

    @State private var hover = false

    var body: some View {
        let rowContent: AnyView = {
            if !canCollapse {
                return AnyView(headerBody)
            }
            if let onTitleAction {
                return AnyView(
                    HStack(spacing: 6) {
                        Button {
                            withAnimation(.easeOut(duration: 0.16)) { onToggle() }
                        } label: {
                            chevronIcon
                                .frame(width: 12, height: 16)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .help(collapsed ? L.s("展开分组", "Expand section") : L.s("折叠分组", "Collapse section"))

                        Button(action: onTitleAction) {
                            labelRow
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .help(helpText ?? L.s("点一下，上面的输入框就加到这一段", "Click to target this section"))
                    }
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .fill(hover ? Theme.hover : .clear)
                    )
                )
            }
            return AnyView(
                Button {
                    withAnimation(.easeOut(duration: 0.16)) { onToggle() }
                } label: {
                    headerBody
                }
                .buttonStyle(.plain)
            )
        }()

        let padded = rowContent
            .contentShape(Rectangle())
            .onHover { hover = $0 }
            .padding(.top, topPadding)
            .padding(.bottom, bottomPadding)

        if let onRightClick {
            padded
                .background(RightClickAction(action: onRightClick))
                .help(helpText ?? "")
        } else if let helpText, onTitleAction == nil {
            padded.help(helpText)
        } else {
            padded
        }
    }

    private var chevronIcon: some View {
        Image(systemName: "chevron.right")
            .font(.system(size: 8.5, weight: .bold))
            .foregroundStyle(hover ? Theme.dim : Theme.faint)
            .rotationEffect(.degrees(collapsed ? 0 : 90))
            .animation(.easeOut(duration: 0.15), value: collapsed)
            .frame(width: 10)
    }

    private var labelRow: some View {
        HStack(spacing: 6) {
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
    }

    private var headerBody: some View {
        HStack(spacing: 6) {
            if canCollapse {
                chevronIcon
            }
            labelRow
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 3)
        .background(
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .fill((hover && canCollapse) ? Theme.hover : .clear)
        )
    }
}

extension CollapsibleGroupHeader where Trailing == EmptyView {
    init(
        title: String,
        countText: String? = nil,
        titleColor: Color = Theme.text,
        titleFont: Font = .system(size: 11, weight: .semibold),
        canCollapse: Bool = true,
        collapsed: Bool,
        topPadding: CGFloat = 7,
        bottomPadding: CGFloat = 3,
        helpText: String? = nil,
        onTitleAction: (() -> Void)? = nil,
        onRightClick: (() -> Void)? = nil,
        onToggle: @escaping () -> Void
    ) {
        self.init(
            title: title,
            countText: countText,
            titleColor: titleColor,
            titleFont: titleFont,
            canCollapse: canCollapse,
            collapsed: collapsed,
            topPadding: topPadding,
            bottomPadding: bottomPadding,
            helpText: helpText,
            onTitleAction: onTitleAction,
            onRightClick: onRightClick,
            onToggle: onToggle,
            trailing: { EmptyView() }
        )
    }
}

/// Shared compact sort & WikiLink grouping dropdown used across Todo, Doing, and Ideas views.
struct SortModeMenu: View {
    @Binding var mode: TodoSortMode
    var modes: [TodoSortMode] = TodoSortMode.allCases
    var smartTitle: String = L.s("默认（置顶 / 优先 / 最新）", "Default (Pinned / Priority / Latest)")

    var body: some View {
        DropdownMenuTrigger(
            entries: {
                modes.map { m in
                    .action(title: title(for: m), selected: mode == m) {
                        mode = m
                    }
                }
            },
            helpText: L.s("排序：\(title(for: mode))（点击切换）", "Sort: \(title(for: mode)) (click to change)")
        ) { isHovered in
            let isDefault = mode == .smart
            HStack(spacing: 3.5) {
                Image(systemName: iconName(for: mode))
                    .font(.system(size: 9, weight: .semibold))
                Text(shortLabel(for: mode))
                    .lineLimit(1)
                Image(systemName: "chevron.down")
                    .font(.system(size: 7.5, weight: .bold))
                    .opacity(isHovered ? 0.9 : 0.65)
            }
            .font(.system(size: 10, weight: isDefault ? .medium : .semibold))
            .foregroundStyle(isDefault ? (isHovered ? Theme.text.opacity(0.88) : Theme.dim) : Theme.violet)
            .padding(.horizontal, 7)
            .padding(.vertical, 2.5)
            .background(
                Capsule()
                    .fill(isDefault ? (isHovered ? Theme.field.opacity(1.5) : Theme.field) : Theme.violet.opacity(isHovered ? 0.22 : 0.14))
                    .overlay(
                        Capsule()
                            .strokeBorder(isHovered ? Theme.hairline : .clear, lineWidth: 0.7)
                    )
            )
            .fixedSize()
        }
    }

    private func iconName(for m: TodoSortMode) -> String {
        switch m {
        case .smart: return "arrow.up.arrow.down"
        case .latest: return "clock"
        case .wikiLinkGroup: return "square.stack.3d.up"
        }
    }

    private func title(for m: TodoSortMode) -> String {
        switch m {
        case .smart: return smartTitle
        case .latest: return L.s("按最新时间", "Latest First")
        case .wikiLinkGroup: return L.s("按关键词分组", "Group by Keyword")
        }
    }

    private func shortLabel(for m: TodoSortMode) -> String {
        switch m {
        case .smart: return L.s("默认", "Smart")
        case .latest: return L.s("最新", "Latest")
        case .wikiLinkGroup: return L.s("按关键词", "Keyword")
        }
    }
}

/// Shared WikiLink-grouped collapsible list used across Todo, Doing, and Ideas views.
struct WikiLinkGroupedSectionList<Item: Identifiable, Row: View>: View {
    let groups: [(key: TodoWikiLinkGroupKey, items: [Item])]
    @ObservedObject var fold: FoldState
    let domain: FoldDomain
    let isSearching: Bool
    let allowOpenWikiLink: Bool
    var onOpenWikiLink: ((WikiLink) -> Void)? = nil
    @ViewBuilder let row: (Item) -> Row

    var body: some View {
        ForEach(groups, id: \.key.id) { group in
            let collapsed = !isSearching && fold.isCollapsed(group.key.id, in: domain)
            let title = group.key.isUngrouped ? L.s("未分组", "Other") : group.key.title
            let titleColor = group.key.isUngrouped ? Theme.dim : Theme.violet
            let canOpen = allowOpenWikiLink && !group.key.isUngrouped && onOpenWikiLink != nil
            CollapsibleGroupHeader(
                title: title,
                countText: "\(group.items.count)",
                titleColor: titleColor,
                collapsed: collapsed,
                helpText: canOpen
                    ? L.s("左键折叠 · 右键打开「\(group.key.title)」", "Click to collapse · Right-click to open “\(group.key.title)”")
                    : L.s("左键折叠", "Click to collapse"),
                onRightClick: canOpen ? {
                    onOpenWikiLink?(WikiLink(target: group.key.title, raw: "[[\(group.key.title)]]"))
                } : nil,
                onToggle: { fold.toggle(group.key.id, in: domain) }
            )
            if !collapsed {
                ForEach(group.items) { item in
                    row(item)
                        .padding(.leading, 8)
                }
            }
        }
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

/// Matching disclosure pill for long single-block items without nested child lines.
struct LongTextDisclosureBadge: View {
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
                Text(expanded ? L.s("收起", "Less") : L.s("全文", "More"))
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
        .help(expanded ? L.s("收起全文", "Collapse text") : L.s("展开全文", "Expand full text"))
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
