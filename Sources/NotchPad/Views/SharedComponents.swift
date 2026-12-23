import AppKit
import SwiftUI
#if canImport(NotchPadCore)
import NotchPadCore
#endif

// MARK: - 通用 SwiftUI 小部件

struct InputShell<Content: View>: View {
    var alignment: VerticalAlignment = .center
    @ViewBuilder let content: () -> Content

    var body: some View {
        HStack(alignment: alignment, spacing: 10) { content() }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .frame(minHeight: 34)
            .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Theme.field))
    }
}

struct CaptureField: View {
    let model: AppModel
    let placeholder: String
    @Binding var text: String
    var multiline = false
    var focusTick = 0
    var onFocusChange: (Bool) -> Void = { _ in }
    var onCommandSubmit: (() -> Void)? = nil
    let onSubmit: () -> Void

    @FocusState private var focused: Bool
    @State private var fieldID = UUID()

    var body: some View {
        TextField("", text: $text, prompt: Text(placeholder).foregroundColor(Theme.faint),
                  axis: multiline ? .vertical : .horizontal)
            .textFieldStyle(.plain)
            .font(.system(size: 13))
            .foregroundStyle(Theme.text)
            .lineLimit(multiline ? 4 : 1)
            .focused($focused)
            .onSubmit(onSubmit)
            .onChange(of: focused) { _, f in
                model.setFieldFocused(fieldID, f)
                model.registerCommandReturn(id: fieldID, action: f ? onCommandSubmit : nil)
                onFocusChange(f)
            }
            .onChange(of: focusTick) { _, _ in focused = true }
            .onDisappear {
                model.setFieldFocused(fieldID, false)
                model.unregisterCommandReturn(id: fieldID)
            }
    }
}

func priorityColor(_ priority: TaskPriority) -> Color {
    switch priority {
    case .a: return Theme.pink
    case .b: return Theme.amber
    case .c: return Theme.cyan
    }
}

struct WikiLinkText: View {
    let text: String
    var font: Font = .system(size: 13)
    var color: Color = Theme.text
    var strikethrough = false
    var strikethroughColor: Color = Theme.faint
    var lineLimit: Int? = 2

    var body: some View {
        Text(attributedContent)
            .lineLimit(lineLimit)
            .truncationMode(.tail)
    }

    private var attributedContent: AttributedString {
        let segments = WikiLinkParser.parse(text)
        guard !segments.isEmpty else {
            return AttributedString("")
        }
        var out = AttributedString()
        for segment in segments {
            switch segment {
            case .plain(let chunk):
                var part = AttributedString(chunk)
                part.font = font
                part.foregroundColor = color
                if strikethrough {
                    part.strikethroughStyle = Text.LineStyle(pattern: .solid, color: strikethroughColor)
                }
                out.append(part)
            case .wikiLink(let link):
                var part = AttributedString("\u{200A}\(link.displayText)\u{200A}")
                part.font = font.weight(.medium)
                part.foregroundColor = strikethrough ? Theme.violet.opacity(0.65) : Theme.violet
                part.backgroundColor = Theme.violet.opacity(strikethrough ? 0.08 : 0.16)
                part.underlineStyle = Text.LineStyle(pattern: .solid, color: Theme.violet.opacity(strikethrough ? 0.25 : 0.42))
                if strikethrough {
                    part.strikethroughStyle = Text.LineStyle(pattern: .solid, color: strikethroughColor)
                }
                out.append(part)
            }
        }
        return out
    }
}

struct SourceGate<Content: View>: View {
    enum Pane {
        case reminders, calendars, automation
        var url: URL {
            switch self {
            case .reminders:
                return URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Reminders")!
            case .calendars:
                return URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Calendars")!
            case .automation:
                return URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Automation")!
            }
        }
    }

    let state: SourceState
    let what: String
    let pane: Pane
    @ViewBuilder let content: () -> Content

    var body: some View {
        switch state {
        case .denied:
            VStack(alignment: .leading, spacing: 8) {
                Text(L.s("还没有权限读写「\(what)」。", "NotchPad doesn't have access to \(what) yet."))
                    .foregroundStyle(Theme.text)
                Text(L.s("到 系统设置 › 隐私与安全性 里，把「刘海记」的开关打开，再回来就好。",
                         "Turn NotchPad on in System Settings › Privacy & Security, then come back."))
                    .foregroundStyle(Theme.dim)
                Button(L.s("打开系统设置", "Open System Settings")) { NSWorkspace.shared.open(pane.url) }
                    .buttonStyle(.plain)
                    .foregroundStyle(Theme.cyan)
            }
            .font(.system(size: 12.5))
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(12)
        case .failed(let message):
            Text(L.s("读取「\(what)」出错：\(message)", "Couldn't read \(what): \(message)"))
                .font(.system(size: 12))
                .foregroundStyle(Theme.dim)
                .lineLimit(4)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(12)
        default:
            content()
        }
    }
}

