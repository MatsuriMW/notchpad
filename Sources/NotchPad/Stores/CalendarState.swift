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

    var onRangeDaysChanged: () -> Void = {}

    private let backend: CalendarBackend
    private var lastLoad = Date.distantPast
    private var dirty = false
    private var reloadTask: Task<Void, Never>?
    private var suppressRangeChangedCallback = false
    private var connecting = false

    init(backend: CalendarBackend, initialDays: Int, presets: [Int]) {
        self.backend = backend
        let saved = UserDefaults.standard.integer(forKey: "calendarRangeDays")
        rangeDays = presets.contains(saved) ? saved : initialDays
    }

    func alignDays(presets: [Int], defaultDays: Int) {
        if !presets.contains(rangeDays) {
            setRangeDaysSilently(presets.contains(defaultDays) ? defaultDays : (presets.first ?? 1))
        }
    }

    func setRangeDaysSilently(_ days: Int) {
        suppressRangeChangedCallback = true
        rangeDays = max(1, days)
        suppressRangeChangedCallback = false
    }

    func markDirty() {
        dirty = true
    }

    func connectIfNeeded(spec: TabSpec?) async {
        if state == .ready {
            refreshCalendarsList()
            if dirty || events.isEmpty {
                await reload(spec: spec, force: true)
            }
            return
        }
        guard !connecting else { return }
        if state == .denied && !backend.authorized {
            return
        }
        connecting = true
        defer { connecting = false }
        let next = await backend.start { [weak self] in
            self?.scheduleReload(specProvider: { nil })
        }
        state = next
        if state == .ready {
            refreshCalendarsList()
            await reload(spec: spec, force: true)
        }
    }

    func attachChangeObserver(specProvider: @escaping () -> TabSpec?) async {
        guard state != .ready, !connecting else {
            if state == .ready {
                refreshCalendarsList()
                await reload(spec: specProvider(), force: true)
            }
            return
        }
        connecting = true
        defer { connecting = false }
        state = await backend.start { [weak self] in
            self?.scheduleReload(specProvider: specProvider)
        }
        if state == .ready {
            refreshCalendarsList()
            await reload(spec: specProvider(), force: true)
        }
    }

    func scheduleReload(specProvider: @escaping () -> TabSpec?) {
        reloadTask?.cancel()
        reloadTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(300))
            guard !Task.isCancelled, let self else { return }
            self.refreshCalendarsList()
            await self.reload(spec: specProvider(), force: true)
        }
    }

    func refreshCalendarsList() {
        guard state == .ready else { return }
        let list = backend.availableCalendars()
        if list != availableCalendars {
            availableCalendars = list
        }
    }

    func refresh(spec: TabSpec?, force: Bool = false) {
        guard let spec else { return }
        if state == .denied && backend.authorized {
            Task { await attachChangeObserver { spec } }
            return
        }
        guard state == .ready else { return }
        guard force || dirty || Date().timeIntervalSince(lastLoad) > 15 else { return }
        Task { await reload(spec: spec, force: force) }
    }

    func reload(spec: TabSpec?, force: Bool = false) async {
        guard state == .ready, let spec else { return }
        guard force || dirty || Date().timeIntervalSince(lastLoad) > 15 else { return }
        dirty = false
        lastLoad = Date()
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
        spec: TabSpec?,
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
                refresh(spec: spec, force: true)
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
