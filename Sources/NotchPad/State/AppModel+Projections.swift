import AppKit
import SwiftUI
#if canImport(NotchPadCore)
import NotchPadCore
#endif

extension AppModel {
    var listPlan: [(name: String, color: Color, doneSince: Date, includeDone: Bool)] {
        let cal = Calendar.current
        let boundary = diaryDayBoundary
        let today = cal.startOfDay(for: Date())
        let monthStart = cal.dateInterval(of: .month, for: Date())?.start ?? today
        let tabs = visibleTabs
        let hasDoneTab = tabs.contains { $0.type == .done }
        let maxDoneDays = max(obsidian.diaryDays, dayPresets.max() ?? 7)
        let nominalDoneSince = boundary.lookbackInterval(days: maxDoneDays).realStart
        let resolvedDoneSince = obsidian.resolvedWindow.flatMap { window in
            window.requestedDays == max(1, obsidian.diaryDays)
                ? boundary.interval(forLogicalDay: window.oldestLogicalDay).start
                : nil
        }
        let doneTabSince = resolvedDoneSince.map { min(nominalDoneSince, $0) } ?? nominalDoneSince
        let pipelineSince = min(monthStart, cal.date(byAdding: .day, value: -30, to: today) ?? today, hasDoneTab ? doneTabSince : today)
        let sectionSince = hasDoneTab ? min(today, doneTabSince) : today

        var plan: [(name: String, color: Color, doneSince: Date, includeDone: Bool)] = []
        func add(_ name: String, _ color: Color, _ since: Date, _ includeDone: Bool) {
            if let i = plan.firstIndex(where: { $0.name == name }) {
                plan[i].doneSince = min(plan[i].doneSince, since)
                plan[i].includeDone = plan[i].includeDone || includeDone
            } else {
                plan.append((name, color, since, includeDone))
            }
        }
        for (i, tab) in tabs.enumerated() {
            if tab.type == .pipeline, tab.boundFile == nil {
                let needsDone = hasDoneTab || (tab.showDone ?? true)
                for stage in tab.stages ?? [] { add(stage.listName, accent(i), pipelineSince, needsDone) }
            }
            if tab.type == .sections {
                for (j, s) in (tab.sections ?? []).enumerated() { add(s.listName, sectionColor(tab, j), sectionSince, true) }
            }
            if tab.type == .todo {
                let todoColor = accent(i)
                for (j, listName) in tab.todoListNames.enumerated() {
                    let c = (tab.sections?.indices.contains(j) == true && tab.list == nil)
                        ? sectionColor(tab, j)
                        : todoColor
                    add(listName, c, sectionSince, hasDoneTab)
                }
            }
            if tab.type == .done, let listName = tab.list?.trimmingCharacters(in: .whitespacesAndNewlines), !listName.isEmpty {
                add(listName, accent(i), sectionSince, true)
            }
        }
        if plan.isEmpty, tabs.contains(where: { $0.type == .calendar }), let fallback = primaryReminderListName {
            add(fallback, Theme.amber, sectionSince, hasDoneTab)
        }
        return plan
    }

    // MARK: Todo / Doing 统一合流与 Schwartzian 预计算排序

    func unifiedTodoItems(for spec: TabSpec) -> [UnifiedTodoItem] {
        var items: [UnifiedTodoItem] = obsidian.todoTasks.map(UnifiedTodoItem.obsidian)
        var seen = Set<String>()
        for name in spec.todoListNames {
            for r in reminders.openItems(name) where seen.insert(r.id).inserted {
                items.append(.reminder(r))
            }
        }
        return sortedUnifiedTodoItems(items, sortMode: todoSortMode, useDoingStatusRank: false)
    }

    func unifiedDoingItems() -> [UnifiedTodoItem] {
        sortedUnifiedTodoItems(obsidian.doingTasks.map(UnifiedTodoItem.obsidian), sortMode: doingSortMode, useDoingStatusRank: true)
    }

