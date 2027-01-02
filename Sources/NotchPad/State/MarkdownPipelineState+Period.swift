import Foundation
#if canImport(NotchPadCore)
import NotchPadCore
#endif

extension MarkdownPipelineState {
    func periodStorageKey(for spec: TabSpec) -> String? {
        guard spec.isMonthlyTemplate, let raw = spec.boundFile else { return nil }
        return raw
    }

    func selectedMonthOverride(for spec: TabSpec) -> PipelineMonthPeriod? {
        guard let key = periodStorageKey(for: spec) else { return nil }
        return selectedMonthByTemplate[key]
    }

    func resolvedMonth(
        for spec: TabSpec,
        boundary: DayBoundary,
        now: Date = Date()
    ) -> PipelineMonthPeriod {
        selectedMonthOverride(for: spec) ?? PipelineMonthPeriod.current(for: now, boundary: boundary)
    }

    func isViewingCurrentMonth(
        for spec: TabSpec,
        boundary: DayBoundary,
        now: Date = Date()
    ) -> Bool {
        let live = PipelineMonthPeriod.current(for: now, boundary: boundary)
        return resolvedMonth(for: spec, boundary: boundary, now: now) == live
    }

    @discardableResult
    func shiftMonth(
        for spec: TabSpec,
        delta: Int,
        boundary: DayBoundary,
        now: Date = Date()
    ) -> PipelineMonthPeriod {
        let current = resolvedMonth(for: spec, boundary: boundary, now: now)
        let target = current.addingMonths(delta)
        let live = PipelineMonthPeriod.current(for: now, boundary: boundary)
        if let key = periodStorageKey(for: spec) {
            if target == live {
                selectedMonthByTemplate.removeValue(forKey: key)
            } else {
                selectedMonthByTemplate[key] = target
            }
        }
        return target
    }

    func resetMonthToCurrent(for spec: TabSpec) {
        guard let key = periodStorageKey(for: spec) else { return }
        selectedMonthByTemplate.removeValue(forKey: key)
    }
}
