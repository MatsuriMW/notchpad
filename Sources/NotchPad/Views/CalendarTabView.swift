import AppKit
import SwiftUI
#if canImport(NotchPadCore)
import NotchPadCore
#endif

// MARK: - 日程 Tab：按自然日纵向排列的 macOS Calendar 事件时间轴

struct CalendarTabView: View {
    let model: AppModel
    @ObservedObject var calendar: CalendarState
    let spec: TabSpec
    let index: Int

    var body: some View {
        let accent = model.accent(index)
        let presets = spec.resolvedCalendarDayPresets
        let tracked = calendar.trackedCalendars(for: spec)
        let writableTracked = tracked.filter(\.isWritable)
        let unmatched = calendar.unmatchedSelectors(for: spec)

        TimelineView(.periodic(from: Self.nextMinuteStart(), by: 60)) { context in
            let now = context.date
            let displayEvents = calendar.filteredEvents()
            let timelines = CalendarTimelineBuilder.build(events: displayEvents, days: calendar.rangeDays, now: now)
            let summary = CalendarTimelineBuilder.summary(events: displayEvents, now: now)

            VStack(spacing: 8) {
                headerBar(accent: accent, presets: presets, tracked: tracked, summary: summary, now: now)

                if calendar.state == .ready {
                    if !writableTracked.isEmpty {
                        CalendarQuickInput(
                            model: model,
                            calendar: calendar,
                            spec: spec,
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
                    Text(err)
                        .font(.system(size: 11))
                        .foregroundStyle(Theme.amber)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 8)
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
                                Button(L.s("去设置", "Settings")) {
                                    model.showingSettings = true
                                }
                                .buttonStyle(.plain)
                                .font(.system(size: 10.5, weight: .semibold))
                                .foregroundStyle(accent)
                            }
                            .padding(.horizontal, 9)
                            .padding(.vertical, 5)
                            .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(Theme.amber.opacity(0.08)))
                        }

                        if tracked.isEmpty {
                            emptyConfigPrompt(
                                text: L.s("当前配置的分类在系统日历中未匹配到，可在设置中重新勾选。",
                                          "None of the configured categories match your system calendars."),
                                accent: accent
                            )
                        } else if timelines.allSatisfy({ $0.totalEventCount == 0 }) {
                            Hint(text: calendar.rangeDays == 1
                                 ? L.s("今天没有日程安排，享受整块专注时间。", "No events today — enjoy the open focus time.")
                                 : L.s("未来 \(calendar.rangeDays) 天没有日程安排。", "No events in the next \(calendar.rangeDays) days."))
                        } else {
                            ScrollView {
                                LazyVStack(alignment: .leading, spacing: 0) {
                                    ForEach(timelines) { dayTimeline in
                                        let showHeader = calendar.rangeDays > 1 || dayTimeline.totalEventCount == 0
                                        if showHeader {
                                            dayHeader(dayTimeline, accent: accent, now: now)
                                        }
                                        if dayTimeline.totalEventCount == 0 {
                                            EmptyLine(text: L.s("无日程", "No events"))
                                                .padding(.bottom, 6)
                                        } else {
                                            if !dayTimeline.allDayEvents.isEmpty {
                                                allDayStrip(dayTimeline.allDayEvents)
                                            }
                                            ForEach(Array(dayTimeline.entries.enumerated()), id: \.element.id) { idx, entry in
                                                let isFirst = idx == 0
                                                let isLast = idx == dayTimeline.entries.count - 1
                                                entryRow(entry, isFirst: isFirst, isLast: isLast, accent: accent)
                                            }
                                        }
                                    }
                                }
                                .padding(.bottom, 6)
                            }
                            .scrollIndicators(.never)
                        }
                    }
                }
            }
        }
    }

    // MARK: - Header

    private func headerBar(
        accent: Color,
        presets: [Int],
        tracked: [CalendarSourceInfo],
        summary: CalendarDaySummary,
        now: Date
    ) -> some View {
        HStack(spacing: 7) {
            DayRangePicker(presets: presets, selection: $calendar.rangeDays, accent: accent)

            if tracked.count == 1, let only = tracked.first {
                Button { model.showingSettings = true } label: {
                    HStack(spacing: 4) {
                        Circle()
                            .fill(Color(hex: only.colorHex) ?? accent)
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
                                color: Color(hex: cal.colorHex) ?? accent,
                                selected: on
                            ) {
                                calendar.selectedCalendarID = on ? nil : cal.id
                            }
                        }
                    }
                }
                .scrollIndicators(.never)
                .frame(maxWidth: 260)
            }

            Spacer(minLength: 4)

            Text(statusSummaryText(summary: summary, now: now))
                .font(.system(size: 10.5, weight: .medium))
                .monospacedDigit()
                .foregroundStyle(summary.ongoing != nil ? Theme.green : (summary.needsAttentionDot ? Theme.amber : Theme.dim))
                .lineLimit(1)

            Button {
                calendar.refresh(spec: spec, force: true)
            } label: {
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

    private func statusSummaryText(summary: CalendarDaySummary, now: Date) -> String {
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
            return L.s("今日共 \(calendar.filteredEvents().count) 场", "\(calendar.filteredEvents().count) today")
        }
        return L.s("共 \(calendar.filteredEvents().count) 场", "\(calendar.filteredEvents().count) events")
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

    // MARK: - Day Sections

    private func dayHeader(_ timeline: CalendarDayTimeline, accent: Color, now: Date) -> some View {
        HStack(spacing: 6) {
            Text(Fmt.dayLabel(timeline.day, boundary: .midnight, now: now))
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(timeline.isToday ? accent : Theme.text.opacity(0.75))
            if timeline.isToday || !Calendar.current.isDateInTomorrow(timeline.day) {
                Text(Fmt.shortMonthDay.string(from: timeline.day))
                    .font(.system(size: 10, weight: .medium))
                    .monospacedDigit()
                    .foregroundStyle(Theme.faint)
            }
            if timeline.totalEventCount > 0 {
                Text("\(timeline.totalEventCount)")
                    .font(.system(size: 10, weight: .medium))
                    .monospacedDigit()
                    .foregroundStyle(Theme.faint)
            }
            Spacer()
        }
        .padding(.horizontal, 8)
        .padding(.top, timeline.isToday ? 4 : 11)
        .padding(.bottom, 4)
    }

    private func allDayStrip(_ events: [CalendarEvent]) -> some View {
        ScrollView(.horizontal) {
            HStack(spacing: 6) {
                Text(L.s("全天", "All-day"))
                    .font(.system(size: 9.5, weight: .semibold))
                    .foregroundStyle(Theme.faint)
                    .padding(.leading, 8)
                ForEach(events) { event in
                    let color = Color(hex: event.calendarColorHex) ?? Theme.violet
                    Button {
                        calendar.open(event, demo: model.demo, collapse: model.collapse)
                    } label: {
                        HStack(spacing: 4.5) {
                            RoundedRectangle(cornerRadius: 1.5)
                                .fill(color)
                                .frame(width: 3, height: 10)
                            Text(event.title)
                                .font(.system(size: 11, weight: .medium))
                                .foregroundStyle(Theme.text.opacity(0.9))
                                .lineLimit(1)
                        }
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3.5)
                        .background(Capsule().fill(color.opacity(0.14)))
                        .overlay(Capsule().strokeBorder(color.opacity(0.28), lineWidth: 0.7))
                        .contentShape(Capsule())
                    }
                    .buttonStyle(.plain)
                    .help(L.s("在系统日历中打开", "Open in Calendar.app"))
                }
            }
        }
        .scrollIndicators(.never)
        .padding(.bottom, 6)
    }

    // MARK: - Timeline Entries

    @ViewBuilder
    private func entryRow(_ entry: CalendarTimelineEntry, isFirst: Bool, isLast: Bool, accent: Color) -> some View {
        switch entry {
        case .event(let event, let status, let overlapping):
            CalendarEventRow(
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
            nowMarkerRow(now: now, nextMinutes: nextMinutes, isFirst: isFirst, isLast: isLast)
        case .gap(_, _, let minutes):
            gapRow(minutes: minutes)
        }
    }

    private func nowMarkerRow(now: Date, nextMinutes: Int?, isFirst: Bool, isLast: Bool) -> some View {
        HStack(spacing: 0) {
            Text(Fmt.time.string(from: now))
                .font(.system(size: 10.5, weight: .bold, design: .monospaced))
                .monospacedDigit()
                .foregroundStyle(Theme.pink)
                .frame(width: 54, alignment: .trailing)
                .padding(.trailing, 4)

            timelineSpine(isFirst: isFirst, isLast: isLast) {
                Circle()
                    .fill(Theme.pink)
                    .frame(width: 8, height: 8)
                    .shadow(color: Theme.pink.opacity(0.8), radius: 4)
            }

            HStack(spacing: 6) {
                Rectangle()
                    .fill(Theme.pink.opacity(0.72))
                    .frame(height: 1)
                Text(nextMinutes.map { mins in
                    L.s("现在 · \(CalendarTimelineBuilder.formatDuration(minutes: mins, zh: L.zh))后下场",
                        "Now · next in \(CalendarTimelineBuilder.formatDuration(minutes: mins, zh: L.zh))")
                } ?? L.s("现在 · 今日日程已结束", "Now · all done for today"))
                .font(.system(size: 10, weight: .semibold))
                .monospacedDigit()
                .foregroundStyle(Theme.pink)
                .fixedSize()
                Rectangle()
                    .fill(Theme.pink.opacity(0.25))
                    .frame(height: 1)
            }
            .padding(.leading, 4)
            .padding(.trailing, 6)
        }
        .frame(height: 22)
    }

    private func gapRow(minutes: Int) -> some View {
        HStack(spacing: 0) {
            Spacer().frame(width: 58)
            ZStack {
                Rectangle()
                    .fill(Theme.hairline.opacity(1.5))
                    .frame(width: 1.2)
            }
            .frame(width: 18)
            Text(L.s("空闲 \(CalendarTimelineBuilder.formatDuration(minutes: minutes, zh: L.zh))",
                     "Free \(CalendarTimelineBuilder.formatDuration(minutes: minutes, zh: L.zh))"))
                .font(.system(size: 10))
                .monospacedDigit()
                .foregroundStyle(Theme.faint)
                .padding(.leading, 8)
            Spacer()
        }
        .frame(height: 20)
    }

    private func timelineSpine<Node: View>(isFirst: Bool, isLast: Bool, @ViewBuilder node: () -> Node) -> some View {
        ZStack {
            VStack(spacing: 0) {
                Rectangle()
                    .fill(isFirst ? Color.clear : Theme.hairline.opacity(1.7))
                    .frame(width: 1.2)
                Rectangle()
                    .fill(isLast ? Color.clear : Theme.hairline.opacity(1.7))
                    .frame(width: 1.2)
            }
            node()
        }
        .frame(width: 18)
    }

    private static func nextMinuteStart() -> Date {
        let now = Date()
        let cal = Calendar.current
        let secs = cal.component(.second, from: now)
        return now.addingTimeInterval(Double(60 - secs))
    }
}

