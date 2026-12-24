import Foundation

/// Pure-Foundation rectangle matching AppKit screen coordinate conventions.
public struct DisplayRect: Equatable, Sendable {
    public var x: Double
    public var y: Double
    public var width: Double
    public var height: Double

    public init(x: Double, y: Double, width: Double, height: Double) {
        self.x = x
        self.y = y
        self.width = width
        self.height = height
    }

    public var minX: Double { x }
    public var maxX: Double { x + width }
    public var minY: Double { y }
    public var maxY: Double { y + height }
    public var midX: Double { x + width / 2.0 }
    public var midY: Double { y + height / 2.0 }

    public func contains(x px: Double, y py: Double) -> Bool {
        px >= minX && px < maxX && py >= minY && py < maxY
    }

    public func containsInclusive(x px: Double, y py: Double) -> Bool {
        px >= minX && px <= maxX && py >= minY && py <= maxY
    }

    public func squaredDistance(toX px: Double, y py: Double) -> Double {
        let clampedX = min(max(px, minX), maxX)
        let clampedY = min(max(py, minY), maxY)
        let dx = px - clampedX
        let dy = py - clampedY
        return dx * dx + dy * dy
    }
}

/// Pure-Foundation snapshot of a display's geometry and physical notch metrics.
public struct DisplayDescriptor: Equatable, Sendable {
    public var id: String
    public var frame: DisplayRect
    public var visibleFrame: DisplayRect
    public var safeAreaTop: Double
    public var auxTopLeftWidth: Double?
    public var auxTopRightWidth: Double?
    public var isMain: Bool

    public init(
        id: String,
        frame: DisplayRect,
        visibleFrame: DisplayRect,
        safeAreaTop: Double = 0,
        auxTopLeftWidth: Double? = nil,
        auxTopRightWidth: Double? = nil,
        isMain: Bool = false
    ) {
        self.id = id
        self.frame = frame
        self.visibleFrame = visibleFrame
        self.safeAreaTop = safeAreaTop
        self.auxTopLeftWidth = auxTopLeftWidth
        self.auxTopRightWidth = auxTopRightWidth
        self.isMain = isMain
    }
}

/// Layout metrics for the notch pill/hot zone and expanded panel header.
public struct DisplayNotchMetrics: Equatable, Sendable {
    public var notchWidth: Double
    public var hotZoneHeight: Double
    public var headerHeight: Double
    public var hasPhysicalNotch: Bool

    public init(
        notchWidth: Double,
        hotZoneHeight: Double,
        headerHeight: Double,
        hasPhysicalNotch: Bool
    ) {
        self.notchWidth = notchWidth
        self.hotZoneHeight = hotZoneHeight
        self.headerHeight = headerHeight
        self.hasPhysicalNotch = hasPhysicalNotch
    }
}

/// Selects target screens for hover vs. global hotkey wake across single and multi-display setups.
public enum ScreenSelector {
    public static func defaultHoverScreen(from displays: [DisplayDescriptor]) -> DisplayDescriptor? {
        guard !displays.isEmpty else { return nil }
        return displays.first(where: { $0.safeAreaTop > 0 })
            ?? displays.first(where: \.isMain)
            ?? displays.first
    }

    public static func hotKeyScreen(
        from displays: [DisplayDescriptor],
        mouseX: Double,
        mouseY: Double
    ) -> DisplayDescriptor? {
        findScreen(containingX: mouseX, y: mouseY, from: displays)
    }

    public static func screenContaining(
        centerX: Double,
        centerY: Double,
        from displays: [DisplayDescriptor]
    ) -> DisplayDescriptor? {
        findScreen(containingX: centerX, y: centerY, from: displays)
    }

    public static func notchMetrics(for display: DisplayDescriptor) -> DisplayNotchMetrics {
        if display.safeAreaTop > 0 {
            let notchWidth: Double
            if let left = display.auxTopLeftWidth,
               let right = display.auxTopRightWidth,
               display.frame.width - left - right > 40 {
                notchWidth = display.frame.width - left - right
            } else {
                notchWidth = 200
            }
            return DisplayNotchMetrics(
                notchWidth: notchWidth,
                hotZoneHeight: display.safeAreaTop,
                headerHeight: display.safeAreaTop,
                hasPhysicalNotch: true
            )
        }

        let menuBarHeight = max(24.0, display.frame.maxY - display.visibleFrame.maxY)
        return DisplayNotchMetrics(
            notchWidth: 200,
            hotZoneHeight: menuBarHeight,
            headerHeight: max(32.0, menuBarHeight),
            hasPhysicalNotch: false
        )
    }

    private static func findScreen(
        containingX px: Double,
        y py: Double,
        from displays: [DisplayDescriptor]
    ) -> DisplayDescriptor? {
        guard !displays.isEmpty else { return nil }
        if let strict = displays.first(where: { $0.frame.contains(x: px, y: py) }) {
            return strict
        }
        if let inclusive = displays.first(where: { $0.frame.containsInclusive(x: px, y: py) }) {
            return inclusive
        }
        if let nearest = displays.min(by: {
            $0.frame.squaredDistance(toX: px, y: py) < $1.frame.squaredDistance(toX: px, y: py)
        }) {
            return nearest
        }
        return displays.first(where: \.isMain) ?? displays.first
    }
}
