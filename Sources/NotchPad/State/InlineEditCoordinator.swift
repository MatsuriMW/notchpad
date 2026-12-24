import Foundation

/// Central coordinator for inline editing sessions, text-field focus tracking, and ⌘⏎ routing.
/// Eliminates N×N cross-cancellation wiring between RemindersState, ObsidianState, and MarkdownPipelineState.
@MainActor
final class InlineEditCoordinator {
    private var activeSession: (domain: String, end: (_ save: Bool) -> Void)?
    private var activeFocusIDs: Set<UUID> = []
    var commandReturnHandler: (id: UUID, action: () -> Void)?
    var onEditingStateChanged: (Bool) -> Void = { _ in }

    var hasActiveInlineEdit: Bool {
        activeSession != nil
    }

    var isEditing: Bool {
        !activeFocusIDs.isEmpty || activeSession != nil
    }

    /// Starts (or replaces) the single active inline editing session across all domains.
    /// When switching domains, the previous domain's editor is ended without saving.
    func begin(domain: String, end: @escaping (_ save: Bool) -> Void) {
        if let current = activeSession, current.domain != domain {
            activeSession = nil
            current.end(false)
        }
        activeSession = (domain: domain, end: end)
        sync()
    }

    /// Clears the active session only if it still belongs to `domain`.
    func finish(domain: String) {
        guard activeSession?.domain == domain else { return }
        activeSession = nil
        sync()
    }

    /// Ends whichever inline editing session is currently active.
    func endActive(save: Bool) {
        guard let current = activeSession else { return }
        activeSession = nil
        current.end(save)
        sync()
    }

    func setFieldFocused(_ id: UUID, _ focused: Bool) {
        if focused {
            activeFocusIDs.insert(id)
        } else {
            activeFocusIDs.remove(id)
        }
        sync()
    }

    func clearFocus() {
        activeFocusIDs.removeAll()
        commandReturnHandler = nil
        sync()
    }

    func registerCommandReturn(id: UUID, action: (() -> Void)?) {
        if let action {
            commandReturnHandler = (id: id, action: action)
        } else if commandReturnHandler?.id == id {
            commandReturnHandler = nil
        }
    }

    func unregisterCommandReturn(id: UUID) {
        if commandReturnHandler?.id == id {
            commandReturnHandler = nil
        }
    }

    private func sync() {
        onEditingStateChanged(isEditing)
    }
}
