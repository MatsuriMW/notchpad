import SwiftUI
#if canImport(NotchPadCore)
import NotchPadCore
#endif

/// Natural-language inline event capture bar for `CalendarTabView`, with collapsible option chips.
struct CalendarQuickInput: View {
    let model: AppModel
    @ObservedObject var calendar: CalendarState
    let writableCalendars: [CalendarSourceInfo]
    let accent: Color
    let now: Date
    let reminderList: String?
    let addedReminder: (TodoItem) -> Void
    let addedEvent: (CalendarEvent) -> Void

    @State private var preferReminder = true
    @State private var noDate = false
    @State private var chosenTime: Date?
    @State private var saving = false

    @State private var draft = ""
    @State private var editorHeight: CGFloat = 20
    @State private var focused = false
    @State private var dayOffset = 0
    @State private var durationMinutes = 60
    @State private var forceAllDay = false
    @State private var targetCalendarID: String?
    @StateObject private var feedback = CaptureFeedbackState()

    private var isReminder: Bool {
        reminderList != nil && (preferReminder || writableCalendars.isEmpty)
    }

    private var targetCalendar: CalendarSourceInfo? {
        if let selectedFilter = calendar.selectedCalendarID,
           let matched = writableCalendars.first(where: { $0.id == selectedFilter }) {
            return matched
        }
        if let targetCalendarID,
           let matched = writableCalendars.first(where: { $0.id == targetCalendarID }) {
            return matched
        }
        return writableCalendars.first
    }

    private var targetColor: Color {
        if isReminder { return Theme.amber }
        return targetCalendar.map { Theme.accentColor(hex: $0.colorHex, fallback: accent) } ?? accent
    }

    private var parsedDraft: CalendarEventDraft? {
        guard let parsed = CalendarQuickParser.parse(
            draft,
            defaultDayOffset: dayOffset,
            defaultDurationMinutes: durationMinutes,
            forceAllDay: forceAllDay,
            now: now
        ) else { return nil }
        guard let chosenTime, !parsed.hasExplicitTime, !parsed.isAllDay else { return parsed }
        let cal = Calendar.current
        let day = parsed.hasExplicitDate ? parsed.startDate : cal.date(byAdding: .day, value: dayOffset, to: now) ?? now
        guard let start = cal.date(bySettingHour: cal.component(.hour, from: chosenTime),
                                   minute: cal.component(.minute, from: chosenTime), second: 0, of: day) else { return nil }
        return CalendarEventDraft(title: parsed.title, startDate: start, endDate: start.addingTimeInterval(Double(durationMinutes * 60)),
            isAllDay: false, hasExplicitTime: parsed.hasExplicitTime, hasExplicitDate: parsed.hasExplicitDate, hasExplicitDuration: false)
    }

    private func effectiveNoDate(for parsed: CalendarEventDraft) -> Bool {
        noDate && !(parsed.hasExplicitDate || parsed.hasExplicitTime)
    }

