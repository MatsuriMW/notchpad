import SwiftUI
#if canImport(NotchPadCore)
import NotchPadCore
#endif

struct DoneItemRow: View {
    let model: AppModel
    @ObservedObject var obsidian: DiaryTaskState
    @ObservedObject var reminders: RemindersState
    let fold: FoldState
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
        ItemFoldScope(itemFold: fold.itemFold) { itemFold in
            rowContainer(itemFold: itemFold)
        }
    }

    @ViewBuilder
    private func rowContainer(itemFold: ItemFoldState) -> some View {
        let isTitleExpanded = childLineCount > 0
            ? itemFold.isChildrenExpanded(entry.id)
            : (isLongSingleText && itemFold.isLongTextExpanded(entry.id))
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
                        TaskStatusButton(
                            isDone: true,
                            color: statusColor,
                            helpText: L.s("点一下恢复为未完成", "Click to undo"),
                            action: onUndo
                        )

                        if case .obsidian(let task) = entry, !task.isCheckbox && task.keyword != "DONE" {
                            TaskKeywordBadge(keyword: task.keyword, color: statusColor)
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
                        .taskRowTap(
                            canFold: childLineCount > 0 || isLongSingleText,
                            onToggleFold: {
                                if childLineCount > 0 {
                                    itemFold.toggleChildren(entry.id)
                                } else if isLongSingleText {
                                    itemFold.toggleLongText(entry.id)
                                }
                            },
                            onEdit: beginEdit
                        )
                        .help(TaskRowTapHelp.label(
                            canFold: childLineCount > 0 || isLongSingleText,
                            isExpanded: isTitleExpanded,
                            canEdit: true
                        ))

                        if childLineCount > 0 {
                            ChildLinesDisclosureBadge(
                                count: childLineCount,
                                expanded: itemFold.isChildrenExpanded(entry.id)
                            ) {
                                itemFold.toggleChildren(entry.id)
                            }
                            .padding(.top, 2)
                        } else if isLongSingleText {
                            LongTextDisclosureBadge(expanded: itemFold.isLongTextExpanded(entry.id)) {
                                itemFold.toggleLongText(entry.id)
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

                    if !childLines.isEmpty && itemFold.isChildrenExpanded(entry.id) {
                        let childDelegate: OutlineMutationDelegate? = {
                            guard case .obsidian(let task) = entry else { return nil }
                            return .forDiaryTask(
                                parent: task,
                                model: model,
                                obsidian: obsidian,
                                pins: model.pins,
                                sourceColor: badgeColor,
                                onOpenSource: onOpen,
                                onOpenWikiLink: onOpenWikiLink
                            )
                        }()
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
                            onOpenWikiLink: onOpenWikiLink,
                            delegate: childDelegate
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
