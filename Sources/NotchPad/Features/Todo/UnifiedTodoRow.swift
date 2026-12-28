import SwiftUI
#if canImport(NotchPadCore)
import NotchPadCore
#endif

struct UnifiedTodoRow: View {
    let model: AppModel
    let entry: UnifiedTodoItem
    @ObservedObject var obsidian: ObsidianState
    @ObservedObject var reminders: RemindersState
    let pins: PinState
    @ObservedObject var todoProgress: TodoProgressState
    @ObservedObject var fold: FoldState
    let isPinned: Bool
    let accent: Color
    let showObsidianDay: Bool
    let onToggleDone: () -> Void
    let onTogglePin: () -> Void
    let onSetPriority: (TaskPriority?) -> Void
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

    private var ringColor: Color {
        if let p = entry.priority { return priorityColor(p) }
        if case .obsidian(let t) = entry {
            return obsidianKeywordColor(t.keyword, fallback: accent)
        }
        return accent
    }

    private var sourceLabel: String {
        switch entry {
        case .obsidian(let t):
            return showObsidianDay ? "\(L.s("日记", "Diary")) · \(Fmt.dayLabel(t.day, boundary: model.diaryDayBoundary))" : L.s("日记", "Diary")
        case .reminder:
            return L.s("提醒", "Reminder")
        }
    }

    private var sourceColor: Color {
        switch entry {
        case .obsidian: return Theme.cyan
        case .reminder: return accent
        }
    }

