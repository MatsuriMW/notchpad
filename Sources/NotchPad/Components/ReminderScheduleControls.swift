import SwiftUI
#if canImport(NotchPadCore)
import NotchPadCore
#endif

/// Compact clickable due-time badge for timed Apple Reminders items.
struct ReminderDueBadge: View {
    let dueDate: Date
    var dateOnly = false
    let onSetDueDate: (Date?) -> Void

    var body: some View {
        let info = ReminderScheduleFormatter.display(for: dueDate, zh: L.zh, dateOnly: dateOnly)
        let color: Color = info.isOverdue ? Theme.pink : (info.isSoon ? Theme.amber : Theme.dim)
        let bg: Color = info.isOverdue ? Theme.pink.opacity(0.14) : (info.isSoon ? Theme.amber.opacity(0.14) : Theme.field)

        let labelView = HStack(spacing: 3) {
            Image(systemName: info.isOverdue ? "bell.badge.fill" : "bell.fill")
                .font(.system(size: 8.5, weight: .semibold))
            Text(info.text)
                .monospacedDigit()
                .lineLimit(1)
        }
        .font(.system(size: 9.5, weight: (info.isOverdue || info.isSoon) ? .semibold : .medium))
        .foregroundStyle(color)
        .padding(.horizontal, 5.5)
        .padding(.vertical, 1.5)
        .background(Capsule().fill(bg))

        ZStack {
            labelView
                .allowsHitTesting(false)
            Menu {
                ForEach(ReminderPreset.availablePresets(), id: \.self) { preset in
                    Button(preset.label(zh: L.zh)) {
                        onSetDueDate(preset.resolveDate())
                    }
                }
                Divider()
                Button(L.s("清除提醒时间", "Clear reminder time"), role: .destructive) {
                    onSetDueDate(nil)
                }
            } label: {
                Color.white.opacity(0.001)
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
        }
        .fixedSize()
        .contentShape(Capsule())
        .help(L.s("点击调整或清除提醒时间", "Click to reschedule or clear reminder time"))
    }
}

/// Reusable context-menu items for sending an important task/idea to Apple Reminders with an optional alarm.
struct ReminderSendMenuItems: View {
    let onSend: (Date?) -> Void
    var onCustomTime: (() -> Void)? = nil

    var body: some View {
        ForEach(ReminderPreset.availablePresets(), id: \.self) { preset in
            Button(preset.label(zh: L.zh)) {
                onSend(preset.resolveDate())
            }
        }
        Divider()
        if let onCustomTime {
            Button(L.s("自定义时间…", "Custom time…"), action: onCustomTime)
        }
        Button(L.s("仅发送到提醒事项（不设时间）", "Send without alarm")) {
            onSend(nil)
        }
    }
}

/// Reusable context-menu items for updating or clearing an existing reminder's alarm time.
struct ReminderRescheduleMenuItems: View {
    let hasDueDate: Bool
    let onSetDueDate: (Date?) -> Void

    var body: some View {
        ForEach(ReminderPreset.availablePresets(), id: \.self) { preset in
            Button(preset.label(zh: L.zh)) {
                onSetDueDate(preset.resolveDate())
            }
        }
        if hasDueDate {
            Divider()
            Button(L.s("清除提醒时间", "Clear reminder time"), role: .destructive) {
                onSetDueDate(nil)
            }
        }
    }
}

/// Popover for picking a timed Apple Reminder alarm via presets, natural language, or date picker.
/// Keeps `model.isInteractionActive` true while open so the notch panel never auto-collapses.
struct ReminderSchedulePopover: View {
    let model: AppModel
    let initialDate: Date?
    let onSelect: (Date?) -> Void
    let onDismiss: () -> Void

    @State private var popoverFieldID = UUID()
    @State private var inputText = ""
    @State private var pickerDate: Date
    @State private var inputFieldID = UUID()
    @FocusState private var inputFocused: Bool

    init(
        model: AppModel,
        initialDate: Date?,
        onSelect: @escaping (Date?) -> Void,
        onDismiss: @escaping () -> Void
    ) {
        self.model = model
        self.initialDate = initialDate
        self.onSelect = onSelect
        self.onDismiss = onDismiss
        _pickerDate = State(initialValue: initialDate ?? ReminderPreset.in1h.resolveDate())
    }

    private var parsedPreview: Date? {
        ReminderScheduleParser.parseTimeOnly(inputText)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Image(systemName: "bell.fill")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(Theme.amber)
                Text(L.s("设置提醒时间", "Schedule Reminder"))
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(Theme.text)
                Spacer()
                if initialDate != nil {
                    Button(L.s("清除", "Clear")) {
                        onSelect(nil)
                        onDismiss()
                    }
                    .buttonStyle(.plain)
                    .font(.system(size: 10.5, weight: .medium))
                    .foregroundStyle(Theme.pink)
                }
            }

