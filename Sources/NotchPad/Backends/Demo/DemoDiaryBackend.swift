import Foundation
#if canImport(NotchPadCore)
import NotchPadCore
#endif

@MainActor
final class DemoDiaryBackend: DiaryTaskBackend {
    private var tasks: [ObsidianTask] = {
        let cal = Calendar.current
        let today = DayBoundary(hour: 7).logicalDay(for: Date(), calendar: cal)
        let yesterday = cal.date(byAdding: .day, value: -1, to: today) ?? today
        let twoDaysAgo = cal.date(byAdding: .day, value: -2, to: today) ?? today
        let key: (Date) -> String = { d in
            let f = DateFormatter(); f.dateFormat = "yyyy-MM-dd"; return f.string(from: d)
        }
        var samples = [
            ObsidianTask(
                id: "/demo/2026_12_23.md:10", filePath: "/demo/2026_12_23.md", fileName: "2026_12_23.md", day: today, dayKey: key(today),
                lineIndex: 10, keyword: "TODO", isCheckbox: false, isDone: false, priority: .b,
                title: L.s("对照 HIG 排版指南 调整 Theme.swift:18 与 SPEC.md", "Align Theme.swift:18 and SPEC.md with HIG Typography"),
                rawTitle: L.s("对照 [HIG 排版指南](https://developer.apple.com/design/human-interface-guidelines/typography) 调整 Sources/NotchPad/Infrastructure/Theme.swift:18 与 SPEC.md", "Align Sources/NotchPad/Infrastructure/Theme.swift:18 and SPEC.md with [HIG Typography](https://developer.apple.com/design/human-interface-guidelines/typography)"),
                timePrefix: nil, rawLine: "- TODO [#B] 对照 HIG 排版指南"
            ),
            ObsidianTask(
                id: "/demo/2026_12_23.md:20", filePath: "/demo/2026_12_23.md", fileName: "2026_12_23.md", day: today, dayKey: key(today),
                lineIndex: 20, keyword: "DOING", isCheckbox: false, isDone: false, priority: .a,
                title: L.s("优化 刘海记 的编辑体验与 Outline Sidebar 双链展示", "Polish NotchPad editing and Outline Sidebar links"),
                rawTitle: L.s("优化 [[刘海记]] 的编辑体验与 [[outline sidebar|Outline Sidebar]] 双链展示", "Polish [[NotchPad]] editing and [[outline sidebar|Outline Sidebar]] links"),
                childLines: L.zh
                    ? [
                        "\t- 检查配置与测试",
                        "\t\t- 核对 `~/Library/Application Support/NotchPad/config.json`",
                        "\t\t- 运行 `swift test`",
                        "\t- 参考 https://github.com/MatsuriMW/notchpad/pull/26",
                    ]
                    : [
                        "\t- Check config and tests",
                        "\t\t- Inspect `~/Library/Application Support/NotchPad/config.json`",
                        "\t\t- Run `swift test`",
                        "\t- See https://github.com/MatsuriMW/notchpad/pull/26",
                    ],
                timePrefix: nil, rawLine: "- DOING [#A] ..."
            ),
            ObsidianTask(
                id: "/demo/2026_12_23.md:40", filePath: "/demo/2026_12_23.md", fileName: "2026_12_23.md", day: today, dayKey: key(today),
                lineIndex: 40, keyword: "DOING", isCheckbox: false, isDone: false,
                title: L.s("notchpad -> Outline Tree & Notes Binding", "notchpad -> Outline Tree & Notes Binding"),
                rawTitle: L.s("[[notchpad]] -> Outline Tree & Notes Binding", "[[notchpad]] -> Outline Tree & Notes Binding"),
                childLines: L.zh
                    ? [
                        "\t- 第2轮：任务：接入递归大纲折叠；结论：已完成 `OutlineTreeBuilder`",
                        "\t\t- 子项：处理 Tab 与空格混用缩进",
                        "\t- 第1轮：任务：排查 🤖 过滤；结论：已放行活跃态进入 Doing",
                        "\t- ⏱ 10:15–10:42 · 共 27m · Antigravity",
                    ]
                    : [
                        "\t- Round 2: Task: Recursive outline folding; Result: Added `OutlineTreeBuilder`",
                        "\t\t- Detail: Handles mixed tab and space indentation",
                        "\t- Round 1: Task: Audit 🤖 filtering; Result: Routed active states to Doing",
                        "\t- ⏱ 10:15–10:42 · 27m · Antigravity",
                    ],
                timePrefix: nil, effectiveTimePrefix: "10:42", isAgentRecord: true, timeRangeText: "10:15-10:42",
                rawLine: "- DOING 🤖 10:15-10:42 **[[notchpad]] -> Outline Tree & Notes Binding**"
            ),
            ObsidianTask(
                id: "/demo/2026_12_23.md:50", filePath: "/demo/2026_12_23.md", fileName: "2026_12_23.md", day: today, dayKey: key(today),
                lineIndex: 50, keyword: "PAUSED", isCheckbox: false, isDone: false,
                title: L.s("剪辑口语对话视频并发布", "Edit talking-head video and publish"),
                rawTitle: L.s("剪辑口语对话视频并发布", "Edit talking-head video and publish"),
                childLines: L.zh ? ["\t- 补录开头 hook", "\t- 导出 1080×1920 竖屏版"] : ["\t- Re-record opening hook", "\t- Export 1080×1920 vertical cut"],
                timePrefix: nil, effectiveTimePrefix: "04:09", timeRangeText: "02:49-04:09",
                rawLine: "- PAUSED 02:49-04:09 剪辑口语对话视频并发布"
            ),
            ObsidianTask(
                id: "/demo/2026_12_23.md:60", filePath: "/demo/2026_12_23.md", fileName: "2026_12_23.md", day: today, dayKey: key(today),
                lineIndex: 60, keyword: "TODO", isCheckbox: false, isDone: false,
                title: L.s("给 刘海记 添加更新检查并核对 https://github.com/MatsuriMW/notchpad/pull/26", "Add update check to NotchPad — see https://github.com/MatsuriMW/notchpad/pull/26"),
                rawTitle: L.s("给 [[刘海记]] 添加更新检查并核对 https://github.com/MatsuriMW/notchpad/pull/26", "Add update check to [[NotchPad]] — see https://github.com/MatsuriMW/notchpad/pull/26"),
                timePrefix: nil, rawLine: "- TODO ..."
            ),
            ObsidianTask(
                id: "/demo/2026_12_23.md:70", filePath: "/demo/2026_12_23.md", fileName: "2026_12_23.md", day: today, dayKey: key(today),
                lineIndex: 70, keyword: "TODO", isCheckbox: false, isDone: false, priority: .c,
                title: L.s("在 outline sidebar 里补上全局思维链", "Add global thought map in outline sidebar"),
                rawTitle: L.s("在 [[outline sidebar]] 里补上全局思维链", "Add global thought map in [[outline sidebar]]"),
                childLines: L.zh
                    ? ["\t- 先统一折叠图标与过渡动画", "\t\t- 保留搜索时自动展开行为", "\t\t- 子块默认折叠"]
                    : ["\t- Unify collapse chevron and transition animation", "\t\t- Keep auto-expand while searching", "\t\t- Collapse nested blocks by default"],
                timePrefix: nil, rawLine: "- TODO [#C] ..."
            ),
            ObsidianTask(
                id: "/demo/2026_12_23.md:30", filePath: "/demo/2026_12_23.md", fileName: "2026_12_23.md", day: today, dayKey: key(today),
                lineIndex: 30, keyword: "DONE", isCheckbox: false, isDone: true,
                title: L.s("规划 12.31~1.1 行程安排", "Plan New Year trip"),
                rawTitle: L.s("规划 12.31~1.1 行程安排", "Plan New Year trip"),
                childLines: L.zh ? ["\t- 订好高铁票和酒店"] : ["\t- Book train tickets and hotel"],
                timePrefix: nil, rawLine: "- DONE 规划 12.31~1.1 行程安排"
            ),
            ObsidianTask(
                id: "/demo/2026_12_23.md:80", filePath: "/demo/2026_12_23.md", fileName: "2026_12_23.md", day: today, dayKey: key(today),
                lineIndex: 80, keyword: "TOREVIEW", isCheckbox: false, isDone: false,
                title: L.s("nautilus-spiral-app -> Review PR #49", "nautilus-spiral-app -> Review PR #49"),
                rawTitle: L.s("[[nautilus-spiral-app]] -> Review PR #49", "[[nautilus-spiral-app]] -> Review PR #49"),
                childLines: L.zh ? ["\t- 第1轮：等待评审通过后合并", "\t- ⏱ 08:30–09:05 · 共 35m · Antigravity"] : ["\t- Round 1: Waiting for approval before merge", "\t- ⏱ 08:30–09:05 · 35m · Antigravity"],
                timePrefix: nil, effectiveTimePrefix: "09:05", isAgentRecord: true, timeRangeText: "08:30-09:05",
                rawLine: "- TOREVIEW 🤖 08:30-09:05 **[[nautilus-spiral-app]] -> Review PR #49**"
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
        let titles = [L.s("整理课程评审反馈", "Summarize review feedback"), L.s("备课与阅读", "Lesson planning"),
                      L.s("整理课堂笔记", "Organize class notes"), L.s("校对讲义", "Proofread handouts")]
        for (offset, count) in [0, 0, 4, 0, 2, 3, 1, 0, 2, 1, 4, 1, 2, 0, 1, 3, 0, 2, 0, 1, 4, 1, 3, 2, 1, 0, 4, 1, 2, 3].enumerated() {
            let day = cal.date(byAdding: .day, value: -offset, to: today) ?? today
            let dayKey = key(day)
            for i in 0..<count {
                let title = titles[(i + offset) % titles.count]
                samples.append(ObsidianTask(
                    id: "/demo/\(dayKey).md:\(i)", filePath: "/demo/\(dayKey).md", fileName: "\(dayKey).md",
                    day: day, dayKey: dayKey, lineIndex: i, keyword: "DONE", isCheckbox: false, isDone: true,
                    title: title, rawTitle: title, timePrefix: nil, rawLine: "- DONE \(title)"
                ))
            }
        }
        return samples
    }()

    func loadTasks(source: DiarySourceConfig, days: Int) async -> Result<DiaryLoadResult, BackendError> {
        let origin: DiaryTaskOrigin = source.isObsidian ? .obsidian : .appleNotes
        let candidateTasks = tasks.filter { source.isObsidian || !$0.isAgentRecord }
        let existingKeys = Set(candidateTasks.map(\.dayKey))
        let resolved = DiaryWindowResolver.resolve(
            requestedDays: days,
            existingNames: existingKeys,
            dateFormat: "YYYY-MM-DD",
            dayBoundary: source.resolvedDayBoundary
        )
        let matchedKeys = Set(resolved.targets.map(\.dayKey))
        let filtered = candidateTasks.filter { matchedKeys.contains($0.dayKey) }
        if origin == .obsidian {
            return .success(DiaryLoadResult(tasks: filtered, window: resolved.window))
        }
        let mapped = filtered.map { t in
            ObsidianTask(
                id: t.id, filePath: AppleNotesOutlineCodec.noteVirtualPath(folder: source.notesSpec?.resolvedFolder ?? "NotchPad", dayKey: t.dayKey),
                fileName: t.dayKey, day: t.day, dayKey: t.dayKey, lineIndex: t.lineIndex,
                keyword: t.keyword, isCheckbox: t.isCheckbox, isDone: t.isDone, priority: t.priority,
                title: t.title, rawTitle: Self.stripWikiLinks(t.rawTitle), childLineCount: t.childLineCount, childLines: t.childLines,
                timePrefix: t.timePrefix, effectiveTimePrefix: t.effectiveTimePrefix,
                isAgentRecord: t.isAgentRecord, timeRangeText: t.timeRangeText, origin: .appleNotes, rawLine: t.rawLine
            )
        }
        return .success(DiaryLoadResult(tasks: mapped, window: resolved.window))
    }

    private static func stripWikiLinks(_ text: String) -> String {
        WikiLinkParser.parse(text).map { segment in
            switch segment {
            case .plain(let chunk): return chunk
            case .wikiLink(let link): return link.displayText
            }
        }.joined()
    }

    func activeKeywordConfig(source: DiarySourceConfig) async -> ObsidianKeywordConfig { .default }

    func appendTask(source: DiarySourceConfig, title: String, priority: TaskPriority?, keyword: String) async -> Result<ObsidianTask, ObsidianWriteError> {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return .failure(.writeFailed(L.s("待办内容不能为空", "Task content cannot be empty"))) }
        let normalizedKw = keyword.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        let kw = normalizedKw.isEmpty ? "TODO" : normalizedKw
        let isDone = ObsidianKeywordConfig.default.doneSet.contains(kw)
        let today = source.resolvedDayBoundary.logicalDay(for: Date())
        let f = DateFormatter(); f.dateFormat = "yyyy-MM-dd"
        let dayKey = f.string(from: today)
        let nextLine = (tasks.map(\.lineIndex).max() ?? 0) + 1
        let prefix = priority.map { " \($0.logseqToken)" } ?? ""
        let origin: DiaryTaskOrigin = source.isObsidian ? .obsidian : .appleNotes
        let filePath = origin == .obsidian ? "/demo/2026_12_23.md" : AppleNotesOutlineCodec.noteVirtualPath(folder: source.notesSpec?.resolvedFolder ?? "NotchPad", dayKey: dayKey)
        let created = ObsidianTask(
            id: "\(filePath):\(nextLine)", filePath: filePath, fileName: origin == .obsidian ? "2026_12_23.md" : dayKey,
            day: today, dayKey: dayKey, lineIndex: nextLine, keyword: kw, isCheckbox: false, isDone: isDone,
            priority: priority, title: ObsidianTaskParser.cleanDisplayTitle(trimmed), rawTitle: ObsidianTaskParser.cleanEditableTitle(trimmed),
            timePrefix: nil, origin: origin, rawLine: "- \(kw)\(prefix) \(trimmed)"
        )
        tasks.insert(created, at: 0)
        return .success(created)
    }

    func appendOutline(source: DiarySourceConfig, rawText: String, priority: TaskPriority?, keyword: String, dayOffset: Int) async -> Result<[ObsidianTask], ObsidianWriteError> {
        let formatted = OutlineMarkdownFormatter.formatOutlineLines(rawText, defaultKeyword: keyword, priority: priority)
        guard !formatted.isEmpty else { return .failure(.writeFailed(L.s("待办内容不能为空", "Task content cannot be empty"))) }
        let baseDay = source.resolvedDayBoundary.logicalDay(for: Date())
        let targetDay = Calendar.current.date(byAdding: .day, value: dayOffset, to: baseDay) ?? baseDay
        let f = DateFormatter(); f.dateFormat = "yyyy-MM-dd"
        let dayKey = f.string(from: targetDay)
        let origin: DiaryTaskOrigin = source.isObsidian ? .obsidian : .appleNotes
        let fileName = origin == .obsidian ? (dayOffset == 0 ? "2026_12_23.md" : "2026_12_24.md") : dayKey
        let filePath = origin == .obsidian ? "/demo/\(fileName)" : AppleNotesOutlineCodec.noteVirtualPath(folder: source.notesSpec?.resolvedFolder ?? "NotchPad", dayKey: dayKey)
        let parsed = ObsidianTaskParser.parse(text: formatted.joined(separator: "\n"), filePath: filePath, day: targetDay, dayKey: dayKey, origin: origin)
        if dayOffset == 0 {
            let baseLine = (tasks.map(\.lineIndex).max() ?? 0) + 1
            let reindexed = parsed.enumerated().map { idx, t in
                ObsidianTask(
                    id: "\(filePath):\(baseLine + idx)", filePath: t.filePath, fileName: t.fileName,
                    day: t.day, dayKey: t.dayKey, lineIndex: baseLine + idx, keyword: t.keyword,
                    isCheckbox: t.isCheckbox, isDone: t.isDone, priority: t.priority, title: t.title, rawTitle: t.rawTitle,
                    childLineCount: t.childLineCount, childLines: t.childLines, timePrefix: t.timePrefix,
                    effectiveTimePrefix: t.effectiveTimePrefix, isAgentRecord: t.isAgentRecord,
                    timeRangeText: t.timeRangeText, origin: origin, rawLine: t.rawLine
                )
            }
            tasks.insert(contentsOf: reindexed, at: 0)
            return .success(reindexed)
        }
        return .success(parsed)
    }

    func moveToTomorrow(task: ObsidianTask, source: DiarySourceConfig) async -> Result<ObsidianMoveResult, ObsidianWriteError> {
        guard let i = tasks.firstIndex(where: { $0.id == task.id }) else { return .failure(.lineChanged) }
        let movedCount = 1 + tasks[i].childLines.count
        tasks.remove(at: i)
        return .success(ObsidianMoveResult(movedLineCount: movedCount, targetFilePath: "/demo/2026_12_24.md"))
    }

    func toggleDone(task: ObsidianTask, restoreKeyword: String, source: DiarySourceConfig) async -> Result<ObsidianTask, ObsidianWriteError> {
        guard let i = tasks.firstIndex(where: { $0.id == task.id && $0.rawLine == task.rawLine }) else {
            return mutateChildLine(task: task, mutation: .toggleDone(toDone: !task.isDone, restoreKeyword: restoreKeyword))
                .map(\.updatedTask)
        }
        tasks[i].isDone.toggle()
        tasks[i].keyword = tasks[i].isDone ? "DONE" : restoreKeyword.uppercased()
        return .success(tasks[i])
    }

    func setKeyword(task: ObsidianTask, keyword: String, source: DiarySourceConfig) async -> Result<ObsidianTask, ObsidianWriteError> {
        let normalized = keyword.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        guard ObsidianLineScanner.isValidKeyword(normalized) else { return .failure(.writeFailed(L.s("无效的任务关键词", "Invalid task keyword"))) }
        guard let i = tasks.firstIndex(where: { $0.id == task.id && $0.rawLine == task.rawLine }) else {
            return mutateChildLine(task: task, mutation: .setKeyword(normalized)).map(\.updatedTask)
        }
        let old = tasks[i]
        let updated = ObsidianTask(
            id: old.id, filePath: old.filePath, fileName: old.fileName,
            day: old.day, dayKey: old.dayKey, lineIndex: old.lineIndex,
            keyword: normalized, isCheckbox: false,
            isDone: ObsidianKeywordConfig.default.doneSet.contains(normalized),
            priority: old.priority, title: old.title, rawTitle: old.rawTitle,
            childLineCount: old.childLineCount, childLines: old.childLines,
            timePrefix: old.timePrefix, effectiveTimePrefix: old.effectiveTimePrefix,
            isAgentRecord: old.isAgentRecord, timeRangeText: old.timeRangeText,
            origin: old.origin, rawLine: old.rawLine
        )
        tasks[i] = updated
        return .success(updated)
    }

    func setPriority(task: ObsidianTask, priority: TaskPriority?, source: DiarySourceConfig) async -> Result<ObsidianTask, ObsidianWriteError> {
        guard let i = tasks.firstIndex(where: { $0.id == task.id && $0.rawLine == task.rawLine }) else {
            return mutateChildLine(task: task, mutation: .setPriority(priority)).map(\.updatedTask)
        }
        tasks[i].priority = priority
        return .success(tasks[i])
    }

    func updateTitle(task: ObsidianTask, newTitle: String, source: DiarySourceConfig) async -> Result<ObsidianTask, ObsidianWriteError> {
        let trimmed = newTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return .failure(.writeFailed(L.s("标题不能为空", "Title cannot be empty"))) }
        guard let i = tasks.firstIndex(where: { $0.id == task.id && $0.rawLine == task.rawLine }) else {
            return mutateChildLine(task: task, mutation: .updateTitle(trimmed)).map(\.updatedTask)
        }
        tasks[i].title = ObsidianTaskParser.cleanDisplayTitle(trimmed)
        tasks[i].rawTitle = ObsidianTaskParser.cleanEditableTitle(trimmed)
        return .success(tasks[i])
    }

