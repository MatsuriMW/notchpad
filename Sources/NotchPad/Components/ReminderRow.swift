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
    @ObservedObject var fold: FoldState
    let item: TodoItem
    let accent: Color
    let toggle: () -> Void
    var hint: String?
    var moves: [MoveTarget] = []
    @ViewBuilder let menu: () -> M

    @State private var hover = false

    private var isLongText: Bool {
        OutlineMarkdownFormatter.isLongSingleBlock(item.title)
    }

    private var isExpanded: Bool {
        isLongText && fold.isLongTextExpanded(item.pinKey)
    }

    var body: some View {
        if reminders.editingItemID == item.id {
            ItemEditorCard(
                model: model,
                sourceLabel: "\(L.s("提醒", "Reminder")) · \(item.list)",
                sourceColor: accent,
                accent: accent,
                source: .reminder,
                childLineCount: 0,
                isPinned: model.pins.isPinned(item.pinKey),
                priority: item.priority,
                draft: $reminders.editDraft,
                onSave: { reminders.endEdit(save: true) },
                onCancel: { reminders.endEdit(save: false) },
                onDelete: { _ in reminders.delete(item) },
                onSetPriority: { p in reminders.setPriority(item, to: p) },
                dueDate: item.dueDate,
                dateOnly: item.dateOnly,
                onSetDueDate: { date in reminders.setDueDate(item, to: date) },
                onOpenWikiLink: model.diarySource.isObsidian ? { link in model.openObsidianWikiLink(link) } : nil
            )
        } else {
            HStack(alignment: .top, spacing: 8) {
                Button(action: toggle) {
                    ZStack {
                        if item.done {
                            Circle()
                                .fill(Theme.taskDone.opacity(0.14))
                                .overlay(Circle().strokeBorder(Theme.taskDone.opacity(0.75), lineWidth: 1.3))
                            Image(systemName: "checkmark")
                                .font(.system(size: 7, weight: .black))
                                .foregroundStyle(Theme.taskDone)
                        } else {
                            Circle().strokeBorder(accent, lineWidth: 1.3)
                        }
                    }
                    .frame(width: 14, height: 14)
                    .frame(width: 20, height: 18)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help(hint ?? "")

                RichEntityText(
                    text: item.title,
                    fontSize: 13,
                    color: item.done ? Theme.dim : Theme.text,
                    strikethrough: item.done,
                    strikethroughColor: Theme.dim,
                    lineLimit: isExpanded ? nil : 2
                )
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.top, 1)
                .overlay(TitleHitArea(text: item.title,
                                      onClick: { reminders.beginEdit(item) },
                                      onDragStart: { reminders.titleDragActive = true; reminders.beginDrag(item) },
                                      onDragEnd: { reminders.clearDrag() }))

                if let dueDate = item.dueDate, !item.done {
                    ReminderDueBadge(dueDate: dueDate, dateOnly: item.dateOnly) { next in
                        reminders.setDueDate(item, to: next)
                    }
                    .padding(.top, 2)
                }

                if isLongText {
                    LongTextDisclosureBadge(expanded: isExpanded) {
                        fold.toggleLongText(item.pinKey)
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
            .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(hover ? Theme.hover : .clear))
            .contentShape(Rectangle())
            .onHover { hover = $0 }
            .contextMenu { menu() }
        }
    }
}
