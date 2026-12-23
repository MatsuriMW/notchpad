import AppKit
import SwiftUI
#if canImport(NotchPadCore)
import NotchPadCore
#endif

/// 薄壳协调器：持有 4 个独立领域状态切片，只发布面板外壳与配置级状态。
@MainActor
final class AppModel: ObservableObject {
    @Published private(set) var config: AppConfig
    @Published private(set) var configNotice: String?
    @Published var showingSettings = false
    @Published var tabIndex: Int {
        didSet {
            guard tabIndex != oldValue else { return }
            UserDefaults.standard.set(tabIndex, forKey: "tab")
            endEdit(save: true)
            clearFocus()
            switch tab.type {
            case .jots: notes.refresh(folder: tab.folderName)
            case .github: github.refreshIfStale(spec: githubTabSpec)
            case .calendar: calendar.refresh()
            case .todo, .done: obsidian.refresh(spec: config.obsidian)
            default: break
            }
        }
    }
    @Published var expanded = false
    /// 仅供 NotchController（AppKit 悬停判断）读取，无需 @Published，避免输入框聚焦/失焦触发整树重绘。
    var editing = false
    var commandReturnHandler: (id: UUID, action: () -> Void)?
    @Published var pinned: [Int: PinnedState] = [:]

    let eventKitHub = EventKitHub()
    let reminders: RemindersState
    let calendar: CalendarState
    let obsidian: ObsidianState
    let github: GitHubState
    let notes: NotesState
    let pins: PinState

    var makeKey: () -> Void = {}
    var collapse: () -> Void = {}
    var panelChanged: () -> Void = {}

    let demo: Bool
    private let fixedPreset: String?
    private var configDate: Date?
    private var activeFocusIDs: Set<UUID> = []

    var visibleTabs: [TabSpec] { config.visibleTabs }

    var tab: TabSpec {
        let tabs = visibleTabs
        return tabs[min(tabIndex, max(0, tabs.count - 1))]
    }

    var diaryDayBoundary: DayBoundary {
        config.diaryDayBoundary
    }

    var dayPresets: [Int] {
        config.obsidian?.resolvedDayPresets ?? [1, 3, 7]
    }

    var githubTabSpec: TabSpec? {
        visibleTabs.first { $0.type == .github }
    }

    var calendarTabSpec: TabSpec? {
        visibleTabs.first { $0.type == .calendar }
    }

    var githubRawTabIndex: Int? {
        config.tabs.firstIndex { $0.type == .github }
    }

    var calendarRawTabIndex: Int? {
        config.tabs.firstIndex { $0.type == .calendar }
    }

    var primaryReminderListName: String? {
        visibleTabs.first(where: { $0.type == .todo })?.primaryTodoListName
            ?? visibleTabs.first(where: { $0.type == .sections })?.sections?.first?.listName
            ?? config.tabs.first(where: { $0.type == .todo })?.primaryTodoListName
    }

    var hasActiveInlineEdit: Bool {
        reminders.editingItemID != nil || obsidian.editingTaskID != nil
    }

    var isInteractionActive: Bool {
        editing || reminders.titleDragActive || hasActiveInlineEdit
    }

    init(demo: Bool, preset: String?) {
        self.demo = demo
        fixedPreset = preset
        let resolvedPreset = preset ?? (demo ? "personal" : nil)
        let loaded = resolvedPreset.map(ConfigStore.preset) ?? ConfigStore.load()
        config = loaded.config
        configNotice = loaded.notice
        configDate = resolvedPreset == nil ? ConfigStore.modificationDate() : nil
        tabIndex = min(UserDefaults.standard.integer(forKey: "tab"), max(0, loaded.config.visibleTabs.count - 1))

        reminders = RemindersState(backend: demo ? DemoTodos() : RemindersStore(hub: eventKitHub))
        let calTab = loaded.config.tabs.first { $0.type == .calendar }
        calendar = CalendarState(
            backend: demo ? DemoCalendar() : CalendarStore(hub: eventKitHub),
            initialDays: calTab?.resolvedCalendarDays ?? 1,
            presets: calTab?.resolvedCalendarDayPresets ?? [1, 3, 7]
        )
        notes = NotesState(backend: demo ? DemoJots() : NotesStore())
        let defaultDays = loaded.config.obsidian?.resolvedDays ?? 1
        let presets = loaded.config.obsidian?.resolvedDayPresets ?? [1, 3, 7]
        obsidian = ObsidianState(backend: demo ? DemoObsidian() : ObsidianDiaryStore(), initialDays: defaultDays, presets: presets)
        let initialGitHubConfig = loaded.config.visibleTabs.first(where: { $0.type == .github })?.resolvedGitHubConfig ?? GitHubTrackConfig()
        github = GitHubState(backend: demo ? DemoGitHub() : GitHubStore(), demo: demo, initialConfig: initialGitHubConfig)
        pins = PinState(demo: demo)

        github.isPanelExpanded = { [weak self] in self?.expanded ?? false }
        calendar.specProvider = { [weak self] in self?.calendarTabSpec }
        calendar.onRangeDaysChanged = { [weak self] in
            self?.calendar.refresh(force: true)
        }
        reminders.planProvider = { [weak self] in self?.listPlan ?? [] }
        reminders.onMakeKey = { [weak self] in self?.makeKey() }
        reminders.onEditingChanged = { [weak self] _ in self?.syncEditingFlag() }
        reminders.onBeginEdit = { [weak self] in
            guard let self else { return }
            self.obsidian.endEdit(save: false, spec: self.config.obsidian, pins: self.pins)
        }
        obsidian.onMakeKey = { [weak self] in self?.makeKey() }
        obsidian.onEditingChanged = { [weak self] _ in self?.syncEditingFlag() }
        obsidian.onBeginEdit = { [weak self] in
            self?.reminders.endEdit(save: false)
        }
        obsidian.onDaysChanged = { [weak self] in
            guard let self else { return }
            self.obsidian.refresh(spec: self.config.obsidian, force: true)
            Task { await self.reminders.reload() }
        }
    }

