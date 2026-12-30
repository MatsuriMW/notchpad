import SwiftUI
#if canImport(NotchPadCore)
import NotchPadCore
#endif

// MARK: - Done Tab：汇总 Obsidian 非 AI DONE + Apple 提醒事项近期完成

struct DoneTabView: View {
    @ObservedObject var model: AppModel
    @ObservedObject var obsidian: DiaryTaskState
    @ObservedObject var reminders: RemindersState
    @ObservedObject var search: SearchState
    @ObservedObject var fold: FoldState
    let spec: TabSpec
    let index: Int

    init(model: AppModel, obsidian: DiaryTaskState, reminders: RemindersState, search: SearchState, spec: TabSpec, index: Int) {
        self.model = model
        self.obsidian = obsidian
        self.reminders = reminders
        self.search = search
        self.fold = model.fold
        self.spec = spec
        self.index = index
    }

    var body: some View {
        let accent = model.accent(index)
        let boundary = model.diaryDayBoundary
        let hasObsidian = model.diarySource.isObsidian
        let targetReminderList = spec.list ?? model.primaryReminderListName
        let query = search.activeQuery
        let allDoneItems = model.unifiedDoneItems(days: obsidian.diaryDays)
        let doneItems = query.isEmpty ? allDoneItems : allDoneItems.filter { SearchMatcher.matches(done: $0, query: query) }
        let obsCount = doneItems.filter { if case .obsidian = $0 { return true }; return false }.count
        let remCount = doneItems.count - obsCount
        let groups = Dictionary(grouping: doneItems, by: { $0.logicalDay(using: boundary) })
        let dates = groups.keys.sorted(by: >)

        VStack(spacing: 8) {
            QuickCaptureBar(
                model: model,
                placeholder: resolvedPlaceholder(hasObsidian: hasObsidian),
                dotColor: Theme.taskDone,
                showPriority: false,
                shiftReturnIndentsChild: true,
                primaryPillLabel: hasObsidian ? L.s("⏎ DONE 日记", "⏎ Diary DONE") : L.s("⏎ 备忘录 DONE", "⏎ Note DONE"),
                primaryPillColor: Theme.taskDone,
                primaryMenuLabel: hasObsidian ? L.s("记入今日日记 DONE", "Log DONE to Today's Diary") : L.s("记入今日备忘录 DONE", "Log DONE to Today's Note"),
                secondaryMenuLabel: targetReminderList != nil ? L.s("补记到 Apple 提醒事项", "Log to Apple Reminders") : nil,
                onPrimarySubmit: { text, _, showFeedback, restoreDraft in
                    let msg = hasObsidian ? L.s("已记入今日日记 DONE", "Saved as DONE in diary") : L.s("已记入今日备忘录 DONE", "Saved as DONE in note")
                    if text.contains("\n") {
                        obsidian.appendOutline(text, priority: nil, targetDay: .today, source: model.diarySource, keyword: "DONE") { result in
                            switch result {
                            case .success:
                                showFeedback(msg, Theme.taskDone)
                            case .failure(let err):
                                restoreDraft()
                                showFeedback(err.message, Theme.pink)
                            }
                        }
                    } else {
                        obsidian.append(text, priority: nil, source: model.diarySource, keyword: "DONE", onSuccess: {
                            showFeedback(msg, Theme.taskDone)
                        }, onFailure: { err in
                            restoreDraft()
                            showFeedback(err, Theme.pink)
                        })
                    }
                },
                onSecondarySubmit: targetReminderList != nil ? { text, _, dueDate, showFeedback, restoreDraft in
                    guard let list = targetReminderList else {
                        showFeedback(L.s("未配置提醒事项列表", "No Reminders list configured"), Theme.amber)
                        return
                    }
                    reminders.add(text, list: list, dueDate: dueDate, completed: true) { item in
                        if item != nil {
                            showFeedback(L.s("已记为提醒事项完成", "Saved completed reminder"), Theme.taskDone)
                        } else {
                            restoreDraft()
                            showFeedback(L.s("未能保存，请检查提醒事项权限与清单。", "Save failed. Check Reminders access and list."), Theme.pink)
                        }
                    }
                } : nil
            )

            if let err = obsidian.writeNotice {
                InlineNoticeBanner(text: err)
            }

            HStack(spacing: 8) {
                DayRangePicker(
                    presets: model.dayPresets,
                    selection: $obsidian.diaryDays,
                    accent: accent,
                    model: model,
                    allowCustom: true,
                    customRange: DayRangePolicy.diary.allowedRange
                )
                DiaryBackfillBadge(window: obsidian.resolvedWindow, requestedDays: obsidian.diaryDays, source: model.diarySource)
                Spacer()
                if groups.count > 1 {
                    let dayKeys = dates.map { DayKeyPolicy.legacyFoldDayKey($0) }
                    let allCollapsed = fold.areAllCollapsed(dayKeys, in: .doneDays)
                    FoldAllToggleButton(allCollapsed: allCollapsed) {
                        if allCollapsed {
                            fold.expandAll(in: .doneDays, ids: dayKeys)
                        } else {
                            fold.collapseAll(dayKeys, in: .doneDays)
                        }
                    }
                }
                Text(!query.isEmpty
                     ? L.s("命中 \(doneItems.count) / 共 \(allDoneItems.count)", "\(doneItems.count) / \(allDoneItems.count) matched")
                     : (hasObsidian
                        ? L.s("Obsidian \(obsCount) · 提醒事项 \(remCount)", "Obsidian \(obsCount) · Reminders \(remCount)")
                        : L.s("备忘录 \(obsCount) · 提醒事项 \(remCount)", "Notes \(obsCount) · Reminders \(remCount)")))
                    .font(.system(size: 11, weight: .medium))
                    .monospacedDigit()
                    .foregroundStyle(Theme.dim)
            }
            .padding(.horizontal, 4)

            let spanDays = obsidian.effectiveLookbackDays
            let strip = model.showTimeHints && spanDays > 1 && (obsidian.state == .ready || !allDoneItems.isEmpty)
                ? HorizonStripBuilder.buildDone(
                    counts: query.isEmpty ? groups.mapValues(\.count)
                        : Dictionary(grouping: allDoneItems, by: { $0.logicalDay(using: boundary) }).mapValues(\.count),
                    matches: query.isEmpty ? nil : groups.mapValues(\.count),
                    days: obsidian.diaryDays, spanDays: spanDays, boundary: boundary
                ) : nil
            HorizonDayBrowser(snapshot: strip, boundary: boundary, accent: accent, fold: fold, domain: .doneDays) { selected, proxy in
                if doneItems.isEmpty && selected == nil {
                    if search.isActive {
                        SearchEmptyState(model: model, search: search, accent: accent)
                    } else if !hasObsidian && obsidian.state == .denied {
                        SourceGate(state: obsidian.state, what: L.s("备忘录", "Notes"), pane: .automation) {
                            EmptyView()
                        }
                    } else {
                        Hint(text: hasObsidian
                             ? L.s("最近 \(obsidian.diaryDays) 天还没有已完成的非 AI 任务。",
                                   "No completed manual tasks in the last \(obsidian.diaryDays) day(s).")
                             : L.s("最近 \(obsidian.diaryDays) 天还没有已完成的备忘录或提醒任务。",
                                   "No completed Notes or Reminders tasks in the last \(obsidian.diaryDays) day(s)."))
                    }
                } else {
                    HorizonScrollView(selected: selected, proxy: proxy) {
                        LazyVStack(alignment: .leading, spacing: 0) {
                            let extra = selected.flatMap { groups[$0] == nil ? [$0] : nil } ?? []
                            ForEach(extra.isEmpty ? dates : (dates + extra).sorted(by: >), id: \.self) { day in
                                let items = groups[day] ?? []
                                let dayID = DayKeyPolicy.legacyFoldDayKey(day)
                                let collapsed = !search.isActive && fold.isCollapsed(dayID, in: .doneDays)
                                VStack(alignment: .leading, spacing: 0) {
                                    CollapsibleGroupHeader(
                                        title: Fmt.dayLabel(day, boundary: boundary),
                                        countText: "\(items.count)",
                                        titleColor: Theme.dim,
                                        titleFont: .system(size: 10.5, weight: .semibold),
                                        canCollapse: !items.isEmpty,
                                        collapsed: collapsed,
                                        topPadding: 8,
                                        bottomPadding: 2,
                                        onToggle: { fold.toggle(dayID, in: .doneDays) }
                                    )

                                    if items.isEmpty {
                                        EmptyLine(text: L.s("当天没有完成记录", "Nothing completed that day"))
                                    } else if !collapsed {
                                        ForEach(items) { entry in
                                            doneRow(entry)
                                        }
                                    }
                                }
                                .horizonDay(day, selected: selected)
                            }
                        }
                    }
                }
            }
        }
    }

