import Foundation

extension AppModel {
    func setFieldFocused(_ id: UUID, _ focused: Bool) {
        interaction.setFieldFocused(id, focused)
    }

    func clearFocus() {
        interaction.clearFocus()
    }

    func registerCommandReturn(id: UUID, action: (() -> Void)?) {
        interaction.registerCommandReturn(id: id, action: action)
    }

    func unregisterCommandReturn(id: UUID) {
        interaction.unregisterCommandReturn(id: id)
    }

    func endEdit(save: Bool) {
        interaction.endActive(save: save)
        reminders.endEdit(save: save)
        obsidian.endEdit(save: save, spec: config.obsidian, pins: pins)
        pipelineFiles.endEdit(save: save, spec: activePipelineSpecForEditing())
    }

    func clearDrag() {
        reminders.clearDrag()
        pipelineFiles.clearDrag()
    }

    // MARK: 全局快捷键录制与唤醒聚焦

    func startRecordingHotKey() {
        hotKeyNotice = nil
        guard !recordingHotKey else { return }
        recordingHotKey = true
        makeKey()
        hotKeyRecordingChanged(true)
    }

    func stopRecordingHotKey() {
        hotKeyNotice = nil
        guard recordingHotKey else { return }
        recordingHotKey = false
        hotKeyRecordingChanged(false)
    }

    func prepareForHotKeySummon() {
        showingSettings = false
        if let todoIdx = visibleTabs.firstIndex(where: { $0.type == .todo }) {
            tabIndex = todoIdx
        }
        // Set after tabIndex because tabIndex.didSet calls clearFocus().
        pendingTodoFocus = true
        todoFocusTick += 1
    }

    func consumePendingTodoFocus() -> Bool {
        guard pendingTodoFocus else { return false }
        pendingTodoFocus = false
        return true
    }

    func clearPendingTodoFocus() {
        pendingTodoFocus = false
    }
}
