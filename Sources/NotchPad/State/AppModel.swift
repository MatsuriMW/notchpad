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
    @Published var showingSettings = false {
        didSet {
            if !showingSettings { stopRecordingHotKey() }
        }
    }
    @Published var recordingHotKey = false
    @Published var hotKeyRegistrationFailed = false
    @Published var hotKeyNotice: String?
    @Published var tabIndex: Int {
        didSet {
            guard tabIndex != oldValue else { return }
            UserDefaults.standard.set(tabIndex, forKey: "tab")
            stopRecordingHotKey()
            endEdit(save: true)
            clearFocus()
            switch tab.type {
            case .jots: notes.refresh(folder: tab.folderName)
            case .github: github.refreshIfStale(spec: githubTabSpec)
            case .calendar: calendar.refresh()
            case .todo, .done: obsidian.refresh(spec: config.obsidian)
            case .pipeline: refreshPipelineFile(for: tab)
            default: break
            }
        }
    }
    @Published var expanded = false
    @Published var todoFocusTick = 0
    /// 仅供 NotchController（AppKit 悬停判断）读取，无需 @Published，避免输入框聚焦/失焦触发整树重绘。
    private(set) var editing = false
    var pickingFile = false
    var commandReturnHandler: (id: UUID, action: () -> Void)?
    @Published var pinned: [Int: PinnedState] = [:]

    let eventKitHub = EventKitHub()
    let reminders: RemindersState
    let calendar: CalendarState
    let obsidian: ObsidianState
    let github: GitHubState
    let notes: NotesState
    let pipelineFiles: MarkdownPipelineState
    let pins: PinState

    var makeKey: () -> Void = {}
    var collapse: () -> Void = {}
    var panelChanged: () -> Void = {}
    var hotKeyChanged: () -> Void = {}
    var hotKeyRecordingChanged: (Bool) -> Void = { _ in }

    let demo: Bool
    let fixedPreset: String?
    var configDate: Date?
    private var activeFocusIDs: Set<UUID> = []
    var pendingTodoFocus = false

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
        reminders.editingItemID != nil || obsidian.editingTaskID != nil || pipelineFiles.editingItemID != nil
    }

    var isInteractionActive: Bool {
        editing || reminders.titleDragActive || pipelineFiles.titleDragActive || hasActiveInlineEdit || recordingHotKey || pickingFile
    }

    var activeHotKey: HotKeyShortcut? {
        if case .enabled(let shortcut) = config.resolvedHotKey { return shortcut }
        return nil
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
        pipelineFiles = MarkdownPipelineState(backend: demo ? DemoMarkdownPipeline() : MarkdownPipelineStore())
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
            self.pipelineFiles.endEdit(save: false, spec: nil)
        }
        obsidian.onMakeKey = { [weak self] in self?.makeKey() }
        obsidian.onEditingChanged = { [weak self] _ in self?.syncEditingFlag() }
        obsidian.onBeginEdit = { [weak self] in
            self?.reminders.endEdit(save: false)
            self?.pipelineFiles.endEdit(save: false, spec: nil)
        }
        pipelineFiles.onMakeKey = { [weak self] in self?.makeKey() }
        pipelineFiles.onEditingChanged = { [weak self] _ in self?.syncEditingFlag() }
        pipelineFiles.onBeginEdit = { [weak self] in
            guard let self else { return }
            self.reminders.endEdit(save: false)
            self.obsidian.endEdit(save: false, spec: self.config.obsidian, pins: self.pins)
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

    func syncEditingFlag() {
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
        for spec in visibleTabs where spec.type == .pipeline {
            refreshPipelineFile(for: spec, force: true)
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
        case .pipeline:
            refreshPipelineFile(for: tab)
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
        for spec in visibleTabs where spec.type == .pipeline {
            refreshPipelineFile(for: spec, force: true)
        }
    }

    func endEdit(save: Bool) {
        reminders.endEdit(save: save)
        obsidian.endEdit(save: save, spec: config.obsidian, pins: pins)
        pipelineFiles.endEdit(save: save, spec: activePipelineSpecForEditing())
    }

    func clearDrag() {
        reminders.clearDrag()
        pipelineFiles.clearDrag()
    }

    // MARK: 颜色

    func accent(_ index: Int) -> Color {
        let tabs = visibleTabs
        let fallback = Theme.tabAccents[index % Theme.tabAccents.count]
        guard tabs.indices.contains(index) else { return fallback }
        return Theme.accentColor(hex: tabs[index].color, fallback: fallback)
    }

    func accent(for tab: TabSpec, rawIndex: Int) -> Color {
        Theme.accentColor(hex: tab.color, fallback: Theme.tabAccents[rawIndex % Theme.tabAccents.count])
    }

    func sectionColor(_ tab: TabSpec, _ i: Int) -> Color {
        Theme.accentColor(hex: tab.sections?[i].color, fallback: Theme.sectionColors[i % Theme.sectionColors.count])
    }

    // MARK: 全局快捷键录制状态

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

    // MARK: 内部配置写入辅助（保持 config/configNotice 对外部视图只读）

    func setConfig(_ value: AppConfig) {
        config = value
    }

    func setConfigNotice(_ notice: String?) {
        configNotice = notice
    }
}
