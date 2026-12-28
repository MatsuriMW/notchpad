import SwiftUI

struct MoveTarget: Identifiable {
    let id: Int
    let color: Color
    let title: String
    let action: () -> Void
}

struct TodoRow<M: View>: View {
    @ObservedObject var reminders: RemindersState
    let item: TodoItem
    let accent: Color
    let toggle: () -> Void
    var hint: String?
    var moves: [MoveTarget] = []
    @ViewBuilder let menu: () -> M

    @State private var hover = false

    var body: some View {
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

            if reminders.editingItemID == item.id {
                EditField(
                    text: $reminders.editDraft,
                    onCancel: { reminders.endEdit(save: false) },
                    onSave: { reminders.endEdit(save: true) }
                )
                .padding(.top, 1)
            } else {
                RichEntityText(
                    text: item.title,
                    fontSize: 13,
                    color: item.done ? Theme.dim : Theme.text,
                    strikethrough: item.done,
                    strikethroughColor: Theme.dim,
                    lineLimit: 2
                )
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.top, 1)
                .overlay(TitleHitArea(text: item.title,
                                      onClick: { reminders.beginEdit(item) },
                                      onDragStart: { reminders.titleDragActive = true; reminders.beginDrag(item) },
                                      onDragEnd: { reminders.clearDrag() }))
            }

            if !moves.isEmpty {
                let show = hover && reminders.editingItemID != item.id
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
        .padding(.horizontal, 6)
        .background(RoundedRectangle(cornerRadius: 7, style: .continuous)
            .fill(reminders.editingItemID == item.id ? Theme.field : (hover ? Theme.hover : .clear)))
        .contentShape(Rectangle())
        .onHover { hover = $0 }
        .contextMenu { menu() }
    }
}