struct Hint: View {
    let text: String

    var body: some View {
        Text(text)
            .font(.system(size: 12))
            .foregroundStyle(Theme.faint)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 12)
            .padding(.top, 10)
    }
}

struct EmptyLine: View {
    let text: String

    var body: some View {
        Text(text)
            .font(.system(size: 11.5))
            .foregroundStyle(Theme.faint)
            .padding(.leading, 34)
            .padding(.vertical, 3)
    }
}

struct SectionHeader: View {
    let title: String
    var count: String?
    let color: Color
    var first = false
    var action: (() -> Void)?

    var body: some View {
        let label = HStack(spacing: 7) {
            Text(title)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(color)
            if let count {
                Text(count)
                    .font(.system(size: 10.5, weight: .medium))
                    .monospacedDigit()
                    .foregroundStyle(Theme.faint)
            }
            Spacer()
        }
        .padding(.leading, 10)
        .padding(.top, first ? 4 : 12)
        .padding(.bottom, 3)
        .contentShape(Rectangle())

        if let action {
            Button(action: action) { label }
                .buttonStyle(.plain)
                .help(L.s("点一下，上面的输入框就加到这一段", "Click to make the input add to this section"))
        } else {
            label
        }
    }
}

struct DayRangePicker: View {
    let presets: [Int]
    @Binding var selection: Int
    let accent: Color

    var body: some View {
        HStack(spacing: 4) {
            ForEach(presets, id: \.self) { days in
                let on = selection == days
                Button { selection = days } label: {
                    Text(days == 1 ? L.s("今天", "Today") : L.s("\(days)天", "\(days)d"))
                        .font(.system(size: 10.5, weight: on ? .semibold : .regular))
                        .foregroundStyle(on ? Color.black : Theme.dim)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 2)
                        .background(Capsule().fill(on ? accent : Theme.field))
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
            }
        }
    }
}

struct ObsidianTaskRow: View {
    let task: ObsidianTask
    let accent: Color
    var showDay = false
    let onToggle: () -> Void
    let onOpen: () -> Void

    @State private var hover = false

    private var keywordColor: Color {
        switch task.keyword {
        case "DOING", "NOW": return Theme.green
        case "TOREVIEW": return Theme.cyan
        case "PAUSED", "WAITING", "SUSPENDED", "MAYBE": return Theme.amber
        case "DONE", "CANCELED", "CANCELLED", "FAILED": return Theme.faint
        default: return accent
        }
    }

    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            Button(action: onToggle) {
                ZStack {
                    Circle().strokeBorder(task.isDone ? Theme.faint : keywordColor, lineWidth: 1.3)
                    if task.isDone {
                        Image(systemName: "checkmark")
                            .font(.system(size: 7, weight: .black))
                            .foregroundStyle(Theme.dim)
                    }
                }
                .frame(width: 14, height: 14)
                .frame(width: 20, height: 18)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help(task.isDone ? L.s("写回日记：取消完成", "Mark open in diary") : L.s("写回日记：标记 DONE", "Mark DONE in diary"))

            if !task.isCheckbox && !task.isDone {
                Text(task.keyword)
                    .font(.system(size: 9.5, weight: .semibold, design: .monospaced))
                    .foregroundStyle(keywordColor)
                    .padding(.horizontal, 5)
                    .padding(.vertical, 1)
                    .background(RoundedRectangle(cornerRadius: 4, style: .continuous).fill(keywordColor.opacity(0.14)))
                    .padding(.top, 2)
            }

            WikiLinkText(
                text: task.rawTitle,
                font: .system(size: 13),
                color: task.isDone ? Theme.dim : Theme.text,
                strikethrough: task.isDone,
                strikethroughColor: Theme.dim,
                lineLimit: 2
            )
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.top, 1)
            .contentShape(Rectangle())
            .onTapGesture(perform: onOpen)
            .help(L.s("在 Obsidian 中打开 \(task.fileName)", "Open \(task.fileName) in Obsidian"))

