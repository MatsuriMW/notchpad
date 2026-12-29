import SwiftUI
#if canImport(NotchPadCore)
import NotchPadCore
#endif

// MARK: - 日程 Tab：按自然日排列日历与提醒事项

struct CalendarTabView: View {
    @ObservedObject var model: AppModel
    @ObservedObject var calendar: CalendarState
    @ObservedObject var reminders: RemindersState
    @ObservedObject var search: SearchState
    @ObservedObject var fold: FoldState
    let spec: TabSpec
    let index: Int
    let now: Date

    init(model: AppModel, calendar: CalendarState, search: SearchState, spec: TabSpec, index: Int, now: Date) {
        self.model = model
        self.calendar = calendar
        self.search = search
        self.reminders = model.reminders
        self.fold = model.fold
        self.spec = spec
        self.index = index
        self.now = now
    }

    private struct Notice {
        let id = UUID()
        let text: String
        let undo: () -> Void
    }

    @State private var notice: Notice?
    @State private var jump: HorizonJump?
    private var source: AgendaSource { calendar.agendaSource }

    var body: some View {
        let tracked = calendar.trackedCalendars(for: spec)
        let writable = source == .reminders ? [] : tracked.filter(\.isWritable)
        let list = source == .events || reminders.state != .ready ? nil : model.primaryReminderListName
        let query = search.activeQuery
        let items = model.agendaItems(now: now)
        let display = items.filtered(query)
        let hints = model.showTimeHints
        let cutoff = hints && calendar.rangeDays == 1 && source != .reminders ? model.diaryDayBoundary : .midnight
        let days = display.timelines(days: calendar.rangeDays, now: now, cutoff: query.isEmpty ? cutoff : .midnight)
        let base = query.isEmpty || !hints ? days : items.timelines(days: calendar.rangeDays, now: now, cutoff: cutoff)
        let strip = hints && calendar.rangeDays > 1 ? AgendaDay.strip(base, matches: query.isEmpty ? nil : days, source: source) : nil
        let accent = source == .reminders ? Theme.amber : Theme.violet

        VStack(spacing: 7) {
            headerBar(accent: accent, tracked: tracked, days: days)
            if !search.isPresented && (list != nil || !writable.isEmpty) {
                CalendarQuickInput(model: model, calendar: calendar, writableCalendars: writable, accent: accent, now: now,
                                   reminderList: list, addedReminder: addedReminder, addedEvent: addedEvent)
            }
            if source != .reminders {
                SourceGate(state: calendar.state, what: L.s("日历", "Calendar"), pane: .calendars) {
                    if calendar.state == .ready {
                        let unmatched = calendar.unmatchedSelectors(for: spec)
                        if tracked.isEmpty {
                            emptyConfigPrompt(text: L.s("未匹配到日历分类。", "No matching calendars."), accent: accent)
                        } else if !unmatched.isEmpty {
                            unmatchedBanner(unmatched, accent: accent)
                        } else if writable.isEmpty {
                            InlineNoticeBanner(text: L.s("当前日历为只读，添加日程请配置可写日历。", "Read-only calendars. Choose a writable calendar in Settings to add events."))
                        }
                    }
                }
                if let error = calendar.writeNotice { InlineNoticeBanner(text: error) }
            }
            if source != .events {
                SourceGate(state: reminders.state, what: L.s("提醒事项", "Reminders"), pane: .reminders) {
                    if list == nil && reminders.state == .ready {
                        InlineNoticeBanner(text: L.s("请在待办中配置用于新增的提醒清单。", "Configure a Todo list to create reminders."))
                    }
                }
            }

            HorizonDayBrowser(snapshot: strip, boundary: .midnight, accent: accent, fold: fold, domain: .calendarDays, jump: jump) { selected, proxy in
                let focus = base.first { $0.day == selected } ?? base.first
                let ambient = hints && (!tracked.isEmpty || source == .reminders) ? focus.map {
                    DayAmbientTimelineBuilder.build(today: $0.timeline, now: $0.isToday ? now : $0.day, boundary: cutoff)
                } : nil
                if let ambient, let focus {
                    DayAmbientBarView(snapshot: ambient,
                        summary: search.isActive ? matchLabel(days, display.count) : dayCounts(focus),
                        reminderTimes: focus.scheduled.filter { !$0.dateOnly }.compactMap(\.dueDate),
                        remindersOnly: source == .reminders, showTrack: calendar.rangeDays == 1)
                }
                if display.count == 0 && selected == nil {
                    if search.isActive {
                        SearchEmptyState(model: model, search: search, accent: accent)
                    } else {
                        Hint(text: source == .reminders ? L.s("此范围内没有到期提醒", "No reminders due in this range")
                             : L.s("此范围内暂无安排", "Nothing scheduled in this range"))
                    }
                } else {
                    timelineList(timelines: days, totalEvents: display.count, accent: accent,
                                 longest: source == .reminders ? nil : ambient?.longestFree, selected: selected, proxy: proxy)
                }
            }
        }
        .overlay(alignment: .bottom) {
            if let notice {
                HStack {
                    Text(notice.text).foregroundStyle(Theme.text)
                    Button(L.s("撤销", "Undo")) { self.notice = nil; notice.undo() }
                        .buttonStyle(.plain).foregroundStyle(Theme.green)
                }
                .font(.system(size: 11.5)).padding(9)
                .background(Color(white: 0.16), in: RoundedRectangle(cornerRadius: 9))
                .task(id: notice.id) {
                    try? await Task.sleep(for: .milliseconds(5500))
                    if !Task.isCancelled { self.notice = nil }
                }
            }
        }
    }

