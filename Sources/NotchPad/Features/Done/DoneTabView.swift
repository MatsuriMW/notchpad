import SwiftUI
#if canImport(NotchPadCore)
import NotchPadCore
#endif

// MARK: - Done Tab：汇总 Obsidian 非 AI DONE + Apple 提醒事项近期完成

struct DoneTabView: View {
    @ObservedObject var model: AppModel
    @ObservedObject var obsidian: DiaryTaskState
    @ObservedObject var reminders: RemindersState
    @ObservedObject var search: SearchState
    @ObservedObject var fold: FoldState
    let spec: TabSpec
    let index: Int

    init(model: AppModel, obsidian: DiaryTaskState, reminders: RemindersState, search: SearchState, spec: TabSpec, index: Int) {
        self.model = model
        self.obsidian = obsidian
        self.reminders = reminders
        self.search = search
        self.fold = model.fold
        self.spec = spec
        self.index = index
    }

    var body: some View {
        let accent = model.accent(index)
        let boundary = model.diaryDayBoundary
        let hasObsidian = model.diarySource.isObsidian
        let targetReminderList = spec.list ?? model.primaryReminderListName
        let query = search.activeQuery
        let allDoneItems = model.unifiedDoneItems(days: obsidian.diaryDays)
        let doneItems = query.isEmpty ? allDoneItems : allDoneItems.filter { SearchMatcher.matches(done: $0, query: query) }
        let obsCount = doneItems.filter { if case .obsidian = $0 { return true }; return false }.count
        let remCount = doneItems.count - obsCount
        let groups = Dictionary(grouping: doneItems, by: { $0.logicalDay(using: boundary) })
        let dates = groups.keys.sorted(by: >)

        VStack(spacing: 8) {
            QuickCaptureBar(
                model: model,
                placeholder: resolvedPlaceholder(hasObsidian: hasObsidian),
                dotColor: Theme.taskDone,
                showPriority: false,
                shiftReturnIndentsChild: true,
                primaryPillLabel: hasObsidian ? L.s("⏎ DONE 日记", "⏎ Diary DONE") : L.s("⏎ 备忘录 DONE", "⏎ Note DONE"),
                primaryPillColor: Theme.taskDone,
                primaryMenuLabel: hasObsidian ? L.s("记入今日日记 DONE", "Log DONE to Today's Diary") : L.s("记入今日备忘录 DONE", "Log DONE to Today's Note"),
                secondaryMenuLabel: targetReminderList != nil ? L.s("补记到 Apple 提醒事项", "Log to Apple Reminders") : nil,
                onPrimarySubmit: { text, _, showFeedback, restoreDraft in
                    let msg = hasObsidian ? L.s("已记入今日日记 DONE", "Saved as DONE in diary") : L.s("已记入今日备忘录 DONE", "Saved as DONE in note")
                    if text.contains("\n") {
                        obsidian.appendOutline(text, priority: nil, targetDay: .today, source: model.diarySource, keyword: "DONE") { result in
                            switch result {
                            case .success:
                                showFeedback(msg, Theme.taskDone)
                            case .failure(let err):
                                restoreDraft()
                                showFeedback(err.message, Theme.pink)
                            }
                        }
                    } else {
                        obsidian.append(text, priority: nil, source: model.diarySource, keyword: "DONE", onSuccess: {
                            showFeedback(msg, Theme.taskDone)
                        }, onFailure: { err in
                            restoreDraft()
                            showFeedback(err, Theme.pink)
                        })
                    }
                },
                onSecondarySubmit: targetReminderList != nil ? { text, _, dueDate, showFeedback, restoreDraft in
                    guard let list = targetReminderList else {
                        showFeedback(L.s("未配置提醒事项列表", "No Reminders list configured"), Theme.amber)
                        return
                    }
                    reminders.add(text, list: list, dueDate: dueDate, completed: true) { item in
                        if item != nil {
                            showFeedback(L.s("已记为提醒事项完成", "Saved completed reminder"), Theme.taskDone)
                        } else {
                            restoreDraft()
                            showFeedback(L.s("未能保存，请检查提醒事项权限与清单。", "Save failed. Check Reminders access and list."), Theme.pink)
                        }
                    }
                } : nil
            )

            if let err = obsidian.writeNotice {
                InlineNoticeBanner(text: err)
            }

            HStack(spacing: 8) {
                DayRangePicker(
                    presets: model.dayPresets,
                    selection: $obsidian.diaryDays,
                    accent: accent,
                    model: model,
                    allowCustom: true,
                    customRange: DayRangePolicy.diary.allowedRange
                )
                DiaryBackfillBadge(window: obsidian.resolvedWindow, requestedDays: obsidian.diaryDays, source: model.diarySource)
                Spacer()
                if groups.count > 1 {
                    let dayKeys = dates.map { DayKeyPolicy.legacyFoldDayKey($0) }
                    let allCollapsed = fold.areAllCollapsed(dayKeys, in: .doneDays)
                    FoldAllToggleButton(allCollapsed: allCollapsed) {
                        if allCollapsed {
                            fold.expandAll(in: .doneDays, ids: dayKeys)
                        } else {
                            fold.collapseAll(dayKeys, in: .doneDays)
                        }
                    }
                }
                Text(!query.isEmpty
                     ? L.s("命中 \(doneItems.count) / 共 \(allDoneItems.count)", "\(doneItems.count) / \(allDoneItems.count) matched")
                     : (hasObsidian
                        ? L.s("Obsidian \(obsCount) · 提醒事项 \(remCount)", "Obsidian \(obsCount) · Reminders \(remCount)")
                        : L.s("备忘录 \(obsCount) · 提醒事项 \(remCount)", "Notes \(obsCount) · Reminders \(remCount)")))
                    .font(.system(size: 11, weight: .medium))
                    .monospacedDigit()
                    .foregroundStyle(Theme.dim)
            }
            .padding(.horizontal, 4)

            let spanDays = obsidian.effectiveLookbackDays
            let strip = model.showTimeHints && spanDays > 1 && (obsidian.state == .ready || !allDoneItems.isEmpty)
                ? HorizonStripBuilder.buildDone(
                    counts: query.isEmpty ? groups.mapValues(\.count)
                        : Dictionary(grouping: allDoneItems, by: { $0.logicalDay(using: boundary) }).mapValues(\.count),
                    matches: query.isEmpty ? nil : groups.mapValues(\.count),
                    days: obsidian.diaryDays, spanDays: spanDays, boundary: boundary
                ) : nil
            HorizonDayBrowser(snapshot: strip, boundary: boundary, accent: accent, fold: fold, domain: .doneDays) { selected, proxy in
                if doneItems.isEmpty && selected == nil {
                    if search.isActive {
                        SearchEmptyState(model: model, search: search, accent: accent)
                    } else if !hasObsidian && obsidian.state == .denied {
                        SourceGate(state: obsidian.state, what: L.s("备忘录", "Notes"), pane: .automation) {
                            EmptyView()
                        }
                    } else {
                        Hint(text: hasObsidian
                             ? L.s("最近 \(obsidian.diaryDays) 天还没有已完成的非 AI 任务。",
                                   "No completed manual tasks in the last \(obsidian.diaryDays) day(s).")
                             : L.s("最近 \(obsidian.diaryDays) 天还没有已完成的备忘录或提醒任务。",
                                   "No completed Notes or Reminders tasks in the last \(obsidian.diaryDays) day(s)."))
                    }
                } else {
                    HorizonScrollView(selected: selected, proxy: proxy) {
                        LazyVStack(alignment: .leading, spacing: 0) {
                            let extra = selected.flatMap { groups[$0] == nil ? [$0] : nil } ?? []
                            ForEach(extra.isEmpty ? dates : (dates + extra).sorted(by: >), id: \.self) { day in
                                let items = groups[day] ?? []
                                let dayID = DayKeyPolicy.legacyFoldDayKey(day)
                                let collapsed = !search.isActive && fold.isCollapsed(dayID, in: .doneDays)
                                VStack(alignment: .leading, spacing: 0) {
                                    CollapsibleGroupHeader(
                                        title: Fmt.dayLabel(day, boundary: boundary),
                                        countText: "\(items.count)",
                                        titleColor: Theme.dim,
                                        titleFont: .system(size: 10.5, weight: .semibold),
                                        canCollapse: !items.isEmpty,
                                        collapsed: collapsed,
                                        topPadding: 8,
                                        bottomPadding: 2,
                                        onToggle: { fold.toggle(dayID, in: .doneDays) }
                                    )

                                    if items.isEmpty {
                                        EmptyLine(text: L.s("当天没有完成记录", "Nothing completed that day"))
                                    } else if !collapsed {
                                        ForEach(items) { entry in
                                            doneRow(entry)
                                        }
                                    }
                                }
                                .horizonDay(day, selected: selected)
                            }
                        }
                    }
                }
            }
        }
    }

