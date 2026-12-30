import AppKit
import SwiftUI
#if canImport(NotchPadCore)
import NotchPadCore
#endif

/// 薄壳协调器：持有各领域状态切片与交互协调器，只发布面板外壳与配置级状态。
@MainActor
final class AppModel: ObservableObject {
    @Published private(set) var config: AppConfig
    @Published private(set) var configNotice: String?
    @Published var showingSettings = false {
        didSet {
            if showingSettings {
                search.close()
            } else {
                stopRecordingHotKey()
            }
        }
    }
    @Published var settingsSection: SettingsSection = .modules
    @Published var recordingHotKey = false
    @Published var hotKeyRegistrationFailed = false
    @Published var hotKeyNotice: String?
    @Published var tabIndex: Int {
        didSet {
            guard tabIndex != oldValue else { return }
            if !demo { UserDefaults.standard.set(tabIndex, forKey: "tab") }
            stopRecordingHotKey()
            endEdit(save: true)
            clearFocus()
            if search.scope == .allTabs {
                search.scope = .currentTab
            }
            switch tab.type {
            case .jots: notes.refresh(folder: tab.folderName)
            case .github: github.refreshIfStale(spec: githubTabSpec)
            case .calendar: calendar.refresh()
            case .todo, .doing, .done: obsidian.refresh(source: diarySource)
            case .pipeline: refreshPipelineFile(for: tab)
            default: break
            }
        }
    }
    @Published var showTimeHints: Bool {
        didSet {
            if !demo { UserDefaults.standard.set(showTimeHints, forKey: "showTimeHints") }
        }
    }
    @Published var expanded = false
    @Published var todoFocusTick = 0
    @Published var captureTargetDay: CaptureTargetDay = .today
    @Published var todoSortMode: TodoSortMode {
        didSet {
            guard !demo, todoSortMode != oldValue else { return }
            UserDefaults.standard.set(todoSortMode.rawValue, forKey: "todoSortMode")
        }
    }
    @Published var doingSortMode: TodoSortMode {
        didSet {
            guard !demo, doingSortMode != oldValue else { return }
            UserDefaults.standard.set(doingSortMode.rawValue, forKey: "doingSortMode")
        }
    }
    @Published var ideasSortMode: TodoSortMode {
        didSet {
            guard !demo, ideasSortMode != oldValue else { return }
            UserDefaults.standard.set(ideasSortMode.rawValue, forKey: "ideasSortMode")
        }
    }
    @Published var userPresets: [UserPreset] = []
    @Published var configSnapshots: [ConfigSnapshot] = []
    /// 仅供 NotchController（AppKit 悬停判断）读取，无需 @Published，避免输入框聚焦/失焦触发整树重绘。
    private(set) var editing = false
    var pickingFile = false
    @Published var pendingMissingFile: MissingFilePrompt?
    var commandReturnHandler: (id: UUID, action: () -> Void)? {
        get { interaction.commandReturnHandler }
        set { interaction.commandReturnHandler = newValue }
    }
    @Published var pinned: [Int: PinnedState] = [:]

    let eventKitHub = EventKitHub()
    let interaction = InlineEditCoordinator()
    let reminders: RemindersState
    let calendar: CalendarState
    let obsidian: DiaryTaskState
    let github: GitHubState
    let notes: JotsState
    let threadComposer: ThreadComposerState
    let pipelineFiles: MarkdownPipelineState
    let pins: PinState
    let todoProgress: TodoProgressState
    let search = SearchState()
    let fold: FoldState
    let updates: UpdateState
    let recordingCue = RecordingCueState()

    var makeKey: () -> Void = {}
    var collapse: () -> Void = {}
    var panelChanged: () -> Void = {}
    var hotKeyChanged: () -> Void = {}
    var hotKeyRecordingChanged: (Bool) -> Void = { _ in }
    var onQuickCaptureSubmitted: ((_ message: String, _ isError: Bool) -> Void)?

    let demo: Bool
    let fixedPreset: String?
    var configDate: Date?
    var pendingTodoFocus = false

    var visibleTabs: [TabSpec] { config.visibleTabs }

    var tab: TabSpec {
        let tabs = visibleTabs
        return tabs[min(tabIndex, max(0, tabs.count - 1))]
    }

    var diarySource: DiarySourceConfig {
        config.diarySource
    }

    var diaryDayBoundary: DayBoundary {
        config.diaryDayBoundary
    }

    var dayPresets: [Int] {
        diarySource.resolvedDayPresets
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
        interaction.hasActiveInlineEdit || reminders.editingItemID != nil || obsidian.editingTaskID != nil || pipelineFiles.editingItemID != nil || pipelineFiles.editingChild != nil
    }

    var isInteractionActive: Bool {
        editing || search.isPresented || reminders.titleDragActive || pipelineFiles.titleDragActive || todoProgress.isDragging || hasActiveInlineEdit || recordingHotKey || pickingFile || pendingMissingFile != nil
    }

