import Foundation

/// Single source of truth for day-range presets, allowed bounds, clamping, and saved-value resolution.
public struct DayRangePolicy: Equatable, Sendable {
    public let defaultPresets: [Int]
    public let minDays: Int
    public let maxDays: Int

    public static let diary = DayRangePolicy(defaultPresets: [1, 3, 7], minDays: 1, maxDays: 90)
    public static let calendar = DayRangePolicy(defaultPresets: [1, 3, 7, 30], minDays: 1, maxDays: 365)

    public init(defaultPresets: [Int], minDays: Int = 1, maxDays: Int) {
        self.defaultPresets = defaultPresets
        self.minDays = min(minDays, maxDays)
        self.maxDays = max(minDays, maxDays)
    }

    public var allowedRange: ClosedRange<Int> {
        minDays...maxDays
    }

    public func clamp(_ days: Int) -> Int {
        min(max(days, minDays), maxDays)
    }

    public func normalizePresets(_ raw: [Int]?) -> [Int] {
        let filtered = (raw ?? defaultPresets).filter { allowedRange.contains($0) }
        return filtered.isEmpty ? defaultPresets : Array(Set(filtered)).sorted()
    }

    public func resolveInitial(saved: Int, configured: Int?) -> Int {
        if allowedRange.contains(saved) {
            return saved
        }
        return clamp(configured ?? defaultPresets.first ?? minDays)
    }

    public func isCustom(_ days: Int, presets: [Int]) -> Bool {
        !presets.contains(days)
    }
}
