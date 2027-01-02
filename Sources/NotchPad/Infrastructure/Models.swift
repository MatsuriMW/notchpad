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
    var priority: TaskPriority? = nil
    var dueDate: Date? = nil
    var dateOnly = false
    var repeats = false

    var pinKey: String { "rem:\(id)" }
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

enum SettingsSection: String, CaseIterable {
    case modules
    case capture
    case sync
    case general
}

struct BackendError: Error {
    var message: String
    var denied = false
}

struct PinnedState: Equatable {
    var list: PinnedList?
    var error: String?
}

enum MissingFileSourceKind: Equatable {
    case generic
    case pinned(heading: String)
    case pipeline(mode: PipelineMode, stages: [String], doneTitle: String, showDone: Bool, initialContent: String? = nil)
}

struct MissingFilePrompt: Identifiable, Equatable {
    let id = UUID()
    let targetPath: String
    let displayLabel: String
    let copyText: String?
    let isDirectory: Bool
    let sourceKind: MissingFileSourceKind
}

/// Todo Tab 里的统一未完成条目（Obsidian 日记任务或 Apple 提醒事项）
enum UnifiedTodoItem: Identifiable, Equatable {
    case obsidian(ObsidianTask)
    case reminder(TodoItem)

    var id: String {
        switch self {
        case .obsidian(let t): return "obs:\(t.id)"
        case .reminder(let r): return "rem:\(r.id)"
        }
    }

    var pinKey: String {
        switch self {
        case .obsidian(let t): return t.pinKey
        case .reminder(let r): return r.pinKey
        }
    }

    var title: String {
        switch self {
        case .obsidian(let t): return t.title
        case .reminder(let r): return r.title
        }
    }

    var richTitle: String {
        switch self {
        case .obsidian(let t): return t.rawTitle
        case .reminder(let r): return r.title
        }
    }

    var obsidianTask: ObsidianTask? {
        if case .obsidian(let t) = self { return t }
        return nil
    }

    var reminderItem: TodoItem? {
        if case .reminder(let r) = self { return r }
        return nil
    }

    var priority: TaskPriority? {
        switch self {
        case .obsidian(let t): return t.priority
        case .reminder(let r): return r.priority
        }
    }

    func sortKey(isPinned: Bool, pinnedAt: Date?, statusRank: Int = 0, boundary: DayBoundary, calendar: Calendar = .current) -> TodoSortKey {
        switch self {
        case .obsidian(let t):
            let logicalDay = calendar.startOfDay(for: t.day)
            let ts = boundary.timestamp(forLogicalDay: logicalDay, timePrefix: t.effectiveTimePrefix, calendar: calendar)
            return TodoSortKey(
                isPinned: isPinned,
                pinnedAt: pinnedAt,
                priority: t.priority,
                statusRank: statusRank,
                day: logicalDay,
                timestamp: ts,
                obsidianFilePath: t.filePath,
                obsidianLineIndex: t.lineIndex,
                stableID: id
            )
        case .reminder(let r):
            let logicalDay = boundary.logicalDay(for: r.created, calendar: calendar)
            return TodoSortKey(
                isPinned: isPinned,
                pinnedAt: pinnedAt,
                priority: r.priority,
                statusRank: statusRank,
                day: logicalDay,
                timestamp: r.created,
                obsidianFilePath: nil,
                obsidianLineIndex: nil,
                stableID: id
            )
        }
    }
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

