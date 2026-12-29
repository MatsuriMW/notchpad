import AppKit
import SwiftUI
#if canImport(NotchPadCore)
import NotchPadCore
#endif

/// Timeline visual primitives for `CalendarTabView`: all-day strip, event cards, live now marker, and idle gap hints.
struct CalendarAllDayStrip: View {
    let events: [CalendarEvent]
    let onOpenEvent: (CalendarEvent) -> Void

    var body: some View {
        ScrollView(.horizontal) {
            HStack(spacing: 6) {
                Text(L.s("全天", "All-day"))
                    .font(.system(size: 9.5, weight: .semibold))
                    .foregroundStyle(Theme.faint)
                    .padding(.leading, 8)
                ForEach(events) { event in
                    let color = Theme.accentColor(hex: event.calendarColorHex, fallback: Theme.violet)
                    Button { onOpenEvent(event) } label: {
                        HStack(spacing: 4.5) {
                            RoundedRectangle(cornerRadius: 1.5)
                                .fill(color)
                                .frame(width: 3, height: 10)
                            RichEntityText(
                                text: event.title,
                                fontSize: 11,
                                weight: .medium,
                                color: Theme.text.opacity(0.9),
                                lineLimit: 1
                            )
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
}

struct CalendarTimelineSpine<Node: View>: View {
    let isFirst: Bool
    let isLast: Bool
    @ViewBuilder let node: () -> Node

    var body: some View {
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
}

struct CalendarNowMarkerRow: View {
    let now: Date
    let nextMinutes: Int?
    let isFirst: Bool
    let isLast: Bool

    var body: some View {
        HStack(spacing: 0) {
            Text(Fmt.time.string(from: now))
                .font(.system(size: 10.5, weight: .bold, design: .monospaced))
                .monospacedDigit()
                .foregroundStyle(Theme.pink)
                .frame(width: 54, alignment: .trailing)
                .padding(.trailing, 4)

            CalendarTimelineSpine(isFirst: isFirst, isLast: isLast) {
                Circle()
                    .fill(Theme.pink)
                    .frame(width: 8, height: 8)
                    .shadow(color: Theme.pink.opacity(0.35), radius: 2)
            }

            HStack(spacing: 6) {
                Rectangle()
                    .fill(Theme.pink.opacity(0.72))
                    .frame(height: 1)
                Text(nextMinutes.map { mins in
                    L.s("现在 · \(CalendarTimelineBuilder.formatDuration(minutes: mins, zh: L.zh))后下一项",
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
}

struct CalendarGapRow: View {
    let minutes: Int
    let longest: Bool

    var body: some View {
        HStack(spacing: 0) {
            Spacer().frame(width: 58)
            ZStack {
                Rectangle()
                    .fill(Theme.hairline.opacity(1.5))
                    .frame(width: 1.2)
            }
            .frame(width: 18)
            let duration = CalendarTimelineBuilder.formatDuration(minutes: minutes, zh: L.zh)
            Text((longest ? L.s("最长空档 ", "Longest gap ") : L.s("空闲 ", "Free ")) + duration)
                .font(.system(size: 10))
                .monospacedDigit()
                .foregroundStyle(longest ? Theme.amber : Theme.faint)
                .padding(.leading, 8)
            Spacer()
        }
        .frame(height: 20)
    }
}

struct CalendarEventRow: View {
    let model: AppModel
    let event: CalendarEvent
    let status: CalendarEventStatus
    let isOverlapping: Bool
    let gutter: TimelineGutterBand?
    let isFirst: Bool
    let isLast: Bool
    let accent: Color
    let onOpenEvent: () -> Void
    let onOpenURL: (URL) -> Void

    @State private var hover = false

    private var eventColor: Color {
        Theme.accentColor(hex: event.calendarColorHex, fallback: accent)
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

    private var eventEntityText: String {
        [event.title, event.location, event.notesPreview, event.urlString]
            .compactMap { $0?.isEmpty == false ? $0 : nil }
            .joined(separator: "\n")
    }

    var body: some View {
        HStack(alignment: .center, spacing: 0) {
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
            .overlay(alignment: .leading) {
                if let gutter {
                    Capsule()
                        .fill(gutter == .live ? Theme.green : (gutter == .elapsed ? Theme.hairline : eventColor.opacity(0.65)))
                        .frame(width: 2)
                }
            }
            .padding(.trailing, 4)

            CalendarTimelineSpine(isFirst: isFirst, isLast: isLast) {
                nodeView
            }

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
                    .shadow(color: Theme.green.opacity(0.35), radius: 2)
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

                    RichEntityText(
                        text: event.title,
                        fontSize: 12.5,
                        weight: isOngoing ? .semibold : .medium,
                        color: isPast ? Theme.dim : Theme.text,
                        lineLimit: 1
                    )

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
                                RichEntityText(
                                    text: location,
                                    fontSize: 10.5,
                                    color: Theme.dim,
                                    lineLimit: 1
                                )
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
                            RichEntityText(
                                text: notes,
                                fontSize: 10.5,
                                color: Theme.faint,
                                lineLimit: 1
                            )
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
            EntityActionMenu.items(
                for: eventEntityText,
                model: model,
                allowWikiLinks: false,
                excludedURLStrings: meetingURL.map { [$0.absoluteString] } ?? []
            )
            Divider()
            Button(L.s("复制标题", "Copy Title")) {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(event.title, forType: .string)
            }
        }
        .help(L.s("点击在系统日历中打开（\(event.calendarTitle)）", "Click to open in Calendar.app (\(event.calendarTitle))"))
    }
}

struct CalendarDayCutoffRow: View {
    let time: Date
    let label: String

    var body: some View {
        HStack(spacing: 5) {
            Text(Fmt.time.string(from: time)).frame(width: 54, alignment: .trailing)
            Divider().frame(height: 14).padding(.horizontal, 7)
            Text(label)
            Rectangle().fill(Theme.hairline).frame(height: 1)
        }
        .monospacedDigit()
        .font(.system(size: 10))
        .foregroundStyle(Theme.dim)
        .frame(height: 19)
    }
}
