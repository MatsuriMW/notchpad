import AppKit
import SwiftUI

enum TaskRowTapHelp {
    static func label(canFold: Bool, isExpanded: Bool, canEdit: Bool) -> String {
        switch (canFold, canEdit) {
        case (true, true):
            return isExpanded
                ? L.s("单击收起 · 双击编辑", "Click to collapse · Double-click to edit")
                : L.s("单击展开 · 双击编辑", "Click to expand · Double-click to edit")
        case (true, false):
            return isExpanded
                ? L.s("单击收起", "Click to collapse")
                : L.s("单击展开", "Click to expand")
        case (false, true):
            return L.s("双击编辑", "Double-click to edit")
        case (false, false):
            return ""
        }
    }
}

/// Unifies row interaction across all task, item, and outline surfaces with zero single-click delay:
/// tap 1 toggles fold immediately; a second tap within `NSEvent.doubleClickInterval` restores the
/// pre-double-click fold state and opens inline editing immediately.
struct TaskRowTapModifier: ViewModifier {
    let canFold: Bool
    let onToggleFold: () -> Void
    let onEdit: (() -> Void)?

    @State private var lastTapAt: TimeInterval = 0
    @State private var toggledOnFirstTap = false

    func body(content: Content) -> some View {
        content
            .contentShape(Rectangle())
            .onTapGesture(count: 1) {
                let now = ProcessInfo.processInfo.systemUptime
                let isDouble = onEdit != nil && lastTapAt > 0 && (now - lastTapAt) <= NSEvent.doubleClickInterval
                if isDouble {
                    lastTapAt = 0
                    let shouldRevert = toggledOnFirstTap
                    toggledOnFirstTap = false
                    if shouldRevert {
                        onToggleFold()
                    }
                    onEdit?()
                    return
                }
                lastTapAt = now
                if canFold {
                    toggledOnFirstTap = true
                    onToggleFold()
                } else {
                    toggledOnFirstTap = false
                }
            }
            .onDisappear {
                lastTapAt = 0
                toggledOnFirstTap = false
            }
    }
}

extension View {
    func taskRowTap(
        canFold: Bool,
        onToggleFold: @escaping () -> Void,
        onEdit: (() -> Void)? = nil
    ) -> some View {
        modifier(TaskRowTapModifier(
            canFold: canFold,
            onToggleFold: onToggleFold,
            onEdit: onEdit
        ))
    }
}