    private func matchLabel(_ days: [AgendaDay], _ count: Int) -> String {
        let hits = days.filter { $0.count > 0 }.count
        return L.s("命中 \(hits) 天 · \(count) 条", "\(count) matches · \(hits) days")
    }

    private func dayCounts(_ day: AgendaDay) -> String {
        var parts: [String] = []
        let events = day.timeline.totalEventCount
        let due = day.scheduled.count
        if source != .reminders { parts.append(L.s("日历 \(events)", "\(events) events")) }
        if source != .events { parts.append(L.s("提醒 \(due)", "\(due) reminders")) }
        return parts.joined(separator: " · ")
    }

    private func headerBar(accent: Color, tracked: [CalendarSourceInfo], days: [AgendaDay]) -> some View {
        let ids = days.filter { $0.bodyCount > 0 }.map { DayKeyPolicy.legacyFoldDayKey($0.day) }
        return HStack(spacing: 5) {
            DayRangePicker(presets: spec.resolvedCalendarDayPresets, selection: $calendar.rangeDays, accent: accent,
                           model: model, allowCustom: true, customRange: DayRangePolicy.calendar.allowedRange)
            Spacer(minLength: 1)
            ForEach(AgendaSource.allCases, id: \.self) { option in
                let selected = source == option
                Button { calendar.agendaSource = option } label: {
                    HStack(spacing: 4) {
                        if option != .all {
                            Circle().fill(option == .events ? Theme.violet : Theme.amber).frame(width: 6, height: 6)
                        }
                        Text(option.title)
                    }
                    .font(.system(size: 10.5, weight: selected ? .semibold : .regular))
                    .foregroundStyle(selected ? Theme.text : Theme.dim).lineLimit(1)
                    .padding(.horizontal, 6).padding(.vertical, 3)
                    .background(selected ? Theme.text.opacity(0.15) : Theme.field, in: Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(selected ? .isSelected : [])
            }
            if source != .reminders {
                Menu {
                    Button(L.s("全部日历", "All calendars")) { calendar.selectedCalendarID = nil }
                    ForEach(tracked) { cal in
                        Button { calendar.selectedCalendarID = cal.id } label: {
                            if calendar.selectedCalendarID == cal.id { Label(cal.title, systemImage: "checkmark") }
                            else { Text(cal.title) }
                        }
                    }
                    Divider()
                    Button(L.s("日历设置", "Calendar settings")) { model.showingSettings = true }
                } label: {
                    Image(systemName: calendar.selectedCalendarID == nil ? "line.3.horizontal.decrease.circle" : "line.3.horizontal.decrease.circle.fill")
                        .foregroundStyle(calendar.selectedCalendarID == nil ? Theme.dim : accent)
                }
                .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
                .help(tracked.first { $0.id == calendar.selectedCalendarID }?.title ?? L.s("筛选日历", "Filter calendars"))
            }
            if ids.count > 1 && !search.isActive {
                let collapsed = fold.areAllCollapsed(ids, in: .calendarDays)
                FoldAllToggleButton(allCollapsed: collapsed) {
                    if collapsed { fold.expandAll(in: .calendarDays, ids: ids) }
                    else { fold.collapseAll(ids, in: .calendarDays) }
                }
            }
            Button {
                calendar.refresh(force: true)
                Task { await reminders.reload() }
            } label: {
                Image(systemName: "arrow.clockwise").font(.system(size: 10)).foregroundStyle(Theme.dim).frame(width: 18)
            }
            .buttonStyle(.plain).help(L.s("刷新日程", "Refresh agenda"))
        }
        .padding(.horizontal, 4)
    }

    private func reveal(_ date: Date?, dateOnly: Bool = false) {
        guard let date else { return }
        let cal = Calendar.current
        let today = cal.startOfDay(for: now)
        if date < (dateOnly ? today : now) {
            fold.showOverdue = true
        }
        let day = max(today, cal.startOfDay(for: date))
        let offset = cal.dateComponents([.day], from: today, to: day).day ?? 0
        if offset >= calendar.rangeDays {
            calendar.rangeDays = spec.resolvedCalendarDayPresets.sorted().first { $0 > offset }
                ?? DayRangePolicy.calendar.clamp(offset + 1)
        }
        fold.expandAll(in: .calendarDays, ids: [DayKeyPolicy.legacyFoldDayKey(day)])
        jump = HorizonJump(day: day)
    }

    private func addedReminder(_ item: TodoItem) {
        reveal(item.dueDate, dateOnly: item.dateOnly)
        notice = Notice(text: item.dueDate == nil ? L.s("已添加到待办", "Added to Todo") : L.s("已添加提醒", "Reminder added")) {
            reminders.delete(item)
        }
    }

    private func addedEvent(_ event: CalendarEvent) {
        reveal(event.startDate)
        notice = Notice(text: L.s("已添加日程", "Event added")) { calendar.undoAddition(event) }
    }

    private func change(_ item: TodoItem, to next: TodoItem) {
        reminders.update(next, from: item) {
            if !next.done { reveal(next.dueDate, dateOnly: next.dateOnly) }
            let when = next.dueDate.map { ReminderScheduleFormatter.display(for: $0, zh: L.zh, dateOnly: next.dateOnly).text }
            let text = next.done ? L.s("已完成 · Done", "Completed · Done")
                : when ?? L.s("已移回待办", "Moved to Todo")
            notice = Notice(text: text) {
                reminders.update(item, from: next)
                reveal(item.dueDate, dateOnly: item.dateOnly)
            }
        }
    }

    private func unmatchedBanner(_ unmatched: [String], accent: Color) -> some View {
        HStack(spacing: 6) {
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.system(size: 10))
                .foregroundStyle(Theme.amber)
            Text(L.s("未找到日历分类：\(unmatched.joined(separator: "、"))",
                     "Calendar not found: \(unmatched.joined(separator: ", "))"))
                .font(.system(size: 10.5))
                .foregroundStyle(Theme.dim)
                .lineLimit(1)
            Spacer()
            Button(L.s("去设置", "Settings")) { model.showingSettings = true }
                .buttonStyle(.plain)
                .font(.system(size: 10.5, weight: .semibold))
                .foregroundStyle(accent)
        }
        .padding(.horizontal, 9)
        .padding(.vertical, 5)
        .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(Theme.amber.opacity(0.08)))
    }

