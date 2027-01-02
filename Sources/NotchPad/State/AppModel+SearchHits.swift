import SwiftUI
#if canImport(NotchPadCore)
import NotchPadCore
#endif

extension AppModel {
    func rankedHits(for spec: TabSpec, index: Int, accent: Color, query: SearchQuery) -> [GlobalSearchHit] {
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
            appendTodoHits(unifiedTodoItems(for: spec), idPrefix: "todo", index: index, accent: accent, query: query, push: push)
        case .doing:
            appendTodoHits(unifiedDoingItems(), idPrefix: "doing", index: index, accent: accent, query: query, push: push)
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
                    let isNotes = task.origin == .appleNotes
                    sub = Fmt.dayLabel(task.day, boundary: diaryDayBoundary)
                    badge = isNotes ? L.s("备忘录", "Notes") : L.s("日记", "Diary")
                    color = isNotes ? Theme.green : Theme.cyan
                    iconColor = Theme.taskKeywordColor(task.keyword, fallback: Theme.taskDone)
                    ext = { [weak self] in
                        guard let self else { return }
                        if isNotes {
                            self.obsidian.open(task, source: self.diarySource, demo: self.demo, collapse: self.collapse)
                        } else {
                            self.openLocalOrObsidianFile(task.filePath)
                        }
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
            let agenda = agendaItems(now: Date())
            for item in agenda.reminders {
                guard let score = SearchMatcher.score(reminder: item, query: query), let due = item.dueDate else { continue }
                let when = ReminderScheduleFormatter.display(for: due, zh: L.zh, dateOnly: item.dateOnly).text
                push(GlobalSearchHit(id: "cal-rem:\(index):\(item.id)", tabIndex: index, icon: "bell",
                    iconColor: Theme.amber, title: item.title, subtitle: when, badge: item.list, badgeColor: Theme.amber,
                    isDone: false, isPinned: false, score: score, openExternal: nil))
            }
            for ev in agenda.events {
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
            if let path = resolvedPipelineFilePath(for: spec) {
                let showDone = spec.showDone ?? true
                let doneTitle = spec.resolvedDoneTitle
                let isChecklist = spec.resolvedPipelineMode == .checklist
                let month = resolvedPipelineMonth(for: spec)
                let sourceKind = MissingFileSourceKind.pipeline(
                    mode: spec.resolvedPipelineMode,
                    stages: (spec.stages ?? []).map(\.title),
                    doneTitle: doneTitle,
                    showDone: showDone,
                    initialContent: spec.resolvedNewFileContent(for: month, boundary: diaryDayBoundary)
                )
                for item in pipelineFiles.items(for: path) where !item.isExcluded && (!item.isDone || showDone) {
                    let stageTitle: String? = item.isDone
                        ? doneTitle
                        : (isChecklist ? nil : item.stageIndex.flatMap { spec.stages?.indices.contains($0) == true ? spec.stages?[$0].title : nil })
                    guard let s = SearchMatcher.score(pipelineFileItem: item, stageTitle: stageTitle, query: query) else { continue }
                    let displayTitle = spec.resolvedPipelineMode == .tags ? item.displayTitleWithoutTags : item.rawTitle
                    push(GlobalSearchHit(
                        id: "pfile:\(index):\(item.id)", tabIndex: index, icon: item.isDone ? "checkmark.circle" : "circle",
                        iconColor: item.isDone ? Theme.dim : accent, title: displayTitle,
                        subtitle: (path as NSString).lastPathComponent, badge: stageTitle, badgeColor: item.isDone ? Theme.dim : accent,
                        isDone: item.isDone, isPinned: false, score: s,
                        openExternal: { [weak self] in self?.openLocalOrObsidianFile(path, sourceKind: sourceKind) }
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
        case .thread:
            for (idx, post) in threadComposer.posts.enumerated() {
                guard let s = query.score(primary: post.text) else { continue }
                let snippet = post.text.split(whereSeparator: \.isNewline).first.map(String.init) ?? post.text
                push(GlobalSearchHit(
                    id: "thread:\(index):\(post.id.uuidString)", tabIndex: index, icon: "bubble.left.and.text.bubble.right",
                    iconColor: accent, title: snippet,
                    subtitle: L.s("草稿 #\(idx + 1)", "Draft #\(idx + 1)"),
                    badge: L.s("发送到X", "Post to X"), badgeColor: accent, isDone: false, isPinned: false, score: s, openExternal: nil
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

    private func appendTodoHits(
        _ items: [UnifiedTodoItem],
        idPrefix: String,
        index: Int,
        accent: Color,
        query: SearchQuery,
        push: (GlobalSearchHit) -> Void
    ) {
        for entry in items {
            guard let s = SearchMatcher.score(todo: entry, query: query) else { continue }
            let pinnedFlag = pins.isPinned(entry.pinKey)
            let badge: String
            if let prio = entry.priority {
                badge = prio.label
            } else if idPrefix == "doing", let kw = entry.obsidianTask?.keyword {
                badge = kw
            } else if let task = entry.obsidianTask {
                badge = task.origin == .appleNotes ? L.s("备忘录", "Notes") : L.s("日记", "Diary")
            } else {
                badge = L.s("提醒", "Rem")
            }
            let statusColor = entry.obsidianTask.map { Theme.taskKeywordColor($0.keyword, fallback: Theme.taskTodo) } ?? Theme.taskTodo
            let badgeColor = entry.priority.map(priorityColor) ?? (idPrefix == "doing" ? statusColor : (entry.obsidianTask.map { $0.origin == .appleNotes ? Theme.green : Theme.cyan } ?? accent))
            let sub: String? = entry.obsidianTask.map { "\($0.fileName)" } ?? entry.reminderItem?.list
            let ext: (() -> Void)? = entry.obsidianTask.map { task in { [weak self] in
                guard let self else { return }
                if task.origin == .appleNotes {
                    self.obsidian.open(task, source: self.diarySource, demo: self.demo, collapse: self.collapse)
                } else {
                    self.openLocalOrObsidianFile(task.filePath)
                }
            } }
            push(GlobalSearchHit(
                id: "\(idPrefix):\(index):\(entry.id)", tabIndex: index, icon: pinnedFlag ? "pin.fill" : (entry.obsidianTask?.isAgentRecord == true ? "sparkles" : "circle"),
                iconColor: pinnedFlag ? Theme.amber : statusColor, title: entry.richTitle, subtitle: sub,
                badge: badge, badgeColor: badgeColor, isDone: false, isPinned: pinnedFlag, score: s, openExternal: ext
            ))
        }
    }
}