private struct CalendarQuickInput: View {
    let model: AppModel
    @ObservedObject var calendar: CalendarState
    let spec: TabSpec
    let writableCalendars: [CalendarSourceInfo]
    let accent: Color
    let now: Date

    @State private var draft = ""
    @State private var focused = false
    @State private var dayOffset = 0
    @State private var durationMinutes = 60
    @State private var forceAllDay = false
    @State private var targetCalendarID: String?
    @State private var feedback: (text: String, color: Color)?
    @State private var feedbackTask: Task<Void, Never>?

    private var targetCalendar: CalendarSourceInfo {
        if let selectedFilter = calendar.selectedCalendarID,
           let matched = writableCalendars.first(where: { $0.id == selectedFilter }) {
            return matched
        }
        if let targetCalendarID,
           let matched = writableCalendars.first(where: { $0.id == targetCalendarID }) {
            return matched
        }
        return writableCalendars[0]
    }

    private var targetColor: Color {
        Color(hex: targetCalendar.colorHex) ?? accent
    }

    private var parsedDraft: CalendarEventDraft? {
        CalendarQuickParser.parse(
            draft,
            defaultDayOffset: dayOffset,
            defaultDurationMinutes: durationMinutes,
            forceAllDay: forceAllDay,
            now: now
        )
    }

