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

/// Unifies row interaction across all task, item, and outline surfaces:
/// single-click toggles fold/expand (debounced when editing is enabled so double-click never flaps),
/// and double-click opens inline editing.
struct TaskRowTapModifier: ViewModifier {
    let canFold: Bool
    let onToggleFold: () -> Void
    let onEdit: (() -> Void)?

    @State private var pendingSingleClick: Task<Void, Never>?

    func body(content: Content) -> some View {
        content
            .contentShape(Rectangle())
            .onTapGesture(count: 2) {
                pendingSingleClick?.cancel()
                pendingSingleClick = nil
                onEdit?()
            }
            .onTapGesture(count: 1) {
                guard canFold else { return }
                pendingSingleClick?.cancel()
                if onEdit == nil {
                    pendingSingleClick = nil
                    onToggleFold()
                    return
                }
                pendingSingleClick = Task { @MainActor in
                    try? await Task.sleep(nanoseconds: 190_000_000)
                    guard !Task.isCancelled else { return }
                    pendingSingleClick = nil
                    onToggleFold()
                }
            }
            .onDisappear {
                pendingSingleClick?.cancel()
                pendingSingleClick = nil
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
