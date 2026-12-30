import SwiftUI
#if canImport(NotchPadCore)
import NotchPadCore
#endif

/// Shared completion/bullet status control used by both top-level task rows and nested outline nodes.
struct TaskStatusButton: View {
    let isDone: Bool
    var isPlainBullet: Bool = false
    var orderedMarker: String? = nil
    let color: Color
    var isCompact: Bool = false
    var isHovered: Bool = false
    let helpText: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Group {
                if isDone {
                    ZStack {
                        Circle()
                            .fill(color)
                            .frame(width: circleSize, height: circleSize)
                        Image(systemName: "checkmark")
                            .font(.system(size: isCompact ? 6.5 : 7.5, weight: .bold))
                            .foregroundStyle(.white)
                    }
                } else if isPlainBullet && !isHovered {
                    if let orderedMarker {
                        Text(orderedMarker)
                            .font(.system(size: 10, weight: .medium, design: .monospaced))
                            .monospacedDigit()
                            .foregroundStyle(Theme.faint)
                            .minimumScaleFactor(0.8)
                    } else {
                        Circle()
                            .fill(Theme.faint.opacity(0.65))
                            .frame(width: 3.5, height: 3.5)
                    }
                } else {
                    Circle()
                        .strokeBorder(isPlainBullet ? Theme.dim : color, lineWidth: isCompact ? 1.2 : 1.35)
                        .frame(width: circleSize, height: circleSize)
                }
            }
            .frame(width: hitWidth, height: hitHeight)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(helpText)
    }

    private var circleSize: CGFloat { isCompact ? 11.5 : 14 }
    private var hitWidth: CGFloat { isCompact ? 14 : 20 }
    private var hitHeight: CGFloat { isCompact ? 15 : 18 }
}

/// Shared amber pin button shown on pinned top-level and child outline items.
struct TaskPinButton: View {
    var isCompact: Bool = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: "pin.fill")
                .font(.system(size: isCompact ? 8.5 : 9.5, weight: .semibold))
                .foregroundStyle(Theme.amber)
                .frame(width: isCompact ? 12 : 14, height: isCompact ? 15 : 18)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(L.s("取消置顶", "Unpin"))
    }
}

/// Shared priority pill (`A`/`B`/`C`) cycling A → B → C → None.
struct TaskPriorityBadgeButton: View {
    let priority: TaskPriority
    var isCompact: Bool = false
    let onSetPriority: (TaskPriority?) -> Void

    var body: some View {
        let c = priorityColor(priority)
        Button { onSetPriority(TaskPriority.next(after: priority)) } label: {
            Text(priority.label)
                .font(.system(size: isCompact ? 8.5 : 9.5, weight: .bold, design: .monospaced))
                .foregroundStyle(c)
                .frame(width: isCompact ? 13.5 : 16, height: isCompact ? 13 : 15)
                .background(RoundedRectangle(cornerRadius: 4, style: .continuous).fill(c.opacity(0.16)))
                .padding(.top, isCompact ? 1 : 2)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(L.s("点一下切换优先级 A→B→C→无", "Click to cycle priority A→B→C→None"))
    }
}

/// Shared Logseq keyword pill (`DOING`, `PAUSED`, `TOREVIEW`, etc.).
struct TaskKeywordBadge: View {
    let keyword: String
    let color: Color
    var isCompact: Bool = false
    var helpText: String? = nil
    var onTap: (() -> Void)? = nil

    var body: some View {
        let pill = Text(keyword)
            .font(.system(size: isCompact ? 8 : 9, weight: .semibold, design: .monospaced))
            .foregroundStyle(color)
            .padding(.horizontal, isCompact ? 3.5 : 4)
            .padding(.vertical, isCompact ? 0.5 : 1)
            .background(RoundedRectangle(cornerRadius: 4, style: .continuous).fill(color.opacity(0.14)))
            .padding(.top, isCompact ? 1 : 2)

        if let onTap {
            Button(action: onTap) { pill }
                .buttonStyle(.plain)
                .help(helpText ?? "")
        } else {
            pill
        }
    }
}
