import Foundation
#if canImport(NotchPadCore)
import NotchPadCore
#endif

@MainActor
final class DemoObsidian: ObsidianBackend {
    private var tasks: [ObsidianTask] = {
        let cal = Calendar.current
        let today = DayBoundary(hour: 7).logicalDay(for: Date(), calendar: cal)
        let yesterday = cal.date(byAdding: .day, value: -1, to: today) ?? today
        let twoDaysAgo = cal.date(byAdding: .day, value: -2, to: today) ?? today
        let key: (Date) -> String = { d in
            let f = DateFormatter(); f.dateFormat = "yyyy-MM-dd"; return f.string(from: d)
        }
        return [
            ObsidianTask(id: "/demo/2026_12_23.md:12", filePath: "/demo/2026_12_23.md", fileName: "2026_12_23.md", day: today, dayKey: key(today),
                         lineIndex: 12, keyword: "TODO", isCheckbox: false, isDone: false, priority: .b,
                         title: L.s("洗澡", "Take a shower"), rawTitle: L.s("洗澡", "Take a shower"), timePrefix: nil, rawLine: "- TODO [#B] 洗澡"),
            ObsidianTask(id: "/demo/2026_12_23.md:13", filePath: "/demo/2026_12_23.md", fileName: "2026_12_23.md", day: today, dayKey: key(today),
                         lineIndex: 13, keyword: "TODO", isCheckbox: false, isDone: false, priority: .a,
                         title: L.s("优化 刘海记 的编辑体验与 Outline Sidebar 双链展示", "Polish NotchPad editing and Outline Sidebar links"),
                         rawTitle: L.s("优化 [[刘海记]] 的编辑体验与 [[outline sidebar|Outline Sidebar]] 双链展示", "Polish [[NotchPad]] editing and [[outline sidebar|Outline Sidebar]] links"),
                         childLineCount: 2,
                         timePrefix: nil, rawLine: "- TODO [#A] ..."),
            ObsidianTask(id: "/demo/2026_12_23.md:14", filePath: "/demo/2026_12_23.md", fileName: "2026_12_23.md", day: today, dayKey: key(today),
                         lineIndex: 14, keyword: "DONE", isCheckbox: false, isDone: true,
                         title: L.s("规划 12.31~1.1 行程安排", "Plan New Year trip"),
                         rawTitle: L.s("规划 12.31~1.1 行程安排", "Plan New Year trip"),
                         timePrefix: nil, rawLine: "- DONE 规划 12.31~1.1 行程安排"),
            ObsidianTask(id: "/demo/2026_12_22.md:40", filePath: "/demo/2026_12_22.md", fileName: "2026_12_22.md", day: yesterday, dayKey: key(yesterday),
                         lineIndex: 40, keyword: "DONE", isCheckbox: false, isDone: true,
                         title: L.s("整理 2026 做的项目的总结", "Summarize 2026 projects"),
                         rawTitle: L.s("整理 2026 做的项目的 [[年度总结|总结]]", "Summarize 2026 [[Projects]]"),
                         timePrefix: nil, rawLine: "- DONE ..."),
            ObsidianTask(id: "/demo/2026_12_21.md:424", filePath: "/demo/2026_12_21.md", fileName: "2026_12_21.md", day: twoDaysAgo, dayKey: key(twoDaysAgo),
                         lineIndex: 424, keyword: "TOREVIEW", isCheckbox: false, isDone: false,
                         title: L.s("把 outline journal 的内置对话和 decision box 做进来", "Integrate inline chat and decision box"),
                         rawTitle: L.s("把 [[outline journal]] 的内置对话和 decision box 做进来", "Integrate [[outline journal]] inline chat and decision box"),
                         timePrefix: nil, rawLine: "- TOREVIEW ..."),
        ]
    }()

    func loadTasks(spec: ObsidianSpec, days: Int) async -> Result<[ObsidianTask], BackendError> {
        let bounds = spec.resolvedDayBoundary.lookbackInterval(days: days)
        return .success(tasks.filter { $0.day >= bounds.oldestLogicalDay })
    }

    func appendTask(spec: ObsidianSpec, title: String, priority: TaskPriority?, keyword: String) async -> Result<ObsidianTask, ObsidianWriteError> {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return .failure(.writeFailed("待办内容不能为空")) }
        let normalizedKw = keyword.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        let kw = normalizedKw.isEmpty ? "TODO" : normalizedKw
        let isDone = ObsidianKeywordConfig.default.doneSet.contains(kw)
        let today = spec.resolvedDayBoundary.logicalDay(for: Date())
        let f = DateFormatter(); f.dateFormat = "yyyy-MM-dd"
        let nextLine = (tasks.map(\.lineIndex).max() ?? 0) + 1
        let prefix = priority.map { " \($0.logseqToken)" } ?? ""
        let created = ObsidianTask(
            id: "/demo/2026_12_23.md:\(nextLine)",
            filePath: "/demo/2026_12_23.md",
            fileName: "2026_12_23.md",
            day: today,
            dayKey: f.string(from: today),
            lineIndex: nextLine,
            keyword: kw,
            isCheckbox: false,
            isDone: isDone,
            priority: priority,
            title: ObsidianTaskParser.cleanDisplayTitle(trimmed),
            rawTitle: ObsidianTaskParser.cleanEditableTitle(trimmed),
            childLineCount: 0,
            timePrefix: nil,
            rawLine: "- \(kw)\(prefix) \(trimmed)"
        )
        tasks.insert(created, at: 0)
        return .success(created)
    }

    func toggleDone(task: ObsidianTask, restoreKeyword: String) async -> Result<ObsidianTask, ObsidianWriteError> {
        guard let i = tasks.firstIndex(where: { $0.id == task.id }) else { return .failure(.lineChanged) }
        tasks[i].isDone.toggle()
        tasks[i].keyword = tasks[i].isDone ? "DONE" : restoreKeyword.uppercased()
        return .success(tasks[i])
    }

    func setPriority(task: ObsidianTask, priority: TaskPriority?) async -> Result<ObsidianTask, ObsidianWriteError> {
        guard let i = tasks.firstIndex(where: { $0.id == task.id }) else { return .failure(.lineChanged) }
        tasks[i].priority = priority
        return .success(tasks[i])
    }

    func updateTitle(task: ObsidianTask, newTitle: String) async -> Result<ObsidianTask, ObsidianWriteError> {
        let trimmed = newTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return .failure(.writeFailed("标题不能为空")) }
        guard let i = tasks.firstIndex(where: { $0.id == task.id }) else { return .failure(.lineChanged) }
        tasks[i].title = ObsidianTaskParser.cleanDisplayTitle(trimmed)
        tasks[i].rawTitle = ObsidianTaskParser.cleanEditableTitle(trimmed)
        return .success(tasks[i])
    }

    func delete(task: ObsidianTask, includeChildren: Bool) async -> Result<Void, ObsidianWriteError> {
        guard let i = tasks.firstIndex(where: { $0.id == task.id }) else { return .failure(.lineChanged) }
        if tasks[i].childLineCount > 0 && !includeChildren {
            return .failure(.hasChildren(tasks[i].childLineCount))
        }
        tasks.remove(at: i)
        return .success(())
    }

    func open(filePath: String) {}
    func openWikiLink(_ link: WikiLink, vaultPath: String) {}
}
