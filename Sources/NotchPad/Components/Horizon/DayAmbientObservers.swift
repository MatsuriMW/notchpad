import SwiftUI
#if canImport(NotchPadCore)
import NotchPadCore
#endif

struct DoingAmbientObserver: View {
    @ObservedObject var calendar: CalendarState
    @ObservedObject var progress: TodoProgressState
    let items: [UnifiedTodoItem]
    let spec: TabSpec?
    let boundary: DayBoundary
    let now: Date

    var body: some View {
        let values = items.compactMap { progress.progress(for: $0.pinKey) }
        let summary = values.isEmpty ? nil : progressLabel(values)
        if calendar.state == .ready && !calendar.trackedCalendars(for: spec).isEmpty {
            let events = calendar.filteredEvents()
            if let today = CalendarTimelineBuilder.build(events: events, days: 1, now: now).first {
                DayAmbientBarView(snapshot: DayAmbientTimelineBuilder.build(today: today, now: now, boundary: boundary),
                                  summary: summary ?? L.s("现在 ", "Now ") + Fmt.time.string(from: now))
            }
        } else if let summary {
            Text(summary)
                .font(.system(size: 10.5, weight: .medium))
                .monospacedDigit()
                .foregroundStyle(Theme.dim)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 6)
        }
    }

    private func progressLabel(_ values: [Int]) -> String {
        let average = Int((Double(values.reduce(0, +)) / Double(values.count)).rounded())
        return L.s("\(values.count) 项平均进度 \(average)%", "Avg. progress \(average)% · \(values.count) tasks")
    }
}
