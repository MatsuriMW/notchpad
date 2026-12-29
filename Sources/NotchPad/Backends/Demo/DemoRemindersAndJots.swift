import Foundation
import SwiftUI
#if canImport(NotchPadCore)
import NotchPadCore
#endif

@MainActor
final class DemoTodos: TodoBackend {
    private var data: [String: [TodoItem]] = [:]

    init() {
        let now = Date()
        for (list, rows) in DemoData.todos {
            data[list] = rows.enumerated().map { idx, row in
                let (title, minutesAgo, done) = row
                let priority: TaskPriority? = ((list == "待办" || list == "To Do") && !done)
                    ? (idx == 0 ? .a : (idx == 1 ? .c : nil))
                    : nil
                let dueDate: Date? = {
                    guard !done else { return nil }
                    if (list == "Urgent, Not Important" || list == "紧急不重要") && idx == 0 {
                        return now.addingTimeInterval(45 * 60)
                    }
                    if (list == "To Do" || list == "待办") && idx == 0 {
                        return now.addingTimeInterval(-25 * 60)
                    }
                    return nil
                }()
                return TodoItem(id: UUID().uuidString, title: title, done: done,
                                created: now.addingTimeInterval(-minutesAgo * 60),
                                completed: done ? now.addingTimeInterval(-minutesAgo * 20) : nil,
                                list: list, priority: priority, dueDate: dueDate)
            }
            if list == "待办" || list == "To Do" {
                let cal = Calendar.current
                func sample(_ zh: String, _ en: String, day: Int, hour: Int?, repeats: Bool = false) {
                    let start = cal.date(byAdding: .day, value: day, to: cal.startOfDay(for: now)) ?? now
                    let due = hour.flatMap { cal.date(bySettingHour: $0, minute: 0, second: 0, of: start) } ?? start
                    data[list, default: []].append(TodoItem(id: UUID().uuidString, title: L.s(zh, en), done: false,
                        created: now, list: list, dueDate: due, dateOnly: hour == nil, repeats: repeats))
                }
                sample("缴纳本月电费", "Pay electricity bill", day: 0, hour: nil)
                sample("提交评审材料", "Send review slides", day: 0, hour: 14)
                sample("同步今日课堂笔记", "Sync class notes", day: 0, hour: 19, repeats: true)
                sample("确认评审名单", "Confirm review list", day: 1, hour: 10)
                sample("归还图书", "Return books", day: 4, hour: nil)
            }
        }
    }

    var authorized: Bool { true }
    func start(onChange: @escaping () -> Void) async -> SourceState { .ready }
    func ensureLists(_ lists: [(name: String, color: Color)]) {}
    func items(list: String, doneSince: Date, includeDone: Bool) async -> [TodoItem] {
        let all = data[list] ?? []
        return includeDone ? all : all.filter { !$0.done }
    }

    func add(_ title: String, list: String, priority: TaskPriority? = nil, dueDate: Date? = nil, dateOnly: Bool = false, completed: Bool = false) async -> TodoItem? {
        let now = Date()
        let item = TodoItem(id: UUID().uuidString, title: title, done: completed, created: now, completed: completed ? now : nil, list: list, priority: priority, dueDate: dueDate, dateOnly: dateOnly)
        data[list, default: []].insert(item, at: 0)
        return item
    }

    func update(_ item: TodoItem, from previous: TodoItem) async -> Bool {
        guard let i = data[item.list]?.firstIndex(where: { $0.id == item.id }) else { return false }
        data[item.list]?[i] = item
        return true
    }

    func setPriority(id: String, _ priority: TaskPriority?) async {
        for key in data.keys {
            if let i = data[key]?.firstIndex(where: { $0.id == id }) {
                data[key]?[i].priority = priority
            }
        }
    }

    func delete(_ item: TodoItem) async -> Bool {
        data[item.list]?.removeAll { $0.id == item.id }
        return true
    }

    func move(id: String, toList list: String) async {
        for key in data.keys {
            guard var item = data[key]?.first(where: { $0.id == id }) else { continue }
            data[key]?.removeAll { $0.id == id }
            item.list = list
            data[list, default: []].append(item)
            return
        }
    }
}

@MainActor
final class DemoJots: JotBackend {
    private var jots: [Jot] = DemoData.jots.enumerated().map { i, row in
        let cal = Calendar.current
        let day = cal.date(byAdding: .day, value: row.1, to: Date()) ?? Date()
        return Jot(id: "\(i)", text: row.0, date: cal.date(bySettingHour: row.2, minute: row.3, second: 0, of: day) ?? day)
    }

    func list(folder: String) async -> Result<[Jot], BackendError> { .success(jots) }

    func add(_ text: String, folder: String) async -> Result<Void, BackendError> {
        jots.insert(Jot(id: UUID().uuidString, text: text, date: Date()), at: 0)
        return .success(())
    }

    func open(id: String) async {}

    func delete(id: String) async { jots.removeAll { $0.id == id } }
}
