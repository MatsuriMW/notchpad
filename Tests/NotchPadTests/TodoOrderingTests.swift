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
            "obs5",
            "obs2",
            "obsOld",
        ])
    }

    func testDoneOrderingLatestFirstAndLineDescending() {
        let day1 = Date(timeIntervalSince1970: 1_798_000_000)
        let day2 = day1.addingTimeInterval(-86_400)

        let obsOlderDay = DoneSortKey(logicalDay: day2, timestamp: day2.addingTimeInterval(7200), obsidianFilePath: "/v/0.md", obsidianLineIndex: 9, stableID: "obsOld")
        let obsLine2 = DoneSortKey(logicalDay: day1, timestamp: day1.addingTimeInterval(3600), obsidianFilePath: "/v/1.md", obsidianLineIndex: 2, stableID: "obs2")
        let obsLine8 = DoneSortKey(logicalDay: day1, timestamp: day1.addingTimeInterval(3600), obsidianFilePath: "/v/1.md", obsidianLineIndex: 8, stableID: "obs8")
        let remLater = DoneSortKey(logicalDay: day1, timestamp: day1.addingTimeInterval(5400), stableID: "remLater")
        let remEarlier = DoneSortKey(logicalDay: day1, timestamp: day1.addingTimeInterval(1800), stableID: "remEarlier")

        let sorted = [obsOlderDay, obsLine2, remEarlier, remLater, obsLine8].sorted(by: DoneOrdering.isBefore)
        XCTAssertEqual(sorted.map(\.stableID), [
            "remLater",
            "obs8",
            "obs2",
            "remEarlier",
            "obsOld",
        ])
    }

    func testTodoAndDoneOrderingWithCustomDayBoundaryAndTimePrefixes() {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "Asia/Shanghai")!
        let boundary = DayBoundary(hour: 7, minute: 0)

        let dec23 = cal.date(from: DateComponents(year: 2026, month: 12, day: 23, hour: 0, minute: 0))!
        let dec24EarlyMorning = cal.date(from: DateComponents(year: 2026, month: 12, day: 24, hour: 1, minute: 30))!
        let dec23TenAM = cal.date(from: DateComponents(year: 2026, month: 12, day: 23, hour: 10, minute: 0))!

        // Reminder created at 01:30 on Dec 24 belongs to logical day Dec 23 under 07:00 cutoff.
        let lateNightReminder = TodoSortKey(
            isPinned: false,
            day: boundary.logicalDay(for: dec24EarlyMorning, calendar: cal),
            timestamp: dec24EarlyMorning,
            stableID: "remLateNight"
        )
        // Obsidian task at 14:00 on Dec 23 sits after the 01:30 next-morning reminder, before 10:00 reminder.
        let obsAfternoon = TodoSortKey(
            isPinned: false,
            day: dec23,
            timestamp: boundary.timestamp(forLogicalDay: dec23, timePrefix: "14:00", calendar: cal),
            obsidianFilePath: "/v/2026_12_23.md",
            obsidianLineIndex: 10,
            stableID: "obs1400"
        )
        let obsAppendedInheritsAfternoon = TodoSortKey(
            isPinned: false,
            day: dec23,
            timestamp: boundary.timestamp(forLogicalDay: dec23, timePrefix: "14:00", calendar: cal),
            obsidianFilePath: "/v/2026_12_23.md",
            obsidianLineIndex: 25,
            stableID: "obs1400New"
        )
        let remMorning = TodoSortKey(
            isPinned: false,
            day: boundary.logicalDay(for: dec23TenAM, calendar: cal),
            timestamp: dec23TenAM,
            stableID: "rem1000"
        )

        let sorted = [remMorning, obsAfternoon, lateNightReminder, obsAppendedInheritsAfternoon].sorted(by: TodoOrdering.isBefore)
        XCTAssertEqual(sorted.map(\.stableID), [
            "remLateNight",
            "obs1400New",
            "obs1400",
            "rem1000",
        ])

        let doneSorted = [
            DoneSortKey(logicalDay: dec23, timestamp: boundary.timestamp(forLogicalDay: dec23, timePrefix: "10:00", calendar: cal), obsidianFilePath: "/v/2026_12_23.md", obsidianLineIndex: 2, stableID: "d1000"),
            DoneSortKey(logicalDay: boundary.logicalDay(for: dec24EarlyMorning, calendar: cal), timestamp: dec24EarlyMorning, stableID: "dLate"),
            DoneSortKey(logicalDay: dec23, timestamp: boundary.timestamp(forLogicalDay: dec23, timePrefix: "14:00", calendar: cal), obsidianFilePath: "/v/2026_12_23.md", obsidianLineIndex: 5, stableID: "d1400"),
        ].sorted(by: DoneOrdering.isBefore)
        XCTAssertEqual(doneSorted.map(\.stableID), ["dLate", "d1400", "d1000"])
    }

    func testLatestOrderingIgnoresPinAndPriority() {
        let day1 = Date(timeIntervalSince1970: 1_798_000_000)
        let day2 = day1.addingTimeInterval(-86_400)

        let pinnedOldA = TodoSortKey(isPinned: true, pinnedAt: day1, priority: .a, day: day2, timestamp: day2, stableID: "oldA")
        let newestPlain = TodoSortKey(isPinned: false, priority: nil, day: day1, timestamp: day1.addingTimeInterval(3600), stableID: "newPlain")
        let todayB = TodoSortKey(isPinned: false, priority: .b, day: day1, timestamp: day1.addingTimeInterval(600), stableID: "todayB")

        let sorted = [pinnedOldA, todayB, newestPlain].sorted(by: TodoOrdering.isBeforeLatest)
        XCTAssertEqual(sorted.map(\.stableID), ["newPlain", "todayB", "oldA"])
    }

    func testWikiLinkGroupingNormalizesTargetAndOrdersGroups() {
        struct Entry {
            let id: String
            let raw: String
            let key: TodoSortKey
        }
        let day = Date(timeIntervalSince1970: 1_798_000_000)
        let entries = [
            Entry(id: "plain", raw: "买咖啡豆", key: TodoSortKey(isPinned: false, day: day, timestamp: day, stableID: "plain")),
            Entry(id: "n1", raw: "修 [[刘海记|NotchPad]] 排序", key: TodoSortKey(isPinned: false, priority: .b, day: day, timestamp: day, stableID: "n1")),
            Entry(id: "n2", raw: "给 [[刘海记]] 加上更新提醒", key: TodoSortKey(isPinned: false, day: day, timestamp: day.addingTimeInterval(60), stableID: "n2")),
            Entry(id: "o1", raw: "在 [[outline sidebar#思维链]] 加折叠", key: TodoSortKey(isPinned: false, priority: .a, day: day, timestamp: day, stableID: "o1")),
        ]

        let groups = TodoWikiLinkGrouping.group(entries, rawTitle: \.raw, sortKey: \.key)
        XCTAssertEqual(groups.map(\.key.title), ["outline sidebar", "刘海记", ""])
        XCTAssertTrue(groups[2].key.isUngrouped)
        XCTAssertEqual(groups[0].items.map(\.id), ["o1"])
        XCTAssertEqual(groups[1].items.map(\.id), ["n1", "n2"])
        XCTAssertEqual(groups[2].items.map(\.id), ["plain"])
    }

    func testWikiLinkGroupingDoesNotCollideWithUngroupedSentinel() {
        struct Entry {
            let id: String
            let raw: String
            let key: TodoSortKey
        }
        let day = Date(timeIntervalSince1970: 1_798_000_000)
        let entries = [
            Entry(id: "plain", raw: "无链接任务", key: TodoSortKey(isPinned: false, day: day, timestamp: day, stableID: "plain")),
            Entry(id: "sentinel", raw: "[[__ungrouped__]] 碰撞测试", key: TodoSortKey(isPinned: false, day: day, timestamp: day, stableID: "sentinel")),
        ]
        let groups = TodoWikiLinkGrouping.group(entries, rawTitle: \.raw, sortKey: \.key)
        XCTAssertEqual(groups.count, 2)
        XCTAssertFalse(groups[0].key.isUngrouped)
        XCTAssertEqual(groups[0].key.title, "__ungrouped__")
        XCTAssertEqual(groups[0].items.map(\.id), ["sentinel"])
        XCTAssertTrue(groups[1].key.isUngrouped)
        XCTAssertEqual(groups[1].items.map(\.id), ["plain"])
    }

    func testStatusRankOrdersDoingAheadOfReviewAheadOfPaused() {
        let day = Date(timeIntervalSince1970: 1_798_000_000)
        let pausedNewer = TodoSortKey(isPinned: false, priority: nil, statusRank: 2, day: day, timestamp: day.addingTimeInterval(3600), stableID: "paused")
        let reviewMid = TodoSortKey(isPinned: false, priority: nil, statusRank: 1, day: day, timestamp: day.addingTimeInterval(1800), stableID: "review")
        let doingOlder = TodoSortKey(isPinned: false, priority: nil, statusRank: 0, day: day, timestamp: day, stableID: "doing")
        let pinnedPaused = TodoSortKey(isPinned: true, priority: nil, statusRank: 2, day: day, timestamp: day, stableID: "pinnedPaused")

        let sorted = [pausedNewer, reviewMid, doingOlder, pinnedPaused].sorted(by: TodoOrdering.isBefore)
        XCTAssertEqual(sorted.map(\.stableID), ["pinnedPaused", "doing", "review", "paused"])
    }

    func testWikiLinkGroupingPreservesDoingStatusRankInsideGroups() {
        struct Entry {
            let id: String
            let raw: String
            let key: TodoSortKey
        }
        let day = Date(timeIntervalSince1970: 1_798_000_000)
        let entries = [
            Entry(id: "paused", raw: "[[刘海记]] 暂停任务", key: TodoSortKey(isPinned: false, statusRank: 2, day: day, timestamp: day.addingTimeInterval(3600), stableID: "paused")),
            Entry(id: "review", raw: "[[刘海记]] 待审任务", key: TodoSortKey(isPinned: false, statusRank: 1, day: day, timestamp: day.addingTimeInterval(1800), stableID: "review")),
            Entry(id: "doing", raw: "[[刘海记]] 进行中任务", key: TodoSortKey(isPinned: false, statusRank: 0, day: day, timestamp: day, stableID: "doing")),
        ]
        let groups = TodoWikiLinkGrouping.group(entries, rawTitle: \.raw, sortKey: \.key)
        XCTAssertEqual(groups.count, 1)
        XCTAssertEqual(groups[0].items.map(\.id), ["doing", "review", "paused"])
    }
}
