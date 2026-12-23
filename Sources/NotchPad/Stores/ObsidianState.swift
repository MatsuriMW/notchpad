import SwiftUI
#if canImport(NotchPadCore)
import NotchPadCore
#endif

/// Obsidian 最近 N 天日记任务领域状态。
@MainActor
final class ObsidianState: ObservableObject {
    @Published var tasks: [ObsidianTask] = []
    @Published var state: SourceState = .idle
    @Published var writeNotice: String?
    @Published var diaryDays: Int {
        didSet {
            guard diaryDays != oldValue else { return }
            UserDefaults.standard.set(diaryDays, forKey: "diaryDays")
            onDaysChanged()
        }
    }

    var onDaysChanged: () -> Void = {}

    private let backend: ObsidianBackend
    private var previousKeywords: [String: String] = [:]
    private var lastLoad = Date.distantPast

    var openTasks: [ObsidianTask] {
        tasks.filter { !$0.isDone }
    }

    init(backend: ObsidianBackend, initialDays: Int, presets: [Int]) {
        self.backend = backend
        let saved = UserDefaults.standard.integer(forKey: "diaryDays")
        diaryDays = presets.contains(saved) ? saved : initialDays
    }

    func alignDays(presets: [Int], defaultDays: Int) {
        if !presets.contains(diaryDays) {
            diaryDays = presets.contains(defaultDays) ? defaultDays : (presets.first ?? 1)
        }
    }

    func refresh(spec: ObsidianSpec?, force: Bool = false) {
        guard let spec else {
            tasks = []
            state = .idle
            return
        }
        guard force || Date().timeIntervalSince(lastLoad) > 1.5 else { return }
        lastLoad = Date()
        let days = max(diaryDays, 1)
        Task {
            switch await backend.loadTasks(spec: spec, days: days) {
            case .success(let loaded):
                withAnimation(.easeOut(duration: 0.18)) {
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

    func open(_ task: ObsidianTask, demo: Bool, collapse: () -> Void) {
        guard !demo else { return }
        collapse()
        backend.open(filePath: task.filePath)
    }
}
