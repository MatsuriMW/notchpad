import SwiftUI
#if canImport(NotchPadCore)
import NotchPadCore
#endif

/// Obsidian 最近 N 天日记任务领域状态。
@MainActor
final class ObsidianState: ObservableObject {
    @Published var tasks: [ObsidianTask] = []
    @Published private(set) var keywordConfig: ObsidianKeywordConfig = .default
    @Published var state: SourceState = .idle
    @Published var writeNotice: String?
    @Published var editingTaskID: String?
    @Published var editDraft = ""
    @Published var diaryDays: Int {
        didSet {
            guard diaryDays != oldValue else { return }
            UserDefaults.standard.set(diaryDays, forKey: "diaryDays")
            if !suppressDaysChangedCallback {
                onDaysChanged()
            }
        }
    }

    var onDaysChanged: () -> Void = {}
    var onMakeKey: () -> Void = {}
    var onEditingChanged: (Bool) -> Void = { _ in }
    var onBeginEdit: () -> Void = {}
    var onTaskKeyRenamed: (_ oldKey: String, _ newKey: String) -> Void = { _, _ in }
    var onTaskMovedKey: (_ oldKey: String, _ newKey: String) -> Void = { _, _ in }
    var onTaskKeyRemoved: (String) -> Void = { _ in }

    private let backend: ObsidianBackend
    private var previousKeywords: [String: String] = [:]
    private var gate = RefreshGate(minInterval: 1.5)
    private var suppressDaysChangedCallback = false

    var openTasks: [ObsidianTask] {
        tasks.filter { !$0.isDone }
    }

    var doingTasks: [ObsidianTask] {
        tasks.filter { $0.isActive(using: keywordConfig) }
    }

