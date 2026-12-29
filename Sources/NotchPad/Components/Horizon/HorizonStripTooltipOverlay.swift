import SwiftUI
#if canImport(NotchPadCore)
import NotchPadCore
#endif

struct HorizonStripTooltipOverlay: View {
    let bin: HorizonDayBin
    let anchored: Bool
    let x: CGFloat
    let width: CGFloat

    var body: some View {
        let cardWidth = min(width, 280)
        Text(Self.summary(bin, anchored: anchored))
            .font(.system(size: 10.5, weight: .medium))
            .monospacedDigit()
            .foregroundStyle(Theme.text)
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(Color(white: 0.15), in: RoundedRectangle(cornerRadius: 7))
            .shadow(color: .black.opacity(0.4), radius: 5, y: 2)
            .frame(width: cardWidth, alignment: x < cardWidth / 2 ? .leading : (x > width - cardWidth / 2 ? .trailing : .center))
            .fixedSize(horizontal: false, vertical: true)
            .offset(x: min(max(x - cardWidth / 2, 0), width - cardWidth))
    }

    static func summary(_ bin: HorizonDayBin, anchored: Bool) -> String {
        var parts = [Fmt.shortMonthDay.string(from: bin.day)]
        if let busy = bin.busyMinutes {
            if !bin.remindersOnly { parts.append(L.s("\(bin.count) 场", "\(bin.count) events")) }
            if bin.reminderCount > 0 || bin.remindersOnly {
                parts.append(L.s("\(bin.reminderCount) 项提醒", "\(bin.reminderCount) reminders"))
            }
            if bin.overdue > 0 { parts.append(L.s("逾期 \(bin.overdue)", "\(bin.overdue) overdue")) }
            if busy > 0 {
                let duration = CalendarTimelineBuilder.formatDuration(minutes: busy, zh: L.zh)
                parts.append(L.s("定时 \(duration)", "Timed \(duration)"))
            }
            if anchored { parts.append(L.s("全天或长跨日", "All-day or long span")) }
        } else {
            parts.append(L.s("完成 \(bin.count) 项", "\(bin.count) completed"))
        }
        if let hits = bin.matches { parts.append(L.s("命中 \(hits)", "\(hits) matched")) }
        return parts.joined(separator: " · ")
    }
}
