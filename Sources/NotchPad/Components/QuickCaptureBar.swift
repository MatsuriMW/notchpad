import SwiftUI
#if canImport(NotchPadCore)
import NotchPadCore
#endif

/// Reusable dual-channel quick capture bar shared by Todo (multi-line outline mode) and Done (single-line mode).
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
    var secondaryPillLabel: String?
    var secondaryPillColor: Color = Theme.pink
    let onPrimarySubmit: (_ text: String, _ priority: TaskPriority?, _ showFeedback: @escaping (String, Color) -> Void) -> Void
    var onSecondarySubmit: ((_ text: String, _ priority: TaskPriority?, _ showFeedback: @escaping (String, Color) -> Void) -> Void)? = nil

    @State private var draft = ""
    @State private var draftPriority: TaskPriority?
    @State private var editorHeight: CGFloat = OutlineCaptureEditor.minHeight
    @StateObject private var feedback = CaptureFeedbackState()

    private var hasDraft: Bool {
        !draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            if outlineMode {
                outlineShell
            } else {
                singleLineShell
            }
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
                    onPrimarySubmit: triggerPrimary,
                    onSecondarySubmit: onSecondarySubmit != nil ? triggerSecondary : nil
                )
                .frame(height: editorHeight)
            }

            HStack(spacing: 6) {
                if let targetDay {
                    targetDayToggle(targetDay)
                }

                if showPriority {
                    priorityPicker
                }

                Spacer(minLength: 4)

                if hasDraft {
                    HStack(spacing: 4) {
                        if let primaryPillLabel {
                            targetPill(label: primaryPillLabel, color: primaryPillColor, action: triggerPrimary)
                        }
                        if let secondaryPillLabel, onSecondarySubmit != nil {
                            targetPill(label: secondaryPillLabel, color: secondaryPillColor, action: triggerSecondary)
                        }
                    }
                } else {
                    Text(L.s("⏎ 换行 · ⇥ 缩进 · ⌘⏎ 提交", "⏎ New line · ⇥ Indent · ⌘⏎ Save"))
                        .font(.system(size: 9.5))
                        .foregroundStyle(Theme.faint.opacity(0.85))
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

            if hasDraft {
                HStack(spacing: 4) {
                    if let primaryPillLabel {
                        targetPill(label: primaryPillLabel, color: primaryPillColor, action: triggerPrimary)
                    }
                    if let secondaryPillLabel, onSecondarySubmit != nil {
                        targetPill(label: secondaryPillLabel, color: secondaryPillColor, action: triggerSecondary)
                    }
                }
            }

            if showPriority {
                priorityPicker
            }
        }
    }

    private func targetDayToggle(_ binding: Binding<CaptureTargetDay>) -> some View {
        let isTomorrow = binding.wrappedValue == .tomorrow
        return HStack(spacing: 2) {
            dayChip(title: L.s("今天", "Today"), selected: !isTomorrow, activeColor: Theme.cyan) {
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

    private var priorityPicker: some View {
        HStack(spacing: 3) {
            ForEach(TaskPriority.allCases, id: \.self) { p in
                let on = draftPriority == p
                let c = priorityColor(p)
                Button { draftPriority = on ? nil : p } label: {
                    Text(p.label)
                        .font(.system(size: 10, weight: .bold, design: .monospaced))
                        .foregroundStyle(on ? Color.black : c.opacity(0.85))
                        .frame(width: 19, height: 18)
                        .background(RoundedRectangle(cornerRadius: 5, style: .continuous)
                            .fill(on ? c : c.opacity(0.14)))
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help(on
                    ? L.s("取消优先级 \(p.label)", "Clear priority \(p.label)")
                    : L.s("设为优先级 \(p.label)", "Set priority \(p.label)"))
            }
        }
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
        guard !raw.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        let priority = showPriority ? draftPriority : nil
        draft = ""
        draftPriority = nil
        editorHeight = OutlineCaptureEditor.minHeight
        onPrimarySubmit(raw, priority) { msg, color in
            feedback.show(msg, color: color)
        }
    }

    private func triggerSecondary() {
        guard let onSecondarySubmit else { return }
        let raw = outlineMode ? draft : draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !raw.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        let priority = showPriority ? draftPriority : nil
        draft = ""
        draftPriority = nil
        editorHeight = OutlineCaptureEditor.minHeight
        onSecondarySubmit(raw, priority) { msg, color in
            feedback.show(msg, color: color)
        }
    }
}
