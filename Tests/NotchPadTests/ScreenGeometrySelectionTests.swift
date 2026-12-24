import XCTest
@testable import NotchPadCore

final class ScreenGeometrySelectionTests: XCTestCase {
    private let builtInNotch = DisplayDescriptor(
        id: "builtin",
        frame: DisplayRect(x: 0, y: 0, width: 1512, height: 982),
        visibleFrame: DisplayRect(x: 0, y: 0, width: 1512, height: 944),
        safeAreaTop: 38,
        auxTopLeftWidth: 650,
        auxTopRightWidth: 650,
        isMain: true
    )

    private let externalMonitor = DisplayDescriptor(
        id: "external",
        frame: DisplayRect(x: 1512, y: -100, width: 2560, height: 1440),
        visibleFrame: DisplayRect(x: 1512, y: -100, width: 2560, height: 1415),
        safeAreaTop: 0,
        isMain: false
    )

    func testDefaultHoverPrefersPhysicalNotchWhileHotKeyFollowsCursor() {
        let displays = [externalMonitor, builtInNotch]
        XCTAssertEqual(ScreenSelector.defaultHoverScreen(from: displays)?.id, "builtin")

        XCTAssertEqual(ScreenSelector.hotKeyScreen(from: displays, mouseX: 400, mouseY: 500)?.id, "builtin")
        XCTAssertEqual(ScreenSelector.hotKeyScreen(from: displays, mouseX: 2000, mouseY: 800)?.id, "external")
        // Top-right inclusive edge of external display
        XCTAssertEqual(ScreenSelector.hotKeyScreen(from: displays, mouseX: 4072, mouseY: 1340)?.id, "external")
        // Slightly outside right edge picks nearest external monitor
        XCTAssertEqual(ScreenSelector.hotKeyScreen(from: displays, mouseX: 4100, mouseY: 600)?.id, "external")
    }

    func testSingleExternalMonitorUsedForBothHoverAndHotKey() {
        let solo = [DisplayDescriptor(
            id: "solo",
            frame: DisplayRect(x: 0, y: 0, width: 2560, height: 1440),
            visibleFrame: DisplayRect(x: 0, y: 0, width: 2560, height: 1415),
            safeAreaTop: 0,
            isMain: true
        )]
        XCTAssertEqual(ScreenSelector.defaultHoverScreen(from: solo)?.id, "solo")
        XCTAssertEqual(ScreenSelector.hotKeyScreen(from: solo, mouseX: 1200, mouseY: 1200)?.id, "solo")
    }

    func testNotchMetricsDifferentiatePhysicalNotchAndExternalDisplay() {
        let notchMetrics = ScreenSelector.notchMetrics(for: builtInNotch)
        XCTAssertTrue(notchMetrics.hasPhysicalNotch)
        XCTAssertEqual(notchMetrics.notchWidth, 212, accuracy: 0.01)
        XCTAssertEqual(notchMetrics.hotZoneHeight, 38, accuracy: 0.01)
        XCTAssertEqual(notchMetrics.headerHeight, 38, accuracy: 0.01)

        let extMetrics = ScreenSelector.notchMetrics(for: externalMonitor)
        XCTAssertFalse(extMetrics.hasPhysicalNotch)
        XCTAssertEqual(extMetrics.notchWidth, 200, accuracy: 0.01)
        XCTAssertEqual(extMetrics.hotZoneHeight, 25, accuracy: 0.01)
        XCTAssertEqual(extMetrics.headerHeight, 32, accuracy: 0.01)
    }
}
