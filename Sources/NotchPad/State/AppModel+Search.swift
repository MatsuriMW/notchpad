import SwiftUI
#if canImport(NotchPadCore)
import NotchPadCore
#endif

struct GlobalSearchHit: Identifiable {
    let id: String
    let tabIndex: Int
    let icon: String
    let iconColor: Color
    let title: String
    let subtitle: String?
    let badge: String?
    let badgeColor: Color
    let isDone: Bool
    let isPinned: Bool
    let score: Int
    let openExternal: (() -> Void)?
}

struct GlobalSearchSection: Identifiable {
    let tabIndex: Int
    let title: String
    let accent: Color
    let hits: [GlobalSearchHit]
    var id: Int { tabIndex }
}

extension AppModel {
    /// Refreshes already-authorized sources when switching to cross-tab search.
    /// Never calls `calendar.connect()` implicitly so Calendar permission prompts stay user-initiated.
    func ensureSearchSourcesLoaded() {
        for spec in visibleTabs {
            switch spec.type {
            case .todo, .done:
                obsidian.refresh(spec: config.obsidian)
            case .github:
                github.refreshIfStale(spec: spec)
            case .jots:
                notes.refresh(folder: spec.folderName)
            case .pipeline:
                refreshPipelineFile(for: spec)
            case .calendar:
                if calendar.state == .ready {
                    calendar.refresh()
                }
            case .sections:
                break
            }
        }
    }

    func searchCountLabel(for query: SearchQuery, scope: SearchScope) -> String {
        let tabs = visibleTabs
        let currentIdx = min(tabIndex, max(0, tabs.count - 1))
        guard !query.isEmpty, tabs.indices.contains(currentIdx) else {
            return ""
        }
        switch scope {
        case .allTabs:
            let total = globalSearchSections(for: query).reduce(0) { $0 + $1.hits.count }
            return "\(total)"
        case .currentTab:
            let current = tabSearchCount(spec: tabs[currentIdx], index: currentIdx, query: query)
            return "\(current.matched)/\(current.total)"
        }
    }

    func globalSearchSections(for query: SearchQuery) -> [GlobalSearchSection] {
        guard !query.isEmpty else { return [] }
        return visibleTabs.enumerated().compactMap { idx, spec in
            let accentColor = accent(idx)
            let hits = rankedHits(for: spec, index: idx, accent: accentColor, query: query)
            guard !hits.isEmpty else { return nil }
            return GlobalSearchSection(tabIndex: idx, title: spec.title, accent: accentColor, hits: hits)
        }
    }

    private func searchablePinnedItems(for spec: TabSpec, index: Int) -> [PinnedItem] {
        guard (spec.type == .todo || spec.type == .sections),
              spec.pinned != nil,
              let items = pinned[index]?.list?.items
        else { return [] }
        return items
    }

    private func pinnedSearchCount(for spec: TabSpec, index: Int, query: SearchQuery) -> (matched: Int, total: Int) {
        let items = searchablePinnedItems(for: spec, index: index)
        return (items.filter { SearchMatcher.matches(pinnedItem: $0, query: query) }.count, items.count)
    }

