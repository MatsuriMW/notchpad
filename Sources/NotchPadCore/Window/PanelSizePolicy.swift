import Foundation

/// Built-in expanded panel size presets.
public enum PanelSizePreset: String, Codable, CaseIterable, Equatable, Sendable {
    case small
    case large

    public static let defaultPreset: PanelSizePreset = .large

    public var size: ResolvedPanelSize {
        switch self {
        case .small: return ResolvedPanelSize(width: 620, height: 380)
        case .large: return ResolvedPanelSize(width: 740, height: 460)
        }
    }

    public var width: Double { size.width }
    public var height: Double { size.height }

    public var toggled: PanelSizePreset {
        switch self {
        case .small: return .large
        case .large: return .small
        }
    }

    public var dimensionsText: String {
        "\(Int(width.rounded()))×\(Int(height.rounded()))"
    }
}

/// Pure-Foundation resolved panel dimensions in points.
public struct ResolvedPanelSize: Equatable, Sendable {
    public var width: Double
    public var height: Double

    public init(width: Double, height: Double) {
        self.width = width
        self.height = height
    }
}

/// Shared policy for resolving, clamping, and toggling panel dimensions.
public enum PanelSizePolicy {
    public static let minWidthPaddingOverNotch: Double = 380.0
    public static let minHeight: Double = 200.0
    public static let verticalScreenMargin: Double = 40.0

    public static func rawSize(
        preset: PanelSizePreset?,
        customWidth: Double?,
        customHeight: Double?
    ) -> ResolvedPanelSize {
        let base = (preset ?? .defaultPreset).size
        let width = customWidth.flatMap { $0.isFinite && $0 > 0 ? $0 : nil } ?? base.width
        let height = customHeight.flatMap { $0.isFinite && $0 > 0 ? $0 : nil } ?? base.height
        return ResolvedPanelSize(width: width, height: height)
    }

    public static func clampedSize(
        preset: PanelSizePreset?,
        customWidth: Double?,
        customHeight: Double?,
        notchWidth: Double,
        screenWidth: Double,
        screenHeight: Double,
        windowMargin: Double
    ) -> ResolvedPanelSize {
        let raw = rawSize(preset: preset, customWidth: customWidth, customHeight: customHeight)
        let safeNotch = notchWidth.isFinite && notchWidth > 0 ? notchWidth : 0
        let safeMargin = windowMargin.isFinite && windowMargin > 0 ? windowMargin : 0

        let minWidth = safeNotch + minWidthPaddingOverNotch
        let maxWidth: Double
        if screenWidth.isFinite && screenWidth > 0 {
            maxWidth = max(minWidth, screenWidth - safeMargin * 2)
        } else {
            maxWidth = max(minWidth, raw.width)
        }

        let maxHeight: Double
        if screenHeight.isFinite && screenHeight > 0 {
            maxHeight = max(minHeight, screenHeight - verticalScreenMargin)
        } else {
            maxHeight = max(minHeight, raw.height)
        }

        return ResolvedPanelSize(
            width: min(max(raw.width, minWidth), maxWidth),
            height: min(max(raw.height, minHeight), maxHeight)
        )
    }

    public static func activePreset(
        preset: PanelSizePreset?,
        customWidth: Double?,
        customHeight: Double?
    ) -> PanelSizePreset? {
        let raw = rawSize(preset: preset, customWidth: customWidth, customHeight: customHeight)
        return PanelSizePreset.allCases.first {
            abs(raw.width - $0.width) < 0.5 && abs(raw.height - $0.height) < 0.5
        }
    }

    public static func nextTogglePreset(
        preset: PanelSizePreset?,
        customWidth: Double?,
        customHeight: Double?
    ) -> PanelSizePreset {
        if let active = activePreset(preset: preset, customWidth: customWidth, customHeight: customHeight) {
            return active.toggled
        }
        let raw = rawSize(preset: preset, customWidth: customWidth, customHeight: customHeight)
        let midpoint = (PanelSizePreset.small.width + PanelSizePreset.large.width) / 2.0
        return raw.width <= midpoint ? .large : .small
    }

    public static func customDimensionsText(
        preset: PanelSizePreset?,
        customWidth: Double?,
        customHeight: Double?
    ) -> String? {
        guard activePreset(preset: preset, customWidth: customWidth, customHeight: customHeight) == nil else {
            return nil
        }
        let raw = rawSize(preset: preset, customWidth: customWidth, customHeight: customHeight)
        let w = Int(min(max(raw.width.rounded(), 1), 99_999))
        let h = Int(min(max(raw.height.rounded(), 1), 99_999))
        return "\(w)×\(h)"
    }
}
