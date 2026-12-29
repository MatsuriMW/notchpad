import SwiftUI
#if canImport(NotchPadCore)
import NotchPadCore
#endif

/// Reusable dual-channel quick capture bar shared across Todo, Doing, Done, and Ideas.
/// Uses `OutlineCaptureEditor` in both outline and single-line modes so `[[WikiLink]]` wrapping stays consistent everywhere.
struct QuickCaptureBar: View {
    let model: AppModel
    let placeholder: String
    let dotColor: Color
    var showPriority = true
    var outlineMode = false
    var allowShiftReturnNewline = true
    var targetDay: Binding<CaptureTargetDay>? = nil
    var enableReminderAlarmPicker = false
    var focusTick = 0
    var consumeAutoFocus: (() -> Bool)? = nil
    var primaryPillLabel: String?
    var primaryPillColor: Color = Theme.cyan
    var primaryMenuLabel: String?
    var secondaryMenuLabel: String?
    let onPrimarySubmit: (_ text: String, _ priority: TaskPriority?, _ showFeedback: @escaping (String, Color) -> Void, _ restoreDraft: @escaping () -> Void) -> Void
    var onSecondarySubmit: ((_ text: String, _ priority: TaskPriority?, _ dueDate: Date?, _ showFeedback: @escaping (String, Color) -> Void, _ restoreDraft: @escaping () -> Void) -> Void)? = nil

    @State private var draft = ""
    @State private var draftPriority: TaskPriority?
    @State private var draftDueDate: Date?
    @State private var showingAlarmPopover = false
    @State private var editorHeight: CGFloat = OutlineCaptureEditor.defaultMinHeight
    @StateObject private var feedback = CaptureFeedbackState()

    private var hasDraft: Bool {
        !draft
            .replacingOccurrences(of: "\u{200B}", with: "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .isEmpty
    }

    private var isTimedReminderArmed: Bool {
        enableReminderAlarmPicker && draftDueDate != nil && onSecondarySubmit != nil
    }

    private var resolvedPrimaryMenuLabel: String {
        primaryMenuLabel ?? primaryPillLabel ?? L.s("提交", "Save")
    }

    private var activeDotColor: Color {
        if isTimedReminderArmed { return Theme.amber }
        return draftPriority.map(priorityColor) ?? dotColor
    }

    private var activePillLabel: String? {
        if isTimedReminderArmed {
            return L.s("⌘⏎ 定时提醒", "⌘⏎ Timed Reminder")
        }
        return primaryPillLabel
    }

    private var activePillColor: Color {
        if isTimedReminderArmed { return Theme.amber }
        return primaryPillColor
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Group {
                if outlineMode {
                    outlineShell
                } else {
                    singleLineShell
                }
            }
            .contextMenu { captureContextMenu }
            CaptureFeedbackRow(state: feedback)
        }
    }