    private func resolvedPlaceholder(hasObsidian: Bool) -> String {
        if let placeholder = spec.placeholder { return placeholder }
        if hasObsidian {
            return L.s("补记一条完成，回车记入今日日记", "Log a done item — press Return")
        }
        return L.s("补记一条完成，回车记入今日备忘录", "Log a done item to today's note — press Return")
    }

    @ViewBuilder
    private func doneRow(_ entry: UnifiedDoneItem) -> some View {
        switch entry {
        case .obsidian(let task):
            let isNotes = task.origin == .appleNotes
            DoneItemRow(
                model: model,
                obsidian: obsidian,
                reminders: reminders,
                fold: fold,
                entry: entry,
                badge: task.origin.badgeLabel,
                badgeColor: task.origin.badgeColor,
                onUndo: { obsidian.toggle(task, source: model.diarySource) },
                onOpen: {
                    if isNotes {
                        obsidian.open(task, source: model.diarySource, demo: model.demo, collapse: model.collapse)
                    } else {
                        model.openLocalOrObsidianFile(task.filePath)
                    }
                },
                onOpenWikiLink: isNotes ? nil : { link in
                    obsidian.openWikiLink(link, source: model.diarySource, demo: model.demo, collapse: model.collapse)
                }
            )
        case .reminder(let item, let sourceLabel, let color):
            DoneItemRow(
                model: model,
                obsidian: obsidian,
                reminders: reminders,
                fold: fold,
                entry: entry,
                badge: sourceLabel,
                badgeColor: color,
                onUndo: { reminders.toggle(item) },
                onOpen: nil,
                onOpenWikiLink: model.diarySource.isObsidian ? { link in model.openObsidianWikiLink(link) } : nil
            )
        }
    }
}

