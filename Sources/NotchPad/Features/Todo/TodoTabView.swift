import AppKit
import SwiftUI
#if canImport(NotchPadCore)
import NotchPadCore
#endif

// MARK: - Todo Tab：统一单列表 / 按最新 / 按双链关键词分组，Obsidian 大纲多行录入 + Apple 提醒事项合流

struct TodoTabView: View {
    @ObservedObject var model: AppModel
    @ObservedObject var search: SearchState
    let spec: TabSpec
    let index: Int

    var body: some View {
        let accent = model.accent(index)
        let hasObsidian = model.config.obsidian != nil
        let targetDay = model.captureTargetDay

        VStack(spacing: 8) {
            if let pinned = spec.pinned {
                PinnedCard(model: model, fold: model.fold, spec: pinned, state: model.pinned[index], query: search.activeQuery)
            }
            if hasObsidian || spec.primaryTodoListName != nil {
                QuickCaptureBar(
                    model: model,
                    placeholder: resolvedPlaceholder(hasObsidian: hasObsidian, targetList: spec.primaryTodoListName, targetDay: targetDay),
                    dotColor: hasObsidian ? (targetDay == .tomorrow ? Theme.amber : Theme.taskTodo) : accent,
                    showPriority: true,
                    outlineMode: true,
                    targetDay: hasObsidian ? $model.captureTargetDay : nil,
                    focusTick: model.todoFocusTick,
                    consumeAutoFocus: { model.consumePendingTodoFocus() },
                    primaryPillLabel: hasObsidian
                        ? (targetDay == .tomorrow ? L.s("⌘⏎ 明日日记", "⌘⏎ Tomorrow") : L.s("⌘⏎ 今日日记", "⌘⏎ Diary"))
                        : L.s("⌘⏎ 提醒", "⌘⏎ Rem"),
                    primaryPillColor: hasObsidian ? (targetDay == .tomorrow ? Theme.amber : Theme.taskTodo) : accent,
                    primaryMenuLabel: hasObsidian
                        ? (targetDay == .tomorrow ? L.s("记入明日日记", "Save to Tomorrow's Diary") : L.s("记入今日日记", "Save to Today's Diary"))
                        : L.s("记入 Apple 提醒事项", "Save to Apple Reminders"),
                    secondaryMenuLabel: (hasObsidian && spec.primaryTodoListName != nil)
                        ? L.s("记入 Apple 提醒事项", "Save to Apple Reminders")
                        : nil,
                    onPrimarySubmit: { rawText, priority, showFeedback, restoreDraft in
                        if hasObsidian {
                            let label = targetDay == .tomorrow
                                ? L.s("已记入明日日记", "Saved to tomorrow's diary")
                                : L.s("已记入今日日记", "Saved to today's diary")
                            let color = targetDay == .tomorrow ? Theme.amber : Theme.taskTodo
                            model.obsidian.appendOutline(rawText, priority: priority, targetDay: targetDay, spec: model.config.obsidian) { result in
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
                        } else if let targetList = spec.primaryTodoListName {
                            let normalized = OutlineMarkdownFormatter.normalizeSingleLineSubmission(rawText)
                            guard !normalized.isEmpty else { return }
                            model.reminders.add(normalized, list: targetList, priority: priority)
                            let msg = L.s("已记入提醒事项", "Saved to Reminders")
                            showFeedback(msg, Theme.pink)
                            model.onQuickCaptureSubmitted?(msg, false)
                        }
                    },
                    onSecondarySubmit: spec.primaryTodoListName != nil ? { rawText, priority, showFeedback, _ in
                        guard let targetList = spec.primaryTodoListName else {
                            showFeedback(L.s("未配置提醒事项列表", "No Reminders list configured"), Theme.amber)
                            return
                        }
                        let normalized = OutlineMarkdownFormatter.normalizeSingleLineSubmission(rawText)
                        guard !normalized.isEmpty else { return }
                        model.reminders.add(normalized, list: targetList, priority: priority)
                        let msg = L.s("已记入提醒事项", "Saved to Reminders")
                        showFeedback(msg, Theme.pink)
                        model.onQuickCaptureSubmitted?(msg, false)
                    } : nil
                )
            }
            UnifiedTodoList(
                model: model,
                obsidian: model.obsidian,
                reminders: model.reminders,
                pins: model.pins,
                fold: model.fold,
                search: search,
                spec: spec,
                accent: accent,
                hasObsidian: hasObsidian
            )
        }
    }

    private func resolvedPlaceholder(hasObsidian: Bool, targetList: String?, targetDay: CaptureTargetDay) -> String {
        if let placeholder = spec.placeholder { return placeholder }
        if hasObsidian {
            return targetDay == .tomorrow
                ? L.s("写给明天的日记…（⌘⏎ 提交）", "Write for tomorrow's diary… (⌘⏎ Save)")
                : L.s("写点什么…（⌘⏎ 记入今日日记）", "Write something… (⌘⏎ Today's diary)")
        }
        return L.s("写一条待办到提醒事项（⌘⏎ 保存）", "Add a reminder — press ⌘⏎ to save")
    }
}

private struct UnifiedTodoList: View {
    @ObservedObject var model: AppModel
    @ObservedObject var obsidian: ObsidianState
    @ObservedObject var reminders: RemindersState
    @ObservedObject var pins: PinState
    @ObservedObject var fold: FoldState
    @ObservedObject var search: SearchState
    let spec: TabSpec
    let accent: Color
    let hasObsidian: Bool

