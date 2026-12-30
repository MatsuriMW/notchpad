import SwiftUI
#if canImport(NotchPadCore)
import NotchPadCore
#endif

struct FilePipelineRow<M: View>: View {
    let model: AppModel
    @ObservedObject var store: MarkdownPipelineState
    @ObservedObject var pins: PinState
    let fold: FoldState
    let item: MarkdownPipelineItem
    let accent: Color
    let spec: TabSpec
    let showDoneToggle: Bool
    let toggle: () -> Void
    var hint: String?
    var stageBadge: String? = nil
    var stageColor: Color? = nil
    var onOpenSource: () -> Void
    @ViewBuilder let menu: () -> M

    @State private var hover = false
    @State private var progressHandleHover = false
    @State private var progressHandleDragging = false
    @State private var pendingDeleteChildCount: Int?
    @State private var showingAlarmPopover = false

    private var pinKey: String { "pipe:\(item.filePath)|\(item.stableKey)" }
    private var expandedKey: String { "pipe:\(item.filePath)|\(item.stableKey)" }

    private var isPinned: Bool {
        pins.isPinned(pinKey)
    }

    private var isTagMode: Bool { spec.resolvedPipelineMode == .tags }
    private var displayTitle: String { isTagMode ? item.displayTitleWithoutTags : item.rawTitle }
    private var actionTitle: String { isTagMode ? item.plainTitleWithoutTags : item.title }
    private var ringColor: Color { stageColor ?? accent }

    private var isLongSingleText: Bool {
        item.childLineCount == 0 && OutlineMarkdownFormatter.isLongSingleBlock(displayTitle)
    }

    private var isTitleExpanded: Bool {
        if item.childLineCount > 0 {
            return fold.isChildrenExpanded(expandedKey)
        }
        return isLongSingleText && fold.isLongTextExpanded(expandedKey)
    }

    var body: some View {
        ItemFoldScope(itemFold: fold.itemFold) { itemFold in
            rowContainer(itemFold: itemFold)
        }
    }

