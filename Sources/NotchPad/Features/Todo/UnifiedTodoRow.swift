import SwiftUI
#if canImport(NotchPadCore)
import NotchPadCore
#endif

struct UnifiedTodoRow: View {
    let model: AppModel
    let entry: UnifiedTodoItem
    @ObservedObject var obsidian: DiaryTaskState
    @ObservedObject var reminders: RemindersState
    let pins: PinState
    let todoProgress: TodoProgressState
    @ObservedObject var fold: FoldState
    let isPinned: Bool
    let accent: Color
    let showObsidianDay: Bool
    let onToggleDone: () -> Void
    let onTogglePin: () -> Void
    let onSetPriority: (TaskPriority?) -> Void
    var onSetKeyword: ((String) -> Void)? = nil
    let onBeginEdit: () -> Void
    let onOpenSource: (() -> Void)?
    let onOpenWikiLink: (WikiLink) -> Void
    let onMoveToTomorrow: (() -> Void)?
    let onDelete: (_ includeChildren: Bool, _ onNeedsChildrenConfirm: ((Int) -> Void)?) -> Void

    private static let progressTrackSpace = "todoRowProgressTrack"

    @State private var hover = false
    @State private var progressHandleHover = false
    @State private var progressHandleDragging = false
    @State private var pendingDeleteChildCount: Int?
    @State private var showingAlarmPopover = false

    private var isEditingObsidian: Bool {
        if case .obsidian(let task) = entry {
            return obsidian.editingTaskID == task.id
        }
        return false
    }

    private var isEditingReminder: Bool {
        if case .reminder(let item) = entry {
            return reminders.editingItemID == item.id
        }
        return false
    }

    /// Status circle and semantic task tint, independent of `[A][B][C]` priority badges.
    private var statusColor: Color {
        if case .obsidian(let t) = entry {
            return Theme.taskKeywordColor(t.keyword, fallback: Theme.taskTodo)
        }
        return Theme.taskTodo
    }

    private var sourceLabel: String {
        switch entry {
        case .obsidian(let t):
            let base = t.origin.badgeLabel
            return showObsidianDay ? "\(base) · \(Fmt.dayLabel(t.day, boundary: model.diaryDayBoundary))" : base
        case .reminder:
            return L.s("提醒", "Reminder")
        }
    }

    private var sourceColor: Color {
        switch entry {
        case .obsidian(let t): return t.origin.badgeColor
        case .reminder: return accent
        }
    }

    private var isAppleNotesEntry: Bool {
        entry.obsidianTask?.origin == .appleNotes
    }

    private var isAgentEntry: Bool {
        entry.obsidianTask?.isAgentRecord == true
    }

    private var openSourceHelpText: String {
        entry.obsidianTask?.origin.openInAppLabel ?? DiaryTaskOrigin.obsidian.openInAppLabel
    }

    private var childLineCount: Int {
        entry.obsidianTask?.childLineCount ?? 0
    }

    private var isLongSingleText: Bool {
        childLineCount == 0 && OutlineMarkdownFormatter.isLongSingleBlock(entry.richTitle)
    }

    private var isTitleExpanded: Bool {
        if childLineCount > 0 {
            return fold.isChildrenExpanded(entry.pinKey)
        }
        return isLongSingleText && fold.isLongTextExpanded(entry.pinKey)
    }

    private var entitySourceText: String {
        guard let task = entry.obsidianTask, !task.childLines.isEmpty else {
            return entry.richTitle
        }
        return ([entry.richTitle] + task.childLines).joined(separator: "\n")
    }

