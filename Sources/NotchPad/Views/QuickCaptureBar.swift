import SwiftUI
#if canImport(NotchPadCore)
import NotchPadCore
#endif

/// Reusable dual-channel quick capture bar shared by Todo and Done tabs.
/// Primary submit (`⏎`) and optional secondary submit (`⌘⏎`) show target pills when text is entered.
struct QuickCaptureBar: View {
    let model: AppModel
    let placeholder: String
    let dotColor: Color
    var showPriority = true
    var primaryPillLabel: String?
    var primaryPillColor: Color = Theme.cyan
    var secondaryPillLabel: String?
    var secondaryPillColor: Color = Theme.pink
    let onPrimarySubmit: (_ text: String, _ priority: TaskPriority?, _ showFeedback: @escaping (String, Color) -> Void) -> Void
    var onSecondarySubmit: ((_ text: String, _ priority: TaskPriority?, _ showFeedback: @escaping (String, Color) -> Void) -> Void)? = nil

    @State private var draft = ""
    @State private var draftPriority: TaskPriority?
    @State private var feedback: (text: String, color: Color)?
    @State private var feedbackTask: Task<Void, Never>?

    private var hasDraft: Bool {
        !draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            InputShell {
                Circle()
                    .fill(draftPriority.map(priorityColor) ?? dotColor)
                    .frame(width: 7, height: 7)
                    .frame(width: 14)

                CaptureField(
                    model: model,
                    placeholder: placeholder,
                    text: $draft,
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
            }

            if let feedback {
                HStack(spacing: 4) {
                    Circle().fill(feedback.color).frame(width: 4.5, height: 4.5)
                    Text(feedback.text)
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundStyle(feedback.color.opacity(0.9))
                }
                .padding(.horizontal, 10)
                .transition(.opacity)
            }
        }
        .onDisappear {
            feedbackTask?.cancel()
            feedbackTask = nil
        }
    }

    private func targetPill(label: String, color: Color, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(label)
                .font(.system(size: 9.5, weight: .semibold, design: .monospaced))
                .foregroundStyle(color)
                .padding(.horizontal, 6)
                .padding(.vertical, 2.5)
                .background(Capsule().fill(color.opacity(0.14)))
                .overlay(Capsule().strokeBorder(color.opacity(0.32), lineWidth: 0.7))
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
    }

    private func triggerPrimary() {
        let text = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        let priority = showPriority ? draftPriority : nil
        draft = ""
        draftPriority = nil
        onPrimarySubmit(text, priority, showFeedback)
    }

    private func triggerSecondary() {
        guard let onSecondarySubmit else { return }
        let text = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        let priority = showPriority ? draftPriority : nil
        draft = ""
        draftPriority = nil
        onSecondarySubmit(text, priority, showFeedback)
    }

    private func showFeedback(_ text: String, color: Color) {
        feedbackTask?.cancel()
        withAnimation(.easeOut(duration: 0.14)) {
            feedback = (text: text, color: color)
        }
        feedbackTask = Task {
            try? await Task.sleep(for: .milliseconds(1400))
            guard !Task.isCancelled else { return }
            withAnimation(.easeOut(duration: 0.2)) {
                feedback = nil
            }
        }
    }
}
