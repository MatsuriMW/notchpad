import EventKit
import Foundation

/// Shared EventKit coordinator owning one `EKEventStore` for both Reminders and Calendars.
/// Defers change notifications while the notch panel is collapsed to avoid idle background reloads.
@MainActor
final class EventKitHub {
    let store = EKEventStore()

    private var observer: NSObjectProtocol?
    private var subscribers: [UUID: () -> Void] = [:]
    private var debounceTask: Task<Void, Never>?
    private var isPanelExpanded = false
    private var pendingChanges = false

    func subscribe(_ handler: @escaping () -> Void) -> UUID {
        let id = UUID()
        subscribers[id] = handler
        ensureObserver()
        return id
    }

    func unsubscribe(_ id: UUID) {
        subscribers.removeValue(forKey: id)
        if subscribers.isEmpty, let observer {
            NotificationCenter.default.removeObserver(observer)
            self.observer = nil
        }
    }

    /// Updates visibility state. Returns `true` if EventKit changed while collapsed.
    @discardableResult
    func setPanelExpanded(_ expanded: Bool) -> Bool {
        isPanelExpanded = expanded
        if expanded && pendingChanges {
            pendingChanges = false
            return true
        }
        return false
    }

    private func ensureObserver() {
        guard observer == nil else { return }
        observer = NotificationCenter.default.addObserver(
            forName: .EKEventStoreChanged,
            object: store,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.handleStoreChanged()
            }
        }
    }

    private func handleStoreChanged() {
        guard isPanelExpanded else {
            pendingChanges = true
            return
        }
        debounceTask?.cancel()
        debounceTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(400))
            guard !Task.isCancelled, let self else { return }
            self.notifySubscribers()
        }
    }

    private func notifySubscribers() {
        for handler in subscribers.values {
            handler()
        }
    }
}