    @ViewBuilder
    private func rowContainer(itemFold: ItemFoldState) -> some View {
        let isEditing = store.editingItemID == item.id
        let childrenExpanded = !item.childLines.isEmpty && itemFold.isChildrenExpanded(expandedKey)
        let isTitleExpanded = item.childLineCount > 0
            ? childrenExpanded
            : (isLongSingleText && itemFold.isLongTextExpanded(expandedKey))

        if isEditing {
            ItemEditorCard(
                model: model,
                sourceLabel: "\((item.filePath as NSString).lastPathComponent)",
                sourceColor: accent,
                accent: accent,
                source: .pipelineFile,
                childLineCount: item.childLineCount,
                isPinned: isPinned,
                priority: nil,
                draft: $store.editDraft,
                onSave: { store.endEdit(save: true, spec: spec) },
                onCancel: { store.endEdit(save: false, spec: spec) },
                onDelete: { _ in store.delete(item, spec: spec) },
                onTogglePin: { pins.toggle(pinKey) },
                onSendToReminders: { dueDate in
                    model.sendImportantToReminders(title: actionTitle, priority: nil, dueDate: dueDate)
                },
                onOpenSource: onOpenSource,
                onOpenWikiLink: model.diarySource.isObsidian ? { link in model.openObsidianWikiLink(link) } : nil,
                contextFilePath: item.filePath
            )
        } else {
            TodoRowProgressContainer(
                pinKey: pinKey,
                todoProgress: model.todoProgress,
                isPinned: isPinned,
                isHovered: hover,
                activeColor: ringColor,
                handleEnabled: pendingDeleteChildCount == nil,
                cornerRadius: 7,
                isHandleHovered: $progressHandleHover,
                isDragging: $progressHandleDragging
            ) {
                VStack(alignment: .leading, spacing: 5) {
                    HStack(alignment: .top, spacing: 7) {
                        if showDoneToggle {
                            TaskStatusButton(
                                isDone: item.isDone,
                                color: item.isDone ? Theme.taskDone : ringColor,
                                helpText: hint ?? "",
                                action: toggle
                            )
                        } else {
                            Circle()
                                .fill(ringColor.opacity(0.65))
                                .frame(width: 5, height: 5)
                                .frame(width: 14, height: 18)
                                .padding(.top, 1)
                        }

                        if isPinned {
                            TaskPinButton { pins.toggle(pinKey) }
                        }

                        RichEntityText(
                            text: displayTitle,
                            fontSize: 13,
                            weight: isPinned ? .medium : .regular,
                            color: item.isDone ? Theme.dim : Theme.text,
                            strikethrough: item.isDone,
                            strikethroughColor: Theme.dim,
                            lineLimit: isTitleExpanded ? nil : 2
                        )
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.top, 1)
                        .overlay(TitleHitArea(
                            text: actionTitle,
                            onClick: (item.childLineCount > 0 || isLongSingleText) ? {
                                if item.childLineCount > 0 {
                                    itemFold.toggleChildren(expandedKey)
                                } else if isLongSingleText {
                                    itemFold.toggleLongText(expandedKey)
                                }
                            } : nil,
                            onDoubleClick: { store.beginEdit(item, spec: spec) },
                            onDragStart: { store.titleDragActive = true; store.beginDrag(item) },
                            onDragEnd: { store.clearDrag() }
                        ))
                        .help(TaskRowTapHelp.label(
                            canFold: item.childLineCount > 0 || isLongSingleText,
                            isExpanded: isTitleExpanded,
                            canEdit: true
                        ))

                        TodoRowProgressBadgeSlot(
                            pinKey: pinKey,
                            todoProgress: model.todoProgress,
                            activeColor: ringColor,
                            isDragging: progressHandleDragging
                        )
                        .padding(.top, 1.5)

                        if let stageBadge, !stageBadge.isEmpty {
                            Text(stageBadge)
                                .font(.system(size: 9, weight: .medium))
                                .foregroundStyle(ringColor.opacity(0.92))
                                .padding(.horizontal, 5.5)
                                .padding(.vertical, 1.5)
                                .background(Capsule().fill(ringColor.opacity(0.14)))
                                .fixedSize()
                                .padding(.top, 2)
                        }

                        if item.childLineCount > 0 {
                            ChildLinesDisclosureBadge(
                                count: item.childLineCount,
                                expanded: childrenExpanded
                            ) {
                                itemFold.toggleChildren(expandedKey)
                            }
                            .padding(.top, 2)
                        } else if isLongSingleText {
                            LongTextDisclosureBadge(expanded: itemFold.isLongTextExpanded(expandedKey)) {
                                itemFold.toggleLongText(expandedKey)
                            }
                            .padding(.top, 2)
                        }

                        if hover {
                            Button {
                                model.recordingCue.start(.from(item, stripTags: isTagMode), spec: spec)
                            } label: {
                                Image(systemName: "text.viewfinder")
                                    .font(.system(size: 9.5, weight: .semibold))
                                    .foregroundStyle(Theme.dim)
                                    .frame(width: 18, height: 18)
                                    .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .help(L.s("打开提词聚焦条", "Open Focus Cue Strip"))

                            Button(action: onOpenSource) {
                                Image(systemName: "arrow.up.right")
                                    .font(.system(size: 9, weight: .bold))
                                    .foregroundStyle(accent.opacity(0.85))
                                    .frame(width: 18, height: 18)
                                    .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .help(L.s("打开绑定文件", "Open bound file"))
                        }
                    }

                    if childrenExpanded {
                        OutlineTreeView(
                            taskKey: expandedKey,
                            rawChildLines: item.childLines,
                            fold: fold,
                            model: model,
                            contextFilePath: item.filePath,
                            allowWikiLinks: model.diarySource.isObsidian,
                            leadingPadding: showDoneToggle ? 28 : 22,
                            onOpenWikiLink: model.diarySource.isObsidian ? { link in model.openObsidianWikiLink(link) } : nil,
                            delegate: .forPipelineItem(
                                parent: item,
                                taskKey: expandedKey,
                                model: model,
                                store: store,
                                spec: spec,
                                sourceColor: accent,
                                onOpenSource: onOpenSource
                            )
                        )
                    }

                    if let count = pendingDeleteChildCount {
                        ChildDeleteConfirmBar(
                            childCount: count,
                            onCancel: { pendingDeleteChildCount = nil },
                            onConfirm: {
                                pendingDeleteChildCount = nil
                                store.delete(item, spec: spec)
                            }
                        )
                    }
                }
                .padding(.vertical, 5)
                .padding(.horizontal, 7)
            }
            .contentShape(Rectangle())
            .onHover { hover = $0 }
            .contextMenu {
                Button(isPinned ? L.s("取消置顶", "Unpin") : L.s("置顶", "Pin")) {
                    pins.toggle(pinKey)
                }
                TodoProgressMenu(currentProgress: model.todoProgress.progress(for: pinKey)) { value in
                    model.todoProgress.setProgress(value, for: pinKey)
                }
                Button(L.s("编辑", "Edit")) {
                    store.beginEdit(item, spec: spec)
                }
                Button(L.s("提词聚焦", "Focus Cue")) {
                    model.recordingCue.start(.from(item, stripTags: isTagMode), spec: spec)
                }
                Divider()
                Button(L.s("转为今日 TODO", "Move to Today's TODO")) {
                    model.convertIdeaToDiary(rawOutline: item.fullOutlineText, keyword: "TODO")
                }
                Button(L.s("转为今日 DOING", "Move to Today's DOING")) {
                    model.convertIdeaToDiary(rawOutline: item.fullOutlineText, keyword: "DOING")
                }
                if model.diarySource.isObsidian {
                    Button(L.s("生成独立笔记…", "Promote to Note…")) {
                        model.promoteIdeaToTopicNote(title: displayTitle, childLines: item.childLines, item: item, spec: spec)
                    }
                }
                Menu(L.s("设定时提醒（发到提醒事项）", "Remind via Apple Reminders")) {
                    ReminderSendMenuItems(
                        onSend: { dueDate in
                            model.sendImportantToReminders(title: actionTitle, priority: nil, dueDate: dueDate)
                        },
                        onCustomTime: { showingAlarmPopover = true }
                    )
                }
                Divider()
                menu()
                Divider()
                Button(L.s("删除", "Delete"), role: .destructive) {
                    if item.childLineCount > 0 {
                        withAnimation(.easeOut(duration: 0.14)) {
                            pendingDeleteChildCount = item.childLineCount
                        }
                    } else {
                        store.delete(item, spec: spec)
                    }
                }
            }
            .reminderSchedule(isPresented: $showingAlarmPopover, model: model) { dueDate in
                model.sendImportantToReminders(title: actionTitle, priority: nil, dueDate: dueDate)
            }
        }
    }
}
