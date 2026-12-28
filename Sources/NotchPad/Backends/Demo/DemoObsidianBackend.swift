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
            ObsidianTask(
                id: "/demo/2026_12_23.md:12", filePath: "/demo/2026_12_23.md", fileName: "2026_12_23.md", day: today, dayKey: key(today),
                lineIndex: 12, keyword: "TODO", isCheckbox: false, isDone: false, priority: .b,
                title: L.s("对照 HIG 排版指南 调整 Theme.swift:18 与 SPEC.md", "Align Theme.swift:18 and SPEC.md with HIG Typography"),
                rawTitle: L.s("对照 [HIG 排版指南](https://developer.apple.com/design/human-interface-guidelines/typography) 调整 Sources/NotchPad/Infrastructure/Theme.swift:18 与 SPEC.md", "Align Sources/NotchPad/Infrastructure/Theme.swift:18 and SPEC.md with [HIG Typography](https://developer.apple.com/design/human-interface-guidelines/typography)"),
                timePrefix: nil, rawLine: "- TODO [#B] 对照 HIG 排版指南"
            ),
            ObsidianTask(
                id: "/demo/2026_12_23.md:13", filePath: "/demo/2026_12_23.md", fileName: "2026_12_23.md", day: today, dayKey: key(today),
                lineIndex: 13, keyword: "DOING", isCheckbox: false, isDone: false, priority: .a,
                title: L.s("优化 刘海记 的编辑体验与 Outline Sidebar 双链展示", "Polish NotchPad editing and Outline Sidebar links"),
                rawTitle: L.s("优化 [[刘海记]] 的编辑体验与 [[outline sidebar|Outline Sidebar]] 双链展示", "Polish [[NotchPad]] editing and [[outline sidebar|Outline Sidebar]] links"),
                childLines: L.zh
                    ? ["\t- 检查 `~/Library/Application Support/NotchPad/config.json` 与 `swift test`", "\t- 参考 https://github.com/MatsuriMW/notchpad/pull/26"]
                    : ["\t- Check `~/Library/Application Support/NotchPad/config.json` and `swift test`", "\t- See https://github.com/MatsuriMW/notchpad/pull/26"],
                timePrefix: nil, rawLine: "- TODO [#A] ..."
            ),
            ObsidianTask(
                id: "/demo/2026_12_23.md:18", filePath: "/demo/2026_12_23.md", fileName: "2026_12_23.md", day: today, dayKey: key(today),
                lineIndex: 18, keyword: "TODO", isCheckbox: false, isDone: false,
                title: L.s("给 刘海记 添加更新检查并核对 https://github.com/MatsuriMW/notchpad/pull/26", "Add update check to NotchPad — see https://github.com/MatsuriMW/notchpad/pull/26"),
                rawTitle: L.s("给 [[刘海记]] 添加更新检查并核对 https://github.com/MatsuriMW/notchpad/pull/26", "Add update check to [[NotchPad]] — see https://github.com/MatsuriMW/notchpad/pull/26"),
                timePrefix: nil, rawLine: "- TODO ..."
            ),
            ObsidianTask(
                id: "/demo/2026_12_23.md:19", filePath: "/demo/2026_12_23.md", fileName: "2026_12_23.md", day: today, dayKey: key(today),
                lineIndex: 19, keyword: "TODO", isCheckbox: false, isDone: false, priority: .c,
                title: L.s("在 outline sidebar 里补上全局思维链", "Add global thought map in outline sidebar"),
                rawTitle: L.s("在 [[outline sidebar]] 里补上全局思维链", "Add global thought map in [[outline sidebar]]"),
                childLines: L.zh
                    ? ["\t- 先统一折叠图标与过渡动画", "\t\t- 保留搜索时自动展开行为"]
                    : ["\t- Unify collapse chevron and transition animation", "\t\t- Keep auto-expand while searching"],
                timePrefix: nil, rawLine: "- TODO [#C] ..."
            ),
            ObsidianTask(
                id: "/demo/2026_12_23.md:14", filePath: "/demo/2026_12_23.md", fileName: "2026_12_23.md", day: today, dayKey: key(today),
                lineIndex: 14, keyword: "DONE", isCheckbox: false, isDone: true,
                title: L.s("规划 12.31~1.1 行程安排", "Plan New Year trip"),
                rawTitle: L.s("规划 12.31~1.1 行程安排", "Plan New Year trip"),
                childLines: L.zh ? ["\t- 订好高铁票和酒店"] : ["\t- Book train tickets and hotel"],
                timePrefix: nil, rawLine: "- DONE 规划 12.31~1.1 行程安排"
            ),
            ObsidianTask(
                id: "/demo/2026_12_23.md:20", filePath: "/demo/2026_12_23.md", fileName: "2026_12_23.md", day: today, dayKey: key(today),
                lineIndex: 20, keyword: "DOING", isCheckbox: false, isDone: false, priority: .b,
                title: L.s("跟进多平台发布脚本性能优化", "Follow up multi-platform publish perf"),
                rawTitle: L.s("跟进多平台发布脚本性能优化（参考 scripts/verify-loop.py）", "Follow up multi-platform publish perf (see scripts/verify-loop.py)"),
                timePrefix: "10:30", rawLine: "- **10:30** DOING [#B] 跟进多平台发布脚本性能优化"
            ),
            ObsidianTask(
                id: "/demo/2026_12_22.md:40", filePath: "/demo/2026_12_22.md", fileName: "2026_12_22.md", day: yesterday, dayKey: key(yesterday),
                lineIndex: 40, keyword: "DONE", isCheckbox: false, isDone: true,
                title: L.s("整理 2026 做的项目的总结", "Summarize 2026 projects"),
                rawTitle: L.s("整理 2026 做的项目的 [[年度总结|总结]]", "Summarize 2026 [[Projects]]"),
                timePrefix: nil, rawLine: "- DONE ..."
            ),
            ObsidianTask(
                id: "/demo/2026_12_21.md:424", filePath: "/demo/2026_12_21.md", fileName: "2026_12_21.md", day: twoDaysAgo, dayKey: key(twoDaysAgo),
                lineIndex: 424, keyword: "TOREVIEW", isCheckbox: false, isDone: false,
                title: L.s("把 outline journal 的内置对话和 decision box 做进来", "Integrate inline chat and decision box"),
                rawTitle: L.s("把 [[outline journal]] 的内置对话和 decision box 做进来", "Integrate [[outline journal]] inline chat and decision box"),
                timePrefix: nil, rawLine: "- TOREVIEW ..."
            ),
        ]
    }()

    func loadTasks(spec: ObsidianSpec, days: Int) async -> Result<[ObsidianTask], BackendError> {
        let bounds = spec.resolvedDayBoundary.lookbackInterval(days: days)
        return .success(tasks.filter { $0.day >= bounds.oldestLogicalDay })
    }

    func activeKeywordConfig(spec: ObsidianSpec) async -> ObsidianKeywordConfig {
        .default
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
            timePrefix: nil,
            rawLine: "- \(kw)\(prefix) \(trimmed)"
        )
        tasks.insert(created, at: 0)
        return .success(created)
    }

    func appendOutline(spec: ObsidianSpec, rawText: String, priority: TaskPriority?, keyword: String, dayOffset: Int) async -> Result<[ObsidianTask], ObsidianWriteError> {
        let formatted = OutlineMarkdownFormatter.formatOutlineLines(rawText, defaultKeyword: keyword, priority: priority)
        guard !formatted.isEmpty else { return .failure(.writeFailed("待办内容不能为空")) }
        let baseDay = spec.resolvedDayBoundary.logicalDay(for: Date())
        let targetDay = Calendar.current.date(byAdding: .day, value: dayOffset, to: baseDay) ?? baseDay
        let f = DateFormatter(); f.dateFormat = "yyyy-MM-dd"
        let dayKey = f.string(from: targetDay)
        let fileName = dayOffset == 0 ? "2026_12_23.md" : "2026_12_24.md"
        let filePath = "/demo/\(fileName)"
        let parsed = ObsidianTaskParser.parse(text: formatted.joined(separator: "\n"), filePath: filePath, day: targetDay, dayKey: dayKey)
        if dayOffset == 0 {
            let baseLine = (tasks.map(\.lineIndex).max() ?? 0) + 1
            let reindexed = parsed.enumerated().map { idx, t in
                ObsidianTask(
                    id: "\(filePath):\(baseLine + idx)",
                    filePath: t.filePath,
                    fileName: t.fileName,
                    day: t.day,
                    dayKey: t.dayKey,
                    lineIndex: baseLine + idx,
                    keyword: t.keyword,
                    isCheckbox: t.isCheckbox,
                    isDone: t.isDone,
                    priority: t.priority,
                    title: t.title,
                    rawTitle: t.rawTitle,
                    childLineCount: t.childLineCount,
                    childLines: t.childLines,
                    timePrefix: t.timePrefix,
                    effectiveTimePrefix: t.effectiveTimePrefix,
                    rawLine: t.rawLine
                )
            }
            tasks.insert(contentsOf: reindexed, at: 0)
            return .success(reindexed)
        }
        return .success(parsed)
    }

    func moveToTomorrow(task: ObsidianTask, spec: ObsidianSpec) async -> Result<ObsidianMoveResult, ObsidianWriteError> {
        guard let i = tasks.firstIndex(where: { $0.id == task.id }) else { return .failure(.lineChanged) }
        let movedCount = 1 + tasks[i].childLines.count
        tasks.remove(at: i)
        return .success(ObsidianMoveResult(movedLineCount: movedCount, targetFilePath: "/demo/2026_12_24.md"))
    }

    func toggleDone(task: ObsidianTask, restoreKeyword: String) async -> Result<ObsidianTask, ObsidianWriteError> {
        guard let i = tasks.firstIndex(where: { $0.id == task.id }) else { return .failure(.lineChanged) }
        tasks[i].isDone.toggle()
        tasks[i].keyword = tasks[i].isDone ? "DONE" : restoreKeyword.uppercased()
        return .success(tasks[i])
    }

    func setKeyword(task: ObsidianTask, keyword: String, spec: ObsidianSpec?) async -> Result<ObsidianTask, ObsidianWriteError> {
        let normalized = keyword.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        guard ObsidianLineScanner.isValidKeyword(normalized) else {
            return .failure(.writeFailed("无效的任务关键词"))
        }
        guard let i = tasks.firstIndex(where: { $0.id == task.id }) else { return .failure(.lineChanged) }
        let old = tasks[i]
        let updated = ObsidianTask(
            id: old.id, filePath: old.filePath, fileName: old.fileName,
            day: old.day, dayKey: old.dayKey, lineIndex: old.lineIndex,
            keyword: normalized, isCheckbox: false,
            isDone: ObsidianKeywordConfig.default.doneSet.contains(normalized),
            priority: old.priority, title: old.title, rawTitle: old.rawTitle,
            childLineCount: old.childLineCount, childLines: old.childLines,
            timePrefix: old.timePrefix, effectiveTimePrefix: old.effectiveTimePrefix,
            rawLine: old.rawLine
        )
        tasks[i] = updated
        return .success(updated)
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
