import XCTest
@testable import NotchPad
@testable import NotchPadCore

final class TabBarScrollPolicyTests: XCTestCase {
    func testScrollEdgesRespectEpsilonAndOverflow() {
        XCTAssertFalse(TabBarScrollPolicy.canScrollLeading(offsetX: 0, contentWidth: 200, viewportWidth: 240))
        XCTAssertFalse(TabBarScrollPolicy.canScrollTrailing(offsetX: 0, contentWidth: 200, viewportWidth: 240))
        XCTAssertFalse(TabBarScrollPolicy.canScrollLeading(offsetX: 1, contentWidth: 400, viewportWidth: 240))
        XCTAssertTrue(TabBarScrollPolicy.canScrollTrailing(offsetX: 0, contentWidth: 400, viewportWidth: 240))
        XCTAssertTrue(TabBarScrollPolicy.canScrollLeading(offsetX: 40, contentWidth: 400, viewportWidth: 240))
        XCTAssertTrue(TabBarScrollPolicy.canScrollTrailing(offsetX: 40, contentWidth: 400, viewportWidth: 240))
        XCTAssertFalse(TabBarScrollPolicy.canScrollTrailing(offsetX: 159, contentWidth: 400, viewportWidth: 240))
    }

    func testStepOffsetClampsToBounds() {
        XCTAssertEqual(TabBarScrollPolicy.stepOffset(current: 0, direction: 1, viewportWidth: 200, contentWidth: 500), 144, accuracy: 0.01)
        XCTAssertEqual(TabBarScrollPolicy.stepOffset(current: 260, direction: 1, viewportWidth: 200, contentWidth: 500), 300, accuracy: 0.01)
        XCTAssertEqual(TabBarScrollPolicy.stepOffset(current: 40, direction: -1, viewportWidth: 200, contentWidth: 500), 0, accuracy: 0.01)
        XCTAssertEqual(TabBarScrollPolicy.stepOffset(current: 0, direction: 1, viewportWidth: 80, contentWidth: 200), 80, accuracy: 0.01)
    }

    func testRevealOffsetKeepsTargetInsideViewportWithPadding() {
        XCTAssertEqual(
            TabBarScrollPolicy.revealOffset(currentOffset: 0, targetMinX: 250, targetMaxX: 300, viewportWidth: 200, contentWidth: 500, padding: 16),
            116, accuracy: 0.01
        )
        XCTAssertEqual(
            TabBarScrollPolicy.revealOffset(currentOffset: 200, targetMinX: 40, targetMaxX: 90, viewportWidth: 200, contentWidth: 500, padding: 16),
            24, accuracy: 0.01
        )
        XCTAssertEqual(
            TabBarScrollPolicy.revealOffset(currentOffset: 50, targetMinX: 80, targetMaxX: 140, viewportWidth: 200, contentWidth: 500, padding: 16),
            50, accuracy: 0.01
        )
    }

    func testNextTabIndexWrapsCleanly() {
        XCTAssertEqual(TabBarScrollPolicy.nextTabIndex(current: 0, count: 0, delta: 1), 0)
        XCTAssertEqual(TabBarScrollPolicy.nextTabIndex(current: 0, count: 5, delta: -1), 4)
        XCTAssertEqual(TabBarScrollPolicy.nextTabIndex(current: 4, count: 5, delta: 1), 0)
        XCTAssertEqual(TabBarScrollPolicy.nextTabIndex(current: 2, count: 5, delta: 1), 3)
    }

    func testEffectiveHorizontalWheelDelta() {
        XCTAssertNil(TabBarScrollPolicy.effectiveHorizontalWheelDelta(deltaX: 0, deltaY: 0, hasPreciseDeltas: true))
        XCTAssertNil(TabBarScrollPolicy.effectiveHorizontalWheelDelta(deltaX: 12, deltaY: 3, hasPreciseDeltas: true))
        XCTAssertNil(TabBarScrollPolicy.effectiveHorizontalWheelDelta(deltaX: 5, deltaY: 5, hasPreciseDeltas: false))
        XCTAssertEqual(TabBarScrollPolicy.effectiveHorizontalWheelDelta(deltaX: 0, deltaY: -8, hasPreciseDeltas: true), -8)
        XCTAssertEqual(TabBarScrollPolicy.effectiveHorizontalWheelDelta(deltaX: 0, deltaY: -1, hasPreciseDeltas: false), -14)
    }

    func testConfigStoreNormalizeAllowsUpToMaxTabs() {
        let tabs = (0..<15).map { TabSpec(type: .jots, title: "J\($0)") }
        let normalized = ConfigStore.normalize(AppConfig(tabs: tabs))
        XCTAssertEqual(normalized.tabs.count, TabBarScrollPolicy.maxTabs)
        XCTAssertEqual(TabBarScrollPolicy.maxTabs, 12)
    }
}