    private func emptyConfigPrompt(text: String, accent: Color) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(text)
                .font(.system(size: 12))
                .foregroundStyle(Theme.dim)
            Button { model.showingSettings = true } label: {
                Text(L.s("打开设置选择日历分类", "Open Settings to choose calendars"))
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(Color.black)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 4)
                    .background(Capsule().fill(accent))
                    .contentShape(Capsule())
            }
            .buttonStyle(.plain)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 10)
        .padding(.top, 12)
    }

    // MARK: - Timeline List

    private func timelineList(timelines: [AgendaDay], totalEvents: Int, accent: Color, longest: DateInterval?, selected: Date?, proxy: ScrollViewProxy) -> some View {
        let isSearching = search.isActive
        let collapseEmptyFuture = calendar.rangeDays > 3
        let visibleTimelines: [AgendaDay]
        if isSearching {
            visibleTimelines = timelines.filter { $0.count > 0 }
        } else if collapseEmptyFuture && !fold.showEmptyCalendarDays {
            visibleTimelines = timelines.filter { $0.isToday || $0.count > 0 || $0.day == selected }
        } else {
            visibleTimelines = timelines
        }
        let emptyFutureCount = isSearching ? 0 : timelines.filter { !$0.isToday && $0.count == 0 && $0.day != selected }.count

        return HorizonScrollView(selected: selected, proxy: proxy) {
            LazyVStack(alignment: .leading, spacing: 0) {
                ForEach(visibleTimelines) { dayTimeline in
                    let showHeader = calendar.rangeDays > 1 || dayTimeline.bodyCount == 0
                    let dayKey = DayKeyPolicy.legacyFoldDayKey(dayTimeline.day)
                    let canCollapseDay = calendar.rangeDays > 1 && dayTimeline.bodyCount > 0
                    let collapsed = !isSearching && canCollapseDay && fold.isCollapsed(dayKey, in: .calendarDays)
                    VStack(alignment: .leading, spacing: 0) {
                        if !dayTimeline.overdue.isEmpty {
                            overdueGroup(dayTimeline.overdue)
                        }
                        if showHeader {
                            dayHeader(dayTimeline, dayKey: dayKey, canCollapse: canCollapseDay, collapsed: collapsed, accent: accent, now: now)
                        }
                        if !collapsed {
                            if dayTimeline.bodyCount == 0 {
                                EmptyLine(text: dayTimeline.isToday && collapseEmptyFuture
                                          ? L.s("今天无安排", "Nothing scheduled today")
                                          : L.s("无安排", "Nothing scheduled"))
                                    .padding(.bottom, 6)
                            } else {
                                if !dayTimeline.timeline.allDayEvents.isEmpty {
                                    CalendarAllDayStrip(events: dayTimeline.timeline.allDayEvents) { event in
                                        calendar.open(event, demo: model.demo, collapse: model.collapse)
                                    }
                                }
                                ForEach(Array(dayTimeline.entries.enumerated()), id: \.element.id) { idx, entry in
                                    let last = idx == dayTimeline.entries.count - 1
                                    switch entry {
                                    case .calendar(let value):
                                        entryRow(value, longest: longest, isFirst: idx == 0, isLast: last, accent: accent)
                                    case .reminder(let item):
                                        AgendaReminderRow(model: model, item: item, overdue: false, first: idx == 0, last: last) {
                                            change(item, to: $0)
                                        }
                                    }
                                }
                            }
                        }
                    }
                    .horizonDay(dayTimeline.day, selected: selected)
                }

                if collapseEmptyFuture && emptyFutureCount > 0 {
                    Button {
                        withAnimation(.easeOut(duration: 0.16)) {
                            fold.showEmptyCalendarDays.toggle()
                        }
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: "chevron.right")
                                .font(.system(size: 8, weight: .bold))
                                .rotationEffect(.degrees(fold.showEmptyCalendarDays ? 90 : 0))
                                .animation(.easeOut(duration: 0.14), value: fold.showEmptyCalendarDays)
                            Text(fold.showEmptyCalendarDays
                                 ? L.s("收起其余 \(emptyFutureCount) 个空闲日", "Hide \(emptyFutureCount) free day(s)")
                                 : L.s("未来 \(calendar.rangeDays) 天共 \(totalEvents) 项 · 展开其余 \(emptyFutureCount) 个空闲日",
                                       "\(totalEvents) items in \(calendar.rangeDays)d · Show \(emptyFutureCount) free day(s)"))
                        }
                        .font(.system(size: 10.5))
                        .foregroundStyle(Theme.faint)
                        .padding(.horizontal, 10)
                        .padding(.top, 10)
                        .padding(.bottom, 4)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.bottom, 6)
        }
    }

    private func overdueGroup(_ items: [TodoItem]) -> some View {
        let open = search.isActive || fold.showOverdue
        return VStack(spacing: 0) {
            Button { fold.showOverdue.toggle() } label: {
                HStack {
                    Image(systemName: open ? "chevron.down" : "chevron.right")
                    Text(L.s("逾期 \(items.count) 项", "\(items.count) overdue"))
                    if !open { Text(items.first?.title ?? "").lineLimit(1).opacity(0.85) }
                    Spacer()
                }
                .foregroundStyle(Theme.pink).font(.system(size: 11, weight: .medium))
                .padding(.horizontal, 10).frame(height: 25).contentShape(Rectangle())
            }
            .buttonStyle(.plain).disabled(search.isActive)
            if open {
                ForEach(items) { item in
                    AgendaReminderRow(model: model, item: item, overdue: true, first: true, last: true) {
                        change(item, to: $0)
                    }
                }
            }
        }
        .background(Theme.pink.opacity(0.10), in: RoundedRectangle(cornerRadius: 7))
    }

    private func dayHeader(_ timeline: AgendaDay, dayKey: String, canCollapse: Bool, collapsed: Bool, accent: Color, now: Date) -> some View {
        CollapsibleGroupHeader(
            title: Fmt.dayLabel(timeline.day, boundary: .midnight, now: now),
            countText: timeline.bodyCount > 0 ? dayCounts(timeline) : nil,
            titleColor: timeline.isToday ? accent : Theme.text.opacity(0.78),
            canCollapse: canCollapse,
            collapsed: collapsed,
            topPadding: timeline.isToday ? 4 : 9,
            bottomPadding: 3,
            onToggle: { fold.toggle(dayKey, in: .calendarDays) }
        ) {
            if timeline.isToday || !Calendar.current.isDateInTomorrow(timeline.day) {
                Text(Fmt.shortMonthDay.string(from: timeline.day))
                    .font(.system(size: 10, weight: .medium))
                    .monospacedDigit()
                    .foregroundStyle(Theme.faint)
            }
        }
    }

    @ViewBuilder
    private func entryRow(_ entry: CalendarTimelineEntry, longest: DateInterval?, isFirst: Bool, isLast: Bool, accent: Color) -> some View {
        switch entry {
        case .event(let event, let status, let overlapping):
            CalendarEventRow(
                model: model,
                event: event,
                status: status,
                isOverlapping: overlapping,
                gutter: model.showTimeHints && calendar.rangeDays == 1 ? TimelineGutterBand(status) : nil,
                isFirst: isFirst,
                isLast: isLast,
                accent: accent,
                onOpenEvent: { calendar.open(event, demo: model.demo, collapse: model.collapse) },
                onOpenURL: { url in calendar.openURL(url, demo: model.demo, collapse: model.collapse) }
            )
        case .dayCutoff(let time):
            CalendarDayCutoffRow(time: time, label: model.diarySource.cutoffLabel)
        case .nowMarker(let now, let nextMinutes):
            CalendarNowMarkerRow(now: now, nextMinutes: nextMinutes, isFirst: isFirst, isLast: isLast)
        case .gap(let start, let end, let minutes):
            CalendarGapRow(minutes: minutes, longest: start == longest?.start && end == longest?.end)
        }
    }
}
