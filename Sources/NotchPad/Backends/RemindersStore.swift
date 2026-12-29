import AppKit
import EventKit
import SwiftUI
#if canImport(NotchPadCore)
import NotchPadCore
#endif

/// 流水线和分段清单都存在「提醒事项」里（iCloud），手机上用自带的提醒事项 app 就能看到和勾选。
/// 配置里用到的列表不存在时会自动建好。
///
/// Pipelines and sections live in Apple Reminders (iCloud), so the stock Reminders app on
/// iPhone sees and checks the same items. Lists the config needs are created automatically.
@MainActor
final class RemindersStore: TodoBackend {
    private let hub: EventKitHub
    private var calendarIDs: [String: String] = [:]
    private var subscriptionID: UUID?

    private var store: EKEventStore { hub.store }

    init(hub: EventKitHub) {
        self.hub = hub
    }

    var authorized: Bool {
        EKEventStore.authorizationStatus(for: .reminder) == .fullAccess
    }

    func start(onChange: @escaping () -> Void) async -> SourceState {
        do {
            guard try await store.requestFullAccessToReminders() else { return .denied }
        } catch {
            return .failed(error.localizedDescription)
        }
        store.refreshSourcesIfNecessary()
        if subscriptionID == nil {
            subscriptionID = hub.subscribe(onChange)
        }
        return .ready
    }

    func ensureLists(_ lists: [(name: String, color: Color)]) {
        for list in lists { _ = calendar(named: list.name, color: list.color) }
    }

    func items(list: String, doneSince: Date, includeDone: Bool) async -> [TodoItem] {
        guard let cal = calendar(named: list) else { return [] }
        let open = store.predicateForIncompleteReminders(withDueDateStarting: nil, ending: nil, calendars: [cal])
        guard includeDone else {
            return await fetch(open, list: list)
        }
        let done = store.predicateForCompletedReminders(withCompletionDateStarting: doneSince, ending: nil, calendars: [cal])
        async let a = fetch(open, list: list)
        async let b = fetch(done, list: list)
        return await a + b
    }

    func add(_ title: String, list: String, priority: TaskPriority? = nil, dueDate: Date? = nil, dateOnly: Bool = false, completed: Bool = false) async -> TodoItem? {
        guard let cal = calendar(named: list) else { return nil }
        let r = EKReminder(eventStore: store)
        r.title = title
        r.calendar = cal
        r.priority = priority?.eventKitPriority ?? 0
        Self.schedule(r, due: dueDate, dateOnly: dateOnly)
        let now = Date()
        if completed {
            r.isCompleted = true
            r.completionDate = now
        }
        do { try store.save(r, commit: true) } catch {
            NSLog("NotchPad: save reminder failed \(error)")
            return nil
        }
        return TodoItem(id: r.calendarItemIdentifier, title: title, done: completed,
                        created: r.creationDate ?? now, completed: completed ? (r.completionDate ?? now) : nil,
                        list: list, priority: priority, dueDate: dueDate, dateOnly: dateOnly)
    }

    static func schedule(_ r: EKReminder, due: Date?, dateOnly: Bool) {
        // Remove all time-based alarms (relative or absolute) while preserving geofence alarms.
        for alarm in r.alarms ?? [] where alarm.structuredLocation == nil {
            r.removeAlarm(alarm)
        }
        guard let due else { r.dueDateComponents = nil; return }
        let parts: Set<Calendar.Component> = dateOnly
            ? [.calendar, .year, .month, .day]
            : [.calendar, .timeZone, .year, .month, .day, .hour, .minute]
        r.dueDateComponents = Calendar.current.dateComponents(parts, from: due)
        if !dateOnly { r.addAlarm(EKAlarm(absoluteDate: due)) }
    }

    nonisolated static func timing(_ r: EKReminder) -> (date: Date?, dateOnly: Bool) {
        // An early alert does not move the deadline. Date-only deadlines float in the local time zone.
        if var parts = r.dueDateComponents {
            let dateOnly = parts.hour == nil
            if dateOnly { parts.timeZone = .current }
            if let date = Calendar.current.date(from: parts) { return (date, dateOnly) }
        }
        return (r.alarms?.compactMap(\.absoluteDate).min(), false)
    }

    func update(_ item: TodoItem, from previous: TodoItem) async -> Bool {
        guard let r = reminder(item.id) else { return false }
        if item.title != previous.title { r.title = item.title }
        if item.dueDate != previous.dueDate || item.dateOnly != previous.dateOnly {
            Self.schedule(r, due: item.dueDate, dateOnly: item.dateOnly)
        }
        if item.done != previous.done { r.isCompleted = item.done }
        do { try store.save(r, commit: true); return true }
        catch { r.reset(); return false }
    }

    func setPriority(id: String, _ priority: TaskPriority?) async {
        guard let r = reminder(id) else { return }
        r.priority = priority?.eventKitPriority ?? 0
        try? store.save(r, commit: true)
    }

    func delete(_ item: TodoItem) async -> Bool {
        guard let r = reminder(item.id), (r.title ?? "") == item.title, r.isCompleted == item.done else { return false }
        do { try store.remove(r, commit: true); return true }
        catch { return false }
    }

    func move(id: String, toList list: String) async {
        guard let r = reminder(id), let cal = calendar(named: list) else { return }
        r.calendar = cal
        try? store.save(r, commit: true)
    }

    // MARK: -

    private func reminder(_ id: String) -> EKReminder? {
        store.calendarItem(withIdentifier: id) as? EKReminder
    }

    private func fetch(_ predicate: NSPredicate, list: String) async -> [TodoItem] {
        await withCheckedContinuation { cont in
            store.fetchReminders(matching: predicate) { reminders in
                let items = (reminders ?? []).map { r -> TodoItem in
                    let timing = Self.timing(r)
                    return TodoItem(id: r.calendarItemIdentifier, title: r.title ?? "",
                                    done: r.isCompleted, created: r.creationDate ?? .distantPast,
                                    completed: r.completionDate, list: list,
                                    priority: TaskPriority.fromEventKit(r.priority),
                                    dueDate: timing.date, dateOnly: timing.dateOnly, repeats: r.hasRecurrenceRules)
                }
                cont.resume(returning: items)
            }
        }
    }

    /// 按名字找列表；没有就在默认账户（通常是 iCloud）里新建一个
    /// Find a list by name; if missing, create it in the default account (usually iCloud)
    private func calendar(named name: String, color: Color? = nil) -> EKCalendar? {
        if let id = calendarIDs[name], let c = store.calendar(withIdentifier: id) { return c }
        if let c = store.calendars(for: .reminder).first(where: { $0.title == name }) {
            calendarIDs[name] = c.calendarIdentifier
            return c
        }
        guard let source = store.defaultCalendarForNewReminders()?.source
                ?? store.sources.first(where: { $0.sourceType == .calDAV })
                ?? store.sources.first(where: { $0.sourceType == .local })
        else { return nil }

        let c = EKCalendar(for: .reminder, eventStore: store)
        c.title = name
        c.source = source
        if let color { c.cgColor = NSColor(color).cgColor }
        do { try store.saveCalendar(c, commit: true) } catch {
            NSLog("NotchPad: create list “\(name)” failed \(error)")
            return nil
        }
        calendarIDs[name] = c.calendarIdentifier
        return c
    }
}
