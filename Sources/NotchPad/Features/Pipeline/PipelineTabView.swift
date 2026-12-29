import SwiftUI
#if canImport(NotchPadCore)
import NotchPadCore
#endif

// MARK: - 流水线（Ideas）

struct PipelineView: View {
    @ObservedObject var model: AppModel
    @ObservedObject var reminders: RemindersState
    @ObservedObject var search: SearchState
    @ObservedObject var fold: FoldState
    let spec: TabSpec
    let index: Int

    init(model: AppModel, reminders: RemindersState, search: SearchState, spec: TabSpec, index: Int) {
        self.model = model
        self.reminders = reminders
        self.search = search
        self.fold = model.fold
        self.spec = spec
        self.index = index
    }

    private var stages: [ListSpec] { spec.stages ?? [] }
    private var doneTitle: String { spec.doneTitle ?? L.s("完成", "Done") }
    private var showDone: Bool { spec.showDone ?? true }
    private var isSinglePool: Bool { stages.count <= 1 && !showDone }

    var body: some View {
        if let filePath = spec.resolvedPipelineFilePath(obsidian: model.config.obsidian) {
            FilePipelineView(
                model: model,
                store: model.pipelineFiles,
                search: search,
                spec: spec,
                filePath: filePath,
                index: index
            )
        } else {
            remindersBody
        }
    }

