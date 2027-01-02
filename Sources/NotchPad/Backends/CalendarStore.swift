import AppKit
import EventKit
import Foundation
#if canImport(NotchPadCore)
import NotchPadCore
#endif

/// macOS Calendar.app backend backed by the shared `EventKitHub` `EKEventStore`.
@MainActor
final class CalendarStore: CalendarBackend {
    private let hub: EventKitHub
    private var subscriptionID: UUID?

    private var store: EKEventStore { hub.store }

    init(hub: EventKitHub) {
        self.hub = hub
    }

    var authorized: Bool {
        EKEventStore.authorizationStatus(for: .event) == .fullAccess
    }

    func start(onChange: @escaping () -> Void) async -> SourceState {
        do {
            guard try await store.requestFullAccessToEvents() else { return .denied }
        } catch {
            return .failed(error.localizedDescription)
        }
        store.refreshSourcesIfNecessary()
        if subscriptionID == nil {
            subscriptionID = hub.subscribe(onChange)
        }
        return .ready
    }

    func availableCalendars() -> [CalendarSourceInfo] {
        store.calendars(for: .event)
            .map { cal in
                CalendarSourceInfo(
                    id: cal.calendarIdentifier,
                    title: cal.title,
                    accountTitle: cal.source?.title ?? "",
                    colorHex: hexString(from: cal.cgColor),
                    isSubscribed: cal.type == .subscription,
                    isWritable: cal.allowsContentModifications
                )
            }
            .sorted { lhs, rhs in
                if lhs.isSubscribed != rhs.isSubscribed { return !lhs.isSubscribed }
                if lhs.title != rhs.title { return lhs.title < rhs.title }
                return lhs.accountTitle < rhs.accountTitle
            }
    }

    func fetchEvents(calendarSelectors: [String], start: Date, end: Date) async -> [CalendarEvent] {
        let normalized = Set(
            calendarSelectors
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                .filter { !$0.isEmpty }
        )
        // Never pass `nil` to predicateForEvents (which would query every calendar).
        guard !normalized.isEmpty else { return [] }
        let ekCalendars = store.calendars(for: .event).filter { cal in
            normalized.contains(cal.calendarIdentifier)
                || normalized.contains(cal.title.trimmingCharacters(in: .whitespacesAndNewlines))
        }
        guard !ekCalendars.isEmpty else { return [] }

        let colorHexByCalID = Dictionary(
            uniqueKeysWithValues: ekCalendars.map { ($0.calendarIdentifier, hexString(from: $0.cgColor)) }
        )
        let predicate = store.predicateForEvents(withStart: start, end: end, calendars: ekCalendars)
        return store.events(matching: predicate).map { ev in
            mapEvent(ev, colorHexOverride: colorHexByCalID[ev.calendar.calendarIdentifier])
        }
    }

    func addEvent(_ draft: CalendarEventDraft, calendarID: String?) async -> Result<CalendarEvent, BackendError> {
        guard authorized else {
            return .failure(BackendError(message: L.s("尚未授权写入 macOS 日历", "Calendar access not granted"), denied: true))
        }
        let targetCalendar: EKCalendar?
        if let calendarID {
            targetCalendar = store.calendar(withIdentifier: calendarID)
        } else {
            targetCalendar = store.defaultCalendarForNewEvents
        }
        guard let cal = targetCalendar else {
            return .failure(BackendError(message: L.s("找不到目标日历分类", "Target calendar not found")))
        }
        guard cal.allowsContentModifications else {
            return .failure(BackendError(message: L.s("「\(cal.title)」是只读日历，无法添加事件", "“\(cal.title)” is read-only")))
        }

        let ev = EKEvent(eventStore: store)
        ev.title = draft.title
        ev.isAllDay = draft.isAllDay
        ev.startDate = draft.startDate
        ev.endDate = draft.endDate
        ev.calendar = cal

        do {
            try store.save(ev, span: .thisEvent, commit: true)
            return .success(mapEvent(ev))
        } catch {
            return .failure(BackendError(message: L.s("保存日程失败：\(error.localizedDescription)", "Couldn't save event: \(error.localizedDescription)")))
        }
    }

    func undoAddition(_ event: CalendarEvent) async -> Bool {
        guard let saved = store.event(withIdentifier: event.eventIdentifier),
              !saved.hasRecurrenceRules, mapEvent(saved) == event else { return false }
        do { try store.remove(saved, span: .thisEvent, commit: true); return true }
        catch { return false }
    }

    private func mapEvent(_ ev: EKEvent, colorHexOverride: String? = nil) -> CalendarEvent {
        let occStart = Int(ev.startDate.timeIntervalSince1970)
        let safeNotes = ev.notes?
            .split(whereSeparator: \.isNewline)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .first(where: { !$0.isEmpty })
            .map { String($0.prefix(120)) }
        return CalendarEvent(
            id: "\(ev.calendarItemIdentifier)::\(occStart)",
            eventIdentifier: ev.eventIdentifier ?? ev.calendarItemIdentifier,
            title: (ev.title ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                ? L.s("（无标题）", "(No Title)")
                : ev.title,
            startDate: ev.startDate,
            endDate: ev.endDate,
            isAllDay: ev.isAllDay,
            calendarID: ev.calendar.calendarIdentifier,
            calendarTitle: ev.calendar.title,
            calendarColorHex: colorHexOverride ?? hexString(from: ev.calendar.cgColor),
            location: ev.location?.trimmingCharacters(in: .whitespacesAndNewlines).nilIfEmpty,
            urlString: ev.url?.absoluteString,
            notesPreview: safeNotes
        )
    }

    func openEvent(_ event: CalendarEvent) {
        let allowed = CharacterSet.urlPathAllowed.subtracting(CharacterSet(charactersIn: "/"))
        if let encoded = event.eventIdentifier.addingPercentEncoding(withAllowedCharacters: allowed),
           let url = URL(string: "ical://ekevent/\(encoded)"),
           NSWorkspace.shared.open(url) {
            return
        }
        let calendarApp = URL(fileURLWithPath: "/System/Applications/Calendar.app")
        NSWorkspace.shared.openApplication(at: calendarApp, configuration: NSWorkspace.OpenConfiguration())
    }

    private func hexString(from cgColor: CGColor?) -> String {
        guard let cgColor,
              let nsColor = NSColor(cgColor: cgColor)?.usingColorSpace(.sRGB)
        else { return ThemeColorTone.violetHex }
        let r = Int(round(min(max(nsColor.redComponent, 0), 1) * 255))
        let g = Int(round(min(max(nsColor.greenComponent, 0), 1) * 255))
        let b = Int(round(min(max(nsColor.blueComponent, 0), 1) * 255))
        return String(format: "#%02X%02X%02X", r, g, b)
    }
}

private extension String {
    var nilIfEmpty: String? { isEmpty ? nil : self }
}
