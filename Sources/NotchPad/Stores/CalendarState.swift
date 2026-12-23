import AppKit
import SwiftUI
#if canImport(NotchPadCore)
import NotchPadCore
#endif

/// macOS Calendar domain state: tracks selected calendars and exposes natural-day vertical timelines.
@MainActor
final class CalendarState: ObservableObject {
    @Published private(set) var availableCalendars: [CalendarSourceInfo] = []
    @Published private(set) var events: [CalendarEvent] = []
    @Published private(set) var state: SourceState = .idle
    @Published var writeNotice: String?
    @Published var selectedCalendarID: String?
    @Published var rangeDays: Int {
        didSet {
            guard rangeDays != oldValue else { return }
            UserDefaults.standard.set(rangeDays, forKey: "calendarRangeDays")
            if !suppressRangeChangedCallback {
                onRangeDaysChanged()
            }
        }
    }

    var specProvider: () -> TabSpec? = { nil }
    var onRangeDaysChanged: () -> Void = {}

    private let backend: CalendarBackend
    private var gate = RefreshGate(minInterval: 15)
    private var reloadTask: Task<Void, Never>?
    private var suppressRangeChangedCallback = false
    private var connecting = false

    init(backend: CalendarBackend, initialDays: Int, presets: [Int]) {
        self.backend = backend
        let saved = UserDefaults.standard.integer(forKey: "calendarRangeDays")
        rangeDays = DayRangePolicy.calendar.resolveInitial(saved: saved, configured: initialDays)
    }

    func alignDays(presets: [Int], defaultDays: Int) {
        if !DayRangePolicy.calendar.allowedRange.contains(rangeDays) {
            setRangeDaysSilently(presets.contains(defaultDays) ? defaultDays : (presets.first ?? 1))
        }
    }

    func setRangeDaysSilently(_ days: Int) {
        suppressRangeChangedCallback = true
        rangeDays = DayRangePolicy.calendar.clamp(days)
        suppressRangeChangedCallback = false
    }

    func markDirty() {
        gate.markDirty()
    }

    func connect() async {
        guard state != .ready else {
            refreshCalendarsList()
            if gate.shouldRefresh() {
                await reload(force: true)
            }
            return
        }
        guard !connecting else { return }
        if state == .denied && !backend.authorized {
            return
        }
        connecting = true
        defer { connecting = false }
        state = await backend.start { [weak self] in
            self?.scheduleReload()
        }
        if state == .ready {
            refreshCalendarsList()
            await reload(force: true)
        }
    }

    func didExpand() {
        if state == .denied, backend.authorized {
            Task { await connect() }
        } else if state == .idle, specProvider() != nil {
            Task { await connect() }
        } else if gate.shouldRefresh() {
            Task { await reload() }
        }
    }

    func scheduleReload() {
        reloadTask?.cancel()
        reloadTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(300))
            guard !Task.isCancelled, let self else { return }
            self.refreshCalendarsList()
            await self.reload(force: true)
        }
    }

    func refreshCalendarsList() {
        guard state == .ready else { return }
        let list = backend.availableCalendars()
        if list != availableCalendars {
            availableCalendars = list
        }
    }

    func refresh(force: Bool = false) {
        if state == .denied && backend.authorized {
            Task { await connect() }
            return
        }
        guard state == .ready, gate.shouldRefresh(force: force) else { return }
        Task { await reload(force: force) }
    }

    func reload(force: Bool = false) async {
        guard state == .ready, let spec = specProvider() else { return }
        guard gate.shouldRefresh(force: force) else { return }
        gate.recordLoaded()
        refreshCalendarsList()

        let selectors = spec.resolvedCalendarSelectors
        guard !selectors.isEmpty else {
            if !events.isEmpty {
                withAnimation(.easeOut(duration: 0.16)) { events = [] }
            }
            selectedCalendarID = nil
            return
        }

        let range = CalendarTimelineBuilder.dateRange(days: rangeDays)
        let fetched = await backend.fetchEvents(calendarSelectors: selectors, start: range.start, end: range.end)
        let tracked = trackedCalendars(for: spec)
        if let selectedCalendarID, !tracked.contains(where: { $0.id == selectedCalendarID }) {
            self.selectedCalendarID = nil
        }
        if fetched != events {
            withAnimation(.easeOut(duration: 0.18)) {
                events = fetched
            }
        }
    }

    func trackedCalendars(for spec: TabSpec?) -> [CalendarSourceInfo] {
        guard let spec else { return [] }
        return CalendarTimelineBuilder.filterCalendars(availableCalendars, selectedSelectors: spec.resolvedCalendarSelectors)
    }

    func writableTrackedCalendars(for spec: TabSpec?) -> [CalendarSourceInfo] {
        trackedCalendars(for: spec).filter(\.isWritable)
    }

    func addEvent(
        _ draft: CalendarEventDraft,
        calendarID: String?,
        onSuccess: ((CalendarEvent) -> Void)? = nil
    ) {
        writeNotice = nil
        Task {
            switch await backend.addEvent(draft, calendarID: calendarID) {
            case .success(let created):
                let range = CalendarTimelineBuilder.dateRange(days: rangeDays)
                let inRange = created.startDate < range.end && created.endDate >= range.start
                let matchesFilter = selectedCalendarID == nil || selectedCalendarID == created.calendarID
                if inRange && matchesFilter {
                    withAnimation(.snappy) {
                        var next = events
                        next.removeAll { $0.id == created.id }
                        next.append(created)
                        next.sort { $0.startDate < $1.startDate }
                        events = next
                    }
                }
                refresh(force: true)
                onSuccess?(created)
            case .failure(let err):
                writeNotice = err.message
            }
        }
    }

    func unmatchedSelectors(for spec: TabSpec?) -> [String] {
        guard let spec, state == .ready else { return [] }
        return spec.resolvedCalendarSelectors.filter { sel in
            !availableCalendars.contains { cal in
                cal.id == sel || cal.title.trimmingCharacters(in: .whitespacesAndNewlines) == sel
            }
        }
    }

    func filteredEvents() -> [CalendarEvent] {
        guard let selectedCalendarID else { return events }
        return events.filter { $0.calendarID == selectedCalendarID }
    }

    func summary(now: Date = Date()) -> CalendarDaySummary {
        CalendarTimelineBuilder.summary(events: events, now: now)
    }

    func open(_ event: CalendarEvent, demo: Bool, collapse: () -> Void) {
        guard !demo else { return }
        collapse()
        backend.openEvent(event)
    }

    func openURL(_ url: URL, demo: Bool, collapse: () -> Void) {
        guard !demo else { return }
        collapse()
        NSWorkspace.shared.open(url)
    }
}
