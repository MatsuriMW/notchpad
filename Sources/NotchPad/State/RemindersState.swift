import SwiftUI
#if canImport(NotchPadCore)
import NotchPadCore
#endif

/// 提醒事项领域状态：列表、授权、行内编辑、拖拽与 CRUD。
@MainActor
final class RemindersState: ObservableObject {
    @Published var lists: [String: [TodoItem]] = [:]
    @Published var state: SourceState = .idle
    @Published var sectionTarget: [Int: Int] = [:]
    @Published var editingItemID: String?
    @Published var editDraft = ""

    var titleDragActive = false
    var dragging: (id: String, at: Date)?

    var onMakeKey: () -> Void = {}
    var onEditingChanged: (Bool) -> Void = { _ in }
    var onBeginEdit: () -> Void = {}
    var onItemKeyRemoved: (String) -> Void = { _ in }
    var planProvider: () -> [(name: String, color: Color, doneSince: Date, includeDone: Bool)] = { [] }

    private let backend: TodoBackend
    private var gate = RefreshGate(minInterval: 15)
    private var reloadTask: Task<Void, Never>?

    init(backend: TodoBackend) {
        self.backend = backend
    }

    func markDirty() {
        gate.markDirty()
    }

    func connect() async {
        state = await backend.start { [weak self] in self?.scheduleReload() }
        if state == .ready {
            let plan = planProvider()
            backend.ensureLists(plan.map { ($0.name, $0.color) })
            await reload()
        }
    }

    func didExpand() {
        if state == .denied, backend.authorized {
            Task { await connect() }
        } else if gate.shouldRefresh() {
            Task { await reload() }
        }
    }

    func configChanged() {
        guard state == .ready else { return }
        let plan = planProvider()
        backend.ensureLists(plan.map { ($0.name, $0.color) })
        Task { await reload() }
    }

    func scheduleReload() {
        reloadTask?.cancel()
        reloadTask = Task {
            try? await Task.sleep(for: .milliseconds(300))
            guard !Task.isCancelled else { return }
            await reload()
        }
    }

    func reload() async {
        guard state == .ready else { return }
        gate.recordLoaded()
        let plan = planProvider()
        let backendRef = backend
        var result: [String: [TodoItem]] = [:]
        await withTaskGroup(of: (String, [TodoItem]).self) { group in
            for entry in plan {
                group.addTask {
                    let items = await backendRef.items(list: entry.name, doneSince: entry.doneSince, includeDone: entry.includeDone)
                    return (entry.name, items)
                }
            }
            for await (name, items) in group {
                result[name] = sorted(items)
            }
        }
        withAnimation(.easeOut(duration: 0.14)) { lists = result }
    }

    func items(_ list: String) -> [TodoItem] { lists[list] ?? [] }

    func openItems(_ list: String) -> [TodoItem] { items(list).filter { !$0.done } }

    func doneItems(_ tab: TabSpec, limit: Int? = 10) -> (items: [TodoItem], thisMonth: Int) {
        let monthStart = Calendar.current.dateInterval(of: .month, for: Date())?.start ?? Date()
        let done = (tab.stages ?? []).flatMap { items($0.listName) }.filter(\.done)
            .sorted(by: Self.doneIsBefore)
        let limited = limit.map { Array(done.prefix(max(0, $0))) } ?? done
        return (limited, done.filter { ($0.completed ?? .distantPast) >= monthStart }.count)
    }

    func add(_ title: String, list: String, priority: TaskPriority? = nil, dueDate: Date? = nil, dateOnly: Bool = false, completed: Bool = false, onAdded: ((TodoItem?) -> Void)? = nil) {
        let t = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { return }
        Task {
            guard let item = await backend.add(t, list: list, priority: priority, dueDate: dueDate, dateOnly: dateOnly, completed: completed) else {
                onAdded?(nil)
                return
            }
            withAnimation(.snappy) {
                lists[list] = sorted((lists[list] ?? []) + [item])
            }
            onAdded?(item)
        }
    }

    func setPriority(_ item: TodoItem, to priority: TaskPriority?) {
        guard item.priority != priority else { return }
        if let i = lists[item.list]?.firstIndex(where: { $0.id == item.id }) {
            withAnimation(.spring(response: 0.3, dampingFraction: 0.85)) {
                lists[item.list]?[i].priority = priority
            }
        }
        Task { await backend.setPriority(id: item.id, priority) }
    }

    func setDueDate(_ item: TodoItem, to dueDate: Date?) {
        guard item.dueDate != dueDate || item.dateOnly else { return }
        if let i = lists[item.list]?.firstIndex(where: { $0.id == item.id }) {
            withAnimation(.easeOut(duration: 0.14)) {
                lists[item.list]?[i].dueDate = dueDate
                lists[item.list]?[i].dateOnly = false
            }
        }
        Task { await backend.setDueDate(id: item.id, dueDate) }
    }

