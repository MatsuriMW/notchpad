import XCTest
@testable import NotchPadCore

final class TodoOrderingTests: XCTestCase {
    func testTaskPriorityEventKitMappingAndCycling() {
        XCTAssertEqual(TaskPriority.a.eventKitPriority, 1)
        XCTAssertEqual(TaskPriority.b.eventKitPriority, 5)
        XCTAssertEqual(TaskPriority.c.eventKitPriority, 9)

        XCTAssertNil(TaskPriority.fromEventKit(0))
        XCTAssertEqual(TaskPriority.fromEventKit(1), .a)
        XCTAssertEqual(TaskPriority.fromEventKit(4), .a)
        XCTAssertEqual(TaskPriority.fromEventKit(5), .b)
        XCTAssertEqual(TaskPriority.fromEventKit(6), .c)
        XCTAssertEqual(TaskPriority.fromEventKit(9), .c)

        XCTAssertEqual(TaskPriority.next(after: nil), .a)
        XCTAssertEqual(TaskPriority.next(after: .a), .b)
        XCTAssertEqual(TaskPriority.next(after: .b), .c)
        XCTAssertNil(TaskPriority.next(after: .c))
    }

    func testOrderingPinnedPriorityAndSameFileLines() {
        let day1 = Date(timeIntervalSince1970: 1_798_000_000)
        let day2 = day1.addingTimeInterval(-86_400)

        let pinnedB = TodoSortKey(isPinned: true, pinnedAt: day1.addingTimeInterval(300), priority: .b, day: day2, timestamp: day2, stableID: "pinnedB")
        let pinnedA = TodoSortKey(isPinned: true, pinnedAt: day1.addingTimeInterval(100), priority: .a, day: day2, timestamp: day2, stableID: "pinnedA")
        let pinnedNoneNew = TodoSortKey(isPinned: true, pinnedAt: day1.addingTimeInterval(500), priority: nil, day: day2, timestamp: day2, stableID: "pinnedNoneNew")
        let pinnedNoneOld = TodoSortKey(isPinned: true, pinnedAt: day1.addingTimeInterval(200), priority: nil, day: day2, timestamp: day2, stableID: "pinnedNoneOld")
        let unpinnedA = TodoSortKey(isPinned: false, priority: .a, day: day2, timestamp: day2, stableID: "unpinnedA")
        let unpinnedC = TodoSortKey(isPinned: false, priority: .c, day: day1, timestamp: day1, stableID: "unpinnedC")
        let reminderToday = TodoSortKey(isPinned: false, priority: nil, day: day1, timestamp: day1.addingTimeInterval(3600), stableID: "remToday")
        let obsLine2 = TodoSortKey(isPinned: false, priority: nil, day: day1, timestamp: day1, obsidianFilePath: "/v/1.md", obsidianLineIndex: 2, stableID: "obs2")
        let obsLine5 = TodoSortKey(isPinned: false, priority: nil, day: day1, timestamp: day1, obsidianFilePath: "/v/1.md", obsidianLineIndex: 5, stableID: "obs5")
        let obsYesterday = TodoSortKey(isPinned: false, priority: nil, day: day2, timestamp: day2, obsidianFilePath: "/v/0.md", obsidianLineIndex: 1, stableID: "obsOld")

        let sorted = [obsYesterday, obsLine5, reminderToday, obsLine2, unpinnedC, unpinnedA, pinnedNoneOld, pinnedNoneNew, pinnedB, pinnedA]
            .sorted(by: TodoOrdering.isBefore)

        XCTAssertEqual(sorted.map(\.stableID), [
            "pinnedA",
            "pinnedB",
            "pinnedNoneNew",
            "pinnedNoneOld",
            "unpinnedA",
            "unpinnedC",
            "remToday",
            "obs2",
            "obs5",
            "obsOld",
        ])
    }
}