    private func sortedUnifiedTodoItems(_ items: [UnifiedTodoItem], sortMode mode: TodoSortMode, useDoingStatusRank: Bool) -> [UnifiedTodoItem] {
        guard items.count > 1 else { return items }
        let cal = Calendar.current
        let boundary = diaryDayBoundary
        let kwConfig = obsidian.keywordConfig
        var dayIntervalStarts: [Date: Date] = [:]

        func cachedIntervalStart(for logicalDay: Date) -> Date {
            if let existing = dayIntervalStarts[logicalDay] { return existing }
            let start = boundary.interval(forLogicalDay: logicalDay, calendar: cal).start
            dayIntervalStarts[logicalDay] = start
            return start
        }

        var keyed: [(item: UnifiedTodoItem, key: TodoSortKey)] = []
        keyed.reserveCapacity(items.count)
        for item in items {
            let isPinned = pins.isPinned(item.pinKey)
            let pinnedAt = isPinned ? pins.pinnedDate(item.pinKey) : nil
            let key: TodoSortKey
            switch item {
            case .obsidian(let t):
                let logicalDay = cal.startOfDay(for: t.day)
                let fallbackStart = cachedIntervalStart(for: logicalDay)
                let ts = boundary.timestamp(forLogicalDay: logicalDay, timePrefix: t.effectiveTimePrefix, intervalStart: fallbackStart, calendar: cal)
                let rank = useDoingStatusRank ? t.doingSortRank(using: kwConfig) : 0
                key = TodoSortKey(isPinned: isPinned, pinnedAt: pinnedAt, priority: t.priority, statusRank: rank, day: logicalDay, timestamp: ts, obsidianFilePath: t.filePath, obsidianLineIndex: t.lineIndex, stableID: item.id)
            case .reminder(let r):
                let logicalDay = boundary.logicalDay(for: r.created, calendar: cal)
                key = TodoSortKey(isPinned: isPinned, pinnedAt: pinnedAt, priority: r.priority, statusRank: 0, day: logicalDay, timestamp: r.created, obsidianFilePath: nil, obsidianLineIndex: nil, stableID: item.id)
            }
            keyed.append((item, key))
        }
        keyed.sort { mode == .latest ? TodoOrdering.isBeforeLatest($0.key, $1.key) : TodoOrdering.isBefore($0.key, $1.key) }
        return keyed.map(\.item)
    }

    func groupedTodoItems(from items: [UnifiedTodoItem], useDoingStatusRank: Bool = false) -> [(key: TodoWikiLinkGroupKey, items: [UnifiedTodoItem])] {
        let cal = Calendar.current
        let boundary = diaryDayBoundary
        let kwConfig = obsidian.keywordConfig
        return TodoWikiLinkGrouping.group(
            items,
            rawTitle: { $0.richTitle },
            sortKey: { entry in
                let rank: Int
                if useDoingStatusRank, case .obsidian(let task) = entry {
                    rank = task.doingSortRank(using: kwConfig)
                } else {
                    rank = 0
                }
                return entry.sortKey(isPinned: pins.isPinned(entry.pinKey), pinnedAt: pins.pinnedDate(entry.pinKey), statusRank: rank, boundary: boundary, calendar: cal)
            }
        )
    }

    // MARK: Done 跨源汇总投影

