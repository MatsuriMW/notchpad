import SwiftUI
#if canImport(NotchPadCore)
import NotchPadCore
#endif

/// 统一日记任务状态：Obsidian 日记与 macOS 备忘录（未配置 Obsidian 时自动绑定）共用同一套状态切片。
@MainActor
final class DiaryTaskState: ObservableObject {
    @Published var tasks: [ObsidianTask] = [] {
        didSet { rebuildLanes() }
    }
    @Published private(set) var resolvedWindow: DiaryLookbackWindow?
    @Published private(set) var keywordConfig: ObsidianKeywordConfig = .default {
        didSet {
            if keywordConfig != oldValue { rebuildLanes() }
        }
    }
    private(set) var todoTasks: [ObsidianTask] = []
    private(set) var doingTasks: [ObsidianTask] = []
    private(set) var doneTasks: [ObsidianTask] = []
    @Published var state: SourceState = .idle
    @Published var writeNotice: String?
    @Published var editingTaskID: String?
    @Published var editDraft = ""
    var editingTask: ObsidianTask?
    private let demo: Bool
    @Published var diaryDays: Int {
        didSet {
            guard diaryDays != oldValue else { return }
            if !demo { UserDefaults.standard.set(diaryDays, forKey: "diaryDays") }
            if !suppressDaysChangedCallback {
                onDaysChanged()
            }
        }
    }

    var onDaysChanged: () -> Void = {}
    var onEffectiveWindowExpanded: () -> Void = {}
    var onMakeKey: () -> Void = {}
    var onEditingChanged: (Bool) -> Void = { _ in }
    var onBeginEdit: () -> Void = {}
    var onTaskKeyRenamed: (_ oldKey: String, _ newKey: String) -> Void = { _, _ in }
    var onTaskMovedKey: (_ oldKey: String, _ newKey: String) -> Void = { _, _ in }
    var onTaskKeyRemoved: (String) -> Void = { _ in }
    var isPanelExpanded: () -> Bool = { false }
    var sourceProvider: () -> DiarySourceConfig = { .appleNotes(AppleNotesDiarySpec()) }

    let obsidianBackend: DiaryTaskBackend
    let appleNotesBackend: DiaryTaskBackend
    private var watcher: ObsidianDiaryWatcher?
    private var dirtyFromWatcher = false
    var previousKeywords: [String: String] = [:]
    private var gate = RefreshGate(minInterval: 1.5)
    private var suppressDaysChangedCallback = false
    private var activeSource: DiarySourceConfig?

    private func rebuildLanes() {
        var todo: [ObsidianTask] = []
        var doing: [ObsidianTask] = []
        var done: [ObsidianTask] = []
        let kw = keywordConfig
        for task in tasks {
            if task.isDone {
                if !task.isAgentRecord { done.append(task) }
            } else if task.isInDoingLane(using: kw) {
                doing.append(task)
            } else if !task.isAgentRecord {
                todo.append(task)
            }
        }
        todoTasks = todo
        doingTasks = doing
        doneTasks = done
    }

    var effectiveLookbackDays: Int {
        if let window = resolvedWindow, window.requestedDays == max(diaryDays, 1) {
            return window.effectiveSpanDays
        }
        return max(diaryDays, 1)
    }

    init(obsidianBackend: DiaryTaskBackend, appleNotesBackend: DiaryTaskBackend, initialDays: Int, presets: [Int], demo: Bool) {
        self.demo = demo
        self.obsidianBackend = obsidianBackend
        self.appleNotesBackend = appleNotesBackend
        let saved = demo ? 0 : UserDefaults.standard.integer(forKey: "diaryDays")
        diaryDays = DayRangePolicy.diary.resolveInitial(saved: saved, configured: initialDays)
        self.watcher = ObsidianDiaryWatcher { [weak self] in
            self?.handleWatcherEvent()
        }
    }

    func backend(for source: DiarySourceConfig) -> DiaryTaskBackend {
        switch source {
        case .obsidian: return obsidianBackend
        case .appleNotes: return appleNotesBackend
        }
    }

    func updateWatcher(for source: DiarySourceConfig, demo: Bool) {
        if demo {
            watcher?.stop()
            return
        }
        watcher?.update(spec: source.obsidianSpec)
    }

    func stopWatcher() {
        watcher?.stop()
    }

    func alignDays(presets: [Int], defaultDays: Int) {
        if !DayRangePolicy.diary.allowedRange.contains(diaryDays) {
            setDiaryDaysSilently(presets.contains(defaultDays) ? defaultDays : (presets.first ?? 1))
        }
    }

    func setDiaryDaysSilently(_ days: Int) {
        suppressDaysChangedCallback = true
        diaryDays = DayRangePolicy.diary.clamp(days)
        suppressDaysChangedCallback = false
    }

    func markDirty() {
        dirtyFromWatcher = true
        gate.markDirty()
    }

    func didExpand(source: DiarySourceConfig) {
        if dirtyFromWatcher {
            dirtyFromWatcher = false
            refresh(source: source, force: true)
        } else {
            refresh(source: source)
        }
    }

    func refresh(source: DiarySourceConfig, force: Bool = false) {
        if activeSource != source {
            activeSource = source
            dirtyFromWatcher = false
            gate.markDirty()
        }
        guard force || dirtyFromWatcher || gate.shouldRefresh(force: false) else { return }
        dirtyFromWatcher = false
        gate.recordLoaded()
        let days = max(diaryDays, 1)
        let activeBackend = backend(for: source)
        Task {
            async let kwTask = activeBackend.activeKeywordConfig(source: source)
            let result = await activeBackend.loadTasks(source: source, days: days)
            let kwConfig = await kwTask
            guard activeSource == source else { return }
            switch result {
            case .success(let loaded):
                let previousOldest = resolvedWindow?.oldestLogicalDay
                withAnimation(.easeOut(duration: 0.12)) {
                    if keywordConfig != kwConfig { keywordConfig = kwConfig }
                    tasks = loaded.tasks
                    resolvedWindow = loaded.window
                    state = .ready
                }
                let didExpand: Bool
                if let previousOldest {
                    didExpand = loaded.window.oldestLogicalDay < previousOldest
                } else {
                    didExpand = loaded.window.isBackfilled
                }
                if didExpand {
                    onEffectiveWindowExpanded()
                }
            case .failure(let err):
                state = err.denied ? .denied : .failed(err.message)
            }
        }
    }

    private func handleWatcherEvent() {
        guard isPanelExpanded() else {
            markDirty()
            return
        }
        refresh(source: sourceProvider(), force: true)
    }
}
