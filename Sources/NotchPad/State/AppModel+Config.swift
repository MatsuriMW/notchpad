import AppKit
import Foundation
#if canImport(NotchPadCore)
import NotchPadCore
#endif

extension AppModel {
    // MARK: 全局快捷键配置

    func applyRecordedHotKey(_ shortcut: HotKeyShortcut) {
        var updated = config
        updated.hotkey = (shortcut == .defaultToggle) ? nil : shortcut.configString
        stopRecordingHotKey()
        persistConfigUpdate(updated, preserveRawTabIndex: activeRawTabIndex())
    }

    func resetHotKeyToDefault() {
        var updated = config
        updated.hotkey = nil
        stopRecordingHotKey()
        persistConfigUpdate(updated, preserveRawTabIndex: activeRawTabIndex())
    }

    func disableHotKey() {
        var updated = config
        updated.hotkey = ""
        stopRecordingHotKey()
        persistConfigUpdate(updated, preserveRawTabIndex: activeRawTabIndex())
    }

    // MARK: 面板尺寸

    func setPanelSize(_ preset: PanelSizePreset) {
        if activePanelSizePreset == preset, config.panel?.width == nil, config.panel?.height == nil {
            return
        }
        var updated = config
        updated.panel = (preset == .defaultPreset) ? nil : PanelSpec(size: preset, width: nil, height: nil)
        persistConfigUpdate(updated, preserveRawTabIndex: activeRawTabIndex())
    }

    func togglePanelSize() {
        setPanelSize(nextPanelSizePreset)
    }

    // MARK: 模块顺序与开关

    func canDisableTab(at rawIndex: Int) -> Bool {
        guard config.tabs.indices.contains(rawIndex), config.tabs[rawIndex].isEnabled else { return true }
        return config.tabs.filter(\.isEnabled).count > 1
    }

    func setTabEnabled(at rawIndex: Int, _ enabled: Bool) {
        guard config.tabs.indices.contains(rawIndex) else { return }
        if !enabled && !canDisableTab(at: rawIndex) { return }
        let selectedRaw = activeRawTabIndex()
        var updated = config
        updated.tabs[rawIndex].enabled = enabled ? nil : false
        persistConfigUpdate(updated, preserveRawTabIndex: selectedRaw)
    }

    func moveTab(from rawIndex: Int, by delta: Int) {
        let target = rawIndex + delta
        guard config.tabs.indices.contains(rawIndex), config.tabs.indices.contains(target) else { return }
        let selectedRaw = activeRawTabIndex()
        let nextSelectedRaw: Int?
        if selectedRaw == rawIndex {
            nextSelectedRaw = target
        } else if selectedRaw == target {
            nextSelectedRaw = rawIndex
        } else {
            nextSelectedRaw = selectedRaw
        }
        var updated = config
        updated.tabs.swapAt(rawIndex, target)
        persistConfigUpdate(updated, preserveRawTabIndex: nextSelectedRaw)
    }

    // MARK: 模块偏好

    func setObsidianDefaultDays(_ days: Int) {
        let clamped = DayRangePolicy.diary.clamp(days)
        var updated = config
        if var obs = updated.obsidian {
            obs.days = clamped
            updated.obsidian = obs
        } else {
            var nd = updated.notesDiary ?? AppleNotesDiarySpec()
            nd.days = clamped
            updated.notesDiary = nd
        }
        obsidian.setDiaryDaysSilently(clamped)
        persistConfigUpdate(updated, preserveRawTabIndex: activeRawTabIndex())
    }

    func setObsidianDayStart(_ boundary: DayBoundary) {
        var updated = config
        let formatted = boundary.isCustom ? boundary.formatted : nil
        if var obs = updated.obsidian {
            obs.dayStart = formatted
            updated.obsidian = obs
        } else {
            var nd = updated.notesDiary ?? AppleNotesDiarySpec()
            nd.dayStart = formatted
            updated.notesDiary = nd
        }
        persistConfigUpdate(updated, preserveRawTabIndex: activeRawTabIndex())
    }

    func setNotesDiaryFolder(_ folder: String) {
        let trimmed = folder.trimmingCharacters(in: .whitespacesAndNewlines)
        var updated = config
        var nd = updated.notesDiary ?? AppleNotesDiarySpec()
        nd.folder = trimmed.isEmpty ? nil : trimmed
        updated.notesDiary = nd
        persistConfigUpdate(updated, preserveRawTabIndex: activeRawTabIndex())
    }