    private var childLineCount: Int {
        entry.obsidianTask?.childLineCount ?? 0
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
                    sourceLabel: "\(L.s("日记", "Diary")) · \(task.fileName)",
                    sourceColor: Theme.cyan,
                    accent: Theme.cyan,
                    isObsidian: true,
                    childLineCount: task.childLineCount,
                    isPinned: isPinned,
                    priority: task.priority,
                    draft: $obsidian.editDraft,
                    onSave: { obsidian.endEdit(save: true, spec: model.config.obsidian, pins: pins) },
                    onCancel: { obsidian.endEdit(save: false, spec: model.config.obsidian, pins: pins) },
                    onDelete: { includeChildren in
                        onDelete(includeChildren, nil)
                    },
                    onTogglePin: onTogglePin,
                    onSetPriority: onSetPriority,
                    onOpenSource: onOpenSource,
                    onOpenWikiLink: onOpenWikiLink,
                    contextFilePath: task.filePath
                )
            } else if isEditingReminder, case .reminder(let item) = entry {
                ItemEditorCard(
                    model: model,
                    sourceLabel: "\(L.s("提醒", "Reminder")) · \(item.list)",
                    sourceColor: accent,
                    accent: accent,
                    isObsidian: false,
                    childLineCount: 0,
                    isPinned: isPinned,
                    priority: item.priority,
                    draft: $reminders.editDraft,
                    onSave: { reminders.endEdit(save: true) },
                    onCancel: { reminders.endEdit(save: false) },
                    onDelete: { _ in onDelete(false, nil) },
                    onTogglePin: onTogglePin,
                    onSetPriority: onSetPriority
                )
            } else {
                let childLines = entry.obsidianTask?.childLines ?? []
                let childrenExpanded = !childLines.isEmpty && fold.isChildrenExpanded(entry.pinKey)
                let progress = todoProgress.progress(for: entry.pinKey)
                VStack(alignment: .leading, spacing: 5) {
                    rowBody
                    if childrenExpanded {
                        OutlineChildrenPreview(childLines: childLines, leadingPadding: 28)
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
                .coordinateSpace(name: Self.progressTrackSpace)
                .background(
                    TodoRowProgressBackground(
                        progress: progress,
                        isPinned: isPinned,
                        isHovered: hover,
                        isHandleHovered: progressHandleHover,
                        isDragging: progressHandleDragging
                    )
                )
                .overlay(
                    TodoRowProgressEdgeHandle(
                        progress: progress,
                        coordinateSpaceName: Self.progressTrackSpace,
                        enabled: pendingDeleteChildCount == nil,
                        isHandleHovered: $progressHandleHover,
                        isDragging: $progressHandleDragging,
                        onDragStart: { todoProgress.beginDrag(for: entry.pinKey) },
                        onPreview: { pct in todoProgress.previewProgress(pct, for: entry.pinKey) },
                        onCommit: { pct in todoProgress.commitProgress(pct, for: entry.pinKey) },
                        onDragEnd: { todoProgress.endDrag(for: entry.pinKey) }
                    )
                )
                .contentShape(Rectangle())
                .onHover { hover = $0 }
                .contextMenu { contextMenuItems }
            }
        }
    }

    private var rowBody: some View {
        HStack(alignment: .top, spacing: 7) {
            Button(action: onToggleDone) {
                Circle()
                    .strokeBorder(ringColor, lineWidth: 1.35)
                    .frame(width: 14, height: 14)
                    .frame(width: 20, height: 18)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help(entryIsObsidian ? L.s("写回日记：标记 DONE", "Mark DONE in diary") : L.s("标记完成", "Mark done"))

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
                let kc = obsidianKeywordColor(t.keyword, fallback: accent)
                Text(t.keyword)
                    .font(.system(size: 9, weight: .semibold, design: .monospaced))
                    .foregroundStyle(kc)
                    .padding(.horizontal, 4)
                    .padding(.vertical, 1)
                    .background(RoundedRectangle(cornerRadius: 4, style: .continuous).fill(kc.opacity(0.14)))
                    .padding(.top, 2)
            }

            RichEntityText(
                text: entry.richTitle,
                fontSize: 13,
                weight: isPinned ? .medium : .regular,
                color: Theme.text,
                lineLimit: 2
            )
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.top, 1)
            .contentShape(Rectangle())
            .onTapGesture(perform: onBeginEdit)
            .help(L.s("点击编辑条目", "Click to edit"))

            if let progress = todoProgress.progress(for: entry.pinKey) {
                TodoProgressBadge(
                    progress: progress,
                    isDragging: progressHandleDragging
                ) { value in
                    todoProgress.setProgress(value, for: entry.pinKey)
                }
                .padding(.top, 1.5)
            }

            if childLineCount > 0 {
                ChildLinesDisclosureBadge(
                    count: childLineCount,
                    expanded: fold.isChildrenExpanded(entry.pinKey)
                ) {
                    fold.toggleChildren(entry.pinKey)
                }
                .padding(.top, 2)
            }

            if hover, let onOpenSource {
                Button(action: onOpenSource) {
                    Image(systemName: "arrow.up.right")
                        .font(.system(size: 9, weight: .bold))
                        .foregroundStyle(Theme.cyan.opacity(0.85))
                        .frame(width: 18, height: 18)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help(L.s("在 Obsidian 中打开", "Open in Obsidian"))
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
        Button(L.s("编辑", "Edit"), action: onBeginEdit)
        if let onMoveToTomorrow {
            Button(L.s("移到明天日记", "Move to Tomorrow's Diary"), action: onMoveToTomorrow)
        }
        if let onOpenSource {
            Button(L.s("在 Obsidian 中打开", "Open in Obsidian"), action: onOpenSource)
        }
        EntityActionMenu.items(
            for: entitySourceText,
            model: model,
            contextFilePath: entry.obsidianTask?.filePath,
            allowWikiLinks: entryIsObsidian,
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

private func obsidianKeywordColor(_ keyword: String, fallback: Color) -> Color {
    switch keyword {
    case "DOING", "NOW": return Theme.green
    case "TOREVIEW": return Theme.cyan
    case "PAUSED", "WAITING", "SUSPENDED", "MAYBE": return Theme.amber
    case "DONE", "CANCELED", "CANCELLED", "FAILED": return Theme.faint
    default: return fallback
    }
}