    func setFieldFocused(_ id: UUID, _ focused: Bool) {
        if focused {
            activeFocusIDs.insert(id)
        } else {
            activeFocusIDs.remove(id)
        }
        syncEditingFlag()
    }

    func clearFocus() {
        activeFocusIDs.removeAll()
        commandReturnHandler = nil
        syncEditingFlag()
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

    private func syncEditingFlag() {
        editing = !activeFocusIDs.isEmpty || hasActiveInlineEdit
    }

    func start() {
        loadPinned()
        obsidian.refresh(spec: config.obsidian, force: true)
        github.startPolling(spec: githubTabSpec, demo: demo)
        Task { await reminders.connect() }
        if config.tabs.contains(where: { $0.type == .calendar }) {
            Task { await calendar.connect() }
        }
    }

    func didExpand() {
        reloadConfigIfChanged()
        let ekChanged = eventKitHub.setPanelExpanded(true)
        if ekChanged {
            reminders.markDirty()
            calendar.markDirty()
        }
        if tab.type == .todo || tab.type == .sections {
            loadPinned()
        }
        reminders.didExpand()
        if calendarTabSpec != nil {
            if ekChanged {
                calendar.refresh(force: true)
            } else {
                calendar.didExpand()
            }
        }
        switch tab.type {
        case .todo, .done:
            obsidian.refresh(spec: config.obsidian)
        case .github:
            github.refreshIfStale(spec: githubTabSpec, maxAge: 60)
        case .jots:
            notes.refresh(folder: tab.folderName)
        default:
            break
        }
    }

    func didCollapse() {
        eventKitHub.setPanelExpanded(false)
    }

    func refreshAll() {
        reloadConfigIfChanged(force: true)
        loadPinned()
        Task { await reminders.reload() }
        if calendarTabSpec != nil {
            calendar.refresh(force: true)
        }
        obsidian.refresh(spec: config.obsidian, force: true)
        github.refresh(spec: githubTabSpec, force: true)
        if tab.type == .jots { notes.refresh(folder: tab.folderName, force: true) }
    }

    func endEdit(save: Bool) {
        reminders.endEdit(save: save)
        obsidian.endEdit(save: save, spec: config.obsidian, pins: pins)
    }

    func clearDrag() {
        reminders.clearDrag()
    }

    // MARK: 颜色

    func accent(_ index: Int) -> Color {
        let tabs = visibleTabs
        guard tabs.indices.contains(index) else { return Theme.tabAccents[index % Theme.tabAccents.count] }
        return Color(hex: tabs[index].color) ?? Theme.tabAccents[index % Theme.tabAccents.count]
    }

    func accent(for tab: TabSpec, rawIndex: Int) -> Color {
        Color(hex: tab.color) ?? Theme.tabAccents[rawIndex % Theme.tabAccents.count]
    }

    func sectionColor(_ tab: TabSpec, _ i: Int) -> Color {
        Color(hex: tab.sections?[i].color) ?? Theme.sectionColors[i % Theme.sectionColors.count]
    }

    // MARK: 设置与模块排序/开关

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

    func setObsidianDefaultDays(_ days: Int) {
        guard var obs = config.obsidian else { return }
        let clamped = DayRangePolicy.diary.clamp(days)
        obs.days = clamped
        var updated = config
        updated.obsidian = obs
        obsidian.setDiaryDaysSilently(clamped)
        persistConfigUpdate(updated, preserveRawTabIndex: activeRawTabIndex())
    }

    func setObsidianDayStart(_ boundary: DayBoundary) {
        guard var obs = config.obsidian else { return }
        obs.dayStart = boundary.isCustom ? boundary.formatted : nil
        var updated = config
        updated.obsidian = obs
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
        guard calendarRawTabIndex == nil, config.tabs.count < 8 else { return }
        var updated = config
        let defaultName = calendar.availableCalendars.first(where: { $0.title == "日历" })?.title
            ?? calendar.availableCalendars.first(where: { !$0.isSubscribed })?.title
            ?? L.s("日历", "Calendar")
        let newTab = TabSpec(
            type: .calendar,
            title: L.s("日程", "Calendar"),
            color: "#B399FF",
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

    private func activeRawTabIndex() -> Int? {
        let enabledIndices = config.tabs.indices.filter { config.tabs[$0].isEnabled }
        guard enabledIndices.indices.contains(tabIndex) else { return enabledIndices.first }
        return enabledIndices[tabIndex]
    }

    private func persistConfigUpdate(_ updated: AppConfig, preserveRawTabIndex: Int?) {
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
                apply(ConfigStore.Loaded(config: updated, notice: nil), nextTabIndex: nextTabIndex)
            } catch {
                configNotice = L.s("保存配置失败：\(error.localizedDescription)", "Couldn't save config: \(error.localizedDescription)")
            }
        } else {
            apply(ConfigStore.Loaded(config: updated, notice: nil), nextTabIndex: nextTabIndex)
        }
    }

    // MARK: 配置

    func reloadConfigIfChanged(force: Bool = false) {
        guard fixedPreset == nil && !demo else { return }
        let date = ConfigStore.modificationDate()
        guard force || date != configDate else { return }
        configDate = date
        apply(ConfigStore.load())
    }

    func applyPreset(_ name: String) {
        guard fixedPreset == nil && !demo else { return }
        ConfigStore.write(preset: name)
        reloadConfigIfChanged(force: true)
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
        let relaunch = Process()
        relaunch.executableURL = URL(fileURLWithPath: "/bin/sh")
        relaunch.arguments = ["-c", "sleep 0.6; /usr/bin/open \"$0\"", Bundle.main.bundlePath]
        try? relaunch.run()
        NSApp.terminate(nil)
    }

    private func apply(_ loaded: ConfigStore.Loaded, nextTabIndex: Int? = nil) {
        let oldPanel = config.panel
        let oldObsidian = config.obsidian
        let oldGitHub = githubTabSpec
        let oldCalendar = calendarTabSpec
        let oldVisibleTabs = visibleTabs
        config = loaded.config
        configNotice = loaded.notice
        let newVisible = visibleTabs
        if let nextTabIndex, newVisible.indices.contains(nextTabIndex) {
            tabIndex = nextTabIndex
        } else if tabIndex >= newVisible.count {
            tabIndex = 0
        }
        obsidian.alignDays(presets: dayPresets, defaultDays: config.obsidian?.resolvedDays ?? 1)
        if let calSpec = calendarTabSpec {
            calendar.alignDays(presets: calSpec.resolvedCalendarDayPresets, defaultDays: calSpec.resolvedCalendarDays)
        }
        reminders.configChanged()
        if oldVisibleTabs != newVisible { pinned = [:] }
        loadPinned()
        if config.obsidian != oldObsidian { obsidian.refresh(spec: config.obsidian, force: true) }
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
        if config.panel != oldPanel { panelChanged() }
    }

    var listPlan: [(name: String, color: Color, doneSince: Date)] {
        let cal = Calendar.current
        let boundary = diaryDayBoundary
        let today = cal.startOfDay(for: Date())
        let monthStart = cal.dateInterval(of: .month, for: Date())?.start ?? today
        let tabs = visibleTabs
        let hasDoneTab = tabs.contains { $0.type == .done }
        let maxDoneDays = max(obsidian.diaryDays, dayPresets.max() ?? 7)
        let doneTabSince = boundary.lookbackInterval(days: maxDoneDays).realStart
        let pipelineSince = min(monthStart, cal.date(byAdding: .day, value: -30, to: today) ?? today, hasDoneTab ? doneTabSince : today)
        let sectionSince = hasDoneTab ? min(today, doneTabSince) : today

        var plan: [(name: String, color: Color, doneSince: Date)] = []
        func add(_ name: String, _ color: Color, _ since: Date) {
            if let i = plan.firstIndex(where: { $0.name == name }) {
                plan[i].doneSince = min(plan[i].doneSince, since)
            } else {
                plan.append((name, color, since))
            }
        }
        for (i, tab) in tabs.enumerated() {
            if tab.type == .pipeline {
                for stage in tab.stages ?? [] { add(stage.listName, accent(i), pipelineSince) }
            }
            if tab.type == .sections {
                for (j, s) in (tab.sections ?? []).enumerated() { add(s.listName, sectionColor(tab, j), sectionSince) }
            }
            if tab.type == .todo {
                let todoColor = accent(i)
                for (j, listName) in tab.todoListNames.enumerated() {
                    let c = (tab.sections?.indices.contains(j) == true && tab.list == nil)
                        ? sectionColor(tab, j)
                        : todoColor
                    add(listName, c, sectionSince)
                }
            }
            if tab.type == .done, let listName = tab.list?.trimmingCharacters(in: .whitespacesAndNewlines), !listName.isEmpty {
                add(listName, accent(i), sectionSince)
            }
        }
        return plan
    }

    // MARK: Done 跨源汇总投影

    func unifiedDoneItems(days: Int) -> [UnifiedDoneItem] {
        let cal = Calendar.current
        let boundary = diaryDayBoundary
        let bounds = boundary.lookbackInterval(days: days, calendar: cal)

        var out: [UnifiedDoneItem] = []
        for task in obsidian.tasks where task.isDone && cal.startOfDay(for: task.day) >= bounds.oldestLogicalDay {
            out.append(.obsidian(task))
        }

        var seenIDs = Set<String>()
        for (i, tab) in visibleTabs.enumerated() {
            if tab.type == .pipeline {
                let c = accent(i)
                for stage in tab.stages ?? [] {
                    for item in reminders.items(stage.listName) where item.done {
                        let d = item.completed ?? item.created
                        guard d >= bounds.realStart, seenIDs.insert(item.id).inserted else { continue }
                        out.append(.reminder(item, sourceLabel: stage.title, color: c))
                    }
                }
            }
            if tab.type == .sections {
                for (j, s) in (tab.sections ?? []).enumerated() {
                    let c = sectionColor(tab, j)
                    for item in reminders.items(s.listName) where item.done {
                        let d = item.completed ?? item.created
                        guard d >= bounds.realStart, seenIDs.insert(item.id).inserted else { continue }
                        out.append(.reminder(item, sourceLabel: s.title, color: c))
                    }
                }
            }
            if tab.type == .todo {
                let c = accent(i)
                for listName in tab.todoListNames {
                    for item in reminders.items(listName) where item.done {
                        let d = item.completed ?? item.created
                        guard d >= bounds.realStart, seenIDs.insert(item.id).inserted else { continue }
                        out.append(.reminder(item, sourceLabel: L.s("提醒", "Reminder"), color: c))
                    }
                }
            }
            if tab.type == .done, let listName = tab.list?.trimmingCharacters(in: .whitespacesAndNewlines), !listName.isEmpty {
                let c = accent(i)
                for item in reminders.items(listName) where item.done {
                    let d = item.completed ?? item.created
                    guard d >= bounds.realStart, seenIDs.insert(item.id).inserted else { continue }
                    out.append(.reminder(item, sourceLabel: L.s("提醒", "Reminder"), color: c))
                }
            }
        }

        return out.sorted { $0.date > $1.date }
    }

    // MARK: 置顶卡片

    func loadPinned() {
        for (i, tab) in visibleTabs.enumerated() {
            guard let spec = tab.pinned else { continue }
            if demo {
                pinned[i] = PinnedState(list: DemoData.pinned, error: nil)
                continue
            }
            let path = spec.path, heading = spec.heading
            Task {
                let result = await Task.detached { PinnedFile.load(path, heading: heading) }.value
                let state: PinnedState
                switch result {
                case .success(let list): state = PinnedState(list: list, error: nil)
                case .failure(let e): state = PinnedState(list: nil, error: e.message)
                }
                if pinned[i] != state { withAnimation(.easeOut(duration: 0.2)) { pinned[i] = state } }
            }
        }
    }

    func openPinned(_ spec: PinnedSpec) {
        guard !demo else { return }
        collapse()
        let path = spec.path
        var dir = URL(fileURLWithPath: path).deletingLastPathComponent()
        while dir.path != "/" {
            if FileManager.default.fileExists(atPath: dir.appendingPathComponent(".obsidian").path) {
                var c = URLComponents()
                c.scheme = "obsidian"
                c.host = "open"
                c.queryItems = [URLQueryItem(name: "path", value: path)]
                if let url = c.url { NSWorkspace.shared.open(url); return }
            }
            dir = dir.deletingLastPathComponent()
        }
        NSWorkspace.shared.open(URL(fileURLWithPath: path))
    }
}
