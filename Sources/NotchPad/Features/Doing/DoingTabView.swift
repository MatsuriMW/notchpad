import SwiftUI
#if canImport(NotchPadCore)
import NotchPadCore
#endif

// MARK: - Doing Tab：展示进行中与暂停任务（DOING / NOW / IN-PROGRESS / PAUSE / PAUSED）及日记中 Agent Deck 🤖 活跃记录

struct DoingTabView: View {
    @ObservedObject var model: AppModel
    @ObservedObject var search: SearchState
    let spec: TabSpec
    let index: Int

    var body: some View {
        let isObsidian = model.diarySource.isObsidian
        let targetDay = model.captureTargetDay

        VStack(spacing: 8) {
            QuickCaptureBar(
                model: model,
                placeholder: spec.placeholder ?? (targetDay == .tomorrow
                    ? L.s("记一条明天开始做的事…（⌘⏎ 提交）", "Add a task to start tomorrow… (⌘⏎ Save)")
                    : L.s("记一条正在做的事…（⌘⏎ 写入 DOING）", "Add a DOING task… (⌘⏎ Save)")),
                dotColor: targetDay == .tomorrow ? Theme.amber : Theme.taskDoing,
                showPriority: true,
                outlineMode: true,
                targetDay: $model.captureTargetDay,
                primaryPillLabel: targetDay == .tomorrow ? L.s("⌘⏎ 明日 DOING", "⌘⏎ Tomorrow") : L.s("⌘⏎ DOING", "⌘⏎ DOING"),
                primaryPillColor: targetDay == .tomorrow ? Theme.amber : Theme.taskDoing,
                primaryMenuLabel: isObsidian
                    ? (targetDay == .tomorrow ? L.s("记入明日日记 DOING", "Save DOING to Tomorrow") : L.s("记入今日日记 DOING", "Save DOING to Today"))
                    : (targetDay == .tomorrow ? L.s("记入明日备忘录 DOING", "Save DOING to Tomorrow's Note") : L.s("记入今日备忘录 DOING", "Save DOING to Today's Note")),
                onPrimarySubmit: { rawText, priority, showFeedback, restoreDraft in
                    let label = isObsidian
                        ? (targetDay == .tomorrow ? L.s("已记入明日日记 DOING", "Saved DOING to tomorrow's diary") : L.s("已记入今日日记 DOING", "Saved DOING to today's diary"))
                        : (targetDay == .tomorrow ? L.s("已记入明日备忘录 DOING", "Saved DOING to tomorrow's note") : L.s("已记入今日备忘录 DOING", "Saved DOING to today's note"))
                    let color = targetDay == .tomorrow ? Theme.amber : Theme.taskDoing
                    model.obsidian.appendOutline(rawText, priority: priority, targetDay: targetDay, source: model.diarySource, keyword: "DOING") { result in
                        switch result {
                        case .success(let count):
                            let msg = count > 1 ? L.s("\(label)（\(count) 条）", "\(label) (\(count))") : label
                            showFeedback(msg, color)
                            model.onQuickCaptureSubmitted?(msg, false)
                        case .failure(let err):
                            restoreDraft()
                            showFeedback(err.message, Theme.pink)
                            model.onQuickCaptureSubmitted?(err.message, true)
                        }
                    }
                }
            )

            DoingTaskList(
                model: model,
                obsidian: model.obsidian,
                reminders: model.reminders,
                pins: model.pins,
                fold: model.fold,
                search: search,
                accent: Theme.taskDoing,
                hasObsidian: isObsidian
            )
        }
    }
}

private struct DoingTaskList: View {
    @ObservedObject var model: AppModel
    @ObservedObject var obsidian: DiaryTaskState
    @ObservedObject var reminders: RemindersState
    @ObservedObject var pins: PinState
    @ObservedObject var fold: FoldState
    @ObservedObject var search: SearchState
    let accent: Color
    let hasObsidian: Bool

