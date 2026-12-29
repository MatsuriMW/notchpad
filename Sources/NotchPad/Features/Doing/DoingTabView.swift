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
        let grouped = model.doingSortMode == .wikiLinkGroup ? model.groupedTodoItems(from: items, useDoingStatusRank: true) : []
        let groupIDs = grouped.map(\.key.id)

        VStack(spacing: 6) {
            HStack(spacing: 7) {
                summaryText(items: items, query: query, total: allItems.count)
                Spacer(minLength: 4)

                SortModeMenu(
                    mode: $model.doingSortMode,
                    smartTitle: L.s("默认（置顶 / 优先 / 状态 / 最新）", "Default (Pinned / Priority / Status / Latest)")
                )

                if model.doingSortMode == .wikiLinkGroup && groupIDs.count > 1 {
                    let allCollapsed = fold.areAllCollapsed(groupIDs, in: .todoGroups)
                    FoldAllToggleButton(allCollapsed: allCollapsed) {
                        if allCollapsed {
                            fold.expandAll(in: .todoGroups, ids: groupIDs)
                        } else {
                            fold.collapseAll(groupIDs, in: .todoGroups)
                        }
                    }
                }

                DiaryBackfillBadge(window: obsidian.resolvedWindow, requestedDays: obsidian.diaryDays, source: model.diarySource)

                DayRangePicker(
                    presets: model.dayPresets,
                    selection: $obsidian.diaryDays,
                    accent: accent,
                    model: model,
                    allowCustom: true,
                    customRange: DayRangePolicy.diary.allowedRange
                )

                ToolbarIconButton(systemName: "arrow.clockwise", helpText: L.s("刷新进行中任务", "Refresh doing tasks")) {
                    obsidian.refresh(source: model.diarySource, force: true)
                }
            }
            .padding(.horizontal, 6)

            if model.showTimeHints {
                TimelineView(.everyMinute) { context in
                    DoingAmbientObserver(calendar: model.calendar, progress: model.todoProgress, items: allItems,
                                         spec: model.calendarTabSpec, boundary: model.diaryDayBoundary, now: context.date)
                }
            }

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
                    if model.doingSortMode == .wikiLinkGroup {
                        WikiLinkGroupedSectionList(
                            groups: grouped,
                            fold: fold,
                            domain: .todoGroups,
                            isSearching: search.isActive,
                            allowOpenWikiLink: hasObsidian,
                            onOpenWikiLink: hasObsidian ? { link in
                                obsidian.openWikiLink(link, source: model.diarySource, demo: model.demo, collapse: model.collapse)
                            } : nil
                        ) { entry in
                            row(entry, indent: false)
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