    var richTitle: String {
        switch self {
        case .obsidian(let t): return t.rawTitle
        case .reminder(let r, _, _): return r.title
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

    /// Obsidian task dates are already logical diary days; only shift Reminder timestamps.
    func logicalDay(using boundary: DayBoundary, calendar: Calendar = .current) -> Date {
        switch self {
        case .obsidian(let task):
            return calendar.startOfDay(for: task.day)
        case .reminder(let item, _, _):
            return boundary.logicalDay(for: item.completed ?? item.created, calendar: calendar)
        }
    }

    func sortKey(using boundary: DayBoundary, calendar: Calendar = .current) -> DoneSortKey {
        switch self {
        case .obsidian(let t):
            let logicalDay = calendar.startOfDay(for: t.day)
            let ts = boundary.timestamp(forLogicalDay: logicalDay, timePrefix: t.effectiveTimePrefix, calendar: calendar)
            return DoneSortKey(
                logicalDay: logicalDay,
                timestamp: ts,
                obsidianFilePath: t.filePath,
                obsidianLineIndex: t.lineIndex,
                stableID: id
            )
        case .reminder(let r, _, _):
            let ts = r.completed ?? r.created
            let logicalDay = boundary.logicalDay(for: ts, calendar: calendar)
            return DoneSortKey(
                logicalDay: logicalDay,
                timestamp: ts,
                obsidianFilePath: nil,
                obsidianLineIndex: nil,
                stableID: id
            )
        }
    }
}

@MainActor
protocol TodoBackend: AnyObject {
    var authorized: Bool { get }
    func start(onChange: @escaping () -> Void) async -> SourceState
    func ensureLists(_ lists: [(name: String, color: Color)])
    func items(list: String, doneSince: Date, includeDone: Bool) async -> [TodoItem]
    func add(_ title: String, list: String, priority: TaskPriority?, dueDate: Date?, dateOnly: Bool, completed: Bool) async -> TodoItem?
    func update(_ item: TodoItem, from previous: TodoItem) async -> Bool
    func setPriority(id: String, _ priority: TaskPriority?) async
    func delete(_ item: TodoItem) async -> Bool
    func move(id: String, toList: String) async
}

@MainActor
protocol JotBackend: AnyObject {
    func list(folder: String) async -> Result<[Jot], BackendError>
    func add(_ text: String, folder: String) async -> Result<Void, BackendError>
    func open(id: String) async
    func delete(id: String) async
}

struct DiaryLoadResult: Sendable {
    let tasks: [ObsidianTask]
    let window: DiaryLookbackWindow
}

@MainActor
protocol DiaryTaskBackend: AnyObject {
    func loadTasks(source: DiarySourceConfig, days: Int) async -> Result<DiaryLoadResult, BackendError>
    func activeKeywordConfig(source: DiarySourceConfig) async -> ObsidianKeywordConfig
    func appendTask(source: DiarySourceConfig, title: String, priority: TaskPriority?, keyword: String) async -> Result<ObsidianTask, ObsidianWriteError>
    func appendOutline(source: DiarySourceConfig, rawText: String, priority: TaskPriority?, keyword: String, dayOffset: Int) async -> Result<[ObsidianTask], ObsidianWriteError>
    func moveToTomorrow(task: ObsidianTask, source: DiarySourceConfig) async -> Result<ObsidianMoveResult, ObsidianWriteError>
    func toggleDone(task: ObsidianTask, restoreKeyword: String, source: DiarySourceConfig) async -> Result<ObsidianTask, ObsidianWriteError>
    func setKeyword(task: ObsidianTask, keyword: String, source: DiarySourceConfig) async -> Result<ObsidianTask, ObsidianWriteError>
    func setPriority(task: ObsidianTask, priority: TaskPriority?, source: DiarySourceConfig) async -> Result<ObsidianTask, ObsidianWriteError>
    func updateTitle(task: ObsidianTask, newTitle: String, source: DiarySourceConfig) async -> Result<ObsidianTask, ObsidianWriteError>
    func delete(task: ObsidianTask, includeChildren: Bool, source: DiarySourceConfig) async -> Result<Void, ObsidianWriteError>
    func open(task: ObsidianTask, source: DiarySourceConfig)
    func openWikiLink(_ link: WikiLink, source: DiarySourceConfig)
}

@MainActor
protocol GitHubBackend: AnyObject {
    func fetch(config: GitHubTrackConfig, ghPath: String?) async -> Result<GitHubFetchResult, BackendError>
}

@MainActor
protocol CalendarBackend: AnyObject {
    var authorized: Bool { get }
    func start(onChange: @escaping () -> Void) async -> SourceState
    func availableCalendars() -> [CalendarSourceInfo]
    func fetchEvents(calendarSelectors: [String], start: Date, end: Date) async -> [CalendarEvent]
    func addEvent(_ draft: CalendarEventDraft, calendarID: String?) async -> Result<CalendarEvent, BackendError>
    func undoAddition(_ event: CalendarEvent) async -> Bool
    func openEvent(_ event: CalendarEvent)
}

@MainActor
protocol MarkdownPipelineBackend: AnyObject {
    func load(filePath: String, config: MarkdownPipelineConfig) async -> Result<MarkdownPipelineDocument, MarkdownPipelineError>
    func append(filePath: String, title: String, stageIndex: Int, targetSection: String?, config: MarkdownPipelineConfig) async -> Result<MarkdownPipelineDocument, MarkdownPipelineError>
    func appendOutline(filePath: String, rawText: String, stageIndex: Int, targetSection: String?, config: MarkdownPipelineConfig) async -> Result<(document: MarkdownPipelineDocument, addedCount: Int), MarkdownPipelineError>
    func appendChildLine(item: MarkdownPipelineItem, childText: String, config: MarkdownPipelineConfig) async -> Result<MarkdownPipelineDocument, MarkdownPipelineError>
    func move(item: MarkdownPipelineItem, toStageIndex: Int?, toDone: Bool, config: MarkdownPipelineConfig) async -> Result<MarkdownPipelineDocument, MarkdownPipelineError>
    func updateTitle(item: MarkdownPipelineItem, newTitle: String, config: MarkdownPipelineConfig) async -> Result<MarkdownPipelineDocument, MarkdownPipelineError>
    func delete(item: MarkdownPipelineItem, config: MarkdownPipelineConfig) async -> Result<MarkdownPipelineDocument, MarkdownPipelineError>
    func mutateChildLine(filePath: String, lineIndex: Int, expectedRawLine: String, mutation: OutlineBulletMutation, config: MarkdownPipelineConfig) async -> Result<MarkdownPipelineDocument, ObsidianWriteError>
}
