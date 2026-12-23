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
    @Published var tabIndex: Int {
        didSet {
            guard tabIndex != oldValue else { return }
            UserDefaults.standard.set(tabIndex, forKey: "tab")
            endEdit(save: true)
            editing = false
            switch tab.type {
            case .jots: notes.refresh(folder: tab.folderName)
            case .github: github.refreshIfStale(spec: githubTabSpec)
            case .todo, .done: obsidian.refresh(spec: config.obsidian)
            default: break
            }
        }
    }
    @Published var expanded = false
    /// 仅供 NotchController（AppKit 悬停判断）读取，无需 @Published，避免输入框聚焦/失焦触发整树重绘。
    var editing = false
    @Published var pinned: [Int: PinnedState] = [:]

    let reminders: RemindersState
    let obsidian: ObsidianState
    let github: GitHubState
    let notes: NotesState

    var makeKey: () -> Void = {}
    var collapse: () -> Void = {}
    var panelChanged: () -> Void = {}

    let demo: Bool
    private let fixedPreset: String?
    private var configDate: Date?

    var tab: TabSpec { config.tabs[min(tabIndex, config.tabs.count - 1)] }

    var dayPresets: [Int] {
        config.obsidian?.resolvedDayPresets ?? [1, 3, 7]
    }

    var githubTabSpec: TabSpec? {
        config.tabs.first { $0.type == .github }
    }

    var hasActiveInlineEdit: Bool {
        reminders.editingItemID != nil
    }

    var isInteractionActive: Bool {
        editing || reminders.titleDragActive || reminders.editingItemID != nil
    }

    init(demo: Bool, preset: String?) {
        self.demo = demo
        fixedPreset = preset
        let resolvedPreset = preset ?? (demo ? "personal" : nil)
        let loaded = resolvedPreset.map(ConfigStore.preset) ?? ConfigStore.load()
        config = loaded.config
        configNotice = loaded.notice
        configDate = resolvedPreset == nil ? ConfigStore.modificationDate() : nil
        tabIndex = min(UserDefaults.standard.integer(forKey: "tab"), max(0, loaded.config.tabs.count - 1))

        reminders = RemindersState(backend: demo ? DemoTodos() : RemindersStore())
        notes = NotesState(backend: demo ? DemoJots() : NotesStore())
        let defaultDays = loaded.config.obsidian?.resolvedDays ?? 1
        let presets = loaded.config.obsidian?.resolvedDayPresets ?? [1, 3, 7]
        obsidian = ObsidianState(backend: demo ? DemoObsidian() : ObsidianDiaryStore(), initialDays: defaultDays, presets: presets)
        let initialRepos = loaded.config.tabs.first(where: { $0.type == .github })?.repos ?? []
        github = GitHubState(backend: demo ? DemoGitHub() : GitHubStore(), demo: demo, initialRepos: initialRepos)

        reminders.planProvider = { [weak self] in self?.listPlan ?? [] }
        reminders.onMakeKey = { [weak self] in self?.makeKey() }
        reminders.onEditingChanged = { [weak self] flag in self?.editing = flag }
        obsidian.onDaysChanged = { [weak self] in
            guard let self else { return }
            self.obsidian.refresh(spec: self.config.obsidian, force: true)
            Task { await self.reminders.reload() }
        }
    }

    func start() {
        loadPinned()
        obsidian.refresh(spec: config.obsidian, force: true)
        github.startPolling(spec: githubTabSpec, demo: demo)
        Task { await reminders.connect() }
    }

    func didExpand() {
        reloadConfigIfChanged()
        loadPinned()
        reminders.didExpand()
        obsidian.refresh(spec: config.obsidian)
        github.refreshIfStale(spec: githubTabSpec, maxAge: 60)
        if tab.type == .jots { notes.refresh(folder: tab.folderName) }
    }

    func refreshAll() {
        reloadConfigIfChanged(force: true)
        loadPinned()
        Task { await reminders.reload() }
        obsidian.refresh(spec: config.obsidian, force: true)
        github.refresh(spec: githubTabSpec, force: true)
        if tab.type == .jots { notes.refresh(folder: tab.folderName, force: true) }
    }

    func endEdit(save: Bool) {
        reminders.endEdit(save: save)
    }

    func clearDrag() {
        reminders.clearDrag()
    }

    // MARK: 颜色

    func accent(_ index: Int) -> Color {
        Color(hex: config.tabs[index].color) ?? Theme.tabAccents[index % Theme.tabAccents.count]
    }

    func sectionColor(_ tab: TabSpec, _ i: Int) -> Color {
        Color(hex: tab.sections?[i].color) ?? Theme.sectionColors[i % Theme.sectionColors.count]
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

    private func apply(_ loaded: ConfigStore.Loaded) {
        let oldPanel = config.panel
        let oldObsidian = config.obsidian
        let oldGitHub = githubTabSpec
        config = loaded.config
        configNotice = loaded.notice
        if tabIndex >= config.tabs.count { tabIndex = 0 }
        obsidian.alignDays(presets: dayPresets, defaultDays: config.obsidian?.resolvedDays ?? 1)
        reminders.configChanged()
        loadPinned()
        if config.obsidian != oldObsidian { obsidian.refresh(spec: config.obsidian, force: true) }
        if githubTabSpec != oldGitHub { github.startPolling(spec: githubTabSpec, demo: demo) }
        if tab.type == .jots { notes.refresh(folder: tab.folderName, force: true) }
        if config.panel != oldPanel { panelChanged() }
    }

    var listPlan: [(name: String, color: Color, doneSince: Date)] {
        let cal = Calendar.current
        let today = cal.startOfDay(for: Date())
        let monthStart = cal.dateInterval(of: .month, for: Date())?.start ?? today
        let hasDoneTab = config.tabs.contains { $0.type == .done }
        let maxDoneDays = max(obsidian.diaryDays, dayPresets.max() ?? 7)
        let doneTabSince = cal.date(byAdding: .day, value: -(maxDoneDays - 1), to: today) ?? today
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
        for (i, tab) in config.tabs.enumerated() {
            if tab.type == .pipeline {
                for stage in tab.stages ?? [] { add(stage.listName, accent(i), pipelineSince) }
            }
            if tab.type == .sections || tab.type == .todo {
                for (j, s) in (tab.sections ?? []).enumerated() { add(s.listName, sectionColor(tab, j), sectionSince) }
            }
        }
        return plan
    }

    // MARK: Done 跨源汇总投影

    func unifiedDoneItems(days: Int) -> [UnifiedDoneItem] {
        let cal = Calendar.current
        let today = cal.startOfDay(for: Date())
        let cutoff = cal.date(byAdding: .day, value: -(max(1, days) - 1), to: today) ?? today

        var out: [UnifiedDoneItem] = []
        for task in obsidian.tasks where task.isDone && task.day >= cutoff {
            out.append(.obsidian(task))
        }

        var seenIDs = Set<String>()
        for (i, tab) in config.tabs.enumerated() {
            if tab.type == .pipeline {
                let c = accent(i)
                for stage in tab.stages ?? [] {
                    for item in reminders.items(stage.listName) where item.done {
                        let d = item.completed ?? item.created
                        guard d >= cutoff, seenIDs.insert(item.id).inserted else { continue }
                        out.append(.reminder(item, sourceLabel: stage.title, color: c))
                    }
                }
            }
            if tab.type == .sections || tab.type == .todo {
                for (j, s) in (tab.sections ?? []).enumerated() {
                    let c = sectionColor(tab, j)
                    for item in reminders.items(s.listName) where item.done {
                        let d = item.completed ?? item.created
                        guard d >= cutoff, seenIDs.insert(item.id).inserted else { continue }
                        out.append(.reminder(item, sourceLabel: s.title, color: c))
                    }
                }
            }
        }

        return out.sorted { $0.date > $1.date }
    }

    // MARK: 置顶卡片

    func loadPinned() {
        for (i, tab) in config.tabs.enumerated() {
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