    func toggle(_ item: TodoItem) {
        let done = !item.done
        if let i = lists[item.list]?.firstIndex(where: { $0.id == item.id }) {
            lists[item.list]?[i].done = done
            lists[item.list]?[i].completed = done ? Date() : nil
        }
        Task { await backend.setDone(id: item.id, done) }
        Task {
            try? await Task.sleep(for: .milliseconds(240))
            withAnimation(.spring(response: 0.24, dampingFraction: 0.88)) {
                lists[item.list] = sorted(lists[item.list] ?? [])
            }
        }
    }

    func advance(_ item: TodoItem, in tab: TabSpec) {
        let names = (tab.stages ?? []).map(\.listName)
        if item.done {
            place(item, list: item.list, done: false)
        } else if let i = names.firstIndex(of: item.list), i + 1 < names.count {
            place(item, list: names[i + 1], done: false)
        } else {
            place(item, list: item.list, done: true)
        }
    }

    func place(_ item: TodoItem, list: String, done: Bool) {
        guard item.list != list || item.done != done else { return }
        var moved = item
        moved.list = list
        moved.done = done
        moved.completed = done ? (item.done ? item.completed : Date()) : nil
        withAnimation(.spring(response: 0.4, dampingFraction: 0.85)) {
            lists[item.list]?.removeAll { $0.id == item.id }
            lists[list] = sorted((lists[list] ?? []) + [moved])
        }
        Task {
            if done != item.done { await backend.setDone(id: item.id, done) }
            if list != item.list { await backend.move(id: item.id, toList: list) }
            scheduleReload()
        }
    }

    func beginEdit(_ item: TodoItem) {
        // Save any previously edited reminder before notifying the coordinator for this session.
        endEdit(save: true)
        onBeginEdit()
        onMakeKey()
        editDraft = item.title
        editingItemID = item.id
        onEditingChanged(true)
    }

    func endEdit(save: Bool) {
        guard let id = editingItemID else { return }
        editingItemID = nil
        onEditingChanged(false)
        guard save, let item = lists.values.lazy.flatMap({ $0 }).first(where: { $0.id == id }) else { return }
        rename(item, to: editDraft)
    }

    func rename(_ item: TodoItem, to title: String) {
        let t = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty, t != item.title else { return }
        if let i = lists[item.list]?.firstIndex(where: { $0.id == item.id }) { lists[item.list]?[i].title = t }
        Task { await backend.rename(id: item.id, title: t) }
    }

    func delete(_ item: TodoItem) {
        if editingItemID == item.id {
            editingItemID = nil
            onEditingChanged(false)
        }
        onItemKeyRemoved(item.pinKey)
        withAnimation(.snappy) { lists[item.list]?.removeAll { $0.id == item.id } }
        Task { await backend.delete(id: item.id) }
    }

    // MARK: 拖拽

    func beginDrag(_ item: TodoItem) {
        dragging = (item.id, Date())
    }

    func clearDrag() {
        dragging = nil
        titleDragActive = false
    }

    func drop(onList list: String, undone: Bool) -> Bool {
        guard let item = takeDragged() else { return false }
        place(item, list: list, done: undone ? false : item.done)
        return true
    }

    func dropDone() -> Bool {
        guard let item = takeDragged() else { return false }
        place(item, list: item.list, done: true)
        return true
    }

    private func takeDragged() -> TodoItem? {
        defer { dragging = nil }
        guard let d = dragging, Date().timeIntervalSince(d.at) < 60 else { return nil }
        return lists.values.lazy.flatMap { $0 }.first { $0.id == d.id }
    }

    private static func openIsBefore(_ lhs: TodoItem, _ rhs: TodoItem) -> Bool {
        if lhs.created != rhs.created { return lhs.created > rhs.created }
        return lhs.id < rhs.id
    }

    private static func doneIsBefore(_ lhs: TodoItem, _ rhs: TodoItem) -> Bool {
        let lc = lhs.completed ?? .distantPast
        let rc = rhs.completed ?? .distantPast
        if lc != rc { return lc > rc }
        if lhs.created != rhs.created { return lhs.created > rhs.created }
        return lhs.id < rhs.id
    }

    private func sorted(_ items: [TodoItem]) -> [TodoItem] {
        let open = items.filter { !$0.done }.sorted(by: Self.openIsBefore)
        let done = items.filter { $0.done }.sorted(by: Self.doneIsBefore)
        return open + done
    }
}