struct DoneItemRow: View {
    let model: AppModel
    @ObservedObject var obsidian: DiaryTaskState
    @ObservedObject var reminders: RemindersState
    @ObservedObject var fold: FoldState
    let entry: UnifiedDoneItem
    let badge: String
    let badgeColor: Color
    let onUndo: () -> Void
    let onOpen: (() -> Void)?
    let onOpenWikiLink: ((WikiLink) -> Void)?

    @State private var hover = false
    @State private var pendingDeleteChildCount: Int?

    private var isEditingObsidian: Bool {
        if case .obsidian(let task) = entry {
            return obsidian.editingTaskID == task.id
        }
        return false
    }

    private var isEditingReminder: Bool {
        if case .reminder(let item, _, _) = entry {
            return reminders.editingItemID == item.id
        }
        return false
    }

    private var childLines: [String] {
        if case .obsidian(let task) = entry { return task.childLines }
        return []
    }

    private var childLineCount: Int {
        if case .obsidian(let task) = entry { return task.childLineCount }
        return 0
    }

    private var isLongSingleText: Bool {
        childLineCount == 0 && OutlineMarkdownFormatter.isLongSingleBlock(entry.richTitle)
    }

    private var isTitleExpanded: Bool {
        if childLineCount > 0 { return fold.isChildrenExpanded(entry.id) }
        return isLongSingleText && fold.isLongTextExpanded(entry.id)
    }