    private func tabSearchCount(spec: TabSpec, index: Int, query: SearchQuery) -> (matched: Int, total: Int) {
        switch spec.type {
        case .todo:
            let items = unifiedTodoItems(for: spec)
            let pinnedCount = pinnedSearchCount(for: spec, index: index, query: query)
            return (
                items.filter { SearchMatcher.matches(todo: $0, query: query) }.count + pinnedCount.matched,
                items.count + pinnedCount.total
            )
        case .done:
            let items = unifiedDoneItems(days: obsidian.diaryDays)
            return (items.filter { SearchMatcher.matches(done: $0, query: query) }.count, items.count)
        case .calendar:
            let items = calendar.filteredEvents()
            return (items.filter { SearchMatcher.matches(event: $0, query: query) }.count, items.count)
        case .github:
            let base = github.hideBots ? github.items.filter { !$0.isBot } : github.items
            let open = GitHubGraphQL.openItems(base)
            let scoped: [GitHubItem]
            switch github.filter {
            case .all: scoped = open
            case .attention: scoped = open.filter(\.needsAttention)
            case .pr: scoped = open.filter { $0.kind == .pr }
            case .issue: scoped = open.filter { $0.kind == .issue }
            case .handledToday: scoped = GitHubGraphQL.handledPRsToday(base, dayBoundary: diaryDayBoundary)
            }
            let byRepo: [GitHubItem]
            if let selectedRepo = github.selectedRepo {
                byRepo = scoped.filter { $0.repo.lowercased() == selectedRepo.lowercased() }
            } else {
                byRepo = scoped
            }
            return (byRepo.filter { SearchMatcher.matches(github: $0, query: query) }.count, byRepo.count)
        case .pipeline:
            let showDone = spec.showDone ?? true
            if let path = spec.resolvedPipelineFilePath(obsidian: config.obsidian) {
                let visible = pipelineFiles.items(for: path).filter { !$0.isDone || showDone }
                let matched = visible.filter { item in
                    let stageTitle = item.isDone ? spec.resolvedDoneTitle : item.stageIndex.flatMap { spec.stages?.indices.contains($0) == true ? spec.stages?[$0].title : nil }
                    return SearchMatcher.matches(pipelineFileItem: item, stageTitle: stageTitle, query: query)
                }.count
                return (matched, visible.count)
            }
            var total = 0, matched = 0
            for stage in spec.stages ?? [] {
                let open = reminders.openItems(stage.listName)
                total += open.count
                matched += open.filter { SearchMatcher.matches(reminder: $0, sectionTitle: stage.title, query: query) }.count
            }
            if showDone {
                let done = reminders.doneItems(spec, limit: nil).items
                total += done.count
                matched += done.filter { SearchMatcher.matches(reminder: $0, sectionTitle: spec.resolvedDoneTitle, query: query) }.count
            }
            return (matched, total)
        case .sections:
            let pinnedCount = pinnedSearchCount(for: spec, index: index, query: query)
            var total = pinnedCount.total, matched = pinnedCount.matched
            for section in spec.sections ?? [] {
                let list = reminders.items(section.listName)
                total += list.count
                matched += list.filter { SearchMatcher.matches(reminder: $0, sectionTitle: section.title, query: query) }.count
            }
            return (matched, total)
        case .jots:
            let list = notes.jots[spec.folderName] ?? []
            return (list.filter { SearchMatcher.matches(jot: $0, query: query) }.count, list.count)
        }
    }