    @ViewBuilder
    private var remindersBody: some View {
        let accent = model.accent(index)
        let query = search.activeQuery
        let allOpen = stages.flatMap { reminders.openItems($0.listName) }
        let filteredOpen = query.isEmpty ? allOpen : allOpen.filter { item in
            let title = stages.first(where: { $0.listName == item.list })?.title ?? ""
            return SearchMatcher.matches(reminder: item, sectionTitle: title, query: query)
        }
        let grouped = model.ideasSortMode == .wikiLinkGroup
            ? model.groupedPipelineItems(
                filteredOpen,
                rawTitle: \.title,
                pinKey: \.pinKey,
                timestamp: \.created,
                stableID: \.id
            )
            : []
        let activeDomain: FoldDomain = model.ideasSortMode == .wikiLinkGroup ? .pipelineGroups : .pipelineSections
        let groupIDs: [String] = {
            if model.ideasSortMode == .wikiLinkGroup {
                return grouped.map(\.key.id)
            }
            if isSinglePool { return [] }
            var ids = stages.map { "rem:\(index):stage:\($0.listName)" }
            if showDone { ids.append("rem:\(index):done") }
            return ids
        }()

        VStack(spacing: 8) {
            QuickCaptureBar(
                model: model,
                placeholder: spec.placeholder ?? L.s("写一条灵感，回车保存（支持 [[双链]] 包裹）", "Capture an idea — press Return"),
                dotColor: accent,
                showPriority: false,
                outlineMode: false,
                primaryPillLabel: L.s("⏎ 添加", "⏎ Add"),
                primaryPillColor: accent,
                primaryMenuLabel: L.s("添加到 \(stages.first?.title ?? spec.title)", "Add to \(stages.first?.title ?? spec.title)"),
                onPrimarySubmit: { text, _, showFeedback, _ in
                    guard let first = stages.first else { return }
                    reminders.add(text, list: first.listName)
                    showFeedback(L.s("已添加到「\(first.title)」", "Added to “\(first.title)”"), accent)
                }
            )

            HStack(spacing: 7) {
                Text(query.isEmpty
                     ? L.s("共 \(filteredOpen.count) 条", "\(filteredOpen.count) ideas")
                     : L.s("命中 \(filteredOpen.count) / 共 \(allOpen.count)", "\(filteredOpen.count) / \(allOpen.count) matched"))
                    .font(.system(size: 10.5, weight: .medium))
                    .monospacedDigit()
                    .foregroundStyle(query.isEmpty ? Theme.faint : Theme.dim)

                Spacer(minLength: 4)

                SortModeMenu(
                    mode: $model.ideasSortMode,
                    modes: [.smart, .wikiLinkGroup],
                    smartTitle: isSinglePool
                        ? L.s("默认（最新时间）", "Default (Latest)")
                        : L.s("默认（按阶段）", "Default (By Stage)")
                )

                if groupIDs.count > 1 {
                    let allCollapsed = fold.areAllCollapsed(groupIDs, in: activeDomain)
                    FoldAllToggleButton(allCollapsed: allCollapsed) {
                        if allCollapsed {
                            fold.expandAll(in: activeDomain, ids: groupIDs)
                        } else {
                            fold.collapseAll(groupIDs, in: activeDomain)
                        }
                    }
                }
            }
            .padding(.horizontal, 6)

            SourceGate(state: reminders.state, what: L.s("提醒事项", "Reminders"), pane: .reminders) {
                if reminders.state != .ready {
                    Hint(text: L.s("正在读取提醒事项…", "Loading Reminders…"))
                } else if model.ideasSortMode == .wikiLinkGroup {
                    if grouped.isEmpty {
                        if !query.isEmpty {
                            SearchEmptyState(model: model, search: search, accent: accent)
                        } else {
                            EmptyLine(text: L.s("暂无灵感", "No ideas yet"))
                        }
                    } else {
                        ScrollView {
                            LazyVStack(alignment: .leading, spacing: 2) {
                                ForEach(grouped, id: \.key.id) { group in
                                    let collapsed = query.isEmpty && fold.isCollapsed(group.key.id, in: .pipelineGroups)
                                    let title = group.key.isUngrouped ? L.s("未分组", "Other") : group.key.title
                                    let titleColor = group.key.isUngrouped ? Theme.dim : Theme.violet
                                    let hasObsidian = model.diarySource.isObsidian
                                    CollapsibleGroupHeader(
                                        title: title,
                                        countText: "\(group.items.count)",
                                        titleColor: titleColor,
                                        collapsed: collapsed,
                                        helpText: (group.key.isUngrouped || !hasObsidian)
                                            ? L.s("左键折叠", "Click to collapse")
                                            : L.s("左键折叠 · 右键打开「\(group.key.title)」", "Click to collapse · Right-click to open “\(group.key.title)”"),
                                        onRightClick: (group.key.isUngrouped || !hasObsidian) ? nil : {
                                            model.openObsidianWikiLink(WikiLink(target: group.key.title, raw: "[[\(group.key.title)]]"))
                                        },
                                        onToggle: { fold.toggle(group.key.id, in: .pipelineGroups) }
                                    )
                                    if !collapsed {
                                        ForEach(group.items) { item in
                                            reminderIdeaRow(item, stageIndex: stages.firstIndex(where: { $0.listName == item.list }) ?? 0, accent: accent)
                                                .padding(.leading, 8)
                                        }
                                    }
                                }
                            }
                        }
                        .scrollIndicators(.never)
                    }
                } else {
                    let matchedStageCounts = stages.map { stage in
                        reminders.openItems(stage.listName)
                            .filter { query.isEmpty || SearchMatcher.matches(reminder: $0, sectionTitle: stage.title, query: query) }
                            .count
                    }
                    let matchedDoneCount = showDone
                        ? reminders.doneItems(spec, limit: query.isEmpty ? 10 : nil).items
                            .filter { query.isEmpty || SearchMatcher.matches(reminder: $0, sectionTitle: doneTitle, query: query) }
                            .count
                        : 0
                    let totalMatches = matchedStageCounts.reduce(0, +) + matchedDoneCount

                    if !query.isEmpty && totalMatches == 0 {
                        SearchEmptyState(model: model, search: search, accent: accent)
                    } else {
                        ScrollView {
                            LazyVStack(alignment: .leading, spacing: 2) {
                                ForEach(Array(stages.enumerated()), id: \.offset) { i, stage in
                                    if query.isEmpty || matchedStageCounts[i] > 0 {
                                        DropSection(accent: accent, drop: { reminders.drop(onList: stage.listName, undone: true) }) {
                                            stageRows(i, stage, accent, query: query)
                                        }
                                    }
                                }
                                if showDone && (query.isEmpty || matchedDoneCount > 0) {
                                    DropSection(accent: accent, drop: { reminders.dropDone() }) {
                                        doneRows(accent, query: query)
                                    }
                                }
                            }
                        }
                        .scrollIndicators(.never)
                    }
                }
            }
        }
    }

    @ViewBuilder
    private func stageRows(_ i: Int, _ stage: ListSpec, _ accent: Color, query: SearchQuery) -> some View {
        let baseItems = reminders.openItems(stage.listName)
        let items = query.isEmpty
            ? baseItems
            : baseItems.filter { SearchMatcher.matches(reminder: $0, sectionTitle: stage.title, query: query) }
        let sectionKey = "rem:\(index):stage:\(stage.listName)"
        let collapsed = !isSinglePool && query.isEmpty && fold.isCollapsed(sectionKey, in: .pipelineSections)
        if !isSinglePool {
            CollapsibleGroupHeader(
                title: stage.title,
                countText: items.isEmpty ? "0" : "\(items.count)",
                titleColor: i == 0 ? Theme.text.opacity(0.85) : accent,
                collapsed: collapsed,
                topPadding: i == 0 ? 4 : 8,
                bottomPadding: 2,
                onToggle: { fold.toggle(sectionKey, in: .pipelineSections) }
            )
        }
        if !collapsed {
            if items.isEmpty {
                EmptyLine(text: i == 0
                          ? L.s("想到什么，先在上面敲下来", "Type above to add one")
                          : L.s("拖到这里，或点上一段条目前面的圆圈", "Drag items here, or click a circle in the section above"))
            }
            ForEach(items) { item in
                reminderIdeaRow(item, stageIndex: i, accent: accent)
            }
        }
    }

