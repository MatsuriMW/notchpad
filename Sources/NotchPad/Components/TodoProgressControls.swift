import SwiftUI
#if canImport(NotchPadCore)
import NotchPadCore
#endif

func todoProgressColor(_ percent: Int, activeColor: Color = Theme.taskTodo) -> Color {
    switch TodoProgress.tone(for: percent) {
    case .zero: return Theme.dim
    case .inProgress: return activeColor
    case .complete: return Theme.taskDone
    }
}

@ViewBuilder
private func todoProgressMenuItems(currentProgress: Int?, onSelect: @escaping (Int?) -> Void) -> some View {
    ForEach(TodoProgress.presets, id: \.self) { pct in
        Button {
            onSelect(pct)
        } label: {
            if currentProgress == pct {
                Label(TodoProgress.formatted(pct), systemImage: "checkmark")
            } else {
                Text(TodoProgress.formatted(pct))
            }
        }
    }
    if currentProgress != nil {
        Divider()
        Button(L.s("清除进度", "Clear Progress"), role: .destructive) {
            onSelect(nil)
        }
    }
}

/// Right-click submenu for quickly choosing a progress preset or clearing progress.
struct TodoProgressMenu: View {
    let currentProgress: Int?
    let onSelect: (Int?) -> Void

    var body: some View {
        Menu {
            todoProgressMenuItems(currentProgress: currentProgress, onSelect: onSelect)
        } label: {
            if let currentProgress {
                Text(L.s(
                    "进度（\(TodoProgress.formatted(currentProgress))）",
                    "Progress (\(TodoProgress.formatted(currentProgress)))"
                ))
            } else {
                Text(L.s("设置进度", "Set Progress"))
            }
        }
    }
}

/// Minimal clickable numeric percentage label that opens a native preset/clear menu.
struct TodoProgressBadge: View {
    let progress: Int
    var activeColor: Color = Theme.taskTodo
    var isDragging: Bool = false
    let onSelect: (Int?) -> Void

    @State private var isHovered = false

    var body: some View {
        let clamped = TodoProgress.clamp(progress)
        let tint = todoProgressColor(clamped, activeColor: activeColor)
        let highlighted = isHovered || isDragging

        Menu {
            todoProgressMenuItems(currentProgress: clamped, onSelect: onSelect)
        } label: {
            Text(TodoProgress.formatted(clamped))
                .font(.system(size: 11, weight: .semibold))
                .monospacedDigit()
                .foregroundStyle(clamped == 0 ? Theme.dim : tint.opacity(highlighted ? 1.0 : 0.88))
                .padding(.horizontal, 4)
                .padding(.vertical, 1)
                .background(
                    RoundedRectangle(cornerRadius: 4, style: .continuous)
                        .fill(highlighted ? tint.opacity(isDragging ? 0.16 : 0.12) : .clear)
                )
                .contentShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        .onHover { isHovered = $0 }
        .help(L.s(
            "拖动进度竖线微调，或点击选择预设 / 清除（\(TodoProgress.formatted(clamped))）",
            "Drag progress edge to fine-tune, or click for presets / clear (\(TodoProgress.formatted(clamped)))"
        ))
    }
}