    func unifiedDoneItems(days: Int) -> [UnifiedDoneItem] {
        let cal = Calendar.current
        let boundary = diaryDayBoundary
        let bounds = boundary.lookbackInterval(days: days, calendar: cal)
        let effectiveOldest: Date
        if let window = obsidian.resolvedWindow, window.requestedDays == max(1, days) {
            effectiveOldest = min(bounds.oldestLogicalDay, window.oldestLogicalDay)
        } else {
            effectiveOldest = bounds.oldestLogicalDay
        }
        let effectiveRealStart = boundary.interval(forLogicalDay: effectiveOldest, calendar: cal).start

        var out: [UnifiedDoneItem] = []
        for task in obsidian.doneTasks where cal.startOfDay(for: task.day) >= effectiveOldest {
            out.append(.obsidian(task))
        }

        var seenIDs = Set<String>()
        for (i, tab) in visibleTabs.enumerated() {
            if tab.type == .pipeline, tab.boundFile == nil {
                let c = accent(i)
                for stage in tab.stages ?? [] {
                    for item in reminders.items(stage.listName) where item.done {
                        let d = item.completed ?? item.created
                        guard d >= effectiveRealStart, seenIDs.insert(item.id).inserted else { continue }
                        out.append(.reminder(item, sourceLabel: stage.title, color: c))
                    }
                }
            }
            if tab.type == .sections {
                for (j, s) in (tab.sections ?? []).enumerated() {
                    let c = sectionColor(tab, j)
                    for item in reminders.items(s.listName) where item.done {
                        let d = item.completed ?? item.created
                        guard d >= effectiveRealStart, seenIDs.insert(item.id).inserted else { continue }
                        out.append(.reminder(item, sourceLabel: s.title, color: c))
                    }
                }
            }
            if tab.type == .todo {
                let c = accent(i)
                for listName in tab.todoListNames {
                    for item in reminders.items(listName) where item.done {
                        let d = item.completed ?? item.created
                        guard d >= effectiveRealStart, seenIDs.insert(item.id).inserted else { continue }
                        out.append(.reminder(item, sourceLabel: L.s("提醒", "Reminder"), color: c))
                    }
                }
            }
            if tab.type == .done, let listName = tab.list?.trimmingCharacters(in: .whitespacesAndNewlines), !listName.isEmpty {
                let c = accent(i)
                for item in reminders.items(listName) where item.done {
                    let d = item.completed ?? item.created
                    guard d >= effectiveRealStart, seenIDs.insert(item.id).inserted else { continue }
                    out.append(.reminder(item, sourceLabel: L.s("提醒", "Reminder"), color: c))
                }
            }
        }

        guard out.count > 1 else { return out }
        var dayIntervalStarts: [Date: Date] = [:]
        var keyed: [(item: UnifiedDoneItem, key: DoneSortKey)] = []
        keyed.reserveCapacity(out.count)
        for entry in out {
            let key: DoneSortKey
            switch entry {
            case .obsidian(let t):
                let logicalDay = cal.startOfDay(for: t.day)
                let start = dayIntervalStarts[logicalDay] ?? {
                    let s = boundary.interval(forLogicalDay: logicalDay, calendar: cal).start
                    dayIntervalStarts[logicalDay] = s
                    return s
                }()
                let ts = boundary.timestamp(forLogicalDay: logicalDay, timePrefix: t.effectiveTimePrefix, intervalStart: start, calendar: cal)
                key = DoneSortKey(logicalDay: logicalDay, timestamp: ts, obsidianFilePath: t.filePath, obsidianLineIndex: t.lineIndex, stableID: entry.id)
            case .reminder(let r, _, _):
                let ts = r.completed ?? r.created
                let logicalDay = boundary.logicalDay(for: ts, calendar: cal)
                key = DoneSortKey(logicalDay: logicalDay, timestamp: ts, obsidianFilePath: nil, obsidianLineIndex: nil, stableID: entry.id)
            }
            keyed.append((entry, key))
        }
        keyed.sort { DoneOrdering.isBefore($0.key, $1.key) }
        return keyed.map(\.item)
    }

    // MARK: 置顶卡片

    func loadPinned() {
        for (i, tab) in visibleTabs.enumerated() {
            guard let spec = tab.pinned else { continue }
            if demo {
                pinned[i] = PinnedState(list: DemoData.pinned, error: nil)
                continue
            }
            let path = spec.path, heading = spec.heading
            Task {
                let result = await Task.detached { PinnedFile.load(path, heading: heading) }.value
                let state: PinnedState
                switch result {
                case .success(let list): state = PinnedState(list: list, error: nil)
                case .failure(let e): state = PinnedState(list: nil, error: e.message)
                }
                if pinned[i] != state { withAnimation(.easeOut(duration: 0.14)) { pinned[i] = state } }
            }
        }
    }

