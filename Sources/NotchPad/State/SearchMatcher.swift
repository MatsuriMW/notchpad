import SwiftUI
#if canImport(NotchPadCore)
import NotchPadCore
#endif

/// Single source of truth for search matching and relevance scoring across all 7 views.
enum SearchMatcher {
    static func score(todo: UnifiedTodoItem, query: SearchQuery) -> Int? {
        guard !query.isEmpty else { return 0 }
        var secondary: [String?] = [todo.richTitle, todo.priority?.label]
        switch todo {
        case .obsidian(let t):
            secondary.append(contentsOf: [t.keyword, t.fileName, t.dayKey, t.timePrefix])
        case .reminder(let r):
            secondary.append(r.list)
        }
        return query.score(primary: todo.title, secondary: secondary)
    }

    static func matches(todo: UnifiedTodoItem, query: SearchQuery) -> Bool {
        score(todo: todo, query: query) != nil
    }

    static func score(done: UnifiedDoneItem, query: SearchQuery) -> Int? {
        guard !query.isEmpty else { return 0 }
        switch done {
        case .obsidian(let t):
            return query.score(primary: t.title, secondary: [t.rawTitle, t.keyword, t.fileName, t.dayKey, t.timePrefix])
        case .reminder(let r, let sourceLabel, _):
            return query.score(primary: r.title, secondary: [r.list, sourceLabel])
        }
    }

    static func matches(done: UnifiedDoneItem, query: SearchQuery) -> Bool {
        score(done: done, query: query) != nil
    }

    static func score(event: CalendarEvent, query: SearchQuery) -> Int? {
        query.score(primary: event.title, secondary: [event.calendarTitle, event.location, event.notesPreview, event.urlString])
    }

    static func matches(event: CalendarEvent, query: SearchQuery) -> Bool {
        score(event: event, query: query) != nil
    }

    static func score(github: GitHubItem, query: SearchQuery) -> Int? {
        guard !query.isEmpty else { return 0 }
        var secondary: [String?] = [
            github.repo, "#\(github.number)", "\(github.number)",
            github.author, "@\(github.author)", github.kind == .pr ? "PR" : "Issue",
        ]
        secondary.append(contentsOf: github.labels.map { Optional($0) })
        return query.score(primary: github.title, secondary: secondary)
    }

    static func matches(github: GitHubItem, query: SearchQuery) -> Bool {
        score(github: github, query: query) != nil
    }

    static func score(reminder: TodoItem, sectionTitle: String? = nil, query: SearchQuery) -> Int? {
        query.score(primary: reminder.title, secondary: [reminder.list, sectionTitle])
    }

    static func matches(reminder: TodoItem, sectionTitle: String? = nil, query: SearchQuery) -> Bool {
        score(reminder: reminder, sectionTitle: sectionTitle, query: query) != nil
    }

    static func score(pipelineFileItem item: MarkdownPipelineItem, stageTitle: String? = nil, query: SearchQuery) -> Int? {
        var secondary: [String?] = [item.rawTitle, stageTitle, item.sectionTitle]
        secondary.append(contentsOf: item.tags.map { Optional($0) })
        return query.score(primary: item.title, secondary: secondary)
    }

    static func matches(pipelineFileItem item: MarkdownPipelineItem, stageTitle: String? = nil, query: SearchQuery) -> Bool {
        score(pipelineFileItem: item, stageTitle: stageTitle, query: query) != nil
    }

    static func score(jot: Jot, query: SearchQuery) -> Int? {
        query.score(primary: jot.headline, secondary: [jot.text])
    }

    static func matches(jot: Jot, query: SearchQuery) -> Bool {
        score(jot: jot, query: query) != nil
    }

    static func matches(pinnedItem item: PinnedItem, query: SearchQuery) -> Bool {
        query.matches(fields: [item.text, item.tag])
    }
}