    func delete(task: ObsidianTask, includeChildren: Bool, source: DiarySourceConfig) async -> Result<Void, ObsidianWriteError> {
        guard let i = tasks.firstIndex(where: { $0.id == task.id && $0.rawLine == task.rawLine }) else {
            return mutateChildLine(task: task, mutation: .delete(includeChildren: includeChildren)).map { _ in () }
        }
        if tasks[i].childLineCount > 0 && !includeChildren {
            return .failure(.hasChildren(tasks[i].childLineCount))
        }
        tasks.remove(at: i)
        return .success(())
    }

    private func mutateChildLine(
        task: ObsidianTask,
        mutation: OutlineBulletMutation
    ) -> Result<(updatedTask: ObsidianTask, deleted: Bool), ObsidianWriteError> {
        guard let pIdx = tasks.firstIndex(where: { parent in
            parent.filePath == task.filePath
                && task.lineIndex > parent.lineIndex
                && task.lineIndex <= parent.lineIndex + parent.childLines.count
        }) else {
            return .failure(.lineChanged)
        }
        let parent = tasks[pIdx]
        let childOffset = task.lineIndex - parent.lineIndex - 1
        guard parent.childLines.indices.contains(childOffset) else {
            return .failure(.lineChanged)
        }
        let joined = parent.childLines.joined(separator: "\n")
        switch OutlineBulletCodec.apply(mutation, in: joined, lineIndex: childOffset, expectedRawLine: task.rawLine) {
        case .failure(let err):
            return .failure(err)
        case .success(let res):
            let nextChildLines = MarkdownLinePrimitives.splitLines(res.updatedText).lines
            tasks[pIdx] = ObsidianTask(
                id: parent.id, filePath: parent.filePath, fileName: parent.fileName,
                day: parent.day, dayKey: parent.dayKey, lineIndex: parent.lineIndex,
                keyword: parent.keyword, isCheckbox: parent.isCheckbox, isDone: parent.isDone,
                priority: parent.priority, title: parent.title, rawTitle: parent.rawTitle,
                childLineCount: nextChildLines.count, childLines: nextChildLines,
                timePrefix: parent.timePrefix, effectiveTimePrefix: parent.effectiveTimePrefix,
                isAgentRecord: parent.isAgentRecord, timeRangeText: parent.timeRangeText,
                origin: parent.origin, rawLine: parent.rawLine
            )
            if case .delete = mutation {
                return .success((task, true))
            }
            guard let updatedLine = res.updatedLine,
                  let bullet = OutlineBulletCodec.parseBulletLine(updatedLine)
            else {
                return .success((task, false))
            }
            let updated = ObsidianTask(
                id: task.id, filePath: task.filePath, fileName: task.fileName,
                day: task.day, dayKey: task.dayKey, lineIndex: task.lineIndex,
                keyword: bullet.effectiveKeyword ?? "", isCheckbox: bullet.isCheckbox, isDone: bullet.isDone,
                priority: bullet.priority,
                title: bullet.cleanTitle.isEmpty ? bullet.rawTitle : bullet.cleanTitle,
                rawTitle: bullet.rawTitle,
                childLineCount: task.childLineCount, childLines: task.childLines,
                timePrefix: task.timePrefix, effectiveTimePrefix: task.effectiveTimePrefix,
                isAgentRecord: false, timeRangeText: task.timeRangeText,
                origin: task.origin, rawLine: updatedLine
            )
            return .success((updated, false))
        }
    }

    func open(task: ObsidianTask, source: DiarySourceConfig) {}
    func openWikiLink(_ link: WikiLink, source: DiarySourceConfig) {}
}
