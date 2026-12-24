import SwiftUI
#if canImport(NotchPadCore)
import NotchPadCore
#endif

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
    var consumeAutoFocus: (() -> Bool)? = nil
    var onFocusChange: (Bool) -> Void = { _ in }
    var onCommandSubmit: (() -> Void)? = nil
    let onSubmit: () -> Void

    @FocusState private var focused: Bool
    @State private var fieldID = UUID()
    @State private var focusRetryTask: Task<Void, Never>?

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
            .onAppear {
                if consumeAutoFocus?() == true {
                    requestFocus()
                }
            }
            .onChange(of: focusTick) { _, newValue in
                if newValue > 0 {
                    _ = consumeAutoFocus?()
                    requestFocus()
                }
            }
            .onDisappear {
                focusRetryTask?.cancel()
                focusRetryTask = nil
                model.setFieldFocused(fieldID, false)
                model.unregisterCommandReturn(id: fieldID)
            }
    }

    private func requestFocus() {
        focusRetryTask?.cancel()
        DispatchQueue.main.async {
            guard model.expanded else { return }
            model.makeKey()
            focused = true
        }
        focusRetryTask = Task {
            try? await Task.sleep(for: .milliseconds(80))
            guard !Task.isCancelled,
                  model.expanded,
                  !focused,
                  !model.showingSettings,
                  !model.hasActiveInlineEdit
            else { return }
            model.makeKey()
            focused = true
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
