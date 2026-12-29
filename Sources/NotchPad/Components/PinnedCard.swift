import SwiftUI
#if canImport(NotchPadCore)
import NotchPadCore
#endif

struct PinnedCard: View {
    let model: AppModel
    @ObservedObject var fold: FoldState
    let spec: PinnedSpec
    let state: PinnedState?
    var query: SearchQuery = SearchQuery("")
    @State private var headerHover = false

    private let columns = [
        GridItem(.flexible(), spacing: 16, alignment: .leading),
        GridItem(.flexible(), spacing: 16, alignment: .leading),
    ]

    var body: some View {
        let rawItems = state?.list?.items ?? []
        let displayItems = query.isEmpty
            ? rawItems
            : rawItems.filter { SearchMatcher.matches(pinnedItem: $0, query: query) }
        let collapsed = query.isEmpty && fold.pinnedCardCollapsed

        if !query.isEmpty && displayItems.isEmpty {
            EmptyView()
        } else {
            VStack(alignment: .leading, spacing: collapsed ? 0 : 7) {
                HStack(spacing: 6) {
                    Button {
                        withAnimation(.easeOut(duration: 0.16)) {
                            fold.pinnedCardCollapsed.toggle()
                        }
                    } label: {
                        HStack(spacing: 5) {
                            Image(systemName: "chevron.right")
                                .font(.system(size: 8.5, weight: .bold))
                                .foregroundStyle(headerHover ? Theme.dim : Theme.faint)
                                .rotationEffect(.degrees(collapsed ? 0 : 90))
                                .animation(.easeOut(duration: 0.14), value: collapsed)
                                .frame(width: 10)
                            Text(spec.title ?? spec.heading)
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundStyle(Theme.text)
                            if collapsed && !rawItems.isEmpty {
                                Text("\(rawItems.count)")
                                    .font(.system(size: 10, weight: .medium))
                                    .monospacedDigit()
                                    .foregroundStyle(Theme.faint)
                            }
                        }
                        .padding(.horizontal, 4)
                        .padding(.vertical, 2)
                        .background(RoundedRectangle(cornerRadius: 5, style: .continuous).fill(headerHover ? Theme.hover : .clear))
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .onHover { headerHover = $0 }
                    .help(collapsed ? L.s("展开置顶目标", "Expand pinned goals") : L.s("折叠置顶目标", "Collapse pinned goals"))

                    if let list = state?.list, let label = list.monthLabel {
                        Text(list.isStale ? L.s("\(label) · 该更新了", "\(label) · time to update") : label)
                            .font(.system(size: 10.5, weight: .medium))
                            .foregroundStyle(list.isStale ? Theme.amber : Theme.faint)
                    }
                    Spacer()
                    Button { model.openPinned(spec) } label: {
                        Image(systemName: "arrow.up.right")
                            .font(.system(size: 9, weight: .bold))
                            .foregroundStyle(Theme.faint)
                            .frame(width: 18, height: 14)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .help(L.s("打开这个文件", "Open this file"))
                }

                if !collapsed {
                    if !displayItems.isEmpty {
                        LazyVGrid(columns: columns, alignment: .leading, spacing: 5) {
                            ForEach(displayItems) { PinnedCell(item: $0) }
                        }
                    } else {
                        let name = (spec.path as NSString).lastPathComponent
                        Text(state?.error ?? L.s("在 \(name) 里写一节「## \(spec.heading)」，就会显示在这里。",
                                                 "Add a “## \(spec.heading)” section to \(name) to show it here."))
                            .font(.system(size: 11.5))
                            .foregroundStyle(Theme.faint)
                    }
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, collapsed ? 7 : 9)
            .background(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(Theme.hairline, lineWidth: 1))
        }
    }
}

struct PinnedCell: View {
    let item: PinnedItem

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            if let tag = item.tag {
                Text(tag)
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(Theme.dim)
                    .lineLimit(1)
                    .frame(width: L.zh ? 24 : 50, alignment: .leading)
            }
            RichEntityText(
                text: item.text,
                fontSize: 12,
                color: item.done ? Theme.faint : Theme.text.opacity(0.88),
                strikethrough: item.done,
                strikethroughColor: Theme.faint,
                lineLimit: 1
            )
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .help(item.text)
    }
}
