import SwiftUI
#if canImport(NotchPadCore)
import NotchPadCore
#endif

// MARK: - Done Tab：汇总 Obsidian 非 AI DONE + Apple 提醒事项近期完成

struct DoneTabView: View {
    let model: AppModel
    @ObservedObject var obsidian: ObsidianState
    @ObservedObject var reminders: RemindersState
    @ObservedObject var search: SearchState
    @ObservedObject var fold: FoldState
    let spec: TabSpec
    let index: Int

    init(model: AppModel, obsidian: ObsidianState, reminders: RemindersState, search: SearchState, spec: TabSpec, index: Int) {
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
        let hasObsidian = model.config.obsidian != nil
        let targetReminderList = spec.list ?? model.primaryReminderListName
        let query = search.activeQuery
        let allDoneItems = model.unifiedDoneItems(days: obsidian.diaryDays)
        let doneItems = query.isEmpty ? allDoneItems : allDoneItems.filter { SearchMatcher.matches(done: $0, query: query) }
        let obsCount = doneItems.filter { if case .obsidian = $0 { return true }; return false }.count
        let remCount = doneItems.count - obsCount
        let groups = Dictionary(grouping: doneItems, by: { $0.logicalDay(using: boundary) }).sorted { $0.key > $1.key }

        VStack(spacing: 8) {
            if hasObsidian || targetReminderList != nil {
                QuickCaptureBar(
                    model: model,
                    placeholder: resolvedPlaceholder(hasObsidian: hasObsidian, targetList: targetReminderList),
                    dotColor: hasObsidian ? accent : Theme.pink,
                    showPriority: false,
                    primaryPillLabel: hasObsidian ? L.s("⏎ DONE 日记", "⏎ Diary DONE") : L.s("⏎ 提醒已完成", "⏎ Rem Done"),
                    primaryPillColor: hasObsidian ? Theme.cyan : Theme.pink,
                    secondaryPillLabel: (hasObsidian && targetReminderList != nil) ? L.s("⌘⏎ 提醒", "⌘⏎ Rem") : nil,
                    secondaryPillColor: Theme.pink,
                    onPrimarySubmit: { text, _, showFeedback in
                        if hasObsidian {
                            obsidian.append(text, priority: nil, spec: model.config.obsidian, keyword: "DONE") {
                                showFeedback(L.s("已记入今日日记 DONE", "Saved as DONE in diary"), Theme.cyan)
                            }
                        } else if let list = targetReminderList {
                            reminders.add(text, list: list, completed: true)
                            showFeedback(L.s("已记为提醒事项完成", "Saved completed reminder"), Theme.pink)
                        }
                    },
                    onSecondarySubmit: targetReminderList != nil ? { text, _, showFeedback in
                        guard let list = targetReminderList else {
                            showFeedback(L.s("未配置提醒事项列表", "No Reminders list configured"), Theme.amber)
                            return
                        }
                        reminders.add(text, list: list, completed: true)
                        showFeedback(L.s("已记为提醒事项完成", "Saved completed reminder"), Theme.pink)
                    } : nil
                )
            }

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
                Spacer()
                if groups.count > 1 {
                    let dayKeys = groups.map { Fmt.yearMonth.string(from: $0.key) + "-" + String(Calendar.current.component(.day, from: $0.key)) }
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
                        : L.s("已完成 \(remCount) 条", "\(remCount) completed")))
                    .font(.system(size: 11, weight: .medium))
                    .monospacedDigit()
                    .foregroundStyle(Theme.dim)
            }
            .padding(.horizontal, 4)

            if doneItems.isEmpty {
                if search.isActive {
                    SearchEmptyState(model: model, search: search, accent: accent)
                } else {
                    Hint(text: hasObsidian
                         ? L.s("最近 \(obsidian.diaryDays) 天还没有已完成的非 AI 任务。",
                               "No completed manual tasks in the last \(obsidian.diaryDays) day(s).")
                         : L.s("最近 \(obsidian.diaryDays) 天还没有已完成的提醒事项。",
                               "No completed reminders in the last \(obsidian.diaryDays) day(s)."))
                }
            } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 0) {
                        ForEach(groups, id: \.key) { day, items in
                            let dayID = Fmt.yearMonth.string(from: day) + "-" + String(Calendar.current.component(.day, from: day))
                            let collapsed = !search.isActive && fold.isCollapsed(dayID, in: .doneDays)
                            CollapsibleGroupHeader(
                                title: Fmt.dayLabel(day, boundary: boundary),
                                countText: "\(items.count)",
                                titleColor: Theme.dim,
                                titleFont: .system(size: 10.5, weight: .semibold),
                                collapsed: collapsed,
                                topPadding: 8,
                                bottomPadding: 2,
                                onToggle: { fold.toggle(dayID, in: .doneDays) }
                            )

                            if !collapsed {
                                ForEach(items) { entry in
                                    doneRow(entry)
                                }
                            }
                        }
                    }
                }
                .scrollIndicators(.never)
            }
        }
    }

    private func resolvedPlaceholder(hasObsidian: Bool, targetList: String?) -> String {
        if let placeholder = spec.placeholder { return placeholder }
        if hasObsidian && targetList != nil {
            return L.s("补记一条完成 · ⏎ 记入日记 DONE · ⌘⏎ 提醒事项", "Log a done item · ⏎ Diary DONE · ⌘⏎ Reminders")
        }
        if hasObsidian {
            return L.s("补记一条完成到今日日记 DONE，回车保存", "Log DONE to today's diary — press Return")
        }
        return L.s("补记一条已完成提醒事项，回车保存", "Log a completed reminder — press Return")
    }

    @ViewBuilder
    private func doneRow(_ entry: UnifiedDoneItem) -> some View {
        switch entry {
        case .obsidian(let task):
            DoneItemRow(
                model: model,
                obsidian: obsidian,
                reminders: reminders,
                fold: fold,
                entry: entry,
                badge: L.s("日记", "Diary"),
                badgeColor: Theme.cyan,
                onUndo: { obsidian.toggle(task, spec: model.config.obsidian) },
                onOpen: { obsidian.open(task, demo: model.demo, collapse: model.collapse) },
                onOpenWikiLink: { link in
                    obsidian.openWikiLink(link, spec: model.config.obsidian, demo: model.demo, collapse: model.collapse)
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
                onOpenWikiLink: nil
            )
        }
    }
}

