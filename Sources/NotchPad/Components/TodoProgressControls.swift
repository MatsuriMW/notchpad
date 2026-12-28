import SwiftUI
#if canImport(NotchPadCore)
import NotchPadCore
#endif

func todoProgressColor(_ percent: Int) -> Color {
    switch TodoProgress.tone(for: percent) {
    case .zero: return Theme.dim
    case .inProgress: return Theme.cyan
    case .complete: return Theme.green
    }
}

/// Context-menu submenu for setting numeric percentage progress on a Todo entry.
struct TodoProgressMenu: View {
    let currentProgress: Int?
    let onSetProgress: (Int?) -> Void
    let onBeginCustom: () -> Void

    var body: some View {
        Menu(L.s("设置进度", "Set Progress")) {
            ForEach(TodoProgress.presets, id: \.self) { preset in
                Button {
                    onSetProgress(preset)
                } label: {
                    if currentProgress == preset {
                        Label(TodoProgress.formatted(preset), systemImage: "checkmark")
                    } else {
                        Text(TodoProgress.formatted(preset))
                    }
                }
            }
            Divider()
            Button(L.s("自定义…", "Custom…"), action: onBeginCustom)
            if currentProgress != nil {
                Button(L.s("清除进度", "Clear Progress")) {
                    onSetProgress(nil)
                }
            }
        }
    }
}

/// Compact inline progress bar + percentage badge shown on Todo rows with progress set.
struct TodoProgressBadge: View {
    let progress: Int
    let onTap: () -> Void

    var body: some View {
        let clamped = TodoProgress.clamp(progress)
        let tint = todoProgressColor(clamped)
        let fillFraction = TodoProgress.fraction(clamped)

        Button(action: onTap) {
            HStack(spacing: 4) {
                ZStack(alignment: .leading) {
                    Capsule()
                        .fill(Theme.field)
                        .frame(width: 22, height: 3.5)
                    if clamped > 0 {
                        Capsule()
                            .fill(tint)
                            .frame(width: max(2.5, 22 * fillFraction), height: 3.5)
                    }
                }
                Text(TodoProgress.formatted(clamped))
                    .font(.system(size: 9.5, weight: .semibold))
                    .monospacedDigit()
                    .foregroundStyle(tint)
            }
            .padding(.horizontal, 5.5)
            .padding(.vertical, 2)
            .background(
                Capsule()
                    .fill(tint.opacity(0.11))
                    .overlay(Capsule().strokeBorder(tint.opacity(0.22), lineWidth: 0.6))
            )
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .help(L.s(
            "点击调整进度（\(TodoProgress.formatted(clamped))）",
            "Click to adjust progress (\(TodoProgress.formatted(clamped)))"
        ))
    }
}

/// Inline preset + custom percentage editor kept inside the row to avoid non-activating panel popover dismissals.
struct TodoProgressInlineEditor: View {
    let model: AppModel
    let currentProgress: Int?
    let onApply: (Int?) -> Void
    let onCancel: () -> Void

    @State private var draft: String
    @State private var fieldID = UUID()
    @FocusState private var focused: Bool

    init(
        model: AppModel,
        currentProgress: Int?,
        onApply: @escaping (Int?) -> Void,
        onCancel: @escaping () -> Void
    ) {
        self.model = model
        self.currentProgress = currentProgress
        self.onApply = onApply
        self.onCancel = onCancel
        _draft = State(initialValue: currentProgress.map(String.init) ?? "")
    }

    private var parsedDraft: Int? {
        TodoProgress.parse(draft)
    }

    var body: some View {
        HStack(spacing: 5) {
            Text(L.s("进度", "Progress"))
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(Theme.dim)

            HStack(spacing: 3.5) {
                ForEach(TodoProgress.presets, id: \.self) { preset in
                    let isActive = currentProgress == preset
                    let tint = todoProgressColor(preset)
                    Button {
                        onApply(preset)
                    } label: {
                        Text(TodoProgress.formatted(preset))
                            .font(.system(size: 9.5, weight: isActive ? .semibold : .medium))
                            .monospacedDigit()
                            .foregroundStyle(isActive ? Color.black : Theme.text.opacity(0.82))
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2.5)
                            .background(Capsule().fill(isActive ? tint : Theme.field))
                            .contentShape(Capsule())
                    }
                    .buttonStyle(.plain)
                }
            }

            HStack(spacing: 2) {
                TextField("0-100", text: $draft)
                    .textFieldStyle(.plain)
                    .font(.system(size: 10.5, weight: .semibold))
                    .monospacedDigit()
                    .foregroundStyle(Theme.text)
                    .multilineTextAlignment(.center)
                    .frame(width: 36)
                    .focused($focused)
                    .onSubmit(commitDraft)
                    .onChange(of: focused) { _, isFocused in
                        model.setFieldFocused(fieldID, isFocused)
                        model.registerCommandReturn(id: fieldID, action: isFocused ? commitDraft : nil)
                    }
                    .onAppear {
                        model.makeKey()
                        DispatchQueue.main.async { focused = true }
                    }
                    .onDisappear {
                        model.setFieldFocused(fieldID, false)
                        model.unregisterCommandReturn(id: fieldID)
                    }

                Text("%")
                    .font(.system(size: 9.5, weight: .medium))
                    .foregroundStyle(Theme.dim)
            }
            .padding(.horizontal, 6)
            .padding(.vertical, 2.5)
            .background(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(Color.black.opacity(0.45))
                    .overlay(
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .strokeBorder(Theme.cyan.opacity(0.45), lineWidth: 1)
                    )
            )

            Spacer(minLength: 4)

            if currentProgress != nil {
                Button(L.s("清除", "Clear")) {
                    onApply(nil)
                }
                .buttonStyle(.plain)
                .font(.system(size: 10, weight: .medium))
                .foregroundStyle(Theme.pink.opacity(0.88))
                .padding(.horizontal, 5)
                .padding(.vertical, 2)
                .contentShape(Rectangle())
            }

            Button(L.s("取消", "Cancel"), action: onCancel)
                .buttonStyle(.plain)
                .font(.system(size: 10, weight: .medium))
                .foregroundStyle(Theme.dim)
                .padding(.horizontal, 4)
                .padding(.vertical, 2)
                .contentShape(Rectangle())

            Button(action: commitDraft) {
                Text(L.s("保存", "Save"))
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(parsedDraft != nil ? Color.black : Theme.faint)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 2.5)
                    .background(Capsule().fill(parsedDraft != nil ? Theme.cyan : Theme.field))
                    .contentShape(Capsule())
            }
            .buttonStyle(.plain)
            .disabled(parsedDraft == nil)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 5.5)
        .background(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(Color.white.opacity(0.055))
                .overlay(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .strokeBorder(Theme.cyan.opacity(0.32), lineWidth: 1)
                )
        )
        .padding(.leading, 26)
    }

    private func commitDraft() {
        guard let value = TodoProgress.parse(draft) else { return }
        onApply(value)
    }
}