    func toggleTrackedCalendar(_ cal: CalendarSourceInfo) {
        guard let rawIdx = calendarRawTabIndex else { return }
        var updated = config
        let titleTrimmed = cal.title.trimmingCharacters(in: .whitespacesAndNewlines)
        let hasDuplicateTitle = calendar.availableCalendars.filter {
            $0.title.trimmingCharacters(in: .whitespacesAndNewlines) == titleTrimmed
        }.count > 1
        let preferredSelector = hasDuplicateTitle ? cal.id : titleTrimmed

        var current = updated.tabs[rawIdx].calendars ?? []
        let matchedIndices = current.indices.filter { idx in
            let sel = current[idx].trimmingCharacters(in: .whitespacesAndNewlines)
            return sel == cal.id || (!hasDuplicateTitle && sel == titleTrimmed)
        }
        if !matchedIndices.isEmpty {
            for idx in matchedIndices.reversed() {
                current.remove(at: idx)
            }
        } else {
            current.append(preferredSelector)
        }
        updated.tabs[rawIdx].calendars = current
        persistConfigUpdate(updated, preserveRawTabIndex: activeRawTabIndex())
    }

    func setGitHubScope(_ scope: GitHubTrackScope) {
        guard let rawIdx = githubRawTabIndex else { return }
        var updated = config
        updated.tabs[rawIdx].scope = scope == .repos ? nil : scope
        persistConfigUpdate(updated, preserveRawTabIndex: activeRawTabIndex())
    }

    func setGitHubIncludeForks(_ includeForks: Bool) {
        guard let rawIdx = githubRawTabIndex else { return }
        var updated = config
        updated.tabs[rawIdx].includeForks = includeForks ? nil : false
        persistConfigUpdate(updated, preserveRawTabIndex: activeRawTabIndex())
    }

    func setCalendarDefaultDays(_ days: Int) {
        guard let rawIdx = calendarRawTabIndex else { return }
        let clamped = DayRangePolicy.calendar.clamp(days)
        var updated = config
        updated.tabs[rawIdx].days = clamped
        calendar.setRangeDaysSilently(clamped)
        persistConfigUpdate(updated, preserveRawTabIndex: activeRawTabIndex())
    }

    func addCalendarTab() {
        guard calendarRawTabIndex == nil, config.tabs.count < TabBarScrollPolicy.maxTabs else { return }
        var updated = config
        let defaultName = calendar.availableCalendars.first(where: { $0.title == "日历" })?.title
            ?? calendar.availableCalendars.first(where: { !$0.isSubscribed })?.title
            ?? L.s("日历", "Calendar")
        let newTab = TabSpec(
            type: .calendar,
            title: L.s("日程", "Calendar"),
            color: ThemeColorTone.violetHex,
            calendars: [defaultName],
            dayPresets: DayRangePolicy.calendar.defaultPresets,
            days: 1
        )
        let insertIdx = min(1, updated.tabs.count)
        updated.tabs.insert(newTab, at: insertIdx)
        let selectedRaw = activeRawTabIndex().map { $0 >= insertIdx ? $0 + 1 : $0 }
        persistConfigUpdate(updated, preserveRawTabIndex: selectedRaw)
        Task { await calendar.connect() }
    }

    func setPipelineFile(at rawIndex: Int, path: String?) {
        guard config.tabs.indices.contains(rawIndex), config.tabs[rawIndex].type == .pipeline else { return }
        var updated = config
        if let path {
            let trimmed = path.trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmed.isEmpty {
                updated.tabs[rawIndex].file = nil
            } else {
                let expanded = NSString(string: trimmed).expandingTildeInPath
                let home = FileManager.default.homeDirectoryForCurrentUser.path
                if expanded.hasPrefix(home + "/") {
                    updated.tabs[rawIndex].file = "~" + String(expanded.dropFirst(home.count))
                } else {
                    updated.tabs[rawIndex].file = expanded
                }
            }
        } else {
            updated.tabs[rawIndex].file = nil
        }
        persistConfigUpdate(updated, preserveRawTabIndex: activeRawTabIndex())
    }

    func updatePipelineTab(at rawIndex: Int, mutate: (inout TabSpec) -> Void) {
        guard config.tabs.indices.contains(rawIndex), config.tabs[rawIndex].type == .pipeline else { return }
        var updated = config
        mutate(&updated.tabs[rawIndex])
        persistConfigUpdate(updated, preserveRawTabIndex: activeRawTabIndex())
    }

    // MARK: 配置文件读写与语言切换

    func reloadConfigIfChanged(force: Bool = false) {
        guard fixedPreset == nil && !demo else { return }
        let date = ConfigStore.modificationDate()
        guard force || date != configDate else { return }
        configDate = date
        applyLoadedConfig(ConfigStore.load())
    }

