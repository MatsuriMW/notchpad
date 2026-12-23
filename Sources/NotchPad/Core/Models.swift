import SwiftUI
#if canImport(NotchPadCore)
import NotchPadCore
#endif

struct TodoItem: Identifiable, Equatable {
    let id: String
    var title: String
    var done: Bool
    var created: Date
    var completed: Date?
    /// 在提醒事项的哪个列表里 / the Reminders list it lives in
    var list: String
}

struct Jot: Identifiable, Equatable {
    let id: String
    var text: String
    var date: Date

    /// 列表里只显示一句：第一行，遇到句号、问号、感叹号、分号就截断
    var headline: String {
        let first = text.split(whereSeparator: \.isNewline).first.map(String.init) ?? text
        if let end = first.firstIndex(where: { "。！？；!?;".contains($0) }), end != first.startIndex {
            return String(first[..<end])
        }
        return first
    }
}

enum SourceState: Equatable {
    case idle, ready, denied
    case failed(String)
}

struct BackendError: Error {
    var message: String
    var denied = false
}

struct PinnedState: Equatable {
    var list: PinnedList?
    var error: String?
}

/// Done Tab 里的统一已完成条目（Obsidian 非 AI DONE 或 Apple 提醒事项已完成）
enum UnifiedDoneItem: Identifiable, Equatable {
    case obsidian(ObsidianTask)
    case reminder(TodoItem, sourceLabel: String, color: Color)

    var id: String {
        switch self {
        case .obsidian(let t): return "obs:\(t.id)"
        case .reminder(let r, _, _): return "rem:\(r.id)"
        }
    }

    var date: Date {
        switch self {
        case .obsidian(let t): return t.day
        case .reminder(let r, _, _): return r.completed ?? r.created
        }
    }

    var day: Date {
        Calendar.current.startOfDay(for: date)
    }
}

@MainActor
protocol TodoBackend: AnyObject {
    var authorized: Bool { get }
    func start(onChange: @escaping () -> Void) async -> SourceState
    func ensureLists(_ lists: [(name: String, color: Color)])
    func items(list: String, doneSince: Date) async -> [TodoItem]
    func add(_ title: String, list: String) async -> TodoItem?
    func setDone(id: String, _ done: Bool) async
    func rename(id: String, title: String) async
    func delete(id: String) async
    func move(id: String, toList: String) async
}

@MainActor
protocol JotBackend: AnyObject {
    func list(folder: String) async -> Result<[Jot], BackendError>
    func add(_ text: String, folder: String) async -> Result<Void, BackendError>
    func open(id: String) async
    func delete(id: String) async
}

@MainActor
protocol ObsidianBackend: AnyObject {
    func loadTasks(spec: ObsidianSpec, days: Int) async -> Result<[ObsidianTask], BackendError>
    func toggleDone(task: ObsidianTask, restoreKeyword: String) async -> Result<ObsidianTask, ObsidianWriteError>
    func open(filePath: String)
}

@MainActor
protocol GitHubBackend: AnyObject {
    func fetch(repos: [String], ghPath: String?) async -> Result<GitHubFetchResult, BackendError>
}
