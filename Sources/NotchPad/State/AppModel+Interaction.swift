import Foundation
#if canImport(NotchPadCore)
import NotchPadCore
#endif

extension AppModel {
    func wireDomainCoordinators() {
        interaction.onEditingStateChanged = { [weak self] active in
            self?.setEditing(active)
        }
        github.isPanelExpanded = { [weak self] in self?.expanded ?? false }
        calendar.specProvider = { [weak self] in self?.calendarTabSpec }
        calendar.onRangeDaysChanged = { [weak self] in
            self?.calendar.refresh(force: true)
        }
        reminders.planProvider = { [weak self] in self?.listPlan ?? [] }
        reminders.onMakeKey = { [weak self] in self?.makeKey() }
        reminders.onEditingChanged = { [weak self] active in
            if !active { self?.interaction.finish(domain: "reminders") }
        }
        reminders.onBeginEdit = { [weak self] in
            self?.interaction.begin(domain: "reminders") { save in
                self?.reminders.endEdit(save: save)
            }
        }
        reminders.onItemKeyRemoved = { [weak self] key in
            self?.pins.unpin(key)
            self?.todoProgress.clear(key)
        }
        obsidian.isPanelExpanded = { [weak self] in self?.expanded ?? false }
        obsidian.sourceProvider = { [weak self] in self?.diarySource ?? .appleNotes(AppleNotesDiarySpec()) }
        obsidian.onMakeKey = { [weak self] in self?.makeKey() }
        obsidian.onEditingChanged = { [weak self] active in
            if !active { self?.interaction.finish(domain: "obsidian") }
        }
        obsidian.onBeginEdit = { [weak self] in
            self?.interaction.begin(domain: "obsidian") { save in
                guard let self else { return }
                self.obsidian.endEdit(save: save, source: self.diarySource, pins: self.pins)
            }
        }
        obsidian.onTaskKeyRenamed = { [weak self] oldKey, newKey in
            self?.todoProgress.renameKey(from: oldKey, to: newKey)
        }
        obsidian.onTaskMovedKey = { [weak self] oldKey, newKey in
            self?.todoProgress.renameKey(from: oldKey, to: newKey)
        }
        obsidian.onTaskKeyRemoved = { [weak self] key in
            self?.todoProgress.clear(key)
        }
        pipelineFiles.onMakeKey = { [weak self] in self?.makeKey() }
        pipelineFiles.onEditingChanged = { [weak self] active in
            if !active { self?.interaction.finish(domain: "pipelineFiles") }
        }
        pipelineFiles.onBeginEdit = { [weak self] in
            self?.interaction.begin(domain: "pipelineFiles") { save in
                guard let self else { return }
                self.pipelineFiles.endEdit(save: save, spec: self.activePipelineSpecForEditing())
            }
        }
        pipelineFiles.onChildKeyRenamed = { [weak self] oldKey, newKey in
            self?.pins.renameKey(from: oldKey, to: newKey)
            self?.todoProgress.renameKey(from: oldKey, to: newKey)
        }
        pipelineFiles.onChildKeyRemoved = { [weak self] key in
            self?.pins.unpin(key)
            self?.todoProgress.clear(key)
        }
        obsidian.onDaysChanged = { [weak self] in
            guard let self else { return }
            self.obsidian.refresh(source: self.diarySource, force: true)
            Task { await self.reminders.reload() }
        }
        obsidian.onEffectiveWindowExpanded = { [weak self] in
            guard let self else { return }
            Task { await self.reminders.reload() }
        }
    }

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
        obsidian.endEdit(save: save, source: diarySource, pins: pins)
        pipelineFiles.endEdit(save: save, spec: activePipelineSpecForEditing())
    }

    func clearDrag() {
        reminders.clearDrag()
        pipelineFiles.clearDrag()
        todoProgress.clearDrag()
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