    private var hasDraft: Bool {
        !draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private var showOptions: Bool {
        focused || hasDraft
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            InputShell {
                Circle()
                    .fill(targetColor)
                    .frame(width: 7, height: 7)
                    .frame(width: 14)

                CaptureField(
                    model: model,
                    placeholder: L.s("加日程（如 14:30 开会 / 明天 10点-11点半 评审），回车保存",
                                     "Add event (e.g. 14:30 Sync / tmr 10:00-11:30 Review)"),
                    text: $draft,
                    onFocusChange: { focused = $0 },
                    onCommandSubmit: submit,
                    onSubmit: submit
                )

                if let parsed = parsedDraft {
                    Text(previewLabel(for: parsed))
                        .font(.system(size: 9.5, weight: .medium, design: .monospaced))
                        .monospacedDigit()
                        .foregroundStyle(targetColor.opacity(0.95))
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(Capsule().fill(targetColor.opacity(0.12)))
                        .lineLimit(1)
                        .fixedSize()

                    Button(action: submit) {
                        Text(L.s("⏎ 添加", "⏎ Add"))
                            .font(.system(size: 9.5, weight: .semibold, design: .monospaced))
                            .foregroundStyle(Color.black)
                            .padding(.horizontal, 6.5)
                            .padding(.vertical, 2.5)
                            .background(Capsule().fill(targetColor))
                            .contentShape(Capsule())
                    }
                    .buttonStyle(.plain)
                }
            }

            if showOptions {
                HStack(spacing: 5) {
                    let parsed = parsedDraft
                    let explicitDate = parsed?.hasExplicitDate ?? false
                    let explicitDuration = parsed?.hasExplicitDuration ?? false
                    let effectiveAllDay = parsed?.isAllDay ?? forceAllDay

                    ForEach([(0, L.s("今天", "Today")), (1, L.s("明天", "Tmr")), (2, L.s("后天", "+2d"))], id: \.0) { offset, label in
                        let on = !explicitDate && dayOffset == offset
                        optionChip(label: label, selected: on, color: accent) {
                            dayOffset = offset
                        }
                        .opacity(explicitDate ? 0.45 : 1)
                    }

                    optionChip(label: L.s("全天", "All-day"), selected: effectiveAllDay, color: targetColor) {
                        forceAllDay.toggle()
                    }

                    if !effectiveAllDay && !explicitDuration {
                        Divider().frame(height: 11).overlay(Theme.hairline)
                        ForEach([(30, "30m"), (60, "1h"), (120, "2h")], id: \.0) { mins, label in
                            optionChip(label: label, selected: durationMinutes == mins, color: accent) {
                                durationMinutes = mins
                            }
                        }
                    }

                    Spacer(minLength: 4)

                    if writableCalendars.count >= 2 {
                        Menu {
                            ForEach(writableCalendars) { cal in
                                Button {
                                    targetCalendarID = cal.id
                                } label: {
                                    if cal.id == targetCalendar.id {
                                        Label(cal.title, systemImage: "checkmark")
                                    } else {
                                        Text(cal.title)
                                    }
                                }
                            }
                        } label: {
                            HStack(spacing: 4) {
                                Circle().fill(targetColor).frame(width: 5.5, height: 5.5)
                                Text(targetCalendar.title).lineLimit(1)
                                Image(systemName: "chevron.down")
                                    .font(.system(size: 7.5, weight: .bold))
                                    .foregroundStyle(Theme.faint)
                            }
                            .font(.system(size: 10, weight: .medium))
                            .foregroundStyle(Theme.text.opacity(0.85))
                            .padding(.horizontal, 6.5)
                            .padding(.vertical, 2)
                            .background(Capsule().fill(Theme.field))
                        }
                        .menuStyle(.borderlessButton)
                        .menuIndicator(.hidden)
                        .fixedSize()
                    } else {
                        HStack(spacing: 4) {
                            Circle().fill(targetColor).frame(width: 5.5, height: 5.5)
                            Text(targetCalendar.title).lineLimit(1)
                        }
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(Theme.dim)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                    }
                }
                .padding(.horizontal, 6)
                .transition(.opacity)
            }

            if let feedback {
                HStack(spacing: 4) {
                    Circle().fill(feedback.color).frame(width: 4.5, height: 4.5)
                    Text(feedback.text)
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundStyle(feedback.color.opacity(0.9))
                }
                .padding(.horizontal, 10)
                .transition(.opacity)
            }
        }
        .onDisappear {
            feedbackTask?.cancel()
            feedbackTask = nil
        }
    }