    private func rankedHits(for spec: TabSpec, index: Int, accent: Color, query: SearchQuery) -> [GlobalSearchHit] {
        var ranked: [(order: Int, hit: GlobalSearchHit)] = []
        func push(_ hit: GlobalSearchHit) { ranked.append((ranked.count, hit)) }

        if let pinnedSpec = spec.pinned {
            for item in searchablePinnedItems(for: spec, index: index) where SearchMatcher.matches(pinnedItem: item, query: query) {
                let s = query.score(primary: item.text, secondary: [item.tag]) ?? 0
                push(GlobalSearchHit(
                    id: "pin:\(index):\(item.id)", tabIndex: index, icon: "pin.fill", iconColor: Theme.amber,
                    title: item.text, subtitle: pinnedSpec.title ?? pinnedSpec.heading, badge: item.tag, badgeColor: Theme.dim,
                    isDone: item.done, isPinned: true, score: s,
                    openExternal: { [weak self] in self?.openPinned(pinnedSpec) }
                ))
            }
        }

        switch spec.type {
        case .todo:
            for entry in unifiedTodoItems(for: spec) {
                guard let s = SearchMatcher.score(todo: entry, query: query) else { continue }
                let pinnedFlag = pins.isPinned(entry.pinKey)
                let badge = entry.priority?.label ?? (entry.obsidianTask != nil ? L.s("日记", "Diary") : L.s("提醒", "Rem"))
                let statusColor = entry.obsidianTask.map { Theme.taskKeywordColor($0.keyword, fallback: Theme.taskTodo) } ?? Theme.taskTodo
                let badgeColor = entry.priority.map(priorityColor) ?? (entry.obsidianTask != nil ? Theme.cyan : accent)
                let sub: String? = entry.obsidianTask.map { "\($0.fileName)" } ?? entry.reminderItem?.list
                let ext: (() -> Void)? = entry.obsidianTask.map { task in { [weak self] in
                    guard let self else { return }
                    self.obsidian.open(task, demo: self.demo, collapse: self.collapse)
                } }
                push(GlobalSearchHit(
                    id: "todo:\(index):\(entry.id)", tabIndex: index, icon: pinnedFlag ? "pin.fill" : "circle",
                    iconColor: pinnedFlag ? Theme.amber : statusColor, title: entry.richTitle, subtitle: sub,
                    badge: badge, badgeColor: badgeColor, isDone: false, isPinned: pinnedFlag, score: s, openExternal: ext
                ))
            }
        case .done:
            for entry in unifiedDoneItems(days: obsidian.diaryDays) {
                guard let s = SearchMatcher.score(done: entry, query: query) else { continue }
                let ext: (() -> Void)?
                let sub: String
                let badge: String
                let color: Color
                let iconColor: Color
                switch entry {
                case .obsidian(let task):
                    sub = Fmt.dayLabel(task.day, boundary: diaryDayBoundary)
                    badge = L.s("日记", "Diary")
                    color = Theme.cyan
                    iconColor = Theme.taskKeywordColor(task.keyword, fallback: Theme.taskDone)
                    ext = { [weak self] in
                        guard let self else { return }
                        self.obsidian.open(task, demo: self.demo, collapse: self.collapse)
                    }
                case .reminder(let item, let label, let c):
                    sub = "\(Fmt.dayLabel(entry.logicalDay(using: diaryDayBoundary), boundary: diaryDayBoundary)) · \(item.list)"
                    badge = label
                    color = c
                    iconColor = Theme.taskDone
                    ext = nil
                }
                push(GlobalSearchHit(
                    id: "done:\(index):\(entry.id)", tabIndex: index, icon: "checkmark.circle", iconColor: iconColor,
                    title: entry.richTitle, subtitle: sub, badge: badge, badgeColor: color, isDone: true,
                    isPinned: false, score: s, openExternal: ext
                ))
            }
        case .calendar:
            for ev in calendar.events {
                guard let s = SearchMatcher.score(event: ev, query: query) else { continue }
                let timeLabel = ev.isAllDay ? L.s("全天", "All-day") : "\(Fmt.shortMonthDay.string(from: ev.startDate)) \(Fmt.time.string(from: ev.startDate))"
                let sub = [timeLabel, ev.location].compactMap { $0?.isEmpty == false ? $0 : nil }.joined(separator: " · ")
                push(GlobalSearchHit(
                    id: "cal:\(index):\(ev.id)", tabIndex: index, icon: "calendar",
                    iconColor: Theme.accentColor(hex: ev.calendarColorHex, fallback: accent), title: ev.title,
                    subtitle: sub, badge: ev.calendarTitle, badgeColor: Theme.accentColor(hex: ev.calendarColorHex, fallback: accent),
                    isDone: false, isPinned: false, score: s,
                    openExternal: { [weak self] in
                        guard let self else { return }
                        self.calendar.open(ev, demo: self.demo, collapse: self.collapse)
                    }
                ))
            }
        case .github:
            let base = github.hideBots ? github.items.filter { !$0.isBot } : github.items
            for item in base {
                guard let s = SearchMatcher.score(github: item, query: query) else { continue }
                let badge = item.kind == .pr ? (item.state == .merged ? L.s("已合并", "Merged") : (item.state == .closed ? L.s("已关闭", "Closed") : "PR")) : "Issue"
                let badgeColor: Color = item.state == .merged ? Theme.violet : (item.needsAttention ? Theme.amber : accent)
                push(GlobalSearchHit(
                    id: "gh:\(index):\(item.id)", tabIndex: index,
                    icon: item.kind == .pr ? (item.state == .merged ? "arrow.triangle.merge" : "arrow.triangle.pull") : "circle.inset.filled",
                    iconColor: badgeColor, title: item.title,
                    subtitle: "\(item.displayRepo(viewerLogin: github.viewerLogin)) #\(item.number) · @\(item.author)",
                    badge: badge, badgeColor: badgeColor, isDone: item.isHandledPR, isPinned: false, score: s,
                    openExternal: { [weak self] in
                        guard let self else { return }
                        self.github.open(item, collapse: self.collapse)
                    }
                ))
            }
        case .pipeline:
            if let path = spec.resolvedPipelineFilePath(obsidian: config.obsidian) {
                let showDone = spec.showDone ?? true
                let doneTitle = spec.resolvedDoneTitle
                for item in pipelineFiles.items(for: path) where !item.isDone || showDone {
                    let stageTitle = item.isDone ? doneTitle : item.stageIndex.flatMap { spec.stages?.indices.contains($0) == true ? spec.stages?[$0].title : nil }
                    guard let s = SearchMatcher.score(pipelineFileItem: item, stageTitle: stageTitle, query: query) else { continue }
                    push(GlobalSearchHit(
                        id: "pfile:\(index):\(item.id)", tabIndex: index, icon: item.isDone ? "checkmark.circle" : "circle",
                        iconColor: item.isDone ? Theme.dim : accent, title: item.rawTitle,
                        subtitle: (path as NSString).lastPathComponent, badge: stageTitle, badgeColor: item.isDone ? Theme.dim : accent,
                        isDone: item.isDone, isPinned: false, score: s,
                        openExternal: { [weak self] in self?.openLocalOrObsidianFile(path) }
                    ))
                }
            } else {
                for stage in spec.stages ?? [] {
                    for item in reminders.openItems(stage.listName) {
                        guard let s = SearchMatcher.score(reminder: item, sectionTitle: stage.title, query: query) else { continue }
                        push(GlobalSearchHit(
                            id: "prem:\(index):\(item.id)", tabIndex: index, icon: "circle", iconColor: accent,
                            title: item.title, subtitle: item.list, badge: stage.title, badgeColor: accent,
                            isDone: false, isPinned: false, score: s, openExternal: nil
                        ))
                    }
                }
                if spec.showDone ?? true {
                    let doneTitle = spec.resolvedDoneTitle
                    for item in reminders.doneItems(spec, limit: nil).items {
                        guard let s = SearchMatcher.score(reminder: item, sectionTitle: doneTitle, query: query) else { continue }
                        push(GlobalSearchHit(
                            id: "prem:\(index):\(item.id)", tabIndex: index, icon: "checkmark.circle", iconColor: Theme.dim,
                            title: item.title, subtitle: item.list, badge: doneTitle, badgeColor: Theme.dim,
                            isDone: true, isPinned: false, score: s, openExternal: nil
                        ))
                    }
                }
            }
        case .sections:
            for (j, section) in (spec.sections ?? []).enumerated() {
                let color = sectionColor(spec, j)
                for item in reminders.items(section.listName) {
                    guard let s = SearchMatcher.score(reminder: item, sectionTitle: section.title, query: query) else { continue }
                    push(GlobalSearchHit(
                        id: "sec:\(index):\(item.id)", tabIndex: index, icon: item.done ? "checkmark.circle" : "circle",
                        iconColor: item.done ? Theme.dim : color, title: item.title, subtitle: item.list,
                        badge: section.title, badgeColor: color, isDone: item.done, isPinned: false, score: s, openExternal: nil
                    ))
                }
            }
        case .jots:
            for jot in notes.jots[spec.folderName] ?? [] {
                guard let s = SearchMatcher.score(jot: jot, query: query) else { continue }
                push(GlobalSearchHit(
                    id: "jot:\(index):\(jot.id)", tabIndex: index, icon: "note.text", iconColor: accent,
                    title: jot.headline, subtitle: "\(Fmt.shortMonthDay.string(from: jot.date)) \(Fmt.time.string(from: jot.date))",
                    badge: nil, badgeColor: accent, isDone: false, isPinned: false, score: s,
                    openExternal: { [weak self] in
                        guard let self else { return }
                        self.notes.open(jot, collapse: self.collapse)
                    }
                ))
            }
        }

        return ranked
            .sorted { lhs, rhs in
                if lhs.hit.score != rhs.hit.score { return lhs.hit.score > rhs.hit.score }
                return lhs.order < rhs.order
            }
            .map(\.hit)
    }
}