    private var hasDraft: Bool {
        !draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private var showOptions: Bool {
        focused || hasDraft
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            InputShell {
                Button {
                    preferReminder = !isReminder
                    forceAllDay = false
                    noDate = false
                    feedback.cancel()
                } label: {
                    HStack(spacing: 4) {
                        Circle().fill(targetColor).frame(width: 6, height: 6)
                        Text(isReminder ? L.s("提醒", "Reminder") : L.s("日历", "Event"))
                        if reminderList != nil && !writableCalendars.isEmpty { Image(systemName: "chevron.down") }
                    }
                    .font(.system(size: 10.5, weight: .medium)).foregroundStyle(targetColor)
                }
                .buttonStyle(.plain)
                .disabled(reminderList == nil || writableCalendars.isEmpty)

                OutlineCaptureEditor(
                    model: model,
                    text: $draft,
                    measuredHeight: $editorHeight,
                    placeholder: isReminder ? L.s("添加提醒，如 明天 14:00 提交评审材料", "Add reminder, e.g. tmr 14:00 Send slides") : L.s("加日程（如 14:30 开会 / 明天 10点-11点半 评审），回车保存",
                                     "Add event (e.g. 14:30 Sync / tmr 10:00-11:30 Review)"),
                    mode: .singleLineReturnSubmit,
                    allowShiftReturnNewline: false,
                    minHeight: 20,
                    maxHeight: 56,
                    onFocusChange: { focused = $0 },
                    primaryMenuTitle: isReminder ? L.s("添加提醒", "Add Reminder") : L.s("添加日程", "Add Event"),
                    onPrimarySubmit: submit,
                    onSecondarySubmit: submit
                )
                .frame(height: max(20, min(editorHeight, 56)))

                if let parsed = parsedDraft {
                    Text(previewLabel(for: parsed))
                        .font(.system(size: 9.5, weight: .medium, design: .monospaced))
                        .monospacedDigit()
                        .foregroundStyle(targetColor.opacity(0.95))
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(Capsule().fill(targetColor.opacity(0.12)))
                        .lineLimit(1)
                        .fixedSize()

                    Button(action: submit) {
                        KeycapBadge(
                            text: L.s("⏎ 添加", "⏎ Add"),
                            color: targetColor,
                            border: targetColor.opacity(0.32),
                            pill: true,
                            compact: true,
                            tracking: 0.4
                        )
                        .contentShape(Capsule())
                    }
                    .buttonStyle(.plain)
                }
            }

            if showOptions {
                optionsStrip
                    .transition(.opacity)
            }

            CaptureFeedbackRow(state: feedback)
        }
        .disabled(saving)
        .onChange(of: calendar.agendaSource) { _, source in
            preferReminder = source != .events
            noDate = false
            forceAllDay = false
        }
    }

    private var optionsStrip: some View {
        VStack(alignment: .leading, spacing: 4) {
        HStack(spacing: 5) {
            let parsed = parsedDraft
            let explicitDate = parsed?.hasExplicitDate ?? false
            let explicitDuration = parsed?.hasExplicitDuration ?? false
            let effectiveAllDay = parsed?.isAllDay ?? forceAllDay

            ForEach([(0, L.s("今天", "Today")), (1, L.s("明天", "Tmr")), (2, L.s("后天", "+2d"))], id: \.0) { offset, label in
                let on = !explicitDate && !noDate && dayOffset == offset
                optionChip(label: label, selected: on, color: accent) {
                    dayOffset = offset
                    noDate = false
                }
                .opacity(explicitDate ? 0.45 : 1)
            }

            optionChip(label: isReminder ? L.s("仅日期", "Date only") : L.s("全天", "All-day"), selected: effectiveAllDay, color: targetColor) {
                forceAllDay.toggle()
                noDate = false
            }

            if isReminder {
                optionChip(label: L.s("未定", "No date"), selected: noDate, color: targetColor) {
                    noDate.toggle()
                    forceAllDay = false
                }
            } else if !effectiveAllDay && !explicitDuration {
                Divider().frame(height: 11).overlay(Theme.hairline)
                ForEach([(30, "30m"), (60, "1h"), (120, "2h")], id: \.0) { mins, label in
                    optionChip(label: label, selected: durationMinutes == mins, color: accent) {
                        durationMinutes = mins
                    }
                }
            }

            Spacer(minLength: 4)
            if isReminder {
                Text(reminderList ?? "").font(.system(size: 10)).foregroundStyle(Theme.dim).lineLimit(1)
            } else if let targetCalendar {
                targetCalendarControl(targetCalendar)
            }
        }
        HStack(spacing: 8) {
            if !noDate {
                DatePicker("", selection: Binding(get: {
                    parsedDraft?.startDate ?? chosenTime ?? CalendarQuickParser.defaultStartDate(dayOffset: dayOffset, now: now)
                }, set: { value in
                    let cal = Calendar.current
                    dayOffset = max(0, cal.dateComponents([.day], from: cal.startOfDay(for: now), to: cal.startOfDay(for: value)).day ?? 0)
                    chosenTime = value
                }), in: Calendar.current.startOfDay(for: now)...,
                    displayedComponents: (parsedDraft?.isAllDay ?? forceAllDay) ? .date : [.date, .hourAndMinute])
                .datePickerStyle(.field).labelsHidden().controlSize(.small)
                .disabled(parsedDraft?.hasExplicitDate == true || parsedDraft?.hasExplicitTime == true)
            }
            Spacer()
            Button(L.s("取消", "Cancel")) { clearDraft() }
                .buttonStyle(.plain).font(.system(size: 11)).foregroundStyle(Theme.dim)
        }
        }
        .padding(.horizontal, 6)
    }

