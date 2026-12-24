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
    let isPinned: Bool
    let accent: Color
    let showObsidianDay: Bool
    let onToggleDone: () -> Void
    let onTogglePin: () -> Void
    let onSetPriority: (TaskPriority?) -> Void
    let onBeginEdit: () -> Void
    let onOpenSource: (() -> Void)?
    let onOpenWikiLink: (WikiLink) -> Void
    let onDelete: (_ includeChildren: Bool, _ onNeedsChildrenConfirm: ((Int) -> Void)?) -> Void

    @State private var hover = false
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
                    onOpenWikiLink: onOpenWikiLink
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
                VStack(alignment: .leading, spacing: 5) {
                    rowBody
                    if let count = pendingDeleteChildCount {
                        HStack(spacing: 7) {
                            Image(systemName: "exclamationmark.triangle.fill")
                                .font(.system(size: 10))
                                .foregroundStyle(Theme.amber)
                            Text(L.s("含 \(count) 行子项，连同删除？", "Delete with \(count) child line(s)?"))
                                .font(.system(size: 11))
                                .foregroundStyle(Theme.text.opacity(0.9))
                            Spacer()
                            Button(L.s("取消", "Cancel")) {
                                pendingDeleteChildCount = nil
                            }
                            .buttonStyle(.plain)
                            .font(.system(size: 10.5, weight: .medium))
                            .foregroundStyle(Theme.dim)
                            Button(L.s("确认", "Confirm")) {
                                pendingDeleteChildCount = nil
                                onDelete(true, nil)
                            }
                            .buttonStyle(.plain)
                            .font(.system(size: 10.5, weight: .semibold))
                            .foregroundStyle(Color.black)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 2)
                            .background(Capsule().fill(Theme.pink))
                        }
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(Theme.pink.opacity(0.10)))
                    }
                }
                .padding(.vertical, 5)
                .padding(.horizontal, 7)
                .background(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(hover ? Theme.hover : (isPinned ? Theme.amber.opacity(0.05) : .clear))
                        .overlay(
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .strokeBorder(Theme.amber.opacity(isPinned ? 0.22 : 0), lineWidth: 1)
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

            WikiLinkText(
                text: entry.richTitle,
                font: .system(size: 13, weight: isPinned ? .medium : .regular),
                color: Theme.text,
                lineLimit: 2
            )
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.top, 1)
            .contentShape(Rectangle())
            .onTapGesture(perform: onBeginEdit)
            .help(L.s("点击编辑条目", "Click to edit"))

            if hover {
                HStack(spacing: 3) {
                    if !isPinned {
                        Button(action: onTogglePin) {
                            Image(systemName: "pin")
                                .font(.system(size: 9.5, weight: .medium))
                                .foregroundStyle(Theme.dim)
                                .frame(width: 18, height: 18)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .help(L.s("置顶", "Pin"))
                    }
                    if entry.priority == nil {
                        Button { onSetPriority(.a) } label: {
                            Text("A")
                                .font(.system(size: 9.5, weight: .bold, design: .monospaced))
                                .foregroundStyle(Theme.pink.opacity(0.85))
                                .frame(width: 17, height: 16)
                                .background(RoundedRectangle(cornerRadius: 4, style: .continuous).fill(Theme.pink.opacity(0.12)))
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .help(L.s("设为优先级 A", "Set priority A"))
                    }
                    Button(action: onBeginEdit) {
                        Image(systemName: "pencil")
                            .font(.system(size: 9.5, weight: .medium))
                            .foregroundStyle(Theme.dim)
                            .frame(width: 18, height: 18)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .help(L.s("编辑", "Edit"))

                    if let onOpenSource {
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
        Divider()
        Button(L.s("编辑", "Edit"), action: onBeginEdit)
        if let onOpenSource {
            Button(L.s("在 Obsidian 中打开", "Open in Obsidian"), action: onOpenSource)
        }
        if entryIsObsidian && !wikiLinks.isEmpty {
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