    private var statusColor: Color {
        if case .obsidian(let task) = entry {
            return Theme.taskKeywordColor(task.keyword, fallback: Theme.taskDone)
        }
        return Theme.taskDone
    }

    private var entitySourceText: String {
        guard !childLines.isEmpty else {
            return entry.richTitle
        }
        return ([entry.richTitle] + childLines).joined(separator: "\n")
    }

    var body: some View {
        Group {
            if isEditingObsidian, case .obsidian(let task) = entry {
                ItemEditorCard(
                    model: model,
                    sourceLabel: "\(task.origin.badgeLabel) · \(task.fileName)",
                    sourceColor: badgeColor,
                    accent: badgeColor,
                    source: task.origin == .appleNotes ? .appleNotes : .obsidian,
                    childLineCount: task.childLineCount,
                    isPinned: false,
                    priority: task.priority,
                    draft: $obsidian.editDraft,
                    onSave: { obsidian.endEdit(save: true, source: model.diarySource, pins: model.pins) },
                    onCancel: { obsidian.endEdit(save: false, source: model.diarySource, pins: model.pins) },
                    onDelete: { includeChildren in
                        obsidian.delete(task, includeChildren: includeChildren, source: model.diarySource, pins: model.pins)
                    },
                    onOpenSource: onOpen,
                    onOpenWikiLink: onOpenWikiLink,
                    contextFilePath: task.origin == .obsidian ? task.filePath : nil
                )
            } else if isEditingReminder, case .reminder(let item, let sourceLabel, let color) = entry {
                ItemEditorCard(
                    model: model,
                    sourceLabel: "\(sourceLabel) · \(item.list)",
                    sourceColor: color,
                    accent: color,
                    source: .reminder,
                    childLineCount: 0,
                    isPinned: false,
                    priority: item.priority,
                    draft: $reminders.editDraft,
                    onSave: { reminders.endEdit(save: true) },
                    onCancel: { reminders.endEdit(save: false) },
                    onDelete: { _ in reminders.delete(item) },
                    onOpenWikiLink: onOpenWikiLink
                )
            } else {
                VStack(alignment: .leading, spacing: 5) {
                    HStack(alignment: .top, spacing: 8) {
                        Button(action: onUndo) {
                            ZStack {
                                Circle()
                                    .fill(statusColor.opacity(0.14))
                                    .overlay(Circle().strokeBorder(statusColor.opacity(0.75), lineWidth: 1.3))
                                Image(systemName: "checkmark")
                                    .font(.system(size: 7, weight: .black))
                                    .foregroundStyle(statusColor)
                            }
                            .frame(width: 14, height: 14)
                            .frame(width: 20, height: 18)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .help(L.s("点一下恢复为未完成", "Click to undo"))

                        if case .obsidian(let task) = entry, !task.isCheckbox && task.keyword != "DONE" {
                            Text(task.keyword)
                                .font(.system(size: 9, weight: .semibold, design: .monospaced))
                                .foregroundStyle(statusColor)
                                .padding(.horizontal, 4)
                                .padding(.vertical, 1)
                                .background(RoundedRectangle(cornerRadius: 4, style: .continuous).fill(statusColor.opacity(0.14)))
                                .padding(.top, 2)
                        }

                        RichEntityText(
                            text: entry.richTitle,
                            fontSize: 13,
                            color: Theme.dim,
                            strikethrough: true,
                            strikethroughColor: Theme.faint,
                            lineLimit: isTitleExpanded ? nil : 2
                        )
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.top, 1)
                        .contentShape(Rectangle())
                        .onTapGesture(perform: beginEdit)
                        .help(L.s("点击编辑条目", "Click to edit"))

                        if childLineCount > 0 {
                            ChildLinesDisclosureBadge(
                                count: childLineCount,
                                expanded: fold.isChildrenExpanded(entry.id)
                            ) {
                                fold.toggleChildren(entry.id)
                            }
                            .padding(.top, 2)
                        } else if isLongSingleText {
                            LongTextDisclosureBadge(expanded: fold.isLongTextExpanded(entry.id)) {
                                fold.toggleLongText(entry.id)
                            }
                            .padding(.top, 2)
                        }

                        if hover, let onOpen {
                            Button(action: onOpen) {
                                Image(systemName: "arrow.up.right")
                                    .font(.system(size: 9, weight: .bold))
                                    .foregroundStyle(badgeColor.opacity(0.85))
                                    .frame(width: 18, height: 18)
                                    .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .help(openSourceLabel)
                        }

                        Text(badge)
                            .font(.system(size: 9.5, weight: .medium))
                            .foregroundStyle(badgeColor.opacity(0.85))
                            .padding(.horizontal, 6)
                            .padding(.vertical, 1)
                            .background(Capsule().fill(badgeColor.opacity(0.12)))
                            .padding(.top, 2)
                    }

                    if !childLines.isEmpty && fold.isChildrenExpanded(entry.id) {
                        OutlineTreeView(
                            taskKey: entry.id,
                            rawChildLines: childLines,
                            fold: fold,
                            model: model,
                            contextFilePath: {
                                if case .obsidian(let task) = entry, task.origin == .obsidian { return task.filePath }
                                return nil
                            }(),
                            allowWikiLinks: onOpenWikiLink != nil,
                            leadingPadding: 28,
                            onOpenWikiLink: onOpenWikiLink
                        )
                    }

                    if let count = pendingDeleteChildCount {
                        ChildDeleteConfirmBar(
                            childCount: count,
                            onCancel: { pendingDeleteChildCount = nil },
                            onConfirm: {
                                pendingDeleteChildCount = nil
                                performDelete(includeChildren: true)
                            }
                        )
                    }
                }
                .padding(.vertical, 4)
                .padding(.horizontal, 6)
                .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(hover ? Theme.hover : .clear))
                .contentShape(Rectangle())
                .onHover { hover = $0 }
                .contextMenu { contextMenuItems }
            }
        }
    }