            if showDay {
                Text(Fmt.dayLabel(task.day))
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(Theme.faint)
                    .padding(.top, 3)
            }
        }
        .padding(.vertical, 5)
        .padding(.horizontal, 6)
        .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(hover ? Theme.hover : .clear))
        .contentShape(Rectangle())
        .onHover { hover = $0 }
        .contextMenu {
            Button(task.isDone ? L.s("标记未完成", "Mark Open") : L.s("标记 DONE", "Mark DONE"), action: onToggle)
            Button(L.s("在 Obsidian 中打开", "Open in Obsidian"), action: onOpen)
        }
    }
}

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
                    Circle().strokeBorder(item.done ? Theme.faint : accent, lineWidth: 1.3)
                    if item.done {
                        Image(systemName: "checkmark")
                            .font(.system(size: 7, weight: .black))
                            .foregroundStyle(Theme.dim)
                    }
                }
                .frame(width: 14, height: 14)
                .frame(width: 20, height: 18)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help(hint ?? "")

            if reminders.editingItemID == item.id {
                EditField(reminders: reminders)
                    .padding(.top, 1)
            } else {
                WikiLinkText(
                    text: item.title,
                    font: .system(size: 13),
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

struct EditField: View {
    @ObservedObject var reminders: RemindersState
    @FocusState private var focused: Bool

    var body: some View {
        VStack(alignment: .trailing, spacing: 5) {
            TextField("", text: $reminders.editDraft, axis: .vertical)
                .textFieldStyle(.plain)
                .font(.system(size: 13))
                .foregroundStyle(Theme.text)
                .lineLimit(1...4)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 8)
                .padding(.vertical, 5)
                .background(
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .fill(Color.black.opacity(0.45))
                        .overlay(RoundedRectangle(cornerRadius: 7, style: .continuous)
                            .strokeBorder(Theme.hairline, lineWidth: 1))
                )
                .focused($focused)
                .onSubmit { reminders.endEdit(save: true) }
                .onAppear { DispatchQueue.main.async { focused = true } }

            HStack(spacing: 6) {
                Button(L.s("取消", "Cancel")) { reminders.endEdit(save: false) }
                    .buttonStyle(.plain)
                    .font(.system(size: 10.5, weight: .medium))
                    .foregroundStyle(Theme.dim)
                Button(L.s("保存", "Save")) { reminders.endEdit(save: true) }
                    .buttonStyle(.plain)
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundStyle(Color.black)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 2)
                    .background(Capsule().fill(Theme.text.opacity(0.9)))
            }
        }
    }
}

struct PinnedCard: View {
    let model: AppModel
    let spec: PinnedSpec
    let state: PinnedState?

    private let columns = [
        GridItem(.flexible(), spacing: 16, alignment: .leading),
        GridItem(.flexible(), spacing: 16, alignment: .leading),
    ]

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack(spacing: 6) {
                Text(spec.title ?? spec.heading)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(Theme.text)
                if let list = state?.list, let label = list.monthLabel {
                    Text(list.isStale ? L.s("\(label) · 该更新了", "\(label) · time to update") : label)
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundStyle(list.isStale ? Theme.amber : Theme.faint)
                }
                Spacer()
                Button { model.openPinned(spec) } label: {
                    Image(systemName: "arrow.up.right")
                        .font(.system(size: 9, weight: .bold))
                        .foregroundStyle(Theme.faint)
                        .frame(width: 18, height: 14)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help(L.s("打开这个文件", "Open this file"))
            }

            if let items = state?.list?.items, !items.isEmpty {
                LazyVGrid(columns: columns, alignment: .leading, spacing: 5) {
                    ForEach(items) { PinnedCell(item: $0) }
                }
            } else {
                let name = (spec.path as NSString).lastPathComponent
                Text(state?.error ?? L.s("在 \(name) 里写一节「## \(spec.heading)」，就会显示在这里。",
                                         "Add a “## \(spec.heading)” section to \(name) to show it here."))
                    .font(.system(size: 11.5))
                    .foregroundStyle(Theme.faint)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(Theme.hairline, lineWidth: 1))
    }
}

struct PinnedCell: View {
    let item: PinnedItem

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            if let tag = item.tag {
                Text(tag)
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(Theme.dim)
                    .lineLimit(1)
                    .frame(width: L.zh ? 24 : 50, alignment: .leading)
            }
            WikiLinkText(
                text: item.text,
                font: .system(size: 12),
                color: item.done ? Theme.faint : Theme.text.opacity(0.88),
                strikethrough: item.done,
                strikethroughColor: Theme.faint,
                lineLimit: 1
            )
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .help(item.text)
    }
}
