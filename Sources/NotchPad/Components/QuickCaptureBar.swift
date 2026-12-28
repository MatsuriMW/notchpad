import SwiftUI
#if canImport(NotchPadCore)
import NotchPadCore
#endif

/// Reusable dual-channel quick capture bar shared by Todo (multi-line outline mode) and Done (single-line mode).
/// Low-frequency actions (Reminders target & priority) live in the right-click context menu and shortcuts.
struct QuickCaptureBar: View {
    let model: AppModel
    let placeholder: String
    let dotColor: Color
    var showPriority = true
    var outlineMode = false
    var targetDay: Binding<CaptureTargetDay>? = nil
    var focusTick = 0
    var consumeAutoFocus: (() -> Bool)? = nil
    var primaryPillLabel: String?
    var primaryPillColor: Color = Theme.cyan
    var primaryMenuLabel: String?
    var secondaryMenuLabel: String?
    let onPrimarySubmit: (_ text: String, _ priority: TaskPriority?, _ showFeedback: @escaping (String, Color) -> Void, _ restoreDraft: @escaping () -> Void) -> Void
    var onSecondarySubmit: ((_ text: String, _ priority: TaskPriority?, _ showFeedback: @escaping (String, Color) -> Void, _ restoreDraft: @escaping () -> Void) -> Void)? = nil

    @State private var draft = ""
    @State private var draftPriority: TaskPriority?
    @State private var editorHeight: CGFloat = OutlineCaptureEditor.minHeight
    @StateObject private var feedback = CaptureFeedbackState()

    private var hasDraft: Bool {
        !draft
            .replacingOccurrences(of: "\u{200B}", with: "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .isEmpty
    }

    private var resolvedPrimaryMenuLabel: String {
        primaryMenuLabel ?? primaryPillLabel ?? L.s("提交", "Save")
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
                    .fill(draftPriority.map(priorityColor) ?? dotColor)
                    .frame(width: 7, height: 7)
                    .frame(width: 14, height: 18)
                    .padding(.top, 2)

                OutlineCaptureEditor(
                    model: model,
                    text: $draft,
                    measuredHeight: $editorHeight,
                    placeholder: placeholder,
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
                if let targetDay {
                    targetDayToggle(targetDay)
                }

                if showPriority, let p = draftPriority {
                    activePriorityBadge(p)
                }

                Spacer(minLength: 4)

                if hasDraft, let primaryPillLabel {
                    targetPill(label: primaryPillLabel, color: primaryPillColor, action: triggerPrimary)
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
        InputShell {
            Circle()
                .fill(draftPriority.map(priorityColor) ?? dotColor)
                .frame(width: 7, height: 7)
                .frame(width: 14)

            CaptureField(
                model: model,
                placeholder: placeholder,
                text: $draft,
                focusTick: focusTick,
                consumeAutoFocus: consumeAutoFocus,
                onCommandSubmit: onSecondarySubmit != nil ? triggerSecondary : nil,
                onSubmit: triggerPrimary
            )

            if hasDraft, let primaryPillLabel {
                targetPill(label: primaryPillLabel, color: primaryPillColor, action: triggerPrimary)
            }

            if showPriority, let p = draftPriority {
                activePriorityBadge(p)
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
        let raw = outlineMode ? draft : draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !raw.replacingOccurrences(of: "\u{200B}", with: "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        let priority = showPriority ? draftPriority : nil
        draft = ""
        draftPriority = nil
        editorHeight = OutlineCaptureEditor.minHeight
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
        draft = ""
        draftPriority = nil
        editorHeight = OutlineCaptureEditor.minHeight
        onSecondarySubmit(raw, priority, { msg, color in
            feedback.show(msg, color: color)
        }, {
            if draft.isEmpty {
                draft = raw
                draftPriority = priority
            }
        })
    }
}
