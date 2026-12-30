import AppKit
import SwiftUI
#if canImport(NotchPadCore)
import NotchPadCore
#endif

struct OutlineBlockRow: View {
    let taskKey: String
    let node: OutlineBlockNode
    @ObservedObject var itemFold: ItemFoldState
    @ObservedObject var pins: PinState
    let model: AppModel
    let contextFilePath: String?
    let allowWikiLinks: Bool
    var newestFirst: Bool = false
    let onOpenWikiLink: ((WikiLink) -> Void)?
    let delegate: OutlineMutationDelegate?

    @State private var hover = false
    @State private var progressHandleHover = false
    @State private var progressHandleDragging = false
    @State private var pendingDeleteChildCount: Int?
    @State private var showingAlarmPopover = false

    private var editID: String { delegate?.editIDForNode(node) ?? "\(taskKey)#\(node.id)" }
    private var foldKey: String { "\(taskKey)#\(node.id)" }
    private var isLongSingleText: Bool {
        !node.hasChildren && OutlineMarkdownFormatter.isLongSingleBlock(node.text)
    }
    private var canFold: Bool {
        node.hasChildren || isLongSingleText
    }
    private var isExpanded: Bool {
        if node.hasChildren {
            return itemFold.isOutlineNodeExpanded(taskKey: taskKey, nodeID: node.id)
        }
        return isLongSingleText && itemFold.isLongTextExpanded(foldKey)
    }
    private var pinKey: String {
        delegate?.pinKeyForNode(node) ?? "\(taskKey)#\(node.id)"
    }
    private var isPinned: Bool {
        delegate != nil && pins.isPinned(pinKey)
    }
    private var statusColor: Color {
        if node.isDone { return Theme.green }
        if let kw = node.keyword {
            return Theme.taskKeywordColor(kw, fallback: Theme.taskTodo)
        }
        if node.isCheckbox { return Theme.taskTodo }
        return delegate?.sourceColor ?? Theme.taskTodo
    }
    private var isEditingThisNode: Bool {
        delegate?.editingNodeID == editID
    }
    private var entitySourceText: String {
        guard !node.childLines.isEmpty else { return node.text }
        return ([node.text] + node.childLines).joined(separator: "\n")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            if isEditingThisNode, let delegate {
                ItemEditorCard(
                    model: model,
                    sourceLabel: delegate.sourceLabel(node),
                    sourceColor: delegate.sourceColor,
                    accent: delegate.sourceColor,
                    source: delegate.editorSource,
                    childLineCount: node.childLines.count,
                    isPinned: isPinned,
                    priority: node.priority,
                    draft: delegate.editDraft,
                    onSave: { delegate.onEndEdit(true) },
                    onCancel: { delegate.onEndEdit(false) },
                    onDelete: { includeChildren in
                        delegate.onDelete(node, includeChildren, nil)
                    },
                    onTogglePin: { pins.toggle(pinKey) },
                    onSetPriority: { delegate.onSetPriority(node, $0) },
                    onSendToReminders: delegate.onSendToReminders.map { send in
                        { dueDate in send(node, dueDate) }
                    },
                    onOpenSource: delegate.onOpenSource,
                    onOpenWikiLink: delegate.onOpenWikiLink,
                    contextFilePath: delegate.contextFilePath
                )
            } else if let delegate {
                editableRow(delegate: delegate)
            } else {
                readOnlyRow
            }

            if node.hasChildren && itemFold.isOutlineNodeExpanded(taskKey: taskKey, nodeID: node.id) {
                let showAll = itemFold.isFullOutlineExpanded(foldKey)
                let sliced = OutlineChildWindowPolicy.visibleSlice(
                    from: node.children,
                    newestFirst: newestFirst,
                    showAll: showAll
                )
                VStack(alignment: .leading, spacing: 2) {
                    if !newestFirst && sliced.hiddenCount > 0 {
                        OutlineChildWindowToggleButton(
                            hiddenCount: sliced.hiddenCount,
                            showingAll: false
                        ) {
                            itemFold.toggleFullOutline(foldKey)
                        }
                    }
                    ForEach(sliced.nodes) { child in
                        OutlineBlockRow(
                            taskKey: taskKey,
                            node: child,
                            itemFold: itemFold,
                            pins: pins,
                            model: model,
                            contextFilePath: contextFilePath,
                            allowWikiLinks: allowWikiLinks,
                            newestFirst: newestFirst,
                            onOpenWikiLink: onOpenWikiLink,
                            delegate: delegate
                        )
                    }
                    if newestFirst && sliced.hiddenCount > 0 {
                        OutlineChildWindowToggleButton(
                            hiddenCount: sliced.hiddenCount,
                            showingAll: false
                        ) {
                            itemFold.toggleFullOutline(foldKey)
                        }
                    } else if showAll && node.children.count > OutlineChildWindowPolicy.defaultVisibleLimit {
                        OutlineChildWindowToggleButton(
                            hiddenCount: node.children.count - OutlineChildWindowPolicy.defaultVisibleLimit,
                            showingAll: true
                        ) {
                            itemFold.toggleFullOutline(foldKey)
                        }
                    }
                }
                .padding(.leading, 9)
                .overlay(alignment: .leading) {
                    Rectangle()
                        .fill(Theme.hairline.opacity(0.8))
                        .frame(width: 1)
                        .padding(.vertical, 2)
                }
                .padding(.leading, 6)
            }
        }
    }

    private func editableRow(delegate: OutlineMutationDelegate) -> some View {
        TodoRowProgressContainer(
            pinKey: pinKey,
            todoProgress: model.todoProgress,
            isPinned: isPinned,
            isHovered: hover,
            activeColor: statusColor,
            handleEnabled: pendingDeleteChildCount == nil,
            cornerRadius: 6,
            isHandleHovered: $progressHandleHover,
            isDragging: $progressHandleDragging
        ) {
            VStack(alignment: .leading, spacing: 3) {
                HStack(alignment: .top, spacing: 4) {
                    if node.hasChildren {
                        Button(action: toggleFold) {
                            Image(systemName: "chevron.right")
                                .font(.system(size: 7.5, weight: .bold))
                                .foregroundStyle(isExpanded ? Theme.cyan : (hover ? Theme.dim : Theme.faint))
                                .rotationEffect(.degrees(isExpanded ? 90 : 0))
                                .frame(width: 10, height: 15)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .help(isExpanded
                            ? L.s("收起 \(node.descendantCount) 行子块", "Collapse \(node.descendantCount) sub-block(s)")
                            : L.s("展开 \(node.descendantCount) 行子块", "Expand \(node.descendantCount) sub-block(s)"))
                    }

                    TaskStatusButton(
                        isDone: node.isDone,
                        isPlainBullet: !node.isTaskLine,
                        orderedMarker: node.orderedMarker,
                        color: statusColor,
                        isCompact: true,
                        isHovered: hover,
                        helpText: node.isDone
                            ? L.s("恢复未完成", "Mark incomplete")
                            : L.s("标记完成", "Mark done")
                    ) {
                        delegate.onToggleDone(node)
                    }

                    if isPinned {
                        TaskPinButton(isCompact: true) {
                            pins.toggle(pinKey)
                        }
                    }

                    if let priority = node.priority {
                        TaskPriorityBadgeButton(priority: priority, isCompact: true) { next in
                            delegate.onSetPriority(node, next)
                        }
                    }

                    if let kw = node.keyword, kw != "TODO" {
                        let cat = TaskKeywordPalette.category(for: kw)
                        let canReset = !node.isDone && (cat == .doing || cat == .paused)
                        TaskKeywordBadge(
                            keyword: kw,
                            color: statusColor,
                            isCompact: true,
                            helpText: canReset ? L.s("点一下移回 TODO", "Click to move back to TODO") : nil,
                            onTap: canReset ? { delegate.onSetKeyword(node, "TODO") } : nil
                        )
                    }

                    RichEntityText(
                        text: node.text,
                        fontSize: 11.5,
                        weight: isPinned ? .medium : .regular,
                        color: node.isDone
                            ? Theme.faint
                            : (hover ? Theme.text.opacity(0.95) : Theme.dim),
                        strikethrough: node.isDone,
                        lineLimit: isExpanded ? nil : 2
                    )
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.top, 0.5)
                    .taskRowTap(
                        canFold: canFold,
                        onToggleFold: toggleFold,
                        onEdit: { delegate.onBeginEdit(editID, node) }
                    )
                    .help(TaskRowTapHelp.label(canFold: canFold, isExpanded: isExpanded, canEdit: true))

                    TodoRowProgressBadgeSlot(
                        pinKey: pinKey,
                        todoProgress: model.todoProgress,
                        activeColor: statusColor,
                        isDragging: progressHandleDragging
                    )
                    .padding(.top, 1)

                    if node.hasChildren && !isExpanded {
                        Text("\(node.descendantCount)")
                            .font(.system(size: 9, weight: .semibold))
                            .monospacedDigit()
                            .foregroundStyle(Theme.faint)
                            .padding(.horizontal, 4)
                            .padding(.vertical, 0.5)
                            .background(Capsule().fill(Theme.field))
                            .padding(.top, 1.5)
                    } else if isLongSingleText {
                        LongTextDisclosureBadge(expanded: isExpanded) {
                            itemFold.toggleLongText(foldKey)
                        }
                        .padding(.top, 1)
                    }
                }

                if let count = pendingDeleteChildCount {
                    ChildDeleteConfirmBar(
                        childCount: count,
                        onCancel: { pendingDeleteChildCount = nil },
                        onConfirm: {
                            pendingDeleteChildCount = nil
                            delegate.onDelete(node, true, nil)
                        }
                    )
                }
            }
            .padding(.vertical, 2.5)
            .padding(.horizontal, 4)
        }
        .contentShape(Rectangle())
        .onHover { hover = $0 }
        .contextMenu { editableContextMenu(delegate: delegate) }
        .reminderSchedule(isPresented: $showingAlarmPopover, model: model) { date in
            delegate.onSendToReminders?(node, date)
        }
    }

    private var readOnlyRow: some View {
        HStack(alignment: .top, spacing: 5) {
            if node.hasChildren {
                Image(systemName: "chevron.right")
                    .font(.system(size: 7.5, weight: .bold))
                    .foregroundStyle(isExpanded ? Theme.cyan : (hover ? Theme.dim : Theme.faint))
                    .rotationEffect(.degrees(isExpanded ? 90 : 0))
                    .frame(width: 10, height: 14)
                    .padding(.top, 1)
            } else if node.orderedMarker == nil {
                Circle()
                    .fill(Theme.faint.opacity(0.65))
                    .frame(width: 3.5, height: 3.5)
                    .frame(width: 10, height: 14)
                    .padding(.top, 1)
            }

            if let orderedMarker = node.orderedMarker {
                Text(orderedMarker)
                    .font(.system(size: 10.5, weight: .medium, design: .monospaced))
                    .monospacedDigit()
                    .foregroundStyle(Theme.faint)
                    .padding(.top, 0.5)
            }

            RichEntityText(
                text: node.text,
                fontSize: 11.5,
                color: hover ? Theme.text.opacity(0.92) : Theme.dim,
                lineLimit: isExpanded ? nil : 3
            )
            .frame(maxWidth: .infinity, alignment: .leading)

            if node.hasChildren && !isExpanded {
                Text("\(node.descendantCount)")
                    .font(.system(size: 9, weight: .semibold))
                    .monospacedDigit()
                    .foregroundStyle(Theme.faint)
                    .padding(.horizontal, 4)
                    .padding(.vertical, 0.5)
                    .background(Capsule().fill(Theme.field))
                    .padding(.top, 1.5)
            } else if isLongSingleText {
                LongTextDisclosureBadge(expanded: isExpanded) {
                    itemFold.toggleLongText(foldKey)
                }
                .padding(.top, 1)
            }
        }
        .padding(.vertical, 2)
        .padding(.horizontal, 4)
        .background(
            RoundedRectangle(cornerRadius: 5, style: .continuous)
                .fill(hover && canFold ? Theme.hover : .clear)
        )
        .taskRowTap(canFold: canFold, onToggleFold: toggleFold, onEdit: nil)
        .onHover { hover = $0 }
        .help(TaskRowTapHelp.label(canFold: canFold, isExpanded: isExpanded, canEdit: false))
        .contextMenu {
            Button(L.s("复制此行", "Copy line")) {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(node.text, forType: .string)
                CaptureToastHUD.shared.show(L.s("已复制", "Copied"))
            }
            EntityActionMenu.items(
                for: entitySourceText,
                model: model,
                contextFilePath: contextFilePath,
                allowWikiLinks: allowWikiLinks,
                leadingDivider: true,
                onOpenWikiLink: onOpenWikiLink
            )
        }
    }

    @ViewBuilder
    private func editableContextMenu(delegate: OutlineMutationDelegate) -> some View {
        Button(isPinned ? L.s("取消置顶", "Unpin") : L.s("置顶", "Pin")) {
            pins.toggle(pinKey)
        }
        Menu(L.s("优先级", "Priority")) {
            ForEach(TaskPriority.allCases, id: \.self) { p in
                Button {
                    delegate.onSetPriority(node, p)
                } label: {
                    if node.priority == p {
                        Label(p.label, systemImage: "checkmark")
                    } else {
                        Text(p.label)
                    }
                }
            }
            Divider()
            Button(L.s("无优先级", "None")) { delegate.onSetPriority(node, nil) }
        }
        TodoProgressMenu(currentProgress: model.todoProgress.progress(for: pinKey)) { value in
            model.todoProgress.setProgress(value, for: pinKey)
        }
        Divider()
        Menu(L.s("状态", "Status")) {
            if node.keyword != "TODO" {
                Button(L.s("设为 TODO（待办）", "Mark as TODO")) { delegate.onSetKeyword(node, "TODO") }
            }
            if node.keyword != "DOING" {
                Button(L.s("设为 DOING（进行中）", "Mark as DOING")) { delegate.onSetKeyword(node, "DOING") }
            }
            if node.keyword != "PAUSED" {
                Button(L.s("设为 PAUSED（已暂停）", "Mark as PAUSED")) { delegate.onSetKeyword(node, "PAUSED") }
            }
            Divider()
            Button(node.isDone ? L.s("恢复未完成", "Mark incomplete") : L.s("标记 DONE（已完成）", "Mark as DONE")) {
                delegate.onToggleDone(node)
            }
        }
        if let onSendToReminders = delegate.onSendToReminders {
            Menu(L.s("设定时提醒（发到提醒事项）", "Remind via Apple Reminders")) {
                ReminderSendMenuItems(
                    onSend: { dueDate in onSendToReminders(node, dueDate) },
                    onCustomTime: { showingAlarmPopover = true }
                )
            }
        }
        Button(L.s("编辑", "Edit")) {
            delegate.onBeginEdit(editID, node)
        }
        Button(L.s("复制此行", "Copy line")) {
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(node.text, forType: .string)
            CaptureToastHUD.shared.show(L.s("已复制", "Copied"))
        }
        if let onOpenSource = delegate.onOpenSource {
            Button(L.s("打开原文件", "Open source"), action: onOpenSource)
        }
        EntityActionMenu.items(
            for: entitySourceText,
            model: model,
            contextFilePath: contextFilePath,
            allowWikiLinks: allowWikiLinks,
            leadingDivider: true,
            onOpenWikiLink: onOpenWikiLink
        )
        Divider()
        Button(L.s("删除", "Delete"), role: .destructive) {
            if !node.childLines.isEmpty {
                withAnimation(.easeOut(duration: 0.14)) {
                    pendingDeleteChildCount = node.childLines.count
                }
            } else {
                delegate.onDelete(node, false) { count in
                    withAnimation(.easeOut(duration: 0.14)) {
                        pendingDeleteChildCount = count
                    }
                }
            }
        }
    }

    private func toggleFold() {
        if node.hasChildren {
            itemFold.toggleOutlineNode(taskKey: taskKey, nodeID: node.id)
        } else if isLongSingleText {
            itemFold.toggleLongText(foldKey)
        }
    }
}
