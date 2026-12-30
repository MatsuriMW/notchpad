import SwiftUI
#if canImport(NotchPadCore)
import NotchPadCore
#endif

struct MoveTarget: Identifiable {
    let id: Int
    let color: Color
    let title: String
    let action: () -> Void
}

struct TodoRow<M: View>: View {
    let model: AppModel
    @ObservedObject var reminders: RemindersState
    let fold: FoldState
    @ObservedObject var pins: PinState
    let item: TodoItem
    let accent: Color
    let toggle: () -> Void
    var hint: String?
    var moves: [MoveTarget] = []
    @ViewBuilder let menu: () -> M

    @State private var hover = false
    @State private var progressHandleHover = false
    @State private var progressHandleDragging = false

    private var isLongText: Bool {
        OutlineMarkdownFormatter.isLongSingleBlock(item.title)
    }

    private var isPinned: Bool {
        pins.isPinned(item.pinKey)
    }

    var body: some View {
        ItemFoldScope(itemFold: fold.itemFold) { itemFold in
            rowContainer(itemFold: itemFold)
        }
    }

    private func rowContainer(itemFold: ItemFoldState) -> some View {
        let isExpanded = isLongText && itemFold.isLongTextExpanded(item.pinKey)
        return Group {
        if reminders.editingItemID == item.id {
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
                onDelete: { _ in reminders.delete(item) },
                onTogglePin: { pins.toggle(item.pinKey) },
                onSetPriority: { p in reminders.setPriority(item, to: p) },
                dueDate: item.dueDate, dateOnly: item.dateOnly,
                onSetDueDate: { date in reminders.setDueDate(item, to: date) },
                onOpenWikiLink: model.diarySource.isObsidian ? { link in model.openObsidianWikiLink(link) } : nil
            )
        } else {
            TodoRowProgressContainer(
                pinKey: item.pinKey,
                todoProgress: model.todoProgress,
                isPinned: isPinned,
                isHovered: hover,
                activeColor: item.done ? Theme.taskDone : accent,
                cornerRadius: 7,
                isHandleHovered: $progressHandleHover,
                isDragging: $progressHandleDragging
            ) {
                HStack(alignment: .top, spacing: 8) {
                    TaskStatusButton(
                        isDone: item.done,
                        color: item.done ? Theme.taskDone : accent,
                        helpText: hint ?? "",
                        action: toggle
                    )

                    if isPinned {
                        TaskPinButton { pins.toggle(item.pinKey) }
                    }

                    if let priority = item.priority, !item.done {
                        TaskPriorityBadgeButton(priority: priority) { next in
                            reminders.setPriority(item, to: next)
                        }
                    }

                    RichEntityText(
                        text: item.title,
                        fontSize: 13,
                        weight: isPinned ? .medium : .regular,
                        color: item.done ? Theme.dim : Theme.text,
                        strikethrough: item.done,
                        strikethroughColor: Theme.dim,
                        lineLimit: isExpanded ? nil : 2
                    )
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.top, 1)
                    .overlay(TitleHitArea(
                        text: item.title,
                        onClick: isLongText ? {
                            itemFold.toggleLongText(item.pinKey)
                        } : nil,
                        onDoubleClick: { reminders.beginEdit(item) },
                        onDragStart: { reminders.titleDragActive = true; reminders.beginDrag(item) },
                        onDragEnd: { reminders.clearDrag() }
                    ))
                    .help(TaskRowTapHelp.label(canFold: isLongText, isExpanded: isExpanded, canEdit: true))

                    TodoRowProgressBadgeSlot(
                        pinKey: item.pinKey,
                        todoProgress: model.todoProgress,
                        activeColor: item.done ? Theme.taskDone : accent,
                        isDragging: progressHandleDragging
                    )
                    .padding(.top, 1.5)

                    if let dueDate = item.dueDate, !item.done {
                        ReminderDueBadge(dueDate: dueDate, dateOnly: item.dateOnly) { next in
                            reminders.setDueDate(item, to: next)
                        }
                        .padding(.top, 2)
                    }

                    if isLongText {
                        LongTextDisclosureBadge(expanded: isExpanded) {
                            itemFold.toggleLongText(item.pinKey)
                        }
                        .padding(.top, 2)
                    }

                    if !moves.isEmpty {
                        let show = hover
                        HStack(spacing: 2) {
                            ForEach(moves) { m in
                                Button(action: m.action) {
                                    Circle().fill(m.color).frame(width: 8, height: 8)
                                        .frame(width: 18, height: 18)
                                        .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                                .help("移到「\(m.title)」")
                            }
                        }
                        .opacity(show ? 1 : 0)
                        .allowsHitTesting(show)
                    }
                }
                .padding(.vertical, 5)
                .padding(.horizontal, 7)
            }
            .contentShape(Rectangle())
            .onHover { hover = $0 }
            .contextMenu {
                Button(isPinned ? L.s("取消置顶", "Unpin") : L.s("置顶", "Pin")) {
                    pins.toggle(item.pinKey)
                }
                Menu(L.s("优先级", "Priority")) {
                    ForEach(TaskPriority.allCases, id: \.self) { p in
                        Button {
                            reminders.setPriority(item, to: p)
                        } label: {
                            if item.priority == p {
                                Label(p.label, systemImage: "checkmark")
                            } else {
                                Text(p.label)
                            }
                        }
                    }
                    Divider()
                    Button(L.s("无优先级", "None")) { reminders.setPriority(item, to: nil) }
                }
                TodoProgressMenu(currentProgress: model.todoProgress.progress(for: item.pinKey)) { value in
                    model.todoProgress.setProgress(value, for: item.pinKey)
                }
                Button(L.s("编辑", "Edit")) { reminders.beginEdit(item) }
                Divider()
                menu()
            }
        }
        }
    }
}
