import Foundation
#if canImport(NotchPadCore)
import NotchPadCore
#endif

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
        search.close()
        showingSettings = false
        if let todoIdx = visibleTabs.firstIndex(where: { $0.type == .todo }) {
            tabIndex = todoIdx
        }
        // Set after tabIndex because tabIndex.didSet calls clearFocus().
        pendingTodoFocus = true
        todoFocusTick += 1
    }

    // MARK: 全局统一搜索

    func openGlobalSearch() {
        showingSettings = false
        endEdit(save: true)
        search.open()
        makeKey()
    }

    func toggleGlobalSearch() {
        if search.isPresented {
            closeGlobalSearch()
        } else {
            openGlobalSearch()
        }
    }

    func closeGlobalSearch() {
        search.close()
    }

    func setSearchScope(_ scope: SearchScope) {
        search.scope = scope
        if scope == .allTabs {
            ensureSearchSourcesLoaded()
        }
    }

    func selectTab(_ idx: Int) {
        guard visibleTabs.indices.contains(idx) else { return }
        showingSettings = false
        if search.scope == .allTabs {
            search.scope = .currentTab
        }
        tabIndex = idx
    }

    func jumpToSearchResult(tabIndex idx: Int) {
        selectTab(idx)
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