    private func resolvedPlaceholder(hasObsidian: Bool) -> String {
        if let placeholder = spec.placeholder { return placeholder }
        if hasObsidian {
            return L.s("补记一条完成，回车记入今日日记", "Log a done item — press Return")
        }
        return L.s("补记一条完成，回车记入今日备忘录", "Log a done item to today's note — press Return")
    }

    @ViewBuilder
    private func doneRow(_ entry: UnifiedDoneItem) -> some View {
        switch entry {
        case .obsidian(let task):
            let isNotes = task.origin == .appleNotes
            DoneItemRow(
                model: model,
                obsidian: obsidian,
                reminders: reminders,
                fold: fold,
                entry: entry,
                badge: task.origin.badgeLabel,
                badgeColor: task.origin.badgeColor,
                onUndo: { obsidian.toggle(task, source: model.diarySource) },
                onOpen: {
                    if isNotes {
                        obsidian.open(task, source: model.diarySource, demo: model.demo, collapse: model.collapse)
                    } else {
                        model.openLocalOrObsidianFile(task.filePath)
                    }
                },
                onOpenWikiLink: isNotes ? nil : { link in
                    obsidian.openWikiLink(link, source: model.diarySource, demo: model.demo, collapse: model.collapse)
                }
            )
        case .reminder(let item, let sourceLabel, let color):
            DoneItemRow(
                model: model,
                obsidian: obsidian,
                reminders: reminders,
                fold: fold,
                entry: entry,
                badge: sourceLabel,
                badgeColor: color,
                onUndo: { reminders.toggle(item) },
                onOpen: nil,
                onOpenWikiLink: model.diarySource.isObsidian ? { link in model.openObsidianWikiLink(link) } : nil
            )
        }
    }
}