    @ViewBuilder
    private func doneRows(_ accent: Color, query: SearchQuery) -> some View {
        let done = reminders.doneItems(spec, limit: query.isEmpty ? 10 : nil)
        let items = query.isEmpty
            ? done.items
            : done.items.filter { SearchMatcher.matches(reminder: $0, sectionTitle: doneTitle, query: query) }
        let doneKey = "rem:\(index):done"
        let collapsed = query.isEmpty && fold.isCollapsed(doneKey, in: .pipelineSections)
        CollapsibleGroupHeader(
            title: doneTitle,
            countText: query.isEmpty ? L.s("本月 \(done.thisMonth)", "\(done.thisMonth) this month") : "\(items.count)",
            titleColor: Theme.dim,
            collapsed: collapsed,
            topPadding: 8,
            bottomPadding: 2,
            onToggle: { fold.toggle(doneKey, in: .pipelineSections) }
        )
        if !collapsed {
            ForEach(items) { item in
                let back = stages.first { $0.listName == item.list }?.title ?? stages.last?.title ?? ""
                TodoRow(
                    model: model,
                    reminders: reminders,
                    fold: fold,
                    item: item,
                    accent: accent,
                    toggle: { reminders.advance(item, in: spec) },
                    hint: L.s("点一下退回「\(back)」", "Click to move back to “\(back)”")
                ) {
                    ForEach(Array(stages.enumerated()), id: \.offset) { _, s in
                        Button(L.s("退回「\(s.title)」", "Move back to “\(s.title)”")) { reminders.place(item, list: s.listName, done: false) }
                    }
                    EntityActionMenu.items(
                        for: item.title,
                        model: model,
                        allowWikiLinks: model.diarySource.isObsidian,
                        onOpenWikiLink: model.diarySource.isObsidian ? { link in model.openObsidianWikiLink(link) } : nil
                    )
                    Divider()
                    Button(L.s("删除", "Delete"), role: .destructive) { reminders.delete(item) }
                }
            }
        }
    }

    private func reminderIdeaRow(_ item: TodoItem, stageIndex i: Int, accent: Color) -> some View {
        let last = i + 1 == stages.count
        let next = last ? doneTitle : (stages.indices.contains(i + 1) ? stages[i + 1].title : doneTitle)
        return TodoRow(
            model: model,
            reminders: reminders,
            fold: fold,
            item: item,
            accent: accent,
            toggle: { reminders.advance(item, in: spec) },
            hint: last
                ? L.s("点一下标记「\(next)」", "Click to mark as “\(next)”")
                : L.s("点一下移到「\(next)」", "Click to move to “\(next)”")
        ) {
            Button(L.s("转为今日 TODO", "Move to Today's TODO")) {
                model.convertIdeaToDiary(rawOutline: item.title, keyword: "TODO")
            }
            Button(L.s("转为今日 DOING", "Move to Today's DOING")) {
                model.convertIdeaToDiary(rawOutline: item.title, keyword: "DOING")
            }
            Menu(L.s("提醒时间", "Reminder Time")) {
                ReminderRescheduleMenuItems(hasDueDate: item.dueDate != nil) { dueDate in
                    reminders.setDueDate(item, to: dueDate)
                }
            }
            Divider()
            ForEach(Array(stages.enumerated()), id: \.offset) { j, s in
                if j != i {
                    Button(L.s("移到「\(s.title)」", "Move to “\(s.title)”")) { reminders.place(item, list: s.listName, done: false) }
                }
            }
            Button(L.s("标记「\(doneTitle)」", "Mark as “\(doneTitle)”")) { reminders.place(item, list: item.list, done: true) }
            EntityActionMenu.items(
                for: item.title,
                model: model,
                allowWikiLinks: model.diarySource.isObsidian,
                onOpenWikiLink: model.diarySource.isObsidian ? { link in model.openObsidianWikiLink(link) } : nil
            )
            Divider()
            Button(L.s("删除", "Delete"), role: .destructive) { reminders.delete(item) }
        }
    }
}