    func openPinned(_ spec: PinnedSpec) {
        guard !demo else { return }
        openLocalOrObsidianFile(
            spec.path,
            sourceKind: .pinned(heading: spec.heading),
            displayLabel: (spec.path as NSString).lastPathComponent
        )
    }

    func openLocalOrObsidianFile(
        _ path: String,
        sourceKind: MissingFileSourceKind = .generic,
        displayLabel: String? = nil,
        copyText: String? = nil,
        isDirectory: Bool = false
    ) {
        guard !demo else { return }
        let expanded = NSString(string: path).expandingTildeInPath
        let standardized = URL(fileURLWithPath: expanded).standardizedFileURL.path
        guard FileManager.default.fileExists(atPath: standardized) else {
            promptCreateMissingFile(
                targetPath: standardized,
                displayLabel: displayLabel ?? standardized,
                copyText: copyText ?? standardized,
                isDirectory: isDirectory,
                sourceKind: sourceKind
            )
            return
        }
        performOpenExistingLocalOrObsidianFile(standardized)
    }

    func performOpenExistingLocalOrObsidianFile(_ path: String) {
        guard !demo else { return }
        collapse()
        var dir = URL(fileURLWithPath: path).deletingLastPathComponent()
        while dir.path != "/" {
            if FileManager.default.fileExists(atPath: dir.appendingPathComponent(".obsidian").path) {
                var c = URLComponents()
                c.scheme = "obsidian"
                c.host = "open"
                c.queryItems = [URLQueryItem(name: "path", value: path)]
                if let url = c.url { NSWorkspace.shared.open(url); return }
            }
            dir = dir.deletingLastPathComponent()
        }
        let url = URL(fileURLWithPath: path)
        if !NSWorkspace.shared.open(url) {
            NSWorkspace.shared.activateFileViewerSelecting([url])
        }
    }

    func resolvedPipelineMonth(for spec: TabSpec) -> PipelineMonthPeriod? {
        guard spec.isMonthlyTemplate else { return nil }
        return pipelineFiles.resolvedMonth(for: spec, boundary: diaryDayBoundary)
    }

    func resolvedPipelineFilePath(for spec: TabSpec) -> String? {
        let month = resolvedPipelineMonth(for: spec)
        return spec.resolvedPipelineFilePath(
            obsidian: diarySource.obsidianSpec,
            month: month,
            boundary: diaryDayBoundary
        )
    }

    func refreshPipelineFile(for spec: TabSpec, force: Bool = false) {
        guard let filePath = resolvedPipelineFilePath(for: spec) else { return }
        pipelineFiles.refresh(
            filePath: filePath,
            spec: spec,
            month: resolvedPipelineMonth(for: spec),
            boundary: diaryDayBoundary,
            force: force
        )
    }

    func syncPipelineWatchers() {
        let targets = visibleTabs.compactMap { spec -> (filePath: String, spec: TabSpec)? in
            guard spec.type == .pipeline,
                  let filePath = resolvedPipelineFilePath(for: spec)
            else { return nil }
            return (filePath: filePath, spec: spec)
        }
        pipelineFiles.updateWatchers(targets: targets, demo: demo)
    }

    func activePipelineSpecForEditing() -> TabSpec? {
        if let childPath = pipelineFiles.editingChild?.filePath {
            if let matched = visibleTabs.first(where: { spec in
                guard spec.type == .pipeline, let path = resolvedPipelineFilePath(for: spec) else { return false }
                return path == childPath
            }) {
                return matched
            }
        }
        guard let id = pipelineFiles.editingItemID else { return nil }
        return visibleTabs.first { spec in
            guard spec.type == .pipeline, let path = resolvedPipelineFilePath(for: spec) else { return false }
            return id.hasPrefix(path + ":")
        }
    }
}