    private var listNames: [String] { spec.todoListNames }

    private func isFocused(_ entry: UnifiedTodoItem) -> Bool {
        pins.isPinned(entry.pinKey) || entry.priority != nil
    }

    var body: some View {
        let query = search.activeQuery
        let allItems = model.unifiedTodoItems(for: spec)
        let items = query.isEmpty ? allItems : allItems.filter { SearchMatcher.matches(todo: $0, query: query) }
        let focusedCount = items.filter(isFocused).count
        let grouped = model.todoSortMode == .wikiLinkGroup ? model.groupedTodoItems(from: items) : []
        let groupIDs = grouped.map(\.key.id)
        let showReminderInlineError = hasObsidian && !listNames.isEmpty && (reminders.state == .denied || isFailed(reminders.state))

        VStack(spacing: 6) {
            HStack(spacing: 7) {
                summaryText(query: query, matched: items.count, total: allItems.count, focused: focusedCount)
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

                if hasObsidian {
                    DayRangePicker(
                        presets: model.dayPresets,
                        selection: $obsidian.diaryDays,
                        accent: Theme.taskTodo,
                        model: model,
                        allowCustom: true,
                        customRange: DayRangePolicy.diary.allowedRange
                    )
                }

                Button {
                    obsidian.refresh(spec: model.config.obsidian, force: true)
                    Task { await reminders.reload() }
                } label: {
                    Image(systemName: "arrow.clockwise")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(Theme.dim)
                        .frame(width: 18, height: 18)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help(L.s("刷新待办", "Refresh todos"))
            }
            .padding(.horizontal, 6)

            if let err = obsidian.writeNotice {
                InlineNoticeBanner(text: err)
            }

            if showReminderInlineError {
                inlineRemindersBanner
            }

            if !hasObsidian && !listNames.isEmpty {
                SourceGate(state: reminders.state, what: L.s("提醒事项", "Reminders"), pane: .reminders) {
                    listContent(items: items, grouped: grouped, focusedCount: focusedCount)
                }
            } else {
                listContent(items: items, grouped: grouped, focusedCount: focusedCount)
            }
        }
    }

    @ViewBuilder
    private func summaryText(query: SearchQuery, matched: Int, total: Int, focused: Int) -> some View {
        if !query.isEmpty {
            Text(L.s("命中 \(matched) / 共 \(total)", "\(matched) / \(total) matched"))
                .font(.system(size: 10.5, weight: .medium))
                .monospacedDigit()
                .foregroundStyle(Theme.dim)
        } else if focused > 0 {
            Text(L.s("置顶/优先 \(focused) · 共 \(matched)", "\(focused) focused · \(matched) total"))
                .font(.system(size: 10.5, weight: .medium))
                .monospacedDigit()
                .foregroundStyle(Theme.dim)
        } else {
            Text(L.s("共 \(matched) 条", "\(matched) open"))
                .font(.system(size: 10.5, weight: .medium))
                .monospacedDigit()
                .foregroundStyle(Theme.faint)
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
            .background(
                Capsule()
                    .fill(model.todoSortMode == .smart ? Theme.field : Theme.violet.opacity(0.14))
            )
            .contentShape(Capsule())
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        .help(L.s("排序与关键词分组", "Sort and keyword grouping"))
    }

    private func sortModeTitle(_ mode: TodoSortMode) -> String {
        switch mode {
        case .smart: return L.s("默认（置顶 / 优先 / 最新）", "Default (Pinned / Priority / Latest)")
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

    @ViewBuilder
    private var inlineRemindersBanner: some View {
        HStack(spacing: 8) {
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.system(size: 10))
                .foregroundStyle(Theme.amber)
            if case .failed(let msg) = reminders.state {
                Text(L.s("提醒事项读取出错：\(msg)", "Reminders error: \(msg)"))
                    .font(.system(size: 11))
                    .foregroundStyle(Theme.dim)
                    .lineLimit(1)
            } else {
                Text(L.s("提醒事项未授权，当前仅显示 Obsidian 日记。", "Reminders access off — showing Obsidian only."))
                    .font(.system(size: 11))
                    .foregroundStyle(Theme.dim)
                Spacer()
                Button(L.s("去设置", "Settings")) {
                    NSWorkspace.shared.open(SourceGate<EmptyView>.Pane.reminders.url)
                }
                .buttonStyle(.plain)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(Theme.cyan)
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 5)
        .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(Theme.amber.opacity(0.08)))
    }

    @ViewBuilder
    private func listContent(
        items: [UnifiedTodoItem],
        grouped: [(key: TodoWikiLinkGroupKey, items: [UnifiedTodoItem])],
        focusedCount: Int
    ) -> some View {
        if items.isEmpty {
            if search.isActive {
                SearchEmptyState(model: model, search: search, accent: accent)
            } else if hasObsidian, case .failed(let msg) = obsidian.state {
                EmptyLine(text: msg)
            } else if (hasObsidian && obsidian.state == .idle) || (!listNames.isEmpty && reminders.state == .idle) {
                EmptyLine(text: L.s("正在读取待办…", "Loading tasks…"))
            } else {
                EmptyLine(text: L.s("暂无未完成待办", "No open tasks"))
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
                                helpText: group.key.isUngrouped
                                    ? L.s("左键折叠", "Click to collapse")
                                    : L.s("左键折叠 · 右键打开「\(group.key.title)」", "Click to collapse · Right-click to open “\(group.key.title)”"),
                                onRightClick: group.key.isUngrouped ? nil : {
                                    let link = WikiLink(target: group.key.title, raw: "[[\(group.key.title)]]")
                                    obsidian.openWikiLink(link, spec: model.config.obsidian, demo: model.demo, collapse: model.collapse)
                                },
                                onToggle: { fold.toggle(group.key.id, in: .todoGroups) }
                            )
                            if !collapsed {
                                ForEach(group.items) { entry in
                                    row(entry, indent: true)
                                }
                            }
                        }
                    } else {
                        ForEach(Array(items.enumerated()), id: \.element.id) { idx, entry in
                            if model.todoSortMode == .smart && idx == focusedCount && focusedCount > 0 {
                                Divider()
                                    .overlay(Theme.hairline)
                                    .padding(.vertical, 5)
                                    .padding(.horizontal, 8)
                            }
                            row(entry, indent: false)
                        }
                    }
                }
            }
            .scrollIndicators(.never)
        }
    }