    var body: some View {
        Group {
            if isEditingObsidian, case .obsidian(let task) = entry {
                ItemEditorCard(
                    model: model,
                    sourceLabel: "\(task.origin.badgeLabel) · \(task.fileName)",
                    sourceColor: sourceColor,
                    accent: sourceColor,
                    source: task.origin == .appleNotes ? .appleNotes : .obsidian,
                    childLineCount: task.childLineCount,
                    isPinned: isPinned,
                    priority: task.priority,
                    draft: $obsidian.editDraft,
                    onSave: { obsidian.endEdit(save: true, source: model.diarySource, pins: pins) },
                    onCancel: { obsidian.endEdit(save: false, source: model.diarySource, pins: pins) },
                    onDelete: { includeChildren in
                        onDelete(includeChildren, nil)
                    },
                    onTogglePin: onTogglePin,
                    onSetPriority: onSetPriority,
                    onSendToReminders: { dueDate in
                        model.sendImportantToReminders(
                            title: task.title,
                            priority: task.priority,
                            dueDate: dueDate
                        )
                    },
                    onOpenSource: onOpenSource,
                    onOpenWikiLink: task.origin == .obsidian ? onOpenWikiLink : nil,
                    contextFilePath: task.origin == .obsidian ? task.filePath : nil
                )
            } else if isEditingReminder, case .reminder(let item) = entry {
                ItemEditorCard(
                    model: model,
                    sourceLabel: "\(L.s("提醒", "Reminder")) · \(item.list)",
                    sourceColor: accent,
                    accent: accent,
                    source: .reminder,
                    childLineCount: 0,
                    isPinned: isPinned,
                    priority: item.priority,
                    draft: $reminders.editDraft,
                    onSave: { reminders.endEdit(save: true) },
                    onCancel: { reminders.endEdit(save: false) },
                    onDelete: { _ in onDelete(false, nil) },
                    onTogglePin: onTogglePin,
                    onSetPriority: onSetPriority,
                    dueDate: item.dueDate,
                    dateOnly: item.dateOnly,
                    onSetDueDate: { date in reminders.setDueDate(item, to: date) },
                    onOpenWikiLink: model.diarySource.isObsidian ? onOpenWikiLink : nil
                )
            } else {
                let childLines = entry.obsidianTask?.childLines ?? []
                let childrenExpanded = !childLines.isEmpty && fold.isChildrenExpanded(entry.pinKey)
                TodoRowProgressContainer(
                    pinKey: entry.pinKey,
                    todoProgress: todoProgress,
                    isPinned: isPinned,
                    isHovered: hover,
                    activeColor: statusColor,
                    handleEnabled: pendingDeleteChildCount == nil,
                    isHandleHovered: $progressHandleHover,
                    isDragging: $progressHandleDragging
                ) {
                    VStack(alignment: .leading, spacing: 5) {
                        rowBody
                        if childrenExpanded {
                            OutlineTreeView(
                                taskKey: entry.pinKey,
                                rawChildLines: childLines,
                                fold: fold,
                                model: model,
                                contextFilePath: isAppleNotesEntry ? nil : entry.obsidianTask?.filePath,
                                allowWikiLinks: !isAppleNotesEntry && entryIsObsidian,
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
                                    onDelete(true, nil)
                                }
                            )
                        }
                    }
                    .padding(.vertical, 5)
                    .padding(.horizontal, 7)
                }
                .contentShape(Rectangle())
                .onHover { hover = $0 }
                .contextMenu { contextMenuItems }
                .popover(isPresented: $showingAlarmPopover, arrowEdge: .bottom) {
                    if case .obsidian(let task) = entry {
                        ReminderSchedulePopover(
                            model: model,
                            initialDate: nil,
                            onSelect: { date in
                                model.sendImportantToReminders(
                                    title: task.title,
                                    priority: task.priority,
                                    dueDate: date
                                )
                            },
                            onDismiss: { showingAlarmPopover = false }
                        )
                    } else if case .reminder(let item) = entry {
                        ReminderSchedulePopover(
                            model: model,
                            initialDate: item.dueDate,
                            onSelect: { date in reminders.setDueDate(item, to: date) },
                            onDismiss: { showingAlarmPopover = false }
                        )
                    }
                }
            }
        }
    }

    private var rowBody: some View {
        HStack(alignment: .top, spacing: 7) {
            Button(action: onToggleDone) {
                Circle()
                    .strokeBorder(statusColor, lineWidth: 1.35)
                    .frame(width: 14, height: 14)
                    .frame(width: 20, height: 18)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help(entry.obsidianTask?.origin.markDoneHelpLabel ?? L.s("标记完成", "Mark done"))

            if isPinned {
                Button(action: onTogglePin) {
                    Image(systemName: "pin.fill")
                        .font(.system(size: 9.5, weight: .semibold))
                        .foregroundStyle(Theme.amber)
                        .frame(width: 14, height: 18)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help(L.s("取消置顶", "Unpin"))
            }

            if let p = entry.priority {
                let c = priorityColor(p)
                Button { onSetPriority(TaskPriority.next(after: p)) } label: {
                    Text(p.label)
                        .font(.system(size: 9.5, weight: .bold, design: .monospaced))
                        .foregroundStyle(c)
                        .frame(width: 16, height: 15)
                        .background(RoundedRectangle(cornerRadius: 4, style: .continuous).fill(c.opacity(0.16)))
                        .padding(.top, 2)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help(L.s("点一下切换优先级 A→B→C→无", "Click to cycle priority A→B→C→None"))
            }

            if case .obsidian(let t) = entry, !t.isCheckbox && t.keyword != "TODO" {
                let isInDoing = t.isInDoingLane(using: obsidian.keywordConfig)
                let badge = Text(t.keyword)
                    .font(.system(size: 9, weight: .semibold, design: .monospaced))
                    .foregroundStyle(statusColor)
                    .padding(.horizontal, 4)
                    .padding(.vertical, 1)
                    .background(RoundedRectangle(cornerRadius: 4, style: .continuous).fill(statusColor.opacity(0.14)))
                    .padding(.top, 2)
                if isInDoing, t.canMoveToTodoLane(using: obsidian.keywordConfig), let onSetKeyword {
                    Button { onSetKeyword("TODO") } label: { badge }
                        .buttonStyle(.plain)
                        .help(L.s("点一下移回 TODO", "Click to move back to TODO"))
                } else {
                    badge
                }
            }

            if isAgentEntry {
                Text("🤖")
                    .font(.system(size: 10))
                    .padding(.top, 2)
                    .help(L.s("Agent Deck 自动追踪记录", "Tracked by Agent Deck"))
            }

            RichEntityText(
                text: entry.richTitle,
                fontSize: 13,
                weight: isPinned ? .medium : .regular,
                color: Theme.text,
                lineLimit: isTitleExpanded ? nil : 2
            )
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.top, 1)
            .contentShape(Rectangle())
            .onTapGesture {
                if isAgentEntry && childLineCount > 0 {
                    withAnimation(.easeOut(duration: 0.15)) {
                        fold.toggleChildren(entry.pinKey)
                    }
                } else {
                    onBeginEdit()
                }
            }
            .help(isAgentEntry && childLineCount > 0
                ? L.s("点击展开/收起轮次与子项", "Click to expand/collapse turns & sub-items")
                : L.s("点击编辑条目", "Click to edit"))

            if let range = entry.obsidianTask?.timeRangeText, !range.isEmpty {
                Text(range)
                    .font(.system(size: 9.5, weight: .medium, design: .monospaced))
                    .monospacedDigit()
                    .foregroundStyle(Theme.faint)
                    .padding(.top, 2.5)
            }

            TodoRowProgressBadgeSlot(
                pinKey: entry.pinKey,
                todoProgress: todoProgress,
                activeColor: statusColor,
                isDragging: progressHandleDragging
            )
            .padding(.top, 1.5)

            if case .reminder(let item) = entry, let dueDate = item.dueDate {
                ReminderDueBadge(dueDate: dueDate, dateOnly: item.dateOnly) { next in
                    reminders.setDueDate(item, to: next)
                }
                .padding(.top, 2)
            }

            if childLineCount > 0 {
                ChildLinesDisclosureBadge(
                    count: childLineCount,
                    expanded: fold.isChildrenExpanded(entry.pinKey)
                ) {
                    fold.toggleChildren(entry.pinKey)
                }
                .padding(.top, 2)
            } else if isLongSingleText {
                LongTextDisclosureBadge(expanded: fold.isLongTextExpanded(entry.pinKey)) {
                    fold.toggleLongText(entry.pinKey)
                }
                .padding(.top, 2)
            }

            if hover, let onOpenSource {
                Button(action: onOpenSource) {
                    Image(systemName: "arrow.up.right")
                        .font(.system(size: 9, weight: .bold))
                        .foregroundStyle(sourceColor.opacity(0.85))
                        .frame(width: 18, height: 18)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help(openSourceHelpText)
            }

            Text(sourceLabel)
                .font(.system(size: 9.5, weight: .medium))
                .foregroundStyle(sourceColor.opacity(0.75))
                .padding(.horizontal, 5)
                .padding(.vertical, 1)
                .background(Capsule().fill(sourceColor.opacity(0.10)))
                .padding(.top, 2)
        }
    }

    @ViewBuilder
    private var contextMenuItems: some View {
        Button(isPinned ? L.s("取消置顶", "Unpin") : L.s("置顶", "Pin"), action: onTogglePin)
        Menu(L.s("优先级", "Priority")) {
            ForEach(TaskPriority.allCases, id: \.self) { p in
                Button {
                    onSetPriority(p)
                } label: {
                    if entry.priority == p {
                        Label(p.label, systemImage: "checkmark")
                    } else {
                        Text(p.label)
                    }
                }
            }
            Divider()
            Button(L.s("无优先级", "None")) { onSetPriority(nil) }
        }
        TodoProgressMenu(
            currentProgress: todoProgress.progress(for: entry.pinKey)
        ) { value in
            todoProgress.setProgress(value, for: entry.pinKey)
        }
        Divider()
        if case .obsidian(let task) = entry, let onSetKeyword {
            Menu(L.s("状态", "Status")) {
                if task.canMoveToTodoLane(using: obsidian.keywordConfig) {
                    Button(L.s("移回 TODO", "Move to TODO")) { onSetKeyword("TODO") }
                }
                if !task.isActive(using: obsidian.keywordConfig) {
                    Button(L.s("设为 DOING（进行中）", "Mark as DOING")) { onSetKeyword("DOING") }
                }
                if !task.isPaused() {
                    Button(L.s("设为 PAUSED（已暂停）", "Mark as PAUSED")) { onSetKeyword("PAUSED") }
                }
                Divider()
                Button(L.s("标记 DONE（已完成）", "Mark as DONE")) { onToggleDone() }
            }
        }
        if case .obsidian(let task) = entry {
            Menu(L.s("设定时提醒（发到提醒事项）", "Remind via Apple Reminders")) {
                ReminderSendMenuItems(
                    onSend: { dueDate in
                        model.sendImportantToReminders(
                            title: task.title,
                            priority: task.priority,
                            dueDate: dueDate
                        )
                    },
                    onCustomTime: { showingAlarmPopover = true }
                )
            }
        } else if case .reminder(let item) = entry {
            Menu(L.s("提醒时间", "Reminder Time")) {
                ReminderRescheduleMenuItems(hasDueDate: item.dueDate != nil) { dueDate in
                    reminders.setDueDate(item, to: dueDate)
                }
                Divider()
                Button(L.s("自定义时间…", "Custom time…")) {
                    showingAlarmPopover = true
                }
            }
        }
        Button(L.s("编辑", "Edit"), action: onBeginEdit)
        if let onMoveToTomorrow {
            Button(entry.obsidianTask?.origin.moveToTomorrowMenuLabel ?? DiaryTaskOrigin.obsidian.moveToTomorrowMenuLabel, action: onMoveToTomorrow)
        }
        if let onOpenSource {
            Button(openSourceHelpText, action: onOpenSource)
        }
        EntityActionMenu.items(
            for: entitySourceText,
            model: model,
            contextFilePath: isAppleNotesEntry ? nil : entry.obsidianTask?.filePath,
            allowWikiLinks: !isAppleNotesEntry && model.diarySource.isObsidian,
            onOpenWikiLink: onOpenWikiLink
        )
        Divider()
        Button(L.s("删除", "Delete"), role: .destructive) { requestDelete() }
    }

    private func requestDelete() {
        if childLineCount > 0 {
            withAnimation(.easeOut(duration: 0.14)) {
                pendingDeleteChildCount = childLineCount
            }
        } else {
            onDelete(false) { count in
                withAnimation(.easeOut(duration: 0.14)) {
                    pendingDeleteChildCount = count
                }
            }
        }
    }

    private var entryIsObsidian: Bool {
        if case .obsidian = entry { return true }
        return false
    }
}

/// Isolates `TodoProgressState` observation to the row's progress background and drag strip.
private struct TodoRowProgressContainer<Content: View>: View {
    let pinKey: String
    @ObservedObject var todoProgress: TodoProgressState
    let isPinned: Bool
    let isHovered: Bool
    let activeColor: Color
    let handleEnabled: Bool
    @Binding var isHandleHovered: Bool
    @Binding var isDragging: Bool
    @ViewBuilder let content: () -> Content

    private static var trackSpace: String { "todoRowProgressTrack" }

    var body: some View {
        let progress = todoProgress.progress(for: pinKey)
        content()
            .coordinateSpace(name: Self.trackSpace)
            .background(
                TodoRowProgressBackground(
                    progress: progress,
                    isPinned: isPinned,
                    isHovered: isHovered,
                    activeColor: activeColor,
                    isHandleHovered: isHandleHovered,
                    isDragging: isDragging
                )
            )
            .overlay(
                TodoRowProgressEdgeHandle(
                    progress: progress,
                    coordinateSpaceName: Self.trackSpace,
                    enabled: handleEnabled,
                    isHandleHovered: $isHandleHovered,
                    isDragging: $isDragging,
                    onDragStart: { todoProgress.beginDrag(for: pinKey) },
                    onPreview: { pct in todoProgress.previewProgress(pct, for: pinKey) },
                    onCommit: { pct in todoProgress.commitProgress(pct, for: pinKey) },
                    onDragEnd: { todoProgress.endDrag(for: pinKey) }
                )
            )
    }
}

/// Isolates `TodoProgressState` observation for the compact percentage badge.
private struct TodoRowProgressBadgeSlot: View {
    let pinKey: String
    @ObservedObject var todoProgress: TodoProgressState
    let activeColor: Color
    let isDragging: Bool

    var body: some View {
        if let progress = todoProgress.progress(for: pinKey) {
            TodoProgressBadge(
                progress: progress,
                activeColor: activeColor,
                isDragging: isDragging
            ) { value in
                todoProgress.setProgress(value, for: pinKey)
            }
        }
    }
}