    private func optionChip(label: String, selected: Bool, color: Color, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(label)
                .font(.system(size: 10, weight: selected ? .semibold : .regular))
                .foregroundStyle(selected ? Color.black : Theme.dim)
                .padding(.horizontal, 6.5)
                .padding(.vertical, 2)
                .background(Capsule().fill(selected ? color : Theme.field))
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
    }

    private func previewLabel(for parsed: CalendarEventDraft) -> String {
        let dayText = Fmt.dayLabel(parsed.startDate, boundary: .midnight, now: now)
        if parsed.isAllDay {
            return L.s("全天 · \(dayText)", "All-day · \(dayText)")
        }
        let s = Fmt.time.string(from: parsed.startDate)
        let e = Fmt.time.string(from: parsed.endDate)
        return "\(dayText) \(s)–\(e)"
    }

    private func submit() {
        guard let parsed = parsedDraft else { return }
        let target = targetCalendar
        let preview = previewLabel(for: parsed)
        draft = ""
        calendar.addEvent(parsed, calendarID: target.id, spec: spec) { created in
            let range = CalendarTimelineBuilder.dateRange(days: calendar.rangeDays, referenceDate: now)
            let visibleNow = created.startDate < range.end && created.endDate >= range.start
            let hint = visibleNow
                ? ""
                : L.s("（切到 3天/7天 可见）", " (switch to 3d/7d to view)")
            showFeedback(
                L.s("已添加到「\(target.title)」· \(preview)\(hint)", "Added to “\(target.title)” · \(preview)\(hint)"),
                color: Color(hex: target.colorHex) ?? accent
            )
        }
    }

