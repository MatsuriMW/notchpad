import Foundation
import SwiftUI
#if canImport(NotchPadCore)
import NotchPadCore
#endif

/// `--demo`：只在内存里的示例数据，不碰提醒事项、备忘录、Obsidian 和 GitHub。
enum DemoData {
    static let todos: [String: [(String, Double, Bool)]] = [
        // 创作者 / 个人（中文）
        "选题": [("为什么我开始用纸质笔记本", 30, false), ("一个人做内容，怎么安排一周", 300, false),
                ("新手剪辑最容易踩的三个坑", 1500, false), ("我的桌面整理前后对比", 4000, true)],
        "待拍": [("读完《原子习惯》的五个改变", 800, false), ("周末城市散步 vlog", 2400, false)],
        "重要紧急": [("周五前交方案", 60, false), ("回复合作邮件", 90, true)],
        "重要不紧急": [("整理本月素材库", 200, false), ("学一下调色", 400, false)],
        "紧急不重要": [("取快递", 20, false)],
        // Creator (English)
        "Content Ideas": [("Why I switched to a paper notebook", 30, false), ("Planning a solo creator's week", 300, false),
                          ("3 editing mistakes beginners make", 1500, false), ("Desk makeover before/after", 4000, true)],
        "Ready to Film": [("5 changes after reading Atomic Habits", 800, false), ("Weekend city walk vlog", 2400, false)],
        "Urgent & Important": [("Send the proposal by Friday", 60, false), ("Reply to the sponsor email", 90, true)],
        "Important, Not Urgent": [("Sort this month's footage", 200, false), ("Learn color grading basics", 400, false)],
        "Urgent, Not Important": [("Pick up the parcel", 20, false)],
        // 学生 / Student
        "作业·待开始": [("统计学第 5 章习题", 100, false), ("小组展示分工", 600, false)],
        "作业·进行中": [("期中论文初稿", 900, false)],
        "今天": [("复习线性代数", 30, false), ("去图书馆还书", 80, true)],
        "本周": [("报名比赛", 300, false)],
        "Assignments · To Start": [("Stats chapter 5 problems", 100, false), ("Group presentation roles", 600, false)],
        "Assignments · In Progress": [("Midterm essay draft", 900, false)],
        "Today": [("Review linear algebra", 30, false), ("Return library books", 80, true)],
        "This Week": [("Sign up for the case competition", 300, false)],
        // 极简 / Minimal
        "待办": [("买咖啡豆", 30, false), ("给妈妈打电话", 120, false), ("交水电费", 300, true)],
        "To Do": [("Buy coffee beans", 30, false), ("Call mom", 120, false), ("Pay the utility bill", 300, true)],
    ]

    static let jots: [(String, Int, Int, Int)] = L.zh
        ? [("地铁上看到的广告文案，可以拆成一期", 0, 9, 12), ("选题不是想出来的，是记下来的。后面可以展开讲讲", 0, 8, 5),
           ("睡前别刷手机", -1, 22, 40), ("朋友说的「先完成再完美」，适合做开头", -1, 14, 5)]
        : [("That subway ad copy could be a whole episode", 0, 9, 12), ("Ideas aren't thought up, they're written down. Expand later", 0, 8, 5),
           ("No phone before bed", -1, 22, 40), ("A friend said “done beats perfect” — good opener", -1, 14, 5)]