    func editConfig() {
        guard fixedPreset == nil else { return }
        collapse()
        _ = ConfigStore.load()
        let file = ConfigStore.file
        if NSWorkspace.shared.urlForApplication(toOpen: file) != nil {
            NSWorkspace.shared.open(file)
        } else {
            NSWorkspace.shared.open([file], withApplicationAt: URL(fileURLWithPath: "/System/Applications/TextEdit.app"),
                                    configuration: NSWorkspace.OpenConfiguration())
        }
    }

    func setLanguage(_ code: String) {
        guard fixedPreset == nil, code.hasPrefix("zh") != L.zh else { return }
        ConfigStore.setLanguage(code)
        // lint-allow: safe-subprocess -- detached /bin/sh relaunch after language switch, no piped I/O
        let relaunch = Process()
        relaunch.executableURL = URL(fileURLWithPath: "/bin/sh")
        relaunch.arguments = ["-c", "sleep 0.6; /usr/bin/open \"$0\"", Bundle.main.bundlePath]
        try? relaunch.run()
        NSApp.terminate(nil)
    }

    // MARK: 配置持久化与热更新应用

    func activeRawTabIndex() -> Int? {
        let enabledIndices = config.tabs.indices.filter { config.tabs[$0].isEnabled }
        guard enabledIndices.indices.contains(tabIndex) else { return enabledIndices.first }
        return enabledIndices[tabIndex]
    }

    @discardableResult
    func persistConfigUpdate(_ updated: AppConfig, preserveRawTabIndex: Int?) -> Bool {
        var nextTabIndex = tabIndex
        if let preserveRaw = preserveRawTabIndex {
            let newEnabled = updated.tabs.indices.filter { updated.tabs[$0].isEnabled }
            if let mapped = newEnabled.firstIndex(of: preserveRaw) {
                nextTabIndex = mapped
            }
        }
        if !demo && fixedPreset == nil {
            do {
                try ConfigStore.save(updated)
                configDate = ConfigStore.modificationDate()
                applyLoadedConfig(ConfigStore.Loaded(config: updated, notice: nil), nextTabIndex: nextTabIndex)
                return true
            } catch {
                setConfigNotice(L.s("保存配置失败：\(error.localizedDescription)", "Couldn't save config: \(error.localizedDescription)"))
                return false
            }
        } else {
            applyLoadedConfig(ConfigStore.Loaded(config: updated, notice: nil), nextTabIndex: nextTabIndex)
            return true
        }
    }

    func applyLoadedConfig(_ loaded: ConfigStore.Loaded, nextTabIndex: Int? = nil) {
        let oldPanel = config.panel
        let oldHotkey = config.hotkey
        let oldObsidian = config.diarySource
        let oldGitHub = githubTabSpec
        let oldCalendar = calendarTabSpec
        let oldVisibleTabs = visibleTabs
        setConfig(loaded.config)
        setConfigNotice(loaded.notice)
        let newVisible = visibleTabs
        if let nextTabIndex, newVisible.indices.contains(nextTabIndex) {
            tabIndex = nextTabIndex
        } else if tabIndex >= newVisible.count {
            tabIndex = 0
        }
        obsidian.alignDays(presets: dayPresets, defaultDays: diarySource.resolvedDays)
        if let calSpec = calendarTabSpec {
            calendar.alignDays(presets: calSpec.resolvedCalendarDayPresets, defaultDays: calSpec.resolvedCalendarDays)
        }
        reminders.configChanged()
        if oldVisibleTabs != newVisible { pinned = [:] }
        loadPinned()
        if diarySource != oldObsidian {
            obsidian.updateWatcher(for: diarySource, demo: demo)
            obsidian.refresh(source: diarySource, force: true)
        }
        if githubTabSpec != oldGitHub { github.startPolling(spec: githubTabSpec, demo: demo) }
        if calendarTabSpec != oldCalendar {
            if calendarTabSpec != nil {
                if calendar.state == .ready {
                    calendar.refresh(force: true)
                } else {
                    Task { await calendar.connect() }
                }
            }
        }
        if tab.type == .jots { notes.refresh(folder: tab.folderName, force: true) }
        for spec in visibleTabs where spec.type == .pipeline {
            refreshPipelineFile(for: spec, force: true)
        }
        syncPipelineWatchers()
        if config.panel != oldPanel { panelChanged() }
        if config.hotkey != oldHotkey { hotKeyChanged() }
    }
}
