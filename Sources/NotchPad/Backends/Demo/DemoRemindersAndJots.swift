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
                                list: list, priority: priority, dueDate: dueDate, dateOnly: false)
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

    func setDone(id: String, _ done: Bool) async {
        for key in data.keys {
            guard let i = data[key]?.firstIndex(where: { $0.id == id }) else { continue }
            data[key]?[i].done = done
            data[key]?[i].completed = done ? Date() : nil
        }
    }

    func setPriority(id: String, _ priority: TaskPriority?) async {
        for key in data.keys {
            if let i = data[key]?.firstIndex(where: { $0.id == id }) {
                data[key]?[i].priority = priority
            }
        }
    }

    func setDueDate(id: String, _ dueDate: Date?) async {
        for key in data.keys {
            if let i = data[key]?.firstIndex(where: { $0.id == id }) {
                data[key]?[i].dueDate = dueDate
                data[key]?[i].dateOnly = false
            }
        }
    }

    func rename(id: String, title: String) async {
        for key in data.keys {
            if let i = data[key]?.firstIndex(where: { $0.id == id }) { data[key]?[i].title = title }
        }
    }

    func delete(id: String) async {
        for key in data.keys { data[key]?.removeAll { $0.id == id } }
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
