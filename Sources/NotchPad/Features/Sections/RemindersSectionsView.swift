import SwiftUI
#if canImport(NotchPadCore)
import NotchPadCore
#endif

// MARK: - 共享提醒事项录入框 + 分区列表（TodoTabView 与 SectionsView 共用）

struct SectionDotPicker: View {
    let sections: [ListSpec]
    let colors: [Color]
    @Binding var target: Int

    var body: some View {
        HStack(spacing: 2) {
            ForEach(Array(sections.enumerated()), id: \.offset) { i, section in
                Button { target = i } label: {
                    Circle()
                        .fill(colors[i].opacity(target == i ? 1 : 0.3))
                        .frame(width: 8, height: 8)
                        .overlay(Circle().stroke(colors[i], lineWidth: 1).padding(-3).opacity(target == i ? 1 : 0))
                        .frame(width: 18, height: 18)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help(section.title)
            }
        }
    }
}

struct RemindersQuickInput: View {
    let model: AppModel
    @ObservedObject var reminders: RemindersState
    let spec: TabSpec
    let index: Int
    let showRemindersLabel: Bool

    @State private var draft = ""

    private var sections: [ListSpec] { spec.sections ?? [] }

    var body: some View {
        let target = min(reminders.sectionTarget[index] ?? 0, max(0, sections.count - 1))
        let colors = sections.indices.map { model.sectionColor(spec, $0) }
        let multiple = sections.count > 1
        let targetBinding = Binding<Int>(
            get: { target },
            set: { reminders.sectionTarget[index] = $0 }
        )

        InputShell {
            if multiple {
                Circle().fill(colors[target]).frame(width: 7, height: 7).frame(width: 14)
            } else {
                Image(systemName: "plus")
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(model.accent(index))
                    .frame(width: 14)
            }
            CaptureField(
                model: model,
                placeholder: spec.placeholder ?? defaultPlaceholder(targetTitle: sections[target].title, multiple: multiple),
                text: $draft
            ) {
                reminders.add(draft, list: sections[target].listName)
                draft = ""
            }
            if multiple {
                SectionDotPicker(sections: sections, colors: colors, target: targetBinding)
            }
        }
    }

    private func defaultPlaceholder(targetTitle: String, multiple: Bool) -> String {
        if multiple {
            return showRemindersLabel
                ? L.s("加到提醒事项「\(targetTitle)」，回车保存", "Add to “\(targetTitle)” — press Return")
                : L.s("加到「\(targetTitle)」，回车保存", "Add to “\(targetTitle)” — press Return")
        }
        return showRemindersLabel
            ? L.s("写一条待办到提醒事项，回车保存", "Add a reminder — press Return")
            : L.s("写一条，回车保存", "Type and press Return")
    }
}

struct RemindersSectionsList: View {
    let model: AppModel
    @ObservedObject var reminders: RemindersState
    @ObservedObject var search: SearchState
    @ObservedObject var fold: FoldState
    let spec: TabSpec
    let index: Int
    let showDoneItems: Bool
    let hasHeaderAbove: Bool

    private var sections: [ListSpec] { spec.sections ?? [] }

    var body: some View {
        let colors = sections.indices.map { model.sectionColor(spec, $0) }
        let multiple = sections.count > 1
        let query = search.activeQuery

        SourceGate(state: reminders.state, what: L.s("提醒事项", "Reminders"), pane: .reminders) {
            if reminders.state != .ready {
                EmptyLine(text: L.s("正在读取提醒事项…", "Loading Reminders…"))
            } else {
                let filteredBySection = sections.map { section -> [TodoItem] in
                    let base = showDoneItems ? reminders.items(section.listName) : reminders.openItems(section.listName)
                    return query.isEmpty
                        ? base
                        : base.filter { SearchMatcher.matches(reminder: $0, sectionTitle: section.title, query: query) }
                }
                let totalMatches = filteredBySection.reduce(0) { $0 + $1.count }

                if !query.isEmpty && totalMatches == 0 {
                    SearchEmptyState(model: model, search: search, accent: model.accent(index))
                } else {
                    ForEach(Array(sections.enumerated()), id: \.offset) { i, section in
                        let items = filteredBySection[i]
                        if query.isEmpty || !items.isEmpty {
                            DropSection(accent: colors[i], drop: { reminders.drop(onList: section.listName, undone: false) }) {
                                let openCount = items.filter { !$0.done }.count
                                let sectionKey = "sec:\(index):\(section.listName)"
                                let hasHeader = multiple || hasHeaderAbove
                                let collapsed = query.isEmpty && hasHeader && fold.isCollapsed(sectionKey, in: .sections)
                                if hasHeader {
                                    SectionHeader(
                                        title: section.title,
                                        count: openCount > 0 ? "\(openCount)" : nil,
                                        color: colors[i],
                                        first: i == 0 && !hasHeaderAbove,
                                        collapsed: collapsed,
                                        onToggleCollapse: { fold.toggle(sectionKey, in: .sections) }
                                    ) {
                                        reminders.sectionTarget[index] = i
                                    }
                                } else if items.isEmpty {
                                    EmptyLine(text: L.s("还没有待办。在上面写一条试试。", "Nothing here yet. Add one above."))
                                }
                                if !collapsed {
                                    if showDoneItems == false && items.isEmpty && i == 0 && !hasHeaderAbove {
                                        EmptyLine(text: L.s("还没有待办。在上面写一条试试。", "Nothing here yet. Add one above."))
                                    }
                                    ForEach(items) { item in
                                        TodoRow(
                                            reminders: reminders,
                                            item: item,
                                            accent: colors[i],
                                            toggle: { reminders.toggle(item) },
                                            moves: sections.indices.filter { $0 != i }.map { j in
                                                MoveTarget(
                                                    id: j,
                                                    color: model.sectionColor(spec, j),
                                                    title: L.s("移到「\(sections[j].title)」", "Move to “\(sections[j].title)”")
                                                ) {
                                                    reminders.place(item, list: sections[j].listName, done: item.done)
                                                }
                                            }
                                        ) {
                                            ForEach(Array(sections.enumerated()), id: \.offset) { j, s in
                                                if j != i {
                                                    Button(L.s("移到「\(s.title)」", "Move to “\(s.title)”")) {
                                                        reminders.place(item, list: s.listName, done: item.done)
                                                    }
                                                }
                                            }
                                            EntityActionMenu.items(
                                                for: item.title,
                                                model: model,
                                                allowWikiLinks: false,
                                                leadingDivider: multiple,
                                                trailingDivider: true
                                            )
                                            if multiple && InlineEntityParser.filterActionEntities(from: item.title, allowWikiLinks: false).isEmpty {
                                                Divider()
                                            }
                                            Button(L.s("删除", "Delete"), role: .destructive) { reminders.delete(item) }
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}