    private func showFeedback(_ text: String, color: Color) {
        feedbackTask?.cancel()
        withAnimation(.easeOut(duration: 0.14)) {
            feedback = (text: text, color: color)
        }
        feedbackTask = Task {
            try? await Task.sleep(for: .milliseconds(1600))
            guard !Task.isCancelled else { return }
            withAnimation(.easeOut(duration: 0.2)) {
                feedback = nil
            }
        }
    }
}

private struct CalendarEventRow: View {
    let event: CalendarEvent
    let status: CalendarEventStatus
    let isOverlapping: Bool
    let isFirst: Bool
    let isLast: Bool
    let accent: Color
    let onOpenEvent: () -> Void
    let onOpenURL: (URL) -> Void

    @State private var hover = false

    private var eventColor: Color {
        Color(hex: event.calendarColorHex) ?? accent
    }

    private var isPast: Bool {
        if case .past = status { return true }
        return false
    }

    private var isOngoing: Bool {
        if case .ongoing = status { return true }
        return false
    }

    private var meetingURL: URL? {
        CalendarTimelineBuilder.extractMeetingURL(
            urlString: event.urlString,
            location: event.location,
            notes: event.notesPreview
        )
    }

    var body: some View {
        HStack(alignment: .center, spacing: 0) {
            // 左侧时间栏
            VStack(alignment: .trailing, spacing: 1.5) {
                Text(Fmt.time.string(from: event.startDate))
                    .font(.system(size: 11.5, weight: isOngoing ? .bold : .semibold, design: .monospaced))
                    .monospacedDigit()
                    .foregroundStyle(isPast ? Theme.faint : (isOngoing ? Theme.green : Theme.text.opacity(0.9)))
                Text(Fmt.time.string(from: event.endDate))
                    .font(.system(size: 9.5, design: .monospaced))
                    .monospacedDigit()
                    .foregroundStyle(Theme.faint)
            }
            .frame(width: 54, alignment: .trailing)
            .padding(.trailing, 4)

            // 中央纵向轨道与节点
            ZStack {
                VStack(spacing: 0) {
                    Rectangle()
                        .fill(isFirst ? Color.clear : Theme.hairline.opacity(1.7))
                        .frame(width: 1.2)
                    Rectangle()
                        .fill(isLast ? Color.clear : Theme.hairline.opacity(1.7))
                        .frame(width: 1.2)
                }
                nodeView
            }
            .frame(width: 18)

            // 右侧事件卡片
            cardView
                .padding(.leading, 4)
                .padding(.trailing, 4)
                .padding(.vertical, 3)
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    @ViewBuilder
    private var nodeView: some View {
        switch status {
        case .ongoing:
            ZStack {
                Circle()
                    .fill(eventColor.opacity(0.24))
                    .frame(width: 13, height: 13)
                Circle()
                    .fill(Theme.green)
                    .frame(width: 7, height: 7)
                    .shadow(color: Theme.green.opacity(0.8), radius: 3)
            }
        case .upcoming:
            Circle()
                .fill(eventColor)
                .frame(width: 7, height: 7)
        case .past:
            Circle()
                .fill(Color.black)
                .frame(width: 6.5, height: 6.5)
                .overlay(Circle().strokeBorder(Theme.faint, lineWidth: 1.2))
        }
    }

    private var cardView: some View {
        Button(action: onOpenEvent) {
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    RoundedRectangle(cornerRadius: 1.5)
                        .fill(isPast ? Theme.faint : eventColor)
                        .frame(width: 3, height: 13)

                    Text(event.title)
                        .font(.system(size: 12.5, weight: isOngoing ? .semibold : .medium))
                        .foregroundStyle(isPast ? Theme.dim : Theme.text)
                        .lineLimit(1)
                        .truncationMode(.tail)

                    if isOverlapping {
                        Text(L.s("重叠", "Overlap"))
                            .font(.system(size: 9, weight: .semibold))
                            .foregroundStyle(Theme.amber)
                            .padding(.horizontal, 4.5)
                            .padding(.vertical, 0.5)
                            .background(RoundedRectangle(cornerRadius: 4, style: .continuous).fill(Theme.amber.opacity(0.14)))
                    }

                    if case .ongoing(_, let rem) = status {
                        Text(L.s("剩 \(CalendarTimelineBuilder.formatDuration(minutes: rem, zh: L.zh))",
                                 "\(CalendarTimelineBuilder.formatDuration(minutes: rem, zh: L.zh)) left"))
                            .font(.system(size: 9.5, weight: .semibold))
                            .monospacedDigit()
                            .foregroundStyle(Theme.green)
                            .padding(.horizontal, 5)
                            .padding(.vertical, 1)
                            .background(Capsule().fill(Theme.green.opacity(0.14)))
                    }

                    Spacer(minLength: 4)

                    if hover {
                        Image(systemName: "arrow.up.right")
                            .font(.system(size: 9, weight: .bold))
                            .foregroundStyle(eventColor.opacity(0.9))
                    }

                    Text(CalendarTimelineBuilder.formatDuration(minutes: event.durationMinutes, zh: L.zh))
                        .font(.system(size: 9.5, weight: .medium, design: .monospaced))
                        .monospacedDigit()
                        .foregroundStyle(Theme.faint)
                }

                if event.location != nil || meetingURL != nil || event.notesPreview != nil {
                    HStack(spacing: 8) {
                        if let location = event.location {
                            HStack(spacing: 3) {
                                Image(systemName: "mappin.and.ellipse")
                                    .font(.system(size: 8.5))
                                Text(location)
                                    .lineLimit(1)
                            }
                            .font(.system(size: 10.5))
                            .foregroundStyle(Theme.dim)
                        }
                        if let url = meetingURL {
                            Button { onOpenURL(url) } label: {
                                HStack(spacing: 3) {
                                    Image(systemName: "video.fill")
                                        .font(.system(size: 8))
                                    Text(L.s("会议链接", "Join"))
                                }
                                .font(.system(size: 9.5, weight: .semibold))
                                .foregroundStyle(Theme.cyan)
                                .padding(.horizontal, 6)
                                .padding(.vertical, 1.5)
                                .background(Capsule().fill(Theme.cyan.opacity(0.14)))
                                .contentShape(Capsule())
                            }
                            .buttonStyle(.plain)
                            .help(url.absoluteString)
                        } else if let notes = event.notesPreview, event.location == nil {
                            Text(notes)
                                .font(.system(size: 10.5))
                                .foregroundStyle(Theme.faint)
                                .lineLimit(1)
                        }
                        Spacer(minLength: 0)
                    }
                    .padding(.leading, 9)
                }

                if case .ongoing(let progress, _) = status {
                    GeometryReader { geo in
                        ZStack(alignment: .leading) {
                            Capsule().fill(Color.white.opacity(0.10))
                            Capsule().fill(Theme.green.opacity(0.85))
                                .frame(width: max(4, geo.size.width * progress))
                        }
                    }
                    .frame(height: 2.5)
                    .padding(.leading, 9)
                    .padding(.top, 1)
                }
            }
            .padding(.horizontal, 9)
            .padding(.vertical, 7)
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(hover ? Theme.hover : (isOngoing ? eventColor.opacity(0.11) : Color.white.opacity(isPast ? 0.02 : 0.045)))
                    .overlay(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .strokeBorder(isOngoing ? Theme.green.opacity(0.35) : Theme.hairline, lineWidth: isOngoing ? 1 : 0.7)
                    )
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hover = $0 }
        .contextMenu {
            Button(L.s("在系统日历中打开", "Open in Calendar.app"), action: onOpenEvent)
            if let url = meetingURL {
                Button(L.s("打开会议链接", "Open Meeting Link")) { onOpenURL(url) }
            }
            Divider()
            Button(L.s("复制标题", "Copy Title")) {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(event.title, forType: .string)
            }
        }
        .help(L.s("点击在系统日历中打开（\(event.calendarTitle)）", "Click to open in Calendar.app (\(event.calendarTitle))"))
    }
}