    var activeHotKey: HotKeyShortcut? {
        if case .enabled(let shortcut) = config.resolvedHotKey { return shortcut }
        return nil
    }

    var activePanelSizePreset: PanelSizePreset? {
        PanelSizePolicy.activePreset(
            preset: config.panel?.size,
            customWidth: config.panel?.width,
            customHeight: config.panel?.height
        )
    }

    var nextPanelSizePreset: PanelSizePreset {
        PanelSizePolicy.nextTogglePreset(
            preset: config.panel?.size,
            customWidth: config.panel?.width,
            customHeight: config.panel?.height
        )
    }

    var customPanelDimensionsText: String? {
        PanelSizePolicy.customDimensionsText(
            preset: config.panel?.size,
            customWidth: config.panel?.width,
            customHeight: config.panel?.height
        )
    }

    init(demo: Bool, preset: String?) {
        self.demo = demo
        showTimeHints = demo || (UserDefaults.standard.object(forKey: "showTimeHints") as? Bool ?? true)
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
            presets: calTab?.resolvedCalendarDayPresets ?? [1, 3, 7], demo: demo
        )
        notes = JotsState(backend: demo ? DemoJots() : AppleNotesJotsStore())
        threadComposer = ThreadComposerState(backend: demo ? DemoXApiBackend() : XApiStore(), demo: demo)
        pipelineFiles = MarkdownPipelineState(backend: demo ? DemoMarkdownPipeline() : MarkdownPipelineStore())
        let initialDiarySource = loaded.config.diarySource
        let defaultDays = initialDiarySource.resolvedDays
        let presets = initialDiarySource.resolvedDayPresets
        let demoDiary = DemoDiaryBackend()
        obsidian = DiaryTaskState(
            obsidianBackend: demo ? demoDiary : ObsidianDiaryStore(),
            appleNotesBackend: demo ? demoDiary : AppleNotesDiaryStore(),
            initialDays: defaultDays,
            presets: presets, demo: demo
        )
        let initialGitHubTab = loaded.config.visibleTabs.first(where: { $0.type == .github })
        let initialGitHubConfig = initialGitHubTab?.resolvedGitHubConfig ?? GitHubTrackConfig()
        github = GitHubState(
            backend: demo ? DemoGitHub() : GitHubStore(),
            demo: demo,
            initialConfig: initialGitHubConfig,
            initialHideBots: initialGitHubTab?.hideBots ?? false
        )
        pins = PinState(demo: demo)
        todoProgress = TodoProgressState(demo: demo)
        fold = FoldState(demo: demo)
        updates = UpdateState(demo: demo)
        let savedSort = demo ? nil : UserDefaults.standard.string(forKey: "todoSortMode")
        todoSortMode = savedSort.flatMap(TodoSortMode.init(rawValue:)) ?? .smart
        let savedDoingSort = demo ? nil : UserDefaults.standard.string(forKey: "doingSortMode")
        doingSortMode = savedDoingSort.flatMap(TodoSortMode.init(rawValue:)) ?? savedSort.flatMap(TodoSortMode.init(rawValue:)) ?? .smart
        let savedIdeasSort = demo ? nil : UserDefaults.standard.string(forKey: "ideasSortMode")
        ideasSortMode = savedIdeasSort.flatMap(TodoSortMode.init(rawValue:)) ?? .smart

        wireDomainCoordinators()
        if !demo && fixedPreset == nil { refreshPresetLibrary() }
    }

    func start() {
        loadPinned()
        obsidian.updateWatcher(for: diarySource, demo: demo)
        obsidian.refresh(source: diarySource, force: true)
        github.startPolling(spec: githubTabSpec, demo: demo)
        updates.checkOnLaunchIfNeeded()
        Task { await reminders.connect() }
        if config.tabs.contains(where: { $0.type == .calendar }) {
            Task { await calendar.connect() }
        }
        for spec in visibleTabs where spec.type == .pipeline {
            refreshPipelineFile(for: spec, force: true)
        }
        syncPipelineWatchers()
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
        case .todo, .doing, .done:
            obsidian.didExpand(source: diarySource)
        case .github:
            github.refreshIfStale(spec: githubTabSpec, maxAge: 60)
        case .jots:
            notes.refresh(folder: tab.folderName)
        case .pipeline:
            refreshPipelineFile(for: tab)
            if tab.isMonthlyTemplate {
                syncPipelineWatchers()
            }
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
        obsidian.refresh(source: diarySource, force: true)
        github.refresh(spec: githubTabSpec, force: true)
        if tab.type == .jots { notes.refresh(folder: tab.folderName, force: true) }
        for spec in visibleTabs where spec.type == .pipeline {
            refreshPipelineFile(for: spec, force: true)
        }
        syncPipelineWatchers()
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

    // MARK: 内部配置写入辅助（保持 config/configNotice 对外部视图只读）

    func setConfig(_ value: AppConfig) {
        config = value
    }

    func setConfigNotice(_ notice: String?) {
        configNotice = notice
    }

    func setEditing(_ active: Bool) {
        editing = active
    }
}
