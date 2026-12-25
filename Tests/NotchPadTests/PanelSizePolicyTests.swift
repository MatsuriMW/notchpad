import XCTest
@testable import NotchPadCore

final class PanelSizePolicyTests: XCTestCase {
    func testPresetDimensionsAndCodableRoundTrip() throws {
        XCTAssertEqual(PanelSizePreset.defaultPreset, .large)
        XCTAssertEqual(PanelSizePreset.small.size, ResolvedPanelSize(width: 620, height: 380))
        XCTAssertEqual(PanelSizePreset.large.size, ResolvedPanelSize(width: 740, height: 460))
        XCTAssertEqual(PanelSizePreset.small.toggled, .large)
        XCTAssertEqual(PanelSizePreset.large.toggled, .small)
        XCTAssertEqual(PanelSizePreset.small.dimensionsText, "620×380")
        XCTAssertEqual(PanelSizePreset.large.dimensionsText, "740×460")

        let encoder = JSONEncoder()
        let decoder = JSONDecoder()
        for preset in PanelSizePreset.allCases {
            let data = try encoder.encode(preset)
            let decoded = try decoder.decode(PanelSizePreset.self, from: data)
            XCTAssertEqual(decoded, preset)
        }
    }

    func testRawSizeActivePresetNextToggleAndCustomText() {
        // Default (no panel config)
        XCTAssertEqual(
            PanelSizePolicy.rawSize(preset: nil, customWidth: nil, customHeight: nil),
            ResolvedPanelSize(width: 740, height: 460)
        )
        XCTAssertEqual(
            PanelSizePolicy.activePreset(preset: nil, customWidth: nil, customHeight: nil),
            .large
        )
        XCTAssertEqual(
            PanelSizePolicy.nextTogglePreset(preset: nil, customWidth: nil, customHeight: nil),
            .small
        )
        XCTAssertNil(PanelSizePolicy.customDimensionsText(preset: nil, customWidth: nil, customHeight: nil))

        // Explicit .small and .large presets
        XCTAssertEqual(
            PanelSizePolicy.activePreset(preset: .small, customWidth: nil, customHeight: nil),
            .small
        )
        XCTAssertEqual(
            PanelSizePolicy.nextTogglePreset(preset: .small, customWidth: nil, customHeight: nil),
            .large
        )
        XCTAssertNil(PanelSizePolicy.customDimensionsText(preset: .small, customWidth: nil, customHeight: nil))

        XCTAssertEqual(
            PanelSizePolicy.activePreset(preset: .large, customWidth: nil, customHeight: nil),
            .large
        )
        XCTAssertEqual(
            PanelSizePolicy.nextTogglePreset(preset: .large, customWidth: nil, customHeight: nil),
            .small
        )

        // Legacy explicit width/height matching presets
        XCTAssertEqual(
            PanelSizePolicy.activePreset(preset: nil, customWidth: 740, customHeight: 460),
            .large
        )
        XCTAssertEqual(
            PanelSizePolicy.activePreset(preset: nil, customWidth: 620, customHeight: 380),
            .small
        )
        XCTAssertNil(PanelSizePolicy.customDimensionsText(preset: nil, customWidth: 620, customHeight: 380))

        // Custom larger size (> midpoint 680) toggles to .small
        XCTAssertNil(PanelSizePolicy.activePreset(preset: nil, customWidth: 820, customHeight: 520))
        XCTAssertEqual(
            PanelSizePolicy.nextTogglePreset(preset: nil, customWidth: 820, customHeight: 520),
            .small
        )
        XCTAssertEqual(
            PanelSizePolicy.customDimensionsText(preset: nil, customWidth: 820, customHeight: 520),
            "820×520"
        )

        // Custom smaller size (<= midpoint 680) toggles to .large
        XCTAssertEqual(
            PanelSizePolicy.nextTogglePreset(preset: nil, customWidth: 680, customHeight: 400),
            .large
        )
        XCTAssertEqual(
            PanelSizePolicy.customDimensionsText(preset: nil, customWidth: 680, customHeight: 400),
            "680×400"
        )

        // Partial preset + custom override
        XCTAssertEqual(
            PanelSizePolicy.rawSize(preset: .small, customWidth: nil, customHeight: 420),
            ResolvedPanelSize(width: 620, height: 420)
        )
        XCTAssertNil(PanelSizePolicy.activePreset(preset: .small, customWidth: nil, customHeight: 420))
        XCTAssertEqual(
            PanelSizePolicy.customDimensionsText(preset: .small, customWidth: nil, customHeight: 420),
            "620×420"
        )

        // Invalid custom values are ignored and fall back to preset
        for invalid in [0.0, -10.0, .nan, .infinity, -.infinity] {
            XCTAssertEqual(
                PanelSizePolicy.rawSize(preset: .small, customWidth: invalid, customHeight: invalid),
                ResolvedPanelSize(width: 620, height: 380)
            )
            XCTAssertEqual(
                PanelSizePolicy.activePreset(preset: .small, customWidth: invalid, customHeight: invalid),
                .small
            )
        }
    }

    func testClampedSizeAcrossDisplaysAndNotches() {
        // MacBook Pro 14" (1512x982, notch 212)
        XCTAssertEqual(
            PanelSizePolicy.clampedSize(
                preset: .small,
                customWidth: nil,
                customHeight: nil,
                notchWidth: 212,
                screenWidth: 1512,
                screenHeight: 982,
                windowMargin: 28
            ),
            ResolvedPanelSize(width: 620, height: 380)
        )
        XCTAssertEqual(
            PanelSizePolicy.clampedSize(
                preset: .large,
                customWidth: nil,
                customHeight: nil,
                notchWidth: 212,
                screenWidth: 1512,
                screenHeight: 982,
                windowMargin: 28
            ),
            ResolvedPanelSize(width: 740, height: 460)
        )

        // Wide notch raises minimum width to notchWidth + 380
        XCTAssertEqual(
            PanelSizePolicy.clampedSize(
                preset: .small,
                customWidth: nil,
                customHeight: nil,
                notchWidth: 260,
                screenWidth: 1512,
                screenHeight: 982,
                windowMargin: 28
            ),
            ResolvedPanelSize(width: 640, height: 380)
        )

        // Narrow & short display clamps both dimensions to fit safely
        XCTAssertEqual(
            PanelSizePolicy.clampedSize(
                preset: .large,
                customWidth: nil,
                customHeight: nil,
                notchWidth: 200,
                screenWidth: 700,
                screenHeight: 360,
                windowMargin: 28
            ),
            ResolvedPanelSize(width: 644, height: 320)
        )

        // Oversized custom dimensions clamp to screen minus margins
        XCTAssertEqual(
            PanelSizePolicy.clampedSize(
                preset: nil,
                customWidth: 2200,
                customHeight: 1400,
                notchWidth: 212,
                screenWidth: 1512,
                screenHeight: 982,
                windowMargin: 28
            ),
            ResolvedPanelSize(width: 1456, height: 942)
        )

        // Absurdly large finite values must not trap Int conversion or exceed screen bounds
        XCTAssertEqual(
            PanelSizePolicy.customDimensionsText(preset: nil, customWidth: 1e30, customHeight: 1e30),
            "99999×99999"
        )
        XCTAssertEqual(
            PanelSizePolicy.clampedSize(
                preset: nil,
                customWidth: 1e30,
                customHeight: 1e30,
                notchWidth: 212,
                screenWidth: 1512,
                screenHeight: 982,
                windowMargin: 28
            ),
            ResolvedPanelSize(width: 1456, height: 942)
        )
    }
}
