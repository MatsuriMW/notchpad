import SwiftUI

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