            // Quick presets grid
            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible()), GridItem(.flexible())], spacing: 5) {
                ForEach(ReminderPreset.availablePresets(), id: \.self) { preset in
                    Button {
                        onSelect(preset.resolveDate())
                        onDismiss()
                    } label: {
                        Text(preset.label(zh: L.zh))
                            .font(.system(size: 10.5, weight: .medium))
                            .foregroundStyle(Theme.text.opacity(0.9))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 5)
                            .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(Theme.field))
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }

            // Natural-language time input
            HStack(spacing: 6) {
                TextField(
                    "",
                    text: $inputText,
                    prompt: Text(L.s("如：30分钟后 / 下午3点半 / 明天 9:00", "e.g. 30m / 15:30 / tmr 9:00"))
                        .foregroundColor(Theme.faint)
                )
                .textFieldStyle(.plain)
                .font(.system(size: 11.5))
                .foregroundStyle(Theme.text)
                .focused($inputFocused)
                .onSubmit {
                    if let parsed = parsedPreview {
                        onSelect(parsed)
                        onDismiss()
                    }
                }
                .onChange(of: inputFocused) { _, f in
                    model.setFieldFocused(inputFieldID, f)
                }

                if let parsed = parsedPreview {
                    Text(ReminderScheduleFormatter.display(for: parsed, zh: L.zh).text)
                        .font(.system(size: 9.5, weight: .semibold))
                        .monospacedDigit()
                        .foregroundStyle(Theme.amber)
                        .padding(.horizontal, 5.5)
                        .padding(.vertical, 2)
                        .background(Capsule().fill(Theme.amber.opacity(0.14)))
                }
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 6)
            .background(
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .fill(Color.black.opacity(0.45))
                    .overlay(RoundedRectangle(cornerRadius: 7, style: .continuous).strokeBorder(Theme.hairline, lineWidth: 0.8))
            )

            // Native exact date picker
            DatePicker(
                "",
                selection: $pickerDate,
                displayedComponents: [.date, .hourAndMinute]
            )
            .labelsHidden()
            .datePickerStyle(.compact)
            .environment(\.colorScheme, .dark)

            HStack(spacing: 8) {
                Spacer()
                Button(L.s("取消", "Cancel"), action: onDismiss)
                    .buttonStyle(.plain)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(Theme.dim)

                Button {
                    onSelect(parsedPreview ?? pickerDate)
                    onDismiss()
                } label: {
                    Text(L.s("确定", "Set"))
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(Color.black)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 4)
                        .background(Capsule().fill(Theme.amber))
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(12)
        .frame(width: 268)
        .background(Color.black.opacity(0.95))
        .environment(\.colorScheme, .dark)
        .onAppear {
            model.setFieldFocused(popoverFieldID, true)
        }
        .onDisappear {
            model.setFieldFocused(inputFieldID, false)
            model.setFieldFocused(popoverFieldID, false)
        }
    }
}

/// Inline schedule bar rendered inside `ItemEditorCard` when editing an Apple Reminder.
struct ReminderEditorScheduleRow: View {
    let model: AppModel
    let dueDate: Date?
    var dateOnly = false
    let onSetDueDate: (Date?) -> Void

    @State private var showingPopover = false

    var body: some View {
        HStack(spacing: 5) {
            Image(systemName: dueDate != nil ? "bell.fill" : "bell")
                .font(.system(size: 9.5, weight: .semibold))
                .foregroundStyle(dueDate != nil ? Theme.amber : Theme.faint)

            if let dueDate {
                let info = ReminderScheduleFormatter.display(for: dueDate, zh: L.zh, dateOnly: dateOnly)
                Text(info.text)
                    .font(.system(size: 10, weight: .semibold))
                    .monospacedDigit()
                    .foregroundStyle(info.isOverdue ? Theme.pink : Theme.amber)
                    .lineLimit(1)
            } else {
                Text(L.s("未设提醒", "No alarm"))
                    .font(.system(size: 10))
                    .foregroundStyle(Theme.faint)
            }

            ScrollView(.horizontal) {
                HStack(spacing: 4) {
                    ForEach([ReminderPreset.in30m, .in1h, .tonight, .tomorrowMorning], id: \.self) { preset in
                        let show = preset != .tonight || ReminderPreset.availablePresets().contains(.tonight)
                        if show {
                            Button {
                                onSetDueDate(preset.resolveDate())
                            } label: {
                                Text(preset.shortLabel(zh: L.zh))
                                    .font(.system(size: 9.5, weight: .medium))
                                    .foregroundStyle(Theme.dim)
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 2)
                                    .background(Capsule().fill(Theme.field))
                                    .contentShape(Capsule())
                            }
                            .buttonStyle(.plain)
                        }
                    }

                    Button {
                        showingPopover = true
                    } label: {
                        Text(L.s("自定义…", "Custom…"))
                            .font(.system(size: 9.5, weight: .medium))
                            .foregroundStyle(Theme.cyan)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(Capsule().fill(Theme.cyan.opacity(0.12)))
                            .contentShape(Capsule())
                    }
                    .buttonStyle(.plain)
                    .popover(isPresented: $showingPopover, arrowEdge: .bottom) {
                        ReminderSchedulePopover(
                            model: model,
                            initialDate: dueDate,
                            onSelect: onSetDueDate,
                            onDismiss: { showingPopover = false }
                        )
                    }
                }
            }
            .scrollIndicators(.never)

            if dueDate != nil {
                Button {
                    onSetDueDate(nil)
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 8.5, weight: .bold))
                        .foregroundStyle(Theme.faint)
                        .frame(width: 16, height: 16)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help(L.s("清除提醒时间", "Clear reminder time"))
            }
        }
    }
}
