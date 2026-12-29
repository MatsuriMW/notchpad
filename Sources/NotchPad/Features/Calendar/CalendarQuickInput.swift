import SwiftUI
#if canImport(NotchPadCore)
import NotchPadCore
#endif

/// Natural-language inline event capture bar for `CalendarTabView`, with collapsible option chips.
struct CalendarQuickInput: View {
    let model: AppModel
    @ObservedObject var calendar: CalendarState
    let writableCalendars: [CalendarSourceInfo]
    let accent: Color
    let now: Date

    @State private var draft = ""
    @State private var editorHeight: CGFloat = 20
    @State private var focused = false
    @State private var dayOffset = 0
    @State private var durationMinutes = 60
    @State private var forceAllDay = false
    @State private var targetCalendarID: String?
    @StateObject private var feedback = CaptureFeedbackState()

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
        Theme.accentColor(hex: targetCalendar.colorHex, fallback: accent)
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

                OutlineCaptureEditor(
                    model: model,
                    text: $draft,
                    measuredHeight: $editorHeight,
                    placeholder: L.s("加日程（如 14:30 开会 / 明天 10点-11点半 评审），回车保存",
                                     "Add event (e.g. 14:30 Sync / tmr 10:00-11:30 Review)"),
                    mode: .singleLineReturnSubmit,
                    allowShiftReturnNewline: false,
                    minHeight: 20,
                    maxHeight: 56,
                    onFocusChange: { focused = $0 },
                    primaryMenuTitle: L.s("添加日程", "Add Event"),
                    onPrimarySubmit: submit,
                    onSecondarySubmit: submit
                )
                .frame(height: max(20, min(editorHeight, 56)))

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
                        KeycapBadge(
                            text: L.s("⏎ 添加", "⏎ Add"),
                            color: targetColor,
                            border: targetColor.opacity(0.32),
                            pill: true,
                            compact: true,
                            tracking: 0.4
                        )
                        .contentShape(Capsule())
                    }
                    .buttonStyle(.plain)
                }
            }

            if showOptions {
                optionsStrip
                    .transition(.opacity)
            }

            CaptureFeedbackRow(state: feedback)
        }
    }

    private var optionsStrip: some View {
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
            targetCalendarControl
        }
        .padding(.horizontal, 6)
    }

    @ViewBuilder
    private var targetCalendarControl: some View {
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
        editorHeight = 20
        calendar.addEvent(parsed, calendarID: target.id) { created in
            let range = CalendarTimelineBuilder.dateRange(days: calendar.rangeDays, referenceDate: now)
            let visibleNow = created.startDate < range.end && created.endDate >= range.start
            let hint = visibleNow ? "" : L.s("（调大追踪范围可见）", " (increase range to view)")
            feedback.show(
                L.s("已添加到「\(target.title)」· \(preview)\(hint)", "Added to “\(target.title)” · \(preview)\(hint)"),
                color: Theme.accentColor(hex: target.colorHex, fallback: accent),
                durationMs: 1600
            )
        }
    }
}
