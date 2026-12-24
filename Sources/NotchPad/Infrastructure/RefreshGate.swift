import Foundation

/// Lightweight staleness and dirty-flag gate shared across domain states.
struct RefreshGate {
    let minInterval: TimeInterval
    private(set) var lastLoadedAt: Date = .distantPast
    private(set) var isDirty = true

    init(minInterval: TimeInterval) {
        self.minInterval = minInterval
    }

    mutating func markDirty() {
        isDirty = true
    }

    func shouldRefresh(force: Bool = false, now: Date = Date()) -> Bool {
        force || isDirty || now.timeIntervalSince(lastLoadedAt) > minInterval
    }

    mutating func recordLoaded(at now: Date = Date()) {
        isDirty = false
        lastLoadedAt = now
    }
}