    static var pinned: PinnedList {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM"
        let text = L.s("""
        ## 本月重点 (\(f.string(from: Date())))
        - 【内容】每周发两条视频
        - 【内容】把素材库整理好
        - [x] 【学习】剪辑课学完
        - 【生活】每天散步 30 分钟
        """, """
        ## This Month (\(f.string(from: Date())))
        - [Content] Publish two videos a week
        - [Content] Organize the footage library
        - [x] [Learning] Finish the editing course
        - [Life] Walk 30 minutes a day
        """)
        return PinnedFile.parse(text, heading: L.s("本月重点", "This Month"))
    }
}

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
                return TodoItem(id: UUID().uuidString, title: title, done: done,
                                created: now.addingTimeInterval(-minutesAgo * 60),
                                completed: done ? now.addingTimeInterval(-minutesAgo * 20) : nil,
                                list: list, priority: priority)
            }
        }
    }

    var authorized: Bool { true }
    func start(onChange: @escaping () -> Void) async -> SourceState { .ready }
    func ensureLists(_ lists: [(name: String, color: Color)]) {}
    func items(list: String, doneSince: Date) async -> [TodoItem] { data[list] ?? [] }

    func add(_ title: String, list: String, priority: TaskPriority? = nil) async -> TodoItem? {
        let item = TodoItem(id: UUID().uuidString, title: title, done: false, created: Date(), completed: nil, list: list, priority: priority)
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

@MainActor
final class DemoObsidian: ObsidianBackend {
    private var tasks: [ObsidianTask] = {
        let cal = Calendar.current
        let today = cal.startOfDay(for: Date())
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
        let cal = Calendar.current
        let today = cal.startOfDay(for: Date())
        let cutoff = cal.date(byAdding: .day, value: -(max(1, days) - 1), to: today) ?? today
        return .success(tasks.filter { $0.day >= cutoff })
    }

    func appendTask(spec: ObsidianSpec, title: String, priority: TaskPriority?) async -> Result<ObsidianTask, ObsidianWriteError> {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return .failure(.writeFailed("待办内容不能为空")) }
        let today = Calendar.current.startOfDay(for: Date())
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
            keyword: "TODO",
            isCheckbox: false,
            isDone: false,
            priority: priority,
            title: ObsidianTaskParser.cleanDisplayTitle(trimmed),
            rawTitle: ObsidianTaskParser.cleanEditableTitle(trimmed),
            childLineCount: 0,
            timePrefix: nil,
            rawLine: "- TODO\(prefix) \(trimmed)"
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

@MainActor
final class DemoGitHub: GitHubBackend {
    func fetch(repos: [String], ghPath: String?) async -> Result<GitHubFetchResult, BackendError> {
        let now = Date()
        let items = [
            GitHubItem(
                id: "ext-1", repo: "MatsuriMW/roam-backlinks", kind: .pr, number: 3,
                title: "Keep scroll position after closing an inline backlink editor",
                url: "https://github.com/MatsuriMW/roam-backlinks", author: "jasonjckn",
                isExternal: true, isBot: false, isDraft: false, ciState: .success,
                commentCount: 2, createdAt: now.addingTimeInterval(-3600 * 6), updatedAt: now.addingTimeInterval(-1800),
                labels: ["bug"], reviewDecision: .reviewRequired, mergeable: .mergeable, reviewRequestedForViewer: true
            ),
            GitHubItem(
                id: "own-fail", repo: "MatsuriMW/goblin-translator", kind: .pr, number: 1,
                title: "refactor: 哥布林语翻译器 Shift Left 下沉重构与评测门禁升级",
                url: "https://github.com/MatsuriMW/goblin-translator/pull/1", author: "MatsuriMW",
                isExternal: false, isBot: false, isDraft: false, ciState: .failure,
                commentCount: 1, createdAt: now.addingTimeInterval(-900), updatedAt: now.addingTimeInterval(-600),
                labels: ["refactor", "ci"], reviewDecision: .approved, mergeable: .mergeable
            ),
            GitHubItem(
                id: "own-conflict", repo: "MatsuriMW/thread-studio", kind: .pr, number: 15,
                title: "feat: 同步导出长图时保留引用块样式",
                url: "https://github.com/MatsuriMW/thread-studio", author: "MatsuriMW",
                isExternal: false, isBot: false, isDraft: false, ciState: .success,
                commentCount: 3, createdAt: now.addingTimeInterval(-7200), updatedAt: now.addingTimeInterval(-2400),
                labels: ["enhancement"], reviewDecision: .changesRequested, mergeable: .conflicting
            ),
            GitHubItem(
                id: "bot-1", repo: "MatsuriMW/thread-studio", kind: .pr, number: 14,
                title: "build(deps-dev): bump vitest from 5.1.2 to 5.1.3",
                url: "https://github.com/MatsuriMW/thread-studio", author: "dependabot",
                isExternal: true, isBot: true, isDraft: false, ciState: .pending,
                commentCount: 0, createdAt: now.addingTimeInterval(-3600 * 12), updatedAt: now.addingTimeInterval(-3600 * 4),
                labels: ["dependencies"]
            ),
            GitHubItem(
                id: "iss-1", repo: "MatsuriMW/obsidian-agent-deck", kind: .issue, number: 20,
                title: "[M1] 记忆 MCP 真机工况验收与体验打磨",
                url: "https://github.com/MatsuriMW/obsidian-agent-deck/issues/20", author: "MatsuriMW",
                isExternal: false, isBot: false, isDraft: false, ciState: .neutral,
                commentCount: 0, createdAt: now.addingTimeInterval(-86400 * 2), updatedAt: now.addingTimeInterval(-3600 * 8),
                labels: ["enhancement", "area: memory"]
            ),
            GitHubItem(
                id: "iss-2", repo: "MatsuriMW/obsidian-agent-deck", kind: .issue, number: 17,
                title: "[Track W] Windows 真机 Obsidian GUI 与客户端全链路验收",
                url: "https://github.com/MatsuriMW/obsidian-agent-deck/issues/17", author: "MatsuriMW",
                isExternal: false, isBot: false, isDraft: false, ciState: .neutral,
                commentCount: 1, createdAt: now.addingTimeInterval(-86400 * 3), updatedAt: now.addingTimeInterval(-3600 * 12),
                labels: ["help wanted", "platform: windows"]
            ),
            GitHubItem(
                id: "iss-3", repo: "Jianing1117/notchpad", kind: .issue, number: 2,
                title: "Support custom panel width for 4+ tabs on notched MacBooks",
                url: "https://github.com/Jianing1117/notchpad", author: "reviewer",
                isExternal: true, isBot: false, isDraft: false, ciState: .neutral,
                commentCount: 4, createdAt: now.addingTimeInterval(-86400 * 2), updatedAt: now.addingTimeInterval(-3600 * 10),
                labels: ["enhancement"]
            ),
        ]
        return .success(GitHubFetchResult(items: items, viewerLogin: "MatsuriMW", partialWarnings: []))
    }
}