    init(backend: ObsidianBackend, initialDays: Int, presets: [Int]) {
        self.backend = backend
        let saved = UserDefaults.standard.integer(forKey: "diaryDays")
        diaryDays = DayRangePolicy.diary.resolveInitial(saved: saved, configured: initialDays)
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

    func refresh(spec: ObsidianSpec?, force: Bool = false) {
        guard let spec else {
            tasks = []
            state = .idle
            return
        }
        guard gate.shouldRefresh(force: force) else { return }
        gate.recordLoaded()
        let days = max(diaryDays, 1)
        Task {
            async let kwTask = backend.activeKeywordConfig(spec: spec)
            let result = await backend.loadTasks(spec: spec, days: days)
            let kwConfig = await kwTask
            switch result {
            case .success(let loaded):
                withAnimation(.easeOut(duration: 0.12)) {
                    if keywordConfig != kwConfig { keywordConfig = kwConfig }
                    tasks = loaded
                    state = .ready
                }
            case .failure(let err):
                state = err.denied ? .denied : .failed(err.message)
            }
        }
    }

    func toggle(_ task: ObsidianTask, spec: ObsidianSpec?) {
        writeNotice = nil
        let restoreKey = "\(task.filePath)::\(task.lineIndex)"
        let restoreKw: String
        if !task.isDone {
            let kw = task.isCheckbox ? "TODO" : task.keyword
            previousKeywords[restoreKey] = kw
            restoreKw = kw
        } else {
            restoreKw = previousKeywords[restoreKey] ?? "TODO"
        }

        Task {
            switch await backend.toggleDone(task: task, restoreKeyword: restoreKw) {
            case .success(let updated):
                withAnimation(.spring(response: 0.35, dampingFraction: 0.85)) {
                    if let idx = tasks.firstIndex(where: { $0.id == task.id }) {
                        tasks[idx] = updated
                    }
                }
            case .failure(let err):
                writeNotice = err.localizedMessage
                refresh(spec: spec, force: true)
            }
        }
    }

    func setKeyword(_ task: ObsidianTask, to keyword: String, spec: ObsidianSpec?) {
        let normalized = keyword.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        guard !normalized.isEmpty, (task.isCheckbox || task.keyword != normalized) else { return }
        writeNotice = nil
        Task {
            switch await backend.setKeyword(task: task, keyword: normalized, spec: spec) {
            case .success(let updated):
                withAnimation(.spring(response: 0.22, dampingFraction: 0.88)) {
                    if let idx = tasks.firstIndex(where: { $0.id == task.id }) {
                        tasks[idx] = updated
                    }
                }
            case .failure(let err):
                writeNotice = err.localizedMessage
                refresh(spec: spec, force: true)
            }
        }
    }

    func setPriority(_ task: ObsidianTask, to priority: TaskPriority?, spec: ObsidianSpec?) {
        guard task.priority != priority else { return }
        writeNotice = nil
        Task {
            switch await backend.setPriority(task: task, priority: priority) {
            case .success(let updated):
                withAnimation(.spring(response: 0.3, dampingFraction: 0.85)) {
                    if let idx = tasks.firstIndex(where: { $0.id == task.id }) {
                        tasks[idx] = updated
                    }
                }
            case .failure(let err):
                writeNotice = err.localizedMessage
                refresh(spec: spec, force: true)
            }
        }
    }

    func append(_ title: String, priority: TaskPriority?, spec: ObsidianSpec?, keyword: String = "TODO", onSuccess: (() -> Void)? = nil, onFailure: ((String) -> Void)? = nil) {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, let spec else { return }
        writeNotice = nil
        Task {
            switch await backend.appendTask(spec: spec, title: trimmed, priority: priority, keyword: keyword) {
            case .success(let created):
                withAnimation(.snappy) {
                    tasks.insert(created, at: 0)
                }
                refresh(spec: spec, force: true)
                onSuccess?()
            case .failure(let err):
                let msg = err.localizedMessage
                writeNotice = msg
                onFailure?(msg)
            }
        }
    }

    func appendOutline(
        _ rawText: String,
        priority: TaskPriority?,
        targetDay: CaptureTargetDay,
        spec: ObsidianSpec?,
        keyword: String = "TODO",
        onResult: ((Result<Int, BackendError>) -> Void)? = nil
    ) {
        guard !rawText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, let spec else { return }
        writeNotice = nil
        Task {
            switch await backend.appendOutline(
                spec: spec,
                rawText: rawText,
                priority: priority,
                keyword: keyword,
                dayOffset: targetDay.rawValue
            ) {
            case .success(let created):
                if targetDay == .today && !created.isEmpty {
                    withAnimation(.snappy) {
                        tasks.insert(contentsOf: created, at: 0)
                    }
                    refresh(spec: spec, force: true)
                }
                if created.isEmpty {
                    let msg = L.s("待办内容不能为空", "Task content cannot be empty")
                    writeNotice = msg
                    onResult?(.failure(BackendError(message: msg)))
                } else {
                    onResult?(.success(created.count))
                }
            case .failure(let err):
                let msg = err.localizedMessage
                writeNotice = msg
                onResult?(.failure(BackendError(message: msg)))
            }
        }
    }

    func moveToTomorrow(
        _ task: ObsidianTask,
        spec: ObsidianSpec?,
        pins: PinState,
        onResult: ((Result<Int, BackendError>) -> Void)? = nil
    ) {
        guard let spec else { return }
        writeNotice = nil
        Task {
            switch await backend.moveToTomorrow(task: task, spec: spec) {
            case .success(let moved):
                if editingTaskID == task.id {
                    editingTaskID = nil
                    onEditingChanged(false)
                }
                let newPinKey = ObsidianTask.makePinKey(filePath: moved.targetFilePath, title: task.title)
                pins.unpin(task.pinKey)
                onTaskMovedKey(task.pinKey, newPinKey)
                withAnimation(.snappy) {
                    tasks.removeAll { $0.id == task.id }
                }
                refresh(spec: spec, force: true)
                onResult?(.success(moved.movedLineCount))
            case .failure(let err):
                let msg = err.localizedMessage
                writeNotice = msg
                refresh(spec: spec, force: true)
                onResult?(.failure(BackendError(message: msg)))
            }
        }
    }

    func beginEdit(_ task: ObsidianTask) {
        onBeginEdit()
        onMakeKey()
        editDraft = task.rawTitle
        editingTaskID = task.id
        onEditingChanged(true)
    }

    func endEdit(save: Bool, spec: ObsidianSpec?, pins: PinState) {
        guard let id = editingTaskID else { return }
        editingTaskID = nil
        onEditingChanged(false)
        guard save, let task = tasks.first(where: { $0.id == id }) else { return }
        updateTitle(task, to: editDraft, spec: spec, pins: pins)
    }

    func updateTitle(_ task: ObsidianTask, to newTitle: String, spec: ObsidianSpec?, pins: PinState) {
        let trimmed = newTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed != task.rawTitle else { return }
        writeNotice = nil
        Task {
            switch await backend.updateTitle(task: task, newTitle: trimmed) {
            case .success(let updated):
                pins.renameKey(from: task.pinKey, to: updated.pinKey)
                onTaskKeyRenamed(task.pinKey, updated.pinKey)
                withAnimation(.easeOut(duration: 0.16)) {
                    if let idx = tasks.firstIndex(where: { $0.id == task.id }) {
                        tasks[idx] = updated
                    }
                }
            case .failure(let err):
                writeNotice = err.localizedMessage
                refresh(spec: spec, force: true)
            }
        }
    }

    func delete(
        _ task: ObsidianTask,
        includeChildren: Bool,
        spec: ObsidianSpec?,
        pins: PinState,
        onNeedsChildrenConfirm: ((Int) -> Void)? = nil
    ) {
        writeNotice = nil
        Task {
            switch await backend.delete(task: task, includeChildren: includeChildren) {
            case .success:
                if editingTaskID == task.id {
                    editingTaskID = nil
                    onEditingChanged(false)
                }
                pins.unpin(task.pinKey)
                onTaskKeyRemoved(task.pinKey)
                withAnimation(.snappy) {
                    tasks.removeAll { $0.id == task.id }
                }
                refresh(spec: spec, force: true)
            case .failure(.hasChildren(let count)):
                onNeedsChildrenConfirm?(count)
            case .failure(let err):
                writeNotice = err.localizedMessage
                refresh(spec: spec, force: true)
            }
        }
    }

    func open(_ task: ObsidianTask, demo: Bool, collapse: () -> Void) {
        guard !demo else { return }
        collapse()
        backend.open(filePath: task.filePath)
    }

    func openWikiLink(_ link: WikiLink, spec: ObsidianSpec?, demo: Bool, collapse: () -> Void) {
        guard !demo, let spec else { return }
        collapse()
        backend.openWikiLink(link, vaultPath: spec.resolvedVaultPath)
    }
}