    private func row(_ entry: UnifiedTodoItem, indent: Bool) -> some View {
        UnifiedTodoRow(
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
            onToggleDone: { toggleDone(entry) },
            onTogglePin: { pins.toggle(entry.pinKey) },
            onSetPriority: { p in setPriority(entry, to: p) },
            onSetKeyword: setKeywordAction(entry),
            onBeginEdit: { beginEdit(entry) },
            onOpenSource: openSourceAction(entry),
            onOpenWikiLink: { link in
                obsidian.openWikiLink(link, spec: model.config.obsidian, demo: model.demo, collapse: model.collapse)
            },
            onMoveToTomorrow: moveToTomorrowAction(entry),
            onDelete: { includeChildren, onConfirm in
                deleteEntry(entry, includeChildren: includeChildren, onNeedsChildrenConfirm: onConfirm)
            }
        )
        .padding(.leading, indent ? 8 : 0)
    }

    private func toggleDone(_ entry: UnifiedTodoItem) {
        switch entry {
        case .obsidian(let task): obsidian.toggle(task, spec: model.config.obsidian)
        case .reminder(let item): reminders.toggle(item)
        }
    }

    private func setPriority(_ entry: UnifiedTodoItem, to priority: TaskPriority?) {
        switch entry {
        case .obsidian(let task): obsidian.setPriority(task, to: priority, spec: model.config.obsidian)
        case .reminder(let item): reminders.setPriority(item, to: priority)
        }
    }

    private func beginEdit(_ entry: UnifiedTodoItem) {
        switch entry {
        case .obsidian(let task): obsidian.beginEdit(task)
        case .reminder(let item): reminders.beginEdit(item)
        }
    }

    private func openSourceAction(_ entry: UnifiedTodoItem) -> (() -> Void)? {
        guard case .obsidian(let task) = entry else { return nil }
        return { model.openLocalOrObsidianFile(task.filePath) }
    }

    private func setKeywordAction(_ entry: UnifiedTodoItem) -> ((String) -> Void)? {
        guard case .obsidian(let task) = entry else { return nil }
        return { kw in obsidian.setKeyword(task, to: kw, spec: model.config.obsidian) }
    }

    private func moveToTomorrowAction(_ entry: UnifiedTodoItem) -> (() -> Void)? {
        guard case .obsidian(let task) = entry, model.config.obsidian != nil else { return nil }
        return {
            obsidian.moveToTomorrow(task, spec: model.config.obsidian, pins: pins) { result in
                if case .success = result {
                    CaptureToastHUD.shared.show(L.s("已移到明天日记", "Moved to tomorrow's diary"))
                }
            }
        }
    }

    private func deleteEntry(_ entry: UnifiedTodoItem, includeChildren: Bool, onNeedsChildrenConfirm: ((Int) -> Void)?) {
        switch entry {
        case .obsidian(let task):
            obsidian.delete(task, includeChildren: includeChildren, spec: model.config.obsidian, pins: pins, onNeedsChildrenConfirm: onNeedsChildrenConfirm)
        case .reminder(let item):
            reminders.delete(item)
        }
    }

    private func isFailed(_ state: SourceState) -> Bool {
        if case .failed = state { return true }
        return false
    }
}
