import SwiftUI
#if canImport(NotchPadCore)
import NotchPadCore
#endif

// MARK: - 日程 Tab：按自然日纵向排列的 macOS Calendar 事件时间轴

struct CalendarTabView: View {
    let model: AppModel
    @ObservedObject var calendar: CalendarState
    @ObservedObject var search: SearchState
    @ObservedObject var fold: FoldState
    let spec: TabSpec
    let index: Int

    init(model: AppModel, calendar: CalendarState, search: SearchState, spec: TabSpec, index: Int) {
        self.model = model
        self.calendar = calendar
        self.search = search
        self.fold = model.fold
        self.spec = spec
        self.index = index
    }

    var body: some View {
        let accent = model.accent(index)
        let presets = spec.resolvedCalendarDayPresets
        let tracked = calendar.trackedCalendars(for: spec)
        let writableTracked = tracked.filter(\.isWritable)
        let unmatched = calendar.unmatchedSelectors(for: spec)
        let query = search.activeQuery

        TimelineView(.periodic(from: Self.nextMinuteStart(), by: 60)) { context in
            let now = context.date
            let baseEvents = calendar.filteredEvents()
            let displayEvents = query.isEmpty ? baseEvents : baseEvents.filter { SearchMatcher.matches(event: $0, query: query) }
            let timelines = CalendarTimelineBuilder.build(events: displayEvents, days: calendar.rangeDays, now: now)
            let summary = CalendarTimelineBuilder.summary(events: baseEvents, now: now)

            VStack(spacing: 8) {
                headerBar(
                    accent: accent,
                    presets: presets,
                    tracked: tracked,
                    timelines: timelines,
                    summary: summary,
                    totalCount: baseEvents.count,
                    now: now
                )

                if calendar.state == .ready {
                    if !writableTracked.isEmpty {
                        CalendarQuickInput(
                            model: model,
                            calendar: calendar,
                            writableCalendars: writableTracked,
                            accent: accent,
                            now: now
                        )
                    } else if !tracked.isEmpty {
                        Text(L.s("当前追踪的日历均为只读/订阅日历，可在设置中添加可写分类后快速新增。",
                                 "Tracked calendars are read-only. Add a writable calendar in Settings to create events."))
                            .font(.system(size: 10.5))
                            .foregroundStyle(Theme.faint)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.horizontal, 6)
                    }
                }

                if let err = calendar.writeNotice {
                    InlineNoticeBanner(text: err)
                }

                SourceGate(state: calendar.state, what: L.s("日历", "Calendar"), pane: .calendars) {
                    if calendar.state == .idle {
                        Hint(text: L.s("正在连接 macOS 日历…", "Connecting to macOS Calendar…"))
                    } else if spec.resolvedCalendarSelectors.isEmpty {
                        emptyConfigPrompt(
                            text: L.s("还没有选择要追踪的日历分类。", "No calendar categories selected yet."),
                            accent: accent
                        )
                    } else {
                        if !unmatched.isEmpty {
                            unmatchedBanner(unmatched, accent: accent)
                        }

                        if tracked.isEmpty {
                            emptyConfigPrompt(
                                text: L.s("当前配置的分类在系统日历中未匹配到，可在设置中重新勾选。",
                                          "None of the configured categories match your system calendars."),
                                accent: accent
                            )
                        } else if timelines.allSatisfy({ $0.totalEventCount == 0 }) {
                            if search.isActive {
                                SearchEmptyState(model: model, search: search, accent: accent)
                            } else {
                                Hint(text: calendar.rangeDays == 1
                                     ? L.s("今天没有日程安排，享受整块专注时间。", "No events today — enjoy the open focus time.")
                                     : L.s("未来 \(calendar.rangeDays) 天没有日程安排。", "No events in the next \(calendar.rangeDays) days."))
                            }
                        } else {
                            timelineList(timelines: timelines, totalEvents: displayEvents.count, accent: accent, now: now)
                        }
                    }
                }
            }
        }
    }

    // MARK: - Header & Banners

    private func headerBar(
        accent: Color,
        presets: [Int],
        tracked: [CalendarSourceInfo],
        timelines: [CalendarDayTimeline],
        summary: CalendarDaySummary,
        totalCount: Int,
        now: Date
    ) -> some View {
        let collapsibleDayIDs = calendar.rangeDays > 1
            ? timelines.filter { $0.totalEventCount > 0 }.map {
                Fmt.yearMonth.string(from: $0.day) + "-" + String(Calendar.current.component(.day, from: $0.day))
            }
            : []
        return HStack(spacing: 7) {
            DayRangePicker(
                presets: presets,
                selection: $calendar.rangeDays,
                accent: accent,
                model: model,
                allowCustom: true,
                customRange: DayRangePolicy.calendar.allowedRange
            )

            if tracked.count == 1, let only = tracked.first {
                Button { model.showingSettings = true } label: {
                    HStack(spacing: 4) {
                        Circle()
                            .fill(Theme.accentColor(hex: only.colorHex, fallback: accent))
                            .frame(width: 6, height: 6)
                        Text(only.title)
                            .lineLimit(1)
                    }
                    .font(.system(size: 10.5, weight: .medium))
                    .foregroundStyle(Theme.text.opacity(0.82))
                    .padding(.horizontal, 7)
                    .padding(.vertical, 2.5)
                    .background(Capsule().fill(Theme.field))
                    .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .help(L.s("在设置中调整追踪的日历分类", "Manage tracked calendars in Settings"))
            } else if tracked.count >= 2 {
                ScrollView(.horizontal) {
                    HStack(spacing: 4) {
                        calendarFilterChip(
                            title: L.s("全部", "All"),
                            color: accent,
                            selected: calendar.selectedCalendarID == nil
                        ) { calendar.selectedCalendarID = nil }
                        ForEach(tracked) { cal in
                            let on = calendar.selectedCalendarID == cal.id
                            calendarFilterChip(
                                title: cal.title,
                                color: Theme.accentColor(hex: cal.colorHex, fallback: accent),
                                selected: on
                            ) {
                                calendar.selectedCalendarID = on ? nil : cal.id
                            }
                        }
                    }
                }
                .scrollIndicators(.never)
                .frame(maxWidth: 240)
            }

            Spacer(minLength: 4)

            Text(statusSummaryText(summary: summary, totalCount: totalCount, now: now))
                .font(.system(size: 10.5, weight: .medium))
                .monospacedDigit()
                .foregroundStyle(summary.ongoing != nil ? Theme.green : (summary.needsAttentionDot ? Theme.amber : Theme.dim))
                .lineLimit(1)
                .fixedSize()

            if collapsibleDayIDs.count > 1 {
                let allCollapsed = fold.areAllCollapsed(collapsibleDayIDs, in: .calendarDays)
                FoldAllToggleButton(allCollapsed: allCollapsed) {
                    if allCollapsed {
                        fold.expandAll(in: .calendarDays, ids: collapsibleDayIDs)
                    } else {
                        fold.collapseAll(collapsibleDayIDs, in: .calendarDays)
                    }
                }
            }

            Button { calendar.refresh(force: true) } label: {
                Image(systemName: "arrow.clockwise")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(Theme.dim)
                    .frame(width: 18, height: 18)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help(L.s("刷新日程", "Refresh calendar"))
        }
        .padding(.horizontal, 4)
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

    private func calendarFilterChip(title: String, color: Color, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 3.5) {
                Circle()
                    .fill(selected ? Color.black.opacity(0.65) : color)
                    .frame(width: 5, height: 5)
                Text(title).lineLimit(1)
            }
            .font(.system(size: 10, weight: selected ? .semibold : .regular))
            .foregroundStyle(selected ? Color.black : Theme.dim)
            .padding(.horizontal, 6.5)
            .padding(.vertical, 2)
            .background(Capsule().fill(selected ? color : Theme.field))
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
    }

    private func statusSummaryText(summary: CalendarDaySummary, totalCount: Int, now: Date) -> String {
        if let ongoing = summary.ongoing {
            let rem = max(1, Int(ceil(ongoing.endDate.timeIntervalSince(now) / 60)))
            return L.s("进行中 · 剩 \(CalendarTimelineBuilder.formatDuration(minutes: rem, zh: L.zh))",
                       "Now · \(CalendarTimelineBuilder.formatDuration(minutes: rem, zh: L.zh)) left")
        }
        if let next = summary.nextUpcoming {
            let mins = max(0, Int(ceil(next.startDate.timeIntervalSince(now) / 60)))
            if mins <= 60 {
                return L.s("下场 \(mins)m 后", "Next in \(mins)m")
            }
            return L.s("下场 \(Fmt.time.string(from: next.startDate))", "Next \(Fmt.time.string(from: next.startDate))")
        }
        if calendar.rangeDays == 1 {
            return L.s("今日共 \(totalCount) 场", "\(totalCount) today")
        }
        return L.s("共 \(totalCount) 场", "\(totalCount) events")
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

    private func timelineList(timelines: [CalendarDayTimeline], totalEvents: Int, accent: Color, now: Date) -> some View {
        let isSearching = search.isActive
        let collapseEmptyFuture = calendar.rangeDays > 3
        let visibleTimelines: [CalendarDayTimeline]
        if isSearching {
            visibleTimelines = timelines.filter { $0.totalEventCount > 0 }
        } else if collapseEmptyFuture && !fold.showEmptyCalendarDays {
            visibleTimelines = timelines.filter { $0.isToday || $0.totalEventCount > 0 }
        } else {
            visibleTimelines = timelines
        }
        let emptyFutureCount = isSearching ? 0 : timelines.filter { !$0.isToday && $0.totalEventCount == 0 }.count

        return ScrollView {
            LazyVStack(alignment: .leading, spacing: 0) {
                ForEach(visibleTimelines) { dayTimeline in
                    let showHeader = calendar.rangeDays > 1 || dayTimeline.totalEventCount == 0
                    let dayKey = Fmt.yearMonth.string(from: dayTimeline.day) + "-" + String(Calendar.current.component(.day, from: dayTimeline.day))
                    let canCollapseDay = calendar.rangeDays > 1 && dayTimeline.totalEventCount > 0
                    let collapsed = !isSearching && canCollapseDay && fold.isCollapsed(dayKey, in: .calendarDays)
                    if showHeader {
                        dayHeader(dayTimeline, dayKey: dayKey, canCollapse: canCollapseDay, collapsed: collapsed, accent: accent, now: now)
                    }
                    if !collapsed {
                        if dayTimeline.totalEventCount == 0 {
                            EmptyLine(text: dayTimeline.isToday && collapseEmptyFuture
                                      ? L.s("今天无日程", "No events today")
                                      : L.s("无日程", "No events"))
                                .padding(.bottom, 6)
                        } else {
                            if !dayTimeline.allDayEvents.isEmpty {
                                CalendarAllDayStrip(events: dayTimeline.allDayEvents) { event in
                                    calendar.open(event, demo: model.demo, collapse: model.collapse)
                                }
                            }
                            ForEach(Array(dayTimeline.entries.enumerated()), id: \.element.id) { idx, entry in
                                entryRow(entry, isFirst: idx == 0, isLast: idx == dayTimeline.entries.count - 1, accent: accent)
                            }
                        }
                    }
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
                                 : L.s("未来 \(calendar.rangeDays) 天共 \(totalEvents) 场 · 展开其余 \(emptyFutureCount) 个空闲日",
                                       "\(totalEvents) events in \(calendar.rangeDays)d · Show \(emptyFutureCount) free day(s)"))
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
        .scrollIndicators(.never)
    }

    private func dayHeader(_ timeline: CalendarDayTimeline, dayKey: String, canCollapse: Bool, collapsed: Bool, accent: Color, now: Date) -> some View {
        CollapsibleGroupHeader(
            title: Fmt.dayLabel(timeline.day, boundary: .midnight, now: now),
            countText: timeline.totalEventCount > 0 ? "\(timeline.totalEventCount)" : nil,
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
    private func entryRow(_ entry: CalendarTimelineEntry, isFirst: Bool, isLast: Bool, accent: Color) -> some View {
        switch entry {
        case .event(let event, let status, let overlapping):
            CalendarEventRow(
                model: model,
                event: event,
                status: status,
                isOverlapping: overlapping,
                isFirst: isFirst,
                isLast: isLast,
                accent: accent,
                onOpenEvent: { calendar.open(event, demo: model.demo, collapse: model.collapse) },
                onOpenURL: { url in calendar.openURL(url, demo: model.demo, collapse: model.collapse) }
            )
        case .nowMarker(let now, let nextMinutes):
            CalendarNowMarkerRow(now: now, nextMinutes: nextMinutes, isFirst: isFirst, isLast: isLast)
        case .gap(_, _, let minutes):
            CalendarGapRow(minutes: minutes)
        }
    }

    private static func nextMinuteStart() -> Date {
        let now = Date()
        let secs = Calendar.current.component(.second, from: now)
        return now.addingTimeInterval(Double(60 - secs))
    }
}
