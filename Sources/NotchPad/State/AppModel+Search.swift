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
            case .todo, .doing, .done:
                obsidian.refresh(source: diarySource)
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
            case .sections, .thread:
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

    func searchablePinnedItems(for spec: TabSpec, index: Int) -> [PinnedItem] {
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
        case .doing:
            let items = unifiedDoingItems()
            return (items.filter { SearchMatcher.matches(todo: $0, query: query) }.count, items.count)
        case .done:
            let items = unifiedDoneItems(days: obsidian.diaryDays)
            return (items.filter { SearchMatcher.matches(done: $0, query: query) }.count, items.count)
        case .calendar:
            let items = agendaItems(now: Date())
            return (items.filtered(query).count, items.count)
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
            if let path = resolvedPipelineFilePath(for: spec) {
                let isChecklist = spec.resolvedPipelineMode == .checklist
                let visible = pipelineFiles.items(for: path).filter { !$0.isDone || showDone }
                let matched = visible.filter { item in
                    let stageTitle: String? = item.isDone
                        ? spec.resolvedDoneTitle
                        : (isChecklist ? nil : item.stageIndex.flatMap { spec.stages?.indices.contains($0) == true ? spec.stages?[$0].title : nil })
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
        case .thread:
            let posts = threadComposer.posts
            return (posts.filter { query.score(primary: $0.text) != nil }.count, posts.count)
        }
    }
}
