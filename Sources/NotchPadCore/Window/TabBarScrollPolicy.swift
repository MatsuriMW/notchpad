import Foundation

/// Pure-Foundation policy for horizontal TabBar scrolling, overflow detection, and keyboard tab cycling.
public enum TabBarScrollPolicy {
    /// Maximum number of configured tabs allowed in `config.tabs`.
    public static let maxTabs = 12

    public static func canScrollLeading(
        offsetX: Double,
        contentWidth: Double,
        viewportWidth: Double,
        epsilon: Double = 2.0
    ) -> Bool {
        guard contentWidth > viewportWidth + epsilon else { return false }
        return offsetX > epsilon
    }

    public static func canScrollTrailing(
        offsetX: Double,
        contentWidth: Double,
        viewportWidth: Double,
        epsilon: Double = 2.0
    ) -> Bool {
        let maxOffset = contentWidth - viewportWidth
        guard maxOffset > epsilon else { return false }
        return offsetX < maxOffset - epsilon
    }

    public static func clampedOffset(
        _ offsetX: Double,
        contentWidth: Double,
        viewportWidth: Double
    ) -> Double {
        let maxOffset = max(0, contentWidth - viewportWidth)
        guard offsetX.isFinite else { return 0 }
        return min(max(0, offsetX), maxOffset)
    }

    public static func stepOffset(
        current: Double,
        direction: Int,
        viewportWidth: Double,
        contentWidth: Double
    ) -> Double {
        guard direction != 0 else {
            return clampedOffset(current, contentWidth: contentWidth, viewportWidth: viewportWidth)
        }
        let step = max(80.0, viewportWidth * 0.72)
        let signed = direction > 0 ? step : -step
        return clampedOffset(current + signed, contentWidth: contentWidth, viewportWidth: viewportWidth)
    }

    /// Computes a clamped scroll offset that keeps `targetMinX...targetMaxX` visible with breathing room.
    public static func revealOffset(
        currentOffset: Double,
        targetMinX: Double,
        targetMaxX: Double,
        viewportWidth: Double,
        contentWidth: Double,
        padding: Double = 16.0
    ) -> Double {
        guard contentWidth > viewportWidth, viewportWidth > 0 else { return 0 }
        let safeCurrent = clampedOffset(currentOffset, contentWidth: contentWidth, viewportWidth: viewportWidth)
        let safePadding = max(0, padding)
        if targetMinX - safePadding < safeCurrent {
            return clampedOffset(targetMinX - safePadding, contentWidth: contentWidth, viewportWidth: viewportWidth)
        }
        if targetMaxX + safePadding > safeCurrent + viewportWidth {
            return clampedOffset(targetMaxX + safePadding - viewportWidth, contentWidth: contentWidth, viewportWidth: viewportWidth)
        }
        return safeCurrent
    }

    public static func nextTabIndex(current: Int, count: Int, delta: Int) -> Int {
        guard count > 0 else { return 0 }
        let raw = (current + delta) % count
        return raw >= 0 ? raw : raw + count
    }

    /// Converts vertical mouse-wheel deltas into horizontal scroll deltas.
    /// Returns `nil` when the user is already scrolling horizontally so native trackpad momentum is preserved.
    public static func effectiveHorizontalWheelDelta(
        deltaX: Double,
        deltaY: Double,
        hasPreciseDeltas: Bool
    ) -> Double? {
        guard deltaX != 0 || deltaY != 0 else { return nil }
        guard abs(deltaY) > abs(deltaX) else { return nil }
        return hasPreciseDeltas ? deltaY : deltaY * 14.0
    }
}