    @ViewBuilder
    private var contextMenuItems: some View {
        Button(L.s("恢复为未完成", "Restore Open"), action: onUndo)
        Button(L.s("编辑", "Edit"), action: beginEdit)
        if let onOpen {
            Button(openSourceLabel, action: onOpen)
        }
        EntityActionMenu.items(
            for: entitySourceText,
            model: model,
            contextFilePath: {
                if case .obsidian(let task) = entry, task.origin == .obsidian { return task.filePath }
                return nil
            }(),
            allowWikiLinks: onOpenWikiLink != nil,
            onOpenWikiLink: onOpenWikiLink
        )
        Divider()
        Button(L.s("删除", "Delete"), role: .destructive) { requestDelete() }
    }

    private var openSourceLabel: String {
        if case .obsidian(let task) = entry {
            return task.origin.openInAppLabel
        }
        return DiaryTaskOrigin.obsidian.openInAppLabel
    }

    private func beginEdit() {
        switch entry {
        case .obsidian(let task): obsidian.beginEdit(task)
        case .reminder(let item, _, _): reminders.beginEdit(item)
        }
    }

    private func requestDelete() {
        if childLineCount > 0 {
            withAnimation(.easeOut(duration: 0.14)) {
                pendingDeleteChildCount = childLineCount
            }
        } else {
            performDelete(includeChildren: false)
        }
    }

    private func performDelete(includeChildren: Bool) {
        switch entry {
        case .obsidian(let task):
            obsidian.delete(task, includeChildren: includeChildren, source: model.diarySource, pins: model.pins) { count in
                withAnimation(.easeOut(duration: 0.14)) {
                    pendingDeleteChildCount = count
                }
            }
        case .reminder(let item, _, _):
            reminders.delete(item)
        }
    }
}
