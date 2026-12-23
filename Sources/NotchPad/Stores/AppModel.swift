import AppKit
import SwiftUI

/// 薄壳协调器：持有领域状态切片，只发布面板外壳与配置级状态。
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
            if tab.type == .jots { notes.refresh(folder: tab.folderName) }
        }
    }
    @Published var expanded = false
    /// 仅供 NotchController（AppKit 悬停判断）读取，无需 @Published，避免输入框聚焦/失焦触发整树重绘。
    var editing = false
    @Published var pinned: [Int: PinnedState] = [:]

    let reminders: RemindersState
    let notes: NotesState

    var makeKey: () -> Void = {}
    var collapse: () -> Void = {}
    var panelChanged: () -> Void = {}

    let demo: Bool
    private let fixedPreset: String?
    private var configDate: Date?

    var tab: TabSpec { config.tabs[min(tabIndex, config.tabs.count - 1)] }

    var hasActiveInlineEdit: Bool {
        reminders.editingItemID != nil
    }

    var isInteractionActive: Bool {
        editing || reminders.titleDragActive || reminders.editingItemID != nil
    }

    init(demo: Bool, preset: String?) {
        self.demo = demo
        fixedPreset = preset
        let loaded = preset.map(ConfigStore.preset) ?? ConfigStore.load()
        config = loaded.config
        configNotice = loaded.notice
        configDate = preset == nil ? ConfigStore.modificationDate() : nil
        tabIndex = min(UserDefaults.standard.integer(forKey: "tab"), max(0, loaded.config.tabs.count - 1))

        reminders = RemindersState(backend: demo ? DemoTodos() : RemindersStore())
        notes = NotesState(backend: demo ? DemoJots() : NotesStore())

        reminders.planProvider = { [weak self] in self?.listPlan ?? [] }
        reminders.onMakeKey = { [weak self] in self?.makeKey() }
        reminders.onEditingChanged = { [weak self] flag in self?.editing = flag }
    }

    func start() {
        loadPinned()
        Task { await reminders.connect() }
    }

    func didExpand() {
        reloadConfigIfChanged()
        loadPinned()
        reminders.didExpand()
        if tab.type == .jots { notes.refresh(folder: tab.folderName) }
    }

    func refreshAll() {
        reloadConfigIfChanged(force: true)
        loadPinned()
        Task { await reminders.reload() }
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
        guard fixedPreset == nil else { return }
        let date = ConfigStore.modificationDate()
        guard force || date != configDate else { return }
        configDate = date
        apply(ConfigStore.load())
    }

    func applyPreset(_ name: String) {
        guard fixedPreset == nil else { return }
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
        config = loaded.config
        configNotice = loaded.notice
        if tabIndex >= config.tabs.count { tabIndex = 0 }
        reminders.configChanged()
        loadPinned()
        if tab.type == .jots { notes.refresh(folder: tab.folderName, force: true) }
        if config.panel != oldPanel { panelChanged() }
    }

    var listPlan: [(name: String, color: Color, doneSince: Date)] {
        let cal = Calendar.current
        let today = cal.startOfDay(for: Date())
        let monthStart = cal.dateInterval(of: .month, for: Date())?.start ?? today
        let pipelineSince = min(monthStart, cal.date(byAdding: .day, value: -30, to: today) ?? today)

        var plan: [(name: String, color: Color, doneSince: Date)] = []
        func add(_ name: String, _ color: Color, _ since: Date) {
            if let i = plan.firstIndex(where: { $0.name == name }) {
                plan[i].doneSince = min(plan[i].doneSince, since)
            } else {
                plan.append((name, color, since))
            }
        }
        for (i, tab) in config.tabs.enumerated() {
            for stage in tab.stages ?? [] where tab.type == .pipeline { add(stage.listName, accent(i), pipelineSince) }
            for (j, s) in (tab.sections ?? []).enumerated() where tab.type == .sections { add(s.listName, sectionColor(tab, j), today) }
        }
        return plan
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