    private var outlineShell: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .top, spacing: 9) {
                Circle()
                    .fill(activeDotColor)
                    .frame(width: 7, height: 7)
                    .frame(width: 14, height: 18)
                    .padding(.top, 2)

                OutlineCaptureEditor(
                    model: model,
                    text: $draft,
                    measuredHeight: $editorHeight,
                    placeholder: placeholder,
                    mode: .outline,
                    allowShiftReturnNewline: allowShiftReturnNewline,
                    focusTick: focusTick,
                    consumeAutoFocus: consumeAutoFocus,
                    primaryMenuTitle: resolvedPrimaryMenuLabel,
                    secondaryMenuTitle: onSecondarySubmit != nil ? secondaryMenuLabel : nil,
                    currentPriority: draftPriority,
                    showPriorityMenu: showPriority,
                    onSelectPriority: { draftPriority = $0 },
                    targetDay: targetDay?.wrappedValue,
                    targetDayMenuTitle: model.diarySource.targetDayMenuTitle,
                    onSelectTargetDay: targetDay != nil ? { targetDay?.wrappedValue = $0 } : nil,
                    onPrimarySubmit: triggerPrimary,
                    onSecondarySubmit: onSecondarySubmit != nil ? triggerSecondary : nil
                )
                .frame(height: editorHeight)
            }

            HStack(spacing: 6) {
                if let targetDay, !isTimedReminderArmed {
                    targetDayToggle(targetDay)
                }

                if enableReminderAlarmPicker, onSecondarySubmit != nil {
                    alarmPickerButton
                }

                if showPriority, let p = draftPriority {
                    activePriorityBadge(p)
                }

                Spacer(minLength: 4)

                if hasDraft, let label = activePillLabel {
                    targetPill(label: label, color: activePillColor, action: triggerPrimary)
                } else {
                    Text(L.s("⏎ 换行 · ⇥ 缩进", "⏎ New line · ⇥ Indent"))
                        .font(.system(size: 9.5))
                        .foregroundStyle(Theme.faint.opacity(0.8))
                        .lineLimit(1)
                }
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Theme.field))
    }

    private var singleLineShell: some View {
        InputShell(alignment: .center) {
            Circle()
                .fill(activeDotColor)
                .frame(width: 7, height: 7)
                .frame(width: 14)

            OutlineCaptureEditor(
                model: model,
                text: $draft,
                measuredHeight: $editorHeight,
                placeholder: placeholder,
                mode: .singleLineReturnSubmit,
                allowShiftReturnNewline: allowShiftReturnNewline,
                minHeight: 20,
                maxHeight: 72,
                focusTick: focusTick,
                consumeAutoFocus: consumeAutoFocus,
                primaryMenuTitle: resolvedPrimaryMenuLabel,
                secondaryMenuTitle: onSecondarySubmit != nil ? secondaryMenuLabel : nil,
                currentPriority: draftPriority,
                showPriorityMenu: showPriority,
                onSelectPriority: { draftPriority = $0 },
                onPrimarySubmit: triggerPrimary,
                onSecondarySubmit: onSecondarySubmit != nil ? triggerSecondary : nil
            )
            .frame(height: max(20, min(editorHeight, 72)))

            if enableReminderAlarmPicker, onSecondarySubmit != nil {
                alarmPickerButton
            }

            if hasDraft, let label = activePillLabel {
                targetPill(label: label, color: activePillColor, action: triggerPrimary)
            }

            if showPriority, let p = draftPriority {
                activePriorityBadge(p)
            }
        }
    }

    private var alarmPickerButton: some View {
        HStack(spacing: 3) {
            Button {
                showingAlarmPopover = true
            } label: {
                HStack(spacing: 3.5) {
                    Image(systemName: draftDueDate != nil ? "bell.fill" : "bell")
                        .font(.system(size: 9, weight: .semibold))
                    if let due = draftDueDate {
                        Text(ReminderScheduleFormatter.display(for: due, zh: L.zh).text)
                            .font(.system(size: 9.5, weight: .semibold))
                            .monospacedDigit()
                            .lineLimit(1)
                    }
                }
                .foregroundStyle(draftDueDate != nil ? Theme.amber : Theme.faint)
                .padding(.horizontal, draftDueDate != nil ? 6 : 5)
                .padding(.vertical, 2)
                .background(
                    Capsule().fill(draftDueDate != nil ? Theme.amber.opacity(0.16) : Color.black.opacity(0.28))
                )
                .contentShape(Capsule())
            }
            .buttonStyle(.plain)
            .help(draftDueDate != nil
                  ? L.s("已设定定时提醒，点击修改时间（提交时将发送到提醒事项）", "Timed reminder armed — click to change (saves to Apple Reminders)")
                  : L.s("为这条任务设定定时提醒（发送到 Apple 提醒事项）", "Schedule a timed alarm in Apple Reminders"))
            .popover(isPresented: $showingAlarmPopover, arrowEdge: .bottom) {
                ReminderSchedulePopover(
                    model: model,
                    initialDate: draftDueDate,
                    onSelect: { draftDueDate = $0 },
                    onDismiss: { showingAlarmPopover = false }
                )
            }

            if draftDueDate != nil {
                Button {
                    draftDueDate = nil
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 7.5, weight: .bold))
                        .foregroundStyle(Theme.amber.opacity(0.85))
                        .frame(width: 14, height: 14)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help(L.s("取消定时提醒", "Clear alarm"))
            }
        }
    }

    @ViewBuilder
    private var captureContextMenu: some View {
        Button(resolvedPrimaryMenuLabel, action: triggerPrimary)
            .disabled(!hasDraft)
        if let secondaryMenuLabel, onSecondarySubmit != nil {
            Button(secondaryMenuLabel, action: triggerSecondary)
                .disabled(!hasDraft)
        }
        if showPriority || targetDay != nil {
            Divider()
        }
        if showPriority {
            Menu(L.s("优先级", "Priority")) {
                ForEach(TaskPriority.allCases, id: \.self) { p in
                    Button {
                        draftPriority = p
                    } label: {
                        if draftPriority == p {
                            Label(p.label, systemImage: "checkmark")
                        } else {
                            Text(p.label)
                        }
                    }
                }
                Divider()
                Button {
                    draftPriority = nil
                } label: {
                    if draftPriority == nil {
                        Label(L.s("无优先级", "None"), systemImage: "checkmark")
                    } else {
                        Text(L.s("无优先级", "None"))
                    }
                }
            }
        }
        if let targetDay {
            Menu(model.diarySource.targetDayMenuTitle) {
                Button {
                    targetDay.wrappedValue = .today
                } label: {
                    if targetDay.wrappedValue == .today {
                        Label(L.s("今天", "Today"), systemImage: "checkmark")
                    } else {
                        Text(L.s("今天", "Today"))
                    }
                }
                Button {
                    targetDay.wrappedValue = .tomorrow
                } label: {
                    if targetDay.wrappedValue == .tomorrow {
                        Label(L.s("明天", "Tomorrow"), systemImage: "checkmark")
                    } else {
                        Text(L.s("明天", "Tomorrow"))
                    }
                }
            }
        }
    }

    private func targetDayToggle(_ binding: Binding<CaptureTargetDay>) -> some View {
        let isTomorrow = binding.wrappedValue == .tomorrow
        return HStack(spacing: 2) {
            dayChip(title: L.s("今天", "Today"), selected: !isTomorrow, activeColor: model.diarySource.accentColor) {
                binding.wrappedValue = .today
            }
            dayChip(title: L.s("明天", "Tomorrow"), selected: isTomorrow, activeColor: Theme.amber) {
                binding.wrappedValue = .tomorrow
            }
        }
        .padding(1.5)
        .background(Capsule().fill(Color.black.opacity(0.32)))
    }

    private func dayChip(title: String, selected: Bool, activeColor: Color, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 9.5, weight: selected ? .semibold : .regular))
                .foregroundStyle(selected ? Color.black : Theme.dim)
                .padding(.horizontal, 6.5)
                .padding(.vertical, 1.5)
                .background(Capsule().fill(selected ? activeColor : .clear))
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
    }

    private func activePriorityBadge(_ priority: TaskPriority) -> some View {
        let c = priorityColor(priority)
        return Button { draftPriority = nil } label: {
            Text(priority.label)
                .font(.system(size: 9.5, weight: .bold, design: .monospaced))
                .foregroundStyle(Color.black)
                .frame(width: 17, height: 16)
                .background(RoundedRectangle(cornerRadius: 4.5, style: .continuous).fill(c))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(L.s("点击清除优先级 \(priority.label)", "Click to clear priority \(priority.label)"))
    }

    private func targetPill(label: String, color: Color, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            KeycapBadge(
                text: label,
                color: color,
                border: color.opacity(0.32),
                pill: true,
                compact: true,
                tracking: 0.4
            )
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
    }

    private func triggerPrimary() {
        if isTimedReminderArmed {
            triggerSecondary()
            return
        }
        let raw = outlineMode ? draft : draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !raw.replacingOccurrences(of: "\u{200B}", with: "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        let priority = showPriority ? draftPriority : nil
        draft = ""
        draftPriority = nil
        editorHeight = outlineMode ? OutlineCaptureEditor.defaultMinHeight : 20
        onPrimarySubmit(raw, priority, { msg, color in
            feedback.show(msg, color: color)
        }, {
            if draft.isEmpty {
                draft = raw
                draftPriority = priority
            }
        })
    }

    private func triggerSecondary() {
        guard let onSecondarySubmit else { return }
        let raw = outlineMode ? draft : draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !raw.replacingOccurrences(of: "\u{200B}", with: "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        let priority = showPriority ? draftPriority : nil
        let dueDate = draftDueDate
        draft = ""
        draftPriority = nil
        draftDueDate = nil
        editorHeight = outlineMode ? OutlineCaptureEditor.defaultMinHeight : 20
        onSecondarySubmit(raw, priority, dueDate, { msg, color in
            feedback.show(msg, color: color)
        }, {
            if draft.isEmpty {
                draft = raw
                draftPriority = priority
                draftDueDate = dueDate
            }
        })
    }
}