struct DoneItemRow: View {
    let model: AppModel
    @ObservedObject var obsidian: ObsidianState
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

    private var wikiLinks: [WikiLink] {
        WikiLinkParser.extractLinks(from: entry.richTitle)
    }

    var body: some View {
        Group {
            if isEditingObsidian, case .obsidian(let task) = entry {
                ItemEditorCard(
                    model: model,
                    sourceLabel: "\(L.s("日记", "Diary")) · \(task.fileName)",
                    sourceColor: Theme.cyan,
                    accent: Theme.cyan,
                    isObsidian: true,
                    childLineCount: task.childLineCount,
                    isPinned: false,
                    priority: task.priority,
                    draft: $obsidian.editDraft,
                    onSave: { obsidian.endEdit(save: true, spec: model.config.obsidian, pins: model.pins) },
                    onCancel: { obsidian.endEdit(save: false, spec: model.config.obsidian, pins: model.pins) },
                    onDelete: { includeChildren in
                        obsidian.delete(task, includeChildren: includeChildren, spec: model.config.obsidian, pins: model.pins)
                    },
                    onOpenSource: onOpen,
                    onOpenWikiLink: onOpenWikiLink
                )
            } else if isEditingReminder, case .reminder(let item, let sourceLabel, let color) = entry {
                ItemEditorCard(
                    model: model,
                    sourceLabel: "\(sourceLabel) · \(item.list)",
                    sourceColor: color,
                    accent: color,
                    isObsidian: false,
                    childLineCount: 0,
                    isPinned: false,
                    priority: item.priority,
                    draft: $reminders.editDraft,
                    onSave: { reminders.endEdit(save: true) },
                    onCancel: { reminders.endEdit(save: false) },
                    onDelete: { _ in reminders.delete(item) }
                )
            } else {
                VStack(alignment: .leading, spacing: 5) {
                    HStack(alignment: .top, spacing: 8) {
                        Button(action: onUndo) {
                            ZStack {
                                Circle().strokeBorder(Theme.faint, lineWidth: 1.3)
                                Image(systemName: "checkmark")
                                    .font(.system(size: 7, weight: .black))
                                    .foregroundStyle(Theme.dim)
                            }
                            .frame(width: 14, height: 14)
                            .frame(width: 20, height: 18)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .help(L.s("点一下恢复为未完成", "Click to undo"))

                        WikiLinkText(
                            text: entry.richTitle,
                            font: .system(size: 13),
                            color: Theme.dim,
                            strikethrough: true,
                            strikethroughColor: Theme.faint,
                            lineLimit: 2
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
                        }

                        if hover {
                            HStack(spacing: 3) {
                                Button(action: beginEdit) {
                                    Image(systemName: "pencil")
                                        .font(.system(size: 9.5, weight: .medium))
                                        .foregroundStyle(Theme.dim)
                                        .frame(width: 18, height: 18)
                                        .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                                .help(L.s("编辑", "Edit"))

                                if let onOpen {
                                    Button(action: onOpen) {
                                        Image(systemName: "arrow.up.right")
                                            .font(.system(size: 9, weight: .bold))
                                            .foregroundStyle(Theme.cyan.opacity(0.85))
                                            .frame(width: 18, height: 18)
                                            .contentShape(Rectangle())
                                    }
                                    .buttonStyle(.plain)
                                    .help(L.s("在 Obsidian 中打开", "Open in Obsidian"))
                                }

                                Button { requestDelete() } label: {
                                    Image(systemName: "trash")
                                        .font(.system(size: 9.5, weight: .medium))
                                        .foregroundStyle(Theme.pink.opacity(0.8))
                                        .frame(width: 18, height: 18)
                                        .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                                .help(L.s("删除", "Delete"))
                            }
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
                        OutlineChildrenPreview(childLines: childLines, leadingPadding: 28)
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
            Button(L.s("在 Obsidian 中打开", "Open in Obsidian"), action: onOpen)
        }
        if let onOpenWikiLink, !wikiLinks.isEmpty {
            Divider()
            ForEach(wikiLinks, id: \.self) { link in
                Button(L.s("打开双链「\(link.displayText)」", "Open link “\(link.displayText)”")) {
                    onOpenWikiLink(link)
                }
            }
        }
        Divider()
        Button(L.s("删除", "Delete"), role: .destructive) { requestDelete() }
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
            obsidian.delete(task, includeChildren: includeChildren, spec: model.config.obsidian, pins: model.pins) { count in
                withAnimation(.easeOut(duration: 0.14)) {
                    pendingDeleteChildCount = count
                }
            }
        case .reminder(let item, _, _):
            reminders.delete(item)
        }
    }
}
