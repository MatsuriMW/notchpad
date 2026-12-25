import AppKit
import SwiftUI
#if canImport(NotchPadCore)
import NotchPadCore
#endif

extension AppModel {
    var listPlan: [(name: String, color: Color, doneSince: Date)] {
        let cal = Calendar.current
        let boundary = diaryDayBoundary
        let today = cal.startOfDay(for: Date())
        let monthStart = cal.dateInterval(of: .month, for: Date())?.start ?? today
        let tabs = visibleTabs
        let hasDoneTab = tabs.contains { $0.type == .done }
        let maxDoneDays = max(obsidian.diaryDays, dayPresets.max() ?? 7)
        let doneTabSince = boundary.lookbackInterval(days: maxDoneDays).realStart
        let pipelineSince = min(monthStart, cal.date(byAdding: .day, value: -30, to: today) ?? today, hasDoneTab ? doneTabSince : today)
        let sectionSince = hasDoneTab ? min(today, doneTabSince) : today

        var plan: [(name: String, color: Color, doneSince: Date)] = []
        func add(_ name: String, _ color: Color, _ since: Date) {
            if let i = plan.firstIndex(where: { $0.name == name }) {
                plan[i].doneSince = min(plan[i].doneSince, since)
            } else {
                plan.append((name, color, since))
            }
        }
        for (i, tab) in tabs.enumerated() {
            if tab.type == .pipeline, tab.boundFile == nil {
                for stage in tab.stages ?? [] { add(stage.listName, accent(i), pipelineSince) }
            }
            if tab.type == .sections {
                for (j, s) in (tab.sections ?? []).enumerated() { add(s.listName, sectionColor(tab, j), sectionSince) }
            }
            if tab.type == .todo {
                let todoColor = accent(i)
                for (j, listName) in tab.todoListNames.enumerated() {
                    let c = (tab.sections?.indices.contains(j) == true && tab.list == nil)
                        ? sectionColor(tab, j)
                        : todoColor
                    add(listName, c, sectionSince)
                }
            }
            if tab.type == .done, let listName = tab.list?.trimmingCharacters(in: .whitespacesAndNewlines), !listName.isEmpty {
                add(listName, accent(i), sectionSince)
            }
        }
        return plan
    }

    // MARK: Todo 统一合流投影

    func unifiedTodoItems(for spec: TabSpec) -> [UnifiedTodoItem] {
        let cal = Calendar.current
        let boundary = diaryDayBoundary
        var items: [UnifiedTodoItem] = []
        if config.obsidian != nil {
            items.append(contentsOf: obsidian.openTasks.map(UnifiedTodoItem.obsidian))
        }
        var seen = Set<String>()
        for name in spec.todoListNames {
            for r in reminders.openItems(name) where seen.insert(r.id).inserted {
                items.append(.reminder(r))
            }
        }
        return items.sorted { lhs, rhs in
            let lk = lhs.sortKey(isPinned: pins.isPinned(lhs.pinKey), pinnedAt: pins.pinnedDate(lhs.pinKey), boundary: boundary, calendar: cal)
            let rk = rhs.sortKey(isPinned: pins.isPinned(rhs.pinKey), pinnedAt: pins.pinnedDate(rhs.pinKey), boundary: boundary, calendar: cal)
            return todoSortMode == .latest ? TodoOrdering.isBeforeLatest(lk, rk) : TodoOrdering.isBefore(lk, rk)
        }
    }

    func groupedTodoItems(from items: [UnifiedTodoItem]) -> [(key: TodoWikiLinkGroupKey, items: [UnifiedTodoItem])] {
        let cal = Calendar.current
        let boundary = diaryDayBoundary
        return TodoWikiLinkGrouping.group(
            items,
            rawTitle: { $0.richTitle },
            sortKey: { entry in
                entry.sortKey(isPinned: pins.isPinned(entry.pinKey), pinnedAt: pins.pinnedDate(entry.pinKey), boundary: boundary, calendar: cal)
            }
        )
    }

    // MARK: Done 跨源汇总投影

    func unifiedDoneItems(days: Int) -> [UnifiedDoneItem] {
        let cal = Calendar.current
        let boundary = diaryDayBoundary
        let bounds = boundary.lookbackInterval(days: days, calendar: cal)

        var out: [UnifiedDoneItem] = []
        for task in obsidian.tasks where task.isDone && cal.startOfDay(for: task.day) >= bounds.oldestLogicalDay {
            out.append(.obsidian(task))
        }

        var seenIDs = Set<String>()
        for (i, tab) in visibleTabs.enumerated() {
            if tab.type == .pipeline, tab.boundFile == nil {
                let c = accent(i)
                for stage in tab.stages ?? [] {
                    for item in reminders.items(stage.listName) where item.done {
                        let d = item.completed ?? item.created
                        guard d >= bounds.realStart, seenIDs.insert(item.id).inserted else { continue }
                        out.append(.reminder(item, sourceLabel: stage.title, color: c))
                    }
                }
            }
            if tab.type == .sections {
                for (j, s) in (tab.sections ?? []).enumerated() {
                    let c = sectionColor(tab, j)
                    for item in reminders.items(s.listName) where item.done {
                        let d = item.completed ?? item.created
                        guard d >= bounds.realStart, seenIDs.insert(item.id).inserted else { continue }
                        out.append(.reminder(item, sourceLabel: s.title, color: c))
                    }
                }
            }
            if tab.type == .todo {
                let c = accent(i)
                for listName in tab.todoListNames {
                    for item in reminders.items(listName) where item.done {
                        let d = item.completed ?? item.created
                        guard d >= bounds.realStart, seenIDs.insert(item.id).inserted else { continue }
                        out.append(.reminder(item, sourceLabel: L.s("提醒", "Reminder"), color: c))
                    }
                }
            }
            if tab.type == .done, let listName = tab.list?.trimmingCharacters(in: .whitespacesAndNewlines), !listName.isEmpty {
                let c = accent(i)
                for item in reminders.items(listName) where item.done {
                    let d = item.completed ?? item.created
                    guard d >= bounds.realStart, seenIDs.insert(item.id).inserted else { continue }
                    out.append(.reminder(item, sourceLabel: L.s("提醒", "Reminder"), color: c))
                }
            }
        }

        return out.sorted {
            DoneOrdering.isBefore($0.sortKey(using: boundary, calendar: cal), $1.sortKey(using: boundary, calendar: cal))
        }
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
                if pinned[i] != state { withAnimation(.easeOut(duration: 0.2)) { pinned[i] = state } }
            }
        }
    }

    func openPinned(_ spec: PinnedSpec) {
        guard !demo else { return }
        openLocalOrObsidianFile(spec.path)
    }

    func openLocalOrObsidianFile(_ path: String) {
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
        NSWorkspace.shared.open(URL(fileURLWithPath: path))
    }

    func refreshPipelineFile(for spec: TabSpec, force: Bool = false) {
        guard let filePath = spec.resolvedPipelineFilePath(obsidian: config.obsidian) else { return }
        pipelineFiles.refresh(filePath: filePath, spec: spec, force: force)
    }

    func activePipelineSpecForEditing() -> TabSpec? {
        guard let id = pipelineFiles.editingItemID else { return nil }
        return visibleTabs.first { spec in
            guard spec.type == .pipeline, let path = spec.resolvedPipelineFilePath(obsidian: config.obsidian) else { return false }
            return id.hasPrefix(path + ":")
        }
    }
}
