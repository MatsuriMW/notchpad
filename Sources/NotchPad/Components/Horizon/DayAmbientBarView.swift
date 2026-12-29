import SwiftUI
#if canImport(NotchPadCore)
import NotchPadCore
#endif

struct DayAmbientBarView: View {
    let snapshot: DayAmbientSnapshot
    let summary: String
    var reminderTimes: [Date] = []
    var remindersOnly = false
    var showTrack = true

    private var freeLabel: String {
        guard let gap = snapshot.longestFree else { return L.s("当天已排满", "No gaps left") }
        let start = Fmt.time.string(from: gap.start)
        let end = gap.end == snapshot.day.end ? "24:00" : Fmt.time.string(from: gap.end)
        let minutes = Int(gap.duration / 60)
        let length = minutes > 0 ? CalendarTimelineBuilder.formatDuration(minutes: minutes, zh: L.zh) : "<1m"
        return L.s("最长空档 \(start)–\(end) · \(length)", "Longest gap \(start)–\(end) · \(length)")
    }

    var body: some View {
        VStack(spacing: 3) {
            HStack {
                Text(summary).foregroundStyle(Theme.dim)
                Spacer(minLength: 4)
                if !remindersOnly { Text(freeLabel).foregroundStyle(Theme.amber) }
            }
            .font(.system(size: 10.5, weight: .medium))
            .monospacedDigit()
            .lineLimit(1)
            if showTrack {
            Canvas { context, size in
                if !reminderTimes.isEmpty {
                    for date in reminderTimes {
                        let x = max(0, min(size.width - 4, snapshot.fraction(date) * size.width - 2))
                        context.fill(Path(ellipseIn: CGRect(x: x, y: 0, width: 4, height: 4)), with: .color(Theme.amber))
                    }
                    context.translateBy(x: 0, y: 5)
                }
                func fill(_ interval: DateInterval, _ color: Color) {
                    let start = snapshot.fraction(interval.start) * size.width
                    let width = snapshot.fraction(interval.end) * size.width - start
                    context.fill(Path(roundedRect: CGRect(x: start, y: 3, width: width, height: 4), cornerRadius: 2),
                                 with: .color(color))
                }
                fill(snapshot.day, Theme.hairline)
                fill(DateInterval(start: snapshot.day.start, end: snapshot.now), Theme.hairline)
                for span in snapshot.busy { fill(span, Theme.violet.opacity(span.end <= snapshot.now ? 0.5 : 0.86)) }
                if !remindersOnly, let gap = snapshot.longestFree { fill(gap, Theme.amber) }
                if let cutoff = snapshot.cutoff {
                    context.fill(Path(CGRect(x: snapshot.fraction(cutoff) * size.width, y: 1, width: 1, height: 8)),
                                 with: .color(Theme.dim))
                }
                let x = min(size.width - 3, max(0, snapshot.fraction(snapshot.now) * size.width - 1.5))
                context.fill(Path(roundedRect: CGRect(x: x, y: 0, width: 3, height: 10), cornerRadius: 1.5),
                             with: .color(Theme.green))
            }
            .frame(height: reminderTimes.isEmpty ? 10 : 15)
            }
        }
        .padding(.horizontal, 5)
        .help(L.s("橙点为提醒。紫色为日程，金色为剩余最长空档，绿色为现在。",
                  "Orange dots show reminders. Purple shows events, gold the longest remaining gap, green the current time."))
    }
}