    var body: some View {
        let query = search.activeQuery
        let allItems = model.unifiedDoingItems()
        let items = query.isEmpty ? allItems : allItems.filter { SearchMatcher.matches(todo: $0, query: query) }
        let grouped = model.todoSortMode == .wikiLinkGroup ? model.groupedTodoItems(from: items) : []
        let groupIDs = grouped.map(\.key.id)

        VStack(spacing: 6) {
            HStack(spacing: 7) {
                summaryText(items: items, query: query, total: allItems.count)
                Spacer(minLength: 4)

                sortMenu

                if model.todoSortMode == .wikiLinkGroup && groupIDs.count > 1 {
                    let allCollapsed = fold.areAllCollapsed(groupIDs, in: .todoGroups)
                    FoldAllToggleButton(allCollapsed: allCollapsed) {
                        if allCollapsed {
                            fold.expandAll(in: .todoGroups, ids: groupIDs)
                        } else {
                            fold.collapseAll(groupIDs, in: .todoGroups)
                        }
                    }
                }

                DayRangePicker(
                    presets: model.dayPresets,
                    selection: $obsidian.diaryDays,
                    accent: accent,
                    model: model,
                    allowCustom: true,
                    customRange: DayRangePolicy.diary.allowedRange
                )

                Button {
                    obsidian.refresh(source: model.diarySource, force: true)
                } label: {
                    Image(systemName: "arrow.clockwise")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(Theme.dim)
                        .frame(width: 18, height: 18)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help(L.s("刷新进行中任务", "Refresh doing tasks"))
            }
            .padding(.horizontal, 6)

            if let err = obsidian.writeNotice {
                InlineNoticeBanner(text: err)
            }

            if !hasObsidian && obsidian.state == .denied {
                SourceGate(state: obsidian.state, what: L.s("备忘录", "Notes"), pane: .automation) {
                    listContent(items: items, grouped: grouped)
                }
            } else {
                listContent(items: items, grouped: grouped)
            }
        }
    }

    @ViewBuilder
    private func listContent(
        items: [UnifiedTodoItem],
        grouped: [(key: TodoWikiLinkGroupKey, items: [UnifiedTodoItem])]
    ) -> some View {
        if items.isEmpty {
            if search.isActive {
                SearchEmptyState(model: model, search: search, accent: accent)
            } else if case .failed(let msg) = obsidian.state {
                EmptyLine(text: msg)
            } else if obsidian.state == .idle {
                EmptyLine(text: L.s("正在读取进行中任务…", "Loading doing tasks…"))
            } else {
                EmptyLine(text: L.s("暂无进行中或暂停任务（在 Todo 右键可设为 DOING / PAUSED，或直接在上方录入）",
                                    "No active or paused tasks (right-click a Todo to mark DOING / PAUSED, or add one above)"))
            }
        } else {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 2) {
                    if model.todoSortMode == .wikiLinkGroup {
                        ForEach(grouped, id: \.key.id) { group in
                            let collapsed = !search.isActive && fold.isCollapsed(group.key.id, in: .todoGroups)
                            let title = group.key.isUngrouped ? L.s("未分组", "Other") : group.key.title
                            let titleColor = group.key.isUngrouped ? Theme.dim : Theme.violet
                            CollapsibleGroupHeader(
                                title: title,
                                countText: "\(group.items.count)",
                                titleColor: titleColor,
                                collapsed: collapsed,
                                helpText: (group.key.isUngrouped || !hasObsidian)
                                    ? L.s("左键折叠", "Click to collapse")
                                    : L.s("左键折叠 · 右键打开「\(group.key.title)」", "Click to collapse · Right-click to open “\(group.key.title)”"),
                                onRightClick: (group.key.isUngrouped || !hasObsidian) ? nil : {
                                    let link = WikiLink(target: group.key.title, raw: "[[\(group.key.title)]]")
                                    obsidian.openWikiLink(link, source: model.diarySource, demo: model.demo, collapse: model.collapse)
                                },
                                onToggle: { fold.toggle(group.key.id, in: .todoGroups) }
                            )
                            if !collapsed {
                                ForEach(group.items) { entry in row(entry, indent: true) }
                            }
                        }
                    } else {
                        ForEach(items) { entry in row(entry, indent: false) }
                    }
                }
            }
            .scrollIndicators(.never)
        }
    }

    @ViewBuilder
    private func summaryText(items: [UnifiedTodoItem], query: SearchQuery, total: Int) -> some View {
        if !query.isEmpty {
            Text(L.s("命中 \(items.count) / 共 \(total)", "\(items.count) / \(total) matched"))
                .font(.system(size: 10.5, weight: .medium))
                .monospacedDigit()
                .foregroundStyle(Theme.dim)
        } else {
            let agentCount = items.filter { $0.obsidianTask?.isAgentRecord == true }.count
            let pausedCount = items.filter { $0.obsidianTask?.isPaused() == true }.count
            let label: String = {
                if agentCount > 0 && pausedCount > 0 {
                    return L.s("共 \(items.count) · 🤖 \(agentCount) · 暂停 \(pausedCount)", "\(items.count) total · 🤖 \(agentCount) · \(pausedCount) paused")
                } else if agentCount > 0 {
                    return L.s("共 \(items.count) · 🤖 \(agentCount)", "\(items.count) total · 🤖 \(agentCount)")
                } else if pausedCount > 0 {
                    return L.s("共 \(items.count) · 暂停 \(pausedCount)", "\(items.count) total · \(pausedCount) paused")
                }
                return L.s("进行中 \(items.count) 条", "\(items.count) active")
            }()
            Text(label)
                .font(.system(size: 10.5, weight: .medium))
                .monospacedDigit()
                .foregroundStyle(items.isEmpty ? Theme.faint : accent.opacity(0.9))
        }
    }

    private var sortMenu: some View {
        Menu {
            ForEach(TodoSortMode.allCases, id: \.self) { mode in
                Toggle(sortModeTitle(mode), isOn: Binding(
                    get: { model.todoSortMode == mode },
                    set: { if $0 { model.todoSortMode = mode } }
                ))
            }
        } label: {
            HStack(spacing: 3) {
                Image(systemName: model.todoSortMode == .wikiLinkGroup ? "square.stack.3d.up" : "arrow.up.arrow.down")
                    .font(.system(size: 9.5, weight: .semibold))
                Text(sortModeShortLabel(model.todoSortMode))
                    .lineLimit(1)
            }
            .font(.system(size: 10, weight: model.todoSortMode == .smart ? .medium : .semibold))
            .foregroundStyle(model.todoSortMode == .smart ? Theme.dim : Theme.violet)
            .padding(.horizontal, 6.5)
            .padding(.vertical, 2.5)
            .background(Capsule().fill(model.todoSortMode == .smart ? Theme.field : Theme.violet.opacity(0.14)))
            .contentShape(Capsule())
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        .help(L.s("排序与关键词分组", "Sort and keyword grouping"))
    }

    private func sortModeTitle(_ mode: TodoSortMode) -> String {
        switch mode {
        case .smart: return L.s("默认（置顶 / 优先 / 状态 / 最新）", "Default (Pinned / Priority / Status / Latest)")
        case .latest: return L.s("按最新时间", "Latest First")
        case .wikiLinkGroup: return L.s("按关键词分组", "Group by Keyword")
        }
    }

    private func sortModeShortLabel(_ mode: TodoSortMode) -> String {
        switch mode {
        case .smart: return L.s("默认", "Smart")
        case .latest: return L.s("最新", "Latest")
        case .wikiLinkGroup: return L.s("按关键词", "Keyword")
        }
    }

    private func row(_ entry: UnifiedTodoItem, indent: Bool) -> some View {
        let obsTask = entry.obsidianTask
        return UnifiedTodoRow(
            model: model,
            entry: entry,
            obsidian: obsidian,
            reminders: reminders,
            pins: pins,
            todoProgress: model.todoProgress,
            fold: fold,
            isPinned: pins.isPinned(entry.pinKey),
            accent: accent,
            showObsidianDay: obsidian.diaryDays > 1,
            onToggleDone: { if let t = obsTask { obsidian.toggle(t, source: model.diarySource) } },
            onTogglePin: { pins.toggle(entry.pinKey) },
            onSetPriority: { p in if let t = obsTask { obsidian.setPriority(t, to: p, source: model.diarySource) } },
            onSetKeyword: obsTask.map { task in { kw in obsidian.setKeyword(task, to: kw, source: model.diarySource) } },
            onBeginEdit: { if let t = obsTask { obsidian.beginEdit(t) } },
            onOpenSource: obsTask.map { task in {
                if task.origin == .appleNotes {
                    obsidian.open(task, source: model.diarySource, demo: model.demo, collapse: model.collapse)
                } else {
                    model.openLocalOrObsidianFile(task.filePath)
                }
            } },
            onOpenWikiLink: { link in
                obsidian.openWikiLink(link, source: model.diarySource, demo: model.demo, collapse: model.collapse)
            },
            onMoveToTomorrow: obsTask.map { task in {
                obsidian.moveToTomorrow(task, source: model.diarySource, pins: pins) { result in
                    if case .success = result {
                        CaptureToastHUD.shared.show(task.origin.movedToTomorrowToast)
                    }
                }
            } },
            onDelete: { includeChildren, onConfirm in
                if let t = obsTask {
                    obsidian.delete(t, includeChildren: includeChildren, source: model.diarySource, pins: pins, onNeedsChildrenConfirm: onConfirm)
                }
            }
        )
        .padding(.leading, indent ? 8 : 0)
    }
}
