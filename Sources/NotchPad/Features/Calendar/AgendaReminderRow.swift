import SwiftUI
#if canImport(NotchPadCore)
import NotchPadCore
#endif

struct AgendaReminderRow: View {
    let model: AppModel
    let item: TodoItem
    let overdue: Bool
    let first: Bool
    let last: Bool
    let onChange: (TodoItem) -> Void

    @State private var editing = false
    @State private var draft = ""
    @State private var due = Date()
    @State private var dateOnly = false
    @State private var undated = false
    @State private var fieldID = UUID()
    @FocusState private var focused: Bool
    private var color: Color { overdue ? Theme.pink : Theme.amber }
    private var domain: String { "agenda:" + item.id }

    var body: some View {
        VStack(spacing: 3) {
            HStack(spacing: 0) {
                if let date = item.dueDate {
                    VStack(alignment: .trailing, spacing: 1) {
                        if overdue { Text(Fmt.shortMonthDay.string(from: date)).font(.system(size: 9)) }
                        Text(item.dateOnly ? L.s("当天", "Due") : Fmt.time.string(from: date))
                    }
                    .font(.system(size: 11, weight: .medium)).monospacedDigit()
                    .foregroundStyle(overdue ? color : Theme.dim)
                    .frame(width: 54, alignment: .trailing).padding(.trailing, 4)
                }
                CalendarTimelineSpine(isFirst: first, isLast: last) {
                    Button {
                        var done = item
                        done.done = true
                        close()
                        onChange(done)
                    } label: {
                        Image(systemName: "circle").font(.system(size: 14, weight: .medium))
                            .background(Circle().fill(Color.black))
                            .foregroundStyle(color).frame(width: 18, height: 28).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(L.s("完成", "Complete") + " " + item.title)
                }
                Text(item.title).lineLimit(2).multilineTextAlignment(.leading)
                    .font(.system(size: 12)).foregroundStyle(Theme.text)
                    .frame(maxWidth: .infinity, minHeight: 29, alignment: .leading)
                    .padding(.horizontal, 7)
                    .taskRowTap(canFold: false, onToggleFold: {}, onEdit: toggleEditor)
                    .help(TaskRowTapHelp.label(canFold: false, isExpanded: false, canEdit: true))
                if item.repeats { Image(systemName: "repeat").foregroundStyle(color).help(L.s("重复提醒", "Recurring reminder")) }
                Text(item.list).lineLimit(1).foregroundStyle(color).padding(.horizontal, 5).padding(.vertical, 2)
                    .background(color.opacity(0.10), in: Capsule()).frame(maxWidth: 84, alignment: .trailing)
                Button(action: toggleEditor) {
                    Label(L.s("延期", "Defer"), systemImage: "clock").foregroundStyle(Theme.dim).padding(6)
                }
                .buttonStyle(.plain)
            }
            .font(.system(size: 10))
            if editing { editor }
        }
        .onDisappear { close() }
    }

    private func toggleEditor() {
        if editing { close(); return }
        draft = item.title
        due = item.dueDate ?? Date()
        dateOnly = item.dateOnly
        undated = false
        model.makeKey()
        model.interaction.begin(domain: domain) { save in
            if save { commit() } else { close() }
        }
        editing = true
    }

    private func close() {
        guard editing else { return }
        editing = false
        model.setFieldFocused(fieldID, false)
        model.interaction.finish(domain: domain)
    }

    private func commit() {
        var next = item
        next.title = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !next.title.isEmpty else { return }
        next.dateOnly = !undated && dateOnly
        next.dueDate = undated ? nil : dateOnly ? Calendar.current.startOfDay(for: due) : due
        close()
        if next != item { onChange(next) }
    }

    private var editor: some View {
        VStack(alignment: .leading, spacing: 7) {
            TextField(L.s("提醒标题", "Reminder title"), text: $draft)
                .textFieldStyle(.plain).foregroundStyle(Theme.text).font(.system(size: 12))
                .focused($focused).onChange(of: focused) { _, value in model.setFieldFocused(fieldID, value) }
                .onSubmit(commit)
            HStack {
                ForEach(AgendaDelay.allCases, id: \.self) { delay in
                    Button(delayLabel(delay)) {
                        close()
                        onChange(delay.apply(to: item, now: Date()))
                    }
                }
                Spacer(minLength: 2)
                Button(L.s("取消", "Cancel"), action: close)
                Button(L.s("保存", "Save"), action: commit)
                    .disabled(draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
            HStack {
                Toggle(L.s("未定日期", "No date"), isOn: $undated)
                if !undated {
                    DatePicker("", selection: $due, displayedComponents: dateOnly ? .date : [.date, .hourAndMinute])
                        .labelsHidden().datePickerStyle(.field)
                    Toggle(L.s("仅日期", "Date only"), isOn: $dateOnly)
                }
            }
        }
        .font(.system(size: 11)).controlSize(.small).tint(Theme.amber)
        .padding(9).background(Theme.field, in: RoundedRectangle(cornerRadius: 9))
        .padding(.bottom, 6)
    }

    private func delayLabel(_ delay: AgendaDelay) -> String {
        let future = (item.dueDate ?? Date()) > Date() && !Calendar.current.isDateInToday(item.dueDate ?? Date())
        switch delay {
        case .hour: return L.s("推迟 1 小时", "+1 hour")
        case .day: return future ? L.s("推迟一天", "+1 day") : L.s("移至明天", "Tomorrow")
        case .morning: return future ? L.s("次日 9 点", "Next day 9am") : L.s("明早 9 点", "Tmr 9am")
        }
    }
}