    @ViewBuilder
    private func targetCalendarControl(_ targetCalendar: CalendarSourceInfo) -> some View {
        if writableCalendars.count >= 2 {
            Menu {
                ForEach(writableCalendars) { cal in
                    Button {
                        targetCalendarID = cal.id
                    } label: {
                        if cal.id == targetCalendar.id {
                            Label(cal.title, systemImage: "checkmark")
                        } else {
                            Text(cal.title)
                        }
                    }
                }
            } label: {
                HStack(spacing: 4) {
                    Circle().fill(targetColor).frame(width: 5.5, height: 5.5)
                    Text(targetCalendar.title).lineLimit(1)
                    Image(systemName: "chevron.down")
                        .font(.system(size: 7.5, weight: .bold))
                        .foregroundStyle(Theme.faint)
                }
                .font(.system(size: 10, weight: .medium))
                .foregroundStyle(Theme.text.opacity(0.85))
                .padding(.horizontal, 6.5)
                .padding(.vertical, 2)
                .background(Capsule().fill(Theme.field))
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize()
        } else {
            HStack(spacing: 4) {
                Circle().fill(targetColor).frame(width: 5.5, height: 5.5)
                Text(targetCalendar.title).lineLimit(1)
            }
            .font(.system(size: 10, weight: .medium))
            .foregroundStyle(Theme.dim)
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
        }
    }

    private func optionChip(label: String, selected: Bool, color: Color, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(label)
                .font(.system(size: 10, weight: selected ? .semibold : .regular))
                .foregroundStyle(selected ? Color.black : Theme.dim)
                .padding(.horizontal, 6.5)
                .padding(.vertical, 2)
                .background(Capsule().fill(selected ? color : Theme.field))
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
    }

    private func previewLabel(for parsed: CalendarEventDraft) -> String {
        let dayText = Fmt.dayLabel(parsed.startDate, boundary: .midnight, now: now)
        if isReminder {
            if effectiveNoDate(for: parsed) { return L.s("未定日期", "No date") }
            return parsed.isAllDay ? dayText : dayText + " " + Fmt.time.string(from: parsed.startDate)
        }
        if parsed.isAllDay {
            return L.s("全天 · \(dayText)", "All-day · \(dayText)")
        }
        let s = Fmt.time.string(from: parsed.startDate)
        let e = Fmt.time.string(from: parsed.endDate)
        return "\(dayText) \(s)–\(e)"
    }

    private func clearDraft() {
        draft = ""
        editorHeight = 20
        noDate = false
        forceAllDay = false
        chosenTime = nil
        dayOffset = 0
        focused = false
    }

    private func submit() {
        guard !saving, let parsed = parsedDraft else { return }
        if isReminder, let reminderList {
            guard !parsed.hasExplicitDuration else {
                feedback.show(L.s("时间段请切换为日历", "Switch to Event for a time range"), color: Theme.amber)
                return
            }
            let skipDate = effectiveNoDate(for: parsed)
            saving = true
            model.reminders.add(parsed.title, list: reminderList, dueDate: skipDate ? nil : parsed.startDate,
                                dateOnly: !skipDate && parsed.isAllDay) { item in
                saving = false
                if let item {
                    clearDraft()
                    addedReminder(item)
                } else {
                    feedback.show(L.s("未能保存，请检查提醒事项权限与清单。", "Save failed. Check Reminders access and list."), color: Theme.pink)
                }
            }
            return
        }
        guard let target = targetCalendar else { return }
        saving = true
        calendar.addEvent(parsed, calendarID: target.id, onFailure: { saving = false }) { created in
            saving = false
            clearDraft()
            addedEvent(created)
        }
    }
}
